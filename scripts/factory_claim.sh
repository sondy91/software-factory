#!/bin/bash
# Local, single-account claim. Direct callers must use the same registry.

factory_claim_acquire() {
  local registry="$1" issue="$2" work="$3" owner="$4" claim
  [[ "$issue" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || return 2
  [[ "$work" == /* && "$owner" =~ ^[0-9]+$ ]] || return 2
  umask 077
  mkdir -p -- "$registry" || return
  claim="$registry/$issue"
  if ! mkdir -- "$claim" 2>/dev/null; then
    echo "Issue already claimed; inspect $claim and reconcile before retrying." >&2
    return 1
  fi
  # A partial record remains claimed if the host stops here.
  printf '%s\n' "$work" > "$claim/work-root" || return
  printf '%s\n' "$owner" > "$claim/launcher-pid" || return
}

factory_claim_release() {
  local claim="$1" owner="$2" count run_id
  [[ -f "$claim/launcher-pid" && ! -L "$claim/launcher-pid" && "$(cat "$claim/launcher-pid")" == "$owner" ]] || return 1
  # Remove only records we own; unexpected contents retain the claim.
  count="$(ls -A "$claim" | wc -l | tr -d ' ')"
  [[ -f "$claim/work-root" && ! -L "$claim/work-root" ]] || return 1
  if [[ "$count" == 3 || "$count" == 4 ]]; then
    [[ -f "$claim/run-id" && ! -L "$claim/run-id" ]] || return 1
    run_id="$(cat "$claim/run-id")"
    [[ "$run_id" =~ ^[0-9a-f]{64}$ ]] || return 1
    if [[ "$count" == 4 ]]; then
      [[ -f "$claim/target.json" && ! -L "$claim/target.json" && $(wc -c < "$claim/target.json") -le 4096 ]] || return 1
      rm -- "$claim/target.json" || return
    fi
    rm -- "$claim/run-id" || return
  else
    [[ "$count" == 2 ]] || return 1
  fi
  rm -- "$claim/work-root" "$claim/launcher-pid" || return
  rmdir -- "$claim"
}

factory_claim_bind_run() {
  [[ $# -eq 2 && ${BASH_SUBSHELL:-1} -eq 0 ]] || return 2
  local claim="$1" run_id="$2"
  [[ "$run_id" =~ ^[0-9a-f]{64}$ && -d "$claim" && ! -L "$claim" &&
     -f "$claim/launcher-pid" && ! -L "$claim/launcher-pid" &&
     -f "$claim/work-root" && ! -L "$claim/work-root" &&
     "$(cat "$claim/launcher-pid")" == "$$" &&
     "$(ls -A "$claim" | wc -l | tr -d ' ')" == 2 ]] || return 1
  (set -o noclobber; printf '%s\n' "$run_id" > "$claim/run-id")
}

# Acquire only after the selected Finstrel issue and exact remote base pass.
# Repeat the check while holding the claim; no worker may start before return.
factory_claim_finstrel() {
  [[ $# -eq 4 && ${BASH_SUBSHELL:-1} -eq 0 && ${HOME:-} == /* ]] || return 2
  local registry="$HOME/Library/Application Support/SoftwareFactory/claims" issue="$1" key="$2" base="$3" work="$4" run_id owner="$$" factory_root target_before target_after home_root
  [[ "$work" == /* && "$issue" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ && "$key" =~ ^AS-[0-9]+$ && "$base" =~ ^[0-9a-f]{40}$ ]] || return 2
  [[ -d "$work" && ! -L "$work" ]] || return 2
  work="$(cd -- "$work" && pwd -P)" || return 2
  home_root="$(cd -- "$HOME" && pwd -P)" || return 2
  [[ "$work" != / && "$home_root" != / ]] || return 2
  [[ "$work/" != "$home_root/"* && "$home_root/" != "$work/"* ]] || return 2
  factory_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)" || return 1
  target_before="$(node "$factory_root/scripts/factory-preflight.mjs" --finstrel-target "$issue" "$key" "$base")" || return 1
  factory_claim_acquire "$registry" "$issue" "$work" "$owner" || return 1
  if ! target_after="$(node "$factory_root/scripts/factory-preflight.mjs" --finstrel-target "$issue" "$key" "$base")" || [[ "$target_before" != "$target_after" ]]; then
    factory_claim_release "$registry/$issue" "$owner" || echo "Claim retained for reconciliation: $registry/$issue" >&2
    return 1
  fi
  if ! run_id="$(/usr/bin/openssl rand -hex 32)" || [[ ! "$run_id" =~ ^[0-9a-f]{64}$ ]] || ! factory_claim_bind_run "$registry/$issue" "$run_id"; then
    echo "Claim retained for reconciliation: $registry/$issue" >&2
    return 1
  fi
  if [[ -z "$target_after" || ${#target_after} -gt 4095 ]] || ! (set -o noclobber; printf '%s\n' "$target_after" > "$registry/$issue/target.json"); then
    echo "Claim retained for reconciliation: $registry/$issue" >&2
    return 1
  fi
}

factory_claim_reconcile() {
  local registry="$1" issue="$2" note="$3" claim pid archive guard
  [[ "$issue" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ && -n "$note" ]] || return 2
  claim="$registry/$issue"
  guard="$registry/.reconcile-$issue"
  if ! mkdir -- "$guard" 2>/dev/null; then
    echo "Another reconciliation is active or requires inspection: $guard" >&2
    return 1
  fi
  if [[ ! -d "$claim" || -L "$claim" ]]; then rmdir -- "$guard"; return 1; fi
  if [[ -f "$claim/launcher-pid" ]]; then
    pid="$(cat "$claim/launcher-pid")"
    if [[ ! "$pid" =~ ^[0-9]+$ ]]; then rmdir -- "$guard"; return 1; fi
    if kill -0 "$pid" 2>/dev/null; then
      echo "Recorded launcher PID is still present; inspect it before reconciliation." >&2
      rmdir -- "$guard"
      return 1
    fi
  fi
  mkdir -p -- "$registry/archive" || { rmdir -- "$guard"; return 1; }
  archive="$(mktemp -d "$registry/archive/$issue.XXXXXXXX")" || { rmdir -- "$guard"; return 1; }
  printf '%s\n' "$note" > "$archive/operator-evidence" || { rmdir -- "$guard"; return 1; }
  mv -- "$claim" "$archive/claim" || { rmdir -- "$guard"; return 1; }
  rmdir -- "$guard" || return
  echo "Claim archived at $archive"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  if [[ $# -ne 4 || "$1" != reconcile || "$3" != --confirmed-stopped-and-reviewed ]]; then
    echo 'Usage: bash scripts/factory_claim.sh reconcile ISSUE_UUID --confirmed-stopped-and-reviewed "evidence"' >&2
    exit 2
  fi
  factory_claim_reconcile "$HOME/Library/Application Support/SoftwareFactory/claims" "$2" "$4"
fi
