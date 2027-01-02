#!/bin/bash
set -euo pipefail

ack=--i-understand-that-this-will-be-running-without-the-usual-guardrails
if [[ ( $# -ne 5 && $# -ne 6 ) || "${5:-}" != "$ack" || ( $# -eq 6 && "$6" != --queue-mode ) ]]; then
  echo "Usage: bash scripts/run-symphony-eval.sh <upstream-checkout> <scratch-checkout> <work-root> <linear-issue-uuid> $ack [--queue-mode]" >&2
  exit 2
fi

CODEX_HOME="${CODEX_HOME:-$HOME/.software-factory/codex}"
if [[ "$CODEX_HOME" != /* || ! -d "$CODEX_HOME" || "$CODEX_HOME" == "$HOME/.codex" ]]; then
  echo "Use an existing absolute, dedicated CODEX_HOME directory (default: \$HOME/.software-factory/codex). Do not use ~/.codex; authenticate the dedicated profile first." >&2
  exit 2
fi

factory_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
upstream="$(cd -- "$1" && pwd -P)"
scratch="$(cd -- "$2" && pwd -P)"
work_root="$(cd -- "$3" && pwd -P)"
pin=be10a1b79df723d6d7612b5651c8522704dafb2e

if [[ "$work_root" == / || "$work_root" == "$factory_root" || "$work_root" == "$upstream" || "$work_root" == "$scratch" ||
      "$factory_root/" == "$work_root/"* || "$upstream/" == "$work_root/"* || "$scratch/" == "$work_root/"* ||
      "$work_root/" == "$factory_root/"* || "$work_root/" == "$upstream/"* || "$work_root/" == "$scratch/"* ]]; then
  echo "Use a dedicated work directory outside all three checkouts." >&2
  exit 2
fi

if [[ "$(git -C "$upstream" rev-parse HEAD)" != "$pin" ]]; then
  echo "Check out the pinned Symphony revision before building." >&2
  exit 2
fi

git -C "$upstream" apply --reverse --check "$factory_root/eval/symphony-single-issue.patch"
if [[ "$scratch" == "$factory_root" || "$scratch" == "$upstream" ]]; then
  echo "Select a dedicated scratch checkout." >&2
  exit 2
fi

# Verify the prepared checkout against the selected issue and current remote base.
(for checkout in "$work_root"/*; do
  if [[ -e "$checkout/.git" ]]; then
    gitdir="$(git -C "$checkout" rev-parse --absolute-git-dir)"
    [[ ! -e "$gitdir/local-writer.lock" ]] || { completed=1; echo "Local writer requires reconciliation" >&2; exit 1; }
  fi
done
cd -- "$upstream/elixir" && mise exec -- elixir "$factory_root/scripts/prepare_factory_run.exs" --verify --scratch "$scratch" --issue-id "$4")

export CODEX_HOME
export FACTORY_EVAL_CODEX_LAUNCHER="$factory_root/scripts/codex-worker.sh"
export FACTORY_EVAL_CODEX_BIN="$(command -v codex || true)"
export FACTORY_EVAL_ISSUE_ID="$4"
export FACTORY_EVAL_SOURCE="$scratch"
export FACTORY_EVAL_WORK_ROOT="$work_root"
export FACTORY_EVAL_RUN_BINDING="$(printf '%s' "$(dirname -- "$work_root")" | shasum -a 256 | cut -d ' ' -f 1)"
# The relay records observed thread/start evidence here; the controller
# records the attempt only from this confirmation, never from intent.
export FACTORY_EVAL_LAUNCH_CONFIRMATION="$(dirname -- "$work_root")/launch-confirmation.json"
if [[ $# -eq 6 ]]; then
  export FACTORY_EVAL_MODE=queue
  issue_json="$(node "$factory_root/scripts/factory-preflight.mjs" "$FACTORY_EVAL_ISSUE_ID" --queue-mode)"
  issue_key="$(node -p 'JSON.parse(require("node:fs").readFileSync(0, "utf8")).issue' <<< "$issue_json")"
else
  export FACTORY_EVAL_MODE=manual
  node "$factory_root/scripts/factory-preflight.mjs" "$FACTORY_EVAL_ISSUE_ID"
fi

workflow="$factory_root/eval/WORKFLOW.md"
grok_result=
if [[ -n "${FACTORY_EVAL_GROK:-}" ]]; then
  run_root="$(dirname -- "$work_root")"
  if [[ -n "${FACTORY_EVAL_LOCAL_MODEL:-}" || -n "${FACTORY_EVAL_HEX_PROJECT:-}" || "$work_root" != "$run_root/work" || ! -f "$run_root/grok-settings.json" || -e "$run_root/grok-result.json" ]]; then
    echo "A Grok run needs fresh Grok settings beside the work root, and supports no local model or Hex bundle." >&2
    exit 2
  fi
  export FACTORY_EVAL_CODEX_LAUNCHER="$factory_root/scripts/grok-worker.sh"
  grok_result="$run_root/grok-result.json"
fi
if [[ -n "${FACTORY_EVAL_LOCAL_MODEL:-}" ]]; then
  # Local models load slowly and generate slowly, and follow a literal example best.
  if [[ "$(cd -- "$CODEX_HOME" && pwd -P)" != "$(dirname -- "$work_root")/codex-home" || -e "$CODEX_HOME/auth.json" ]]; then
    echo "A local model needs its own credential-free CODEX_HOME beside the work root." >&2
    exit 2
  fi
  workflow="$(dirname -- "$work_root")/WORKFLOW.local.md"
  awk '{ print } $0 == "codex:" && !done { print "  stall_timeout_ms: 1200000"; print "  read_timeout_ms: 60000"; print "  turn_timeout_ms: 3600000"; done = 1 } END { if (!done) exit 1 }' \
    "$factory_root/eval/WORKFLOW.md" > "$workflow"
  cat >> "$workflow" <<'EOF'

Every value in `.factory-worker-report.json` must be one plain string on one line.
Never use a list or an object for `tests`. Follow this shape exactly:

```json
{"issue": "{{ issue.identifier }}", "status": "ready", "summary": "What changed.", "tests": "npm run qa passed.", "improvement": "none"}
```
EOF
  chmod 600 "$workflow"
fi

source "$factory_root/scripts/factory_claim.sh"
claim_registry="$HOME/Library/Application Support/SoftwareFactory/claims"
factory_claim_acquire "$claim_registry" "$FACTORY_EVAL_ISSUE_ID" "$work_root" "$$"
claim="$claim_registry/$FACTORY_EVAL_ISSUE_ID"
lock="$work_root/.controller-lock"
if ! mkdir "$lock"; then
  echo "This work root has a controller lock. Reconcile the prior controller before clearing it." >&2
  exit 2
fi
controller_pid=
completed=0
cleanup() {
  if [[ -n "$controller_pid" ]] && kill -0 "$controller_pid" 2>/dev/null; then
    kill -TERM "$controller_pid" 2>/dev/null || true
    wait "$controller_pid" 2>/dev/null || true
  fi
  # Keep the lock while the Grok adapter is still ending its processes.
  if [[ -n "$grok_result" ]]; then
    for _ in $(seq 1 60); do
      grep -q '"status":"running"' "$grok_result" 2>/dev/null || break
      sleep 0.5
    done
    if [[ -e "$grok_result" ]] && ! grep -q '"processes_ended":true' "$grok_result" 2>/dev/null; then
      echo "Grok cleanup is unconfirmed; controller lock retained: $lock" >&2
      return
    fi
  fi
  rmdir -- "$lock"
  if [[ "$completed" == 1 ]]; then
    factory_claim_release "$claim" "$$" || echo "Claim retained for reconciliation: $claim" >&2
  fi
}
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

for checkout in "$work_root"/*; do
  if [[ -e "$checkout/.git" ]]; then
    gitdir="$(git -C "$checkout" rev-parse --absolute-git-dir)"
    [[ ! -e "$gitdir/local-writer.lock" ]] || { completed=1; echo "Local writer requires reconciliation" >&2; exit 1; }
  fi
done
cd -- "$upstream/elixir"
mise exec -- mix build
if [[ "$FACTORY_EVAL_MODE" == queue ]]; then
  node "$factory_root/scripts/factory-preflight.mjs" --claim "$FACTORY_EVAL_ISSUE_ID" "$issue_key"
fi
mise exec -- ./bin/symphony "$ack" --logs-root "$work_root/logs" "$workflow" &
controller_pid=$!
if wait "$controller_pid"; then
  controller_status=0
else
  controller_status=$?
fi
controller_pid=
if [[ "$controller_status" == 0 ]]; then completed=1; fi
exit "$controller_status"
