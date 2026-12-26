#!/bin/bash
# Cancel a real isolated verifier during a synthetic long-running test.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-active-cancel.XXXXXXXX")
pid=''
cleanup() {
  if [[ -n $pid ]] && kill -0 "$pid" 2>/dev/null; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
  if [[ -f "$fixture/state/container.id" ]]; then
    id=$(cat "$fixture/state/container.id")
    if [[ $id =~ ^[0-9a-f]{64}$ ]]; then docker rm -f "$id" >/dev/null 2>&1 || true; fi
  fi
  rm -rf "$fixture"
}
trap cleanup EXIT
mkdir "$fixture/work" "$fixture/home"
gitclean() {
  env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR \
    -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES \
    HOME="$fixture/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_ALLOW_PROTOCOL=file git "$@"
}
gitclean -C "$fixture/work" init -q
gitclean -C "$fixture/work" config user.name 'Fixture'
gitclean -C "$fixture/work" config user.email 'fixture@localhost'
printf '{"scripts":{"test":"node test.js"}}\n' > "$fixture/work/package.json"
printf 'require("fs").writeFileSync("/tmp/test-started", "1"); setTimeout(() => {}, 30000);\n' > "$fixture/work/test.js"
printf 'base\n' > "$fixture/work/value"
gitclean -C "$fixture/work" add .
gitclean -C "$fixture/work" commit -qm 'chore: create base'
base=$(gitclean -C "$fixture/work" rev-parse HEAD)
printf 'candidate\n' > "$fixture/work/value"
gitclean -C "$fixture/work" add value
gitclean -C "$fixture/work" commit -qm 'fix: change value'
head=$(gitclean -C "$fixture/work" rev-parse HEAD)
gitclean -C "$fixture/work" bundle create "$fixture/candidate.bundle" HEAD
python3 "$root/scripts/isolated_candidate_verify.py" --bundle "$fixture/candidate.bundle" --state-dir "$fixture/state" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" --candidate "$head" --test npm-test \
  > "$fixture/verifier.log" 2>&1 &
pid=$!
started=0
for _ in $(seq 1 300); do
  if [[ -f "$fixture/state/container.id" ]]; then
    id=$(cat "$fixture/state/container.id")
    if [[ $id =~ ^[0-9a-f]{64}$ ]] && docker exec "$id" sh -c 'test -f /tmp/test-started' >/dev/null 2>&1; then
      started=1; break
    fi
  fi
  kill -0 "$pid" 2>/dev/null || { cat "$fixture/verifier.log" >&2; echo 'Verifier exited before test started' >&2; exit 1; }
  sleep 0.1
done
[[ $started == 1 ]] || { echo 'Synthetic test did not start' >&2; exit 1; }
python3 "$root/scripts/reconcile_candidate_verification.py" --state-dir "$fixture/state"
if wait "$pid"; then echo 'Cancelled verifier unexpectedly passed' >&2; exit 1; fi
pid=''
[[ -f "$fixture/state/cancelled.json" && ! -e "$fixture/state/candidate-verification.json" ]]
[[ $(docker inspect -f '{{.State.Status}} {{.State.Running}}' "$id") == 'exited false' ]]
printf '%s\n' 'Active candidate cancellation fixture passed'
