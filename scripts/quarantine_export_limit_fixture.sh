#!/bin/bash
# Verify an oversized synthetic export fails and is reconciled.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-export-limit.XXXXXXXX")
worker=''
cleanup() {
  for cidfile in "$fixture"/parent/factory-quarantine-export-*/export-container.id; do
    if [[ -f $cidfile ]]; then
      id=$(cat "$cidfile")
      if [[ $id =~ ^[0-9a-f]{64}$ ]]; then docker rm -f "$id" >/dev/null 2>&1 || true; fi
    fi
  done
  if [[ -n $worker ]]; then docker rm -f "$worker" >/dev/null 2>&1 || true; fi
  rm -rf "$fixture"
}
trap cleanup EXIT
mkdir "$fixture/work" "$fixture/home" "$fixture/parent"
chmod 700 "$fixture/parent"
gitclean() {
  env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR \
    -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES \
    HOME="$fixture/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_ALLOW_PROTOCOL=file git "$@"
}
gitclean -C "$fixture/work" init -q
gitclean -C "$fixture/work" config user.name 'Fixture'
gitclean -C "$fixture/work" config user.email 'fixture@localhost'
printf 'base\n' > "$fixture/work/value"
gitclean -C "$fixture/work" add value
gitclean -C "$fixture/work" commit -qm 'chore: create base'
base=$(gitclean -C "$fixture/work" rev-parse HEAD)
python3 - "$fixture/work/large.bin" <<'PY'
import os, sys
with open(sys.argv[1], 'wb') as f:
    for _ in range(66):
        f.write(os.urandom(1024 * 1024))
PY
gitclean -C "$fixture/work" add large.bin
gitclean -C "$fixture/work" commit -qm 'test: add oversized fixture'
head=$(gitclean -C "$fixture/work" rev-parse HEAD)
printf '%s\n' '{"acceptanceCriteria":["Fixture"],"unresolvedFindings":[],"nextAction":"Review"}' > "$fixture/handoff.json"
run_id=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
worker=$(docker run -d --pull=never --network none --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=16m --cap-drop ALL --security-opt no-new-privileges \
  --label "com.softwarefactory.run=$run_id" \
  --label "com.softwarefactory.project=11111111-1111-1111-1111-111111111111" \
  --label "com.softwarefactory.repository=fixture/project" \
  --label "com.softwarefactory.issue=22222222-2222-2222-2222-222222222222" \
  --label "com.softwarefactory.base=$base" \
  --mount "type=bind,src=$fixture/work,dst=/work" \
  sha256:216792844093cdacdccaf5815aa8c0e110d0df8e674b4323c38dd132e186c26a sh -c 'exit 0')
[[ $(docker wait "$worker") == 0 ]]
if python3 "$root/scripts/adopt_quarantined_candidate.py" --workspace "$fixture/work" --state-dir "$fixture/parent/state" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" --candidate "$head" \
  --handoff "$fixture/handoff.json" --worker-container "$worker" --run-id "$run_id"; then
  echo 'Oversized export unexpectedly passed' >&2; exit 1
fi
[[ ! -e "$fixture/parent/state" ]]
exports=("$fixture"/parent/factory-quarantine-export-*)
[[ ${#exports[@]} == 1 && -f ${exports[0]}/export-container.id ]]
python3 "$root/scripts/reconcile_quarantine_export.py" --export-root "${exports[0]}"
[[ -f ${exports[0]}/export-stopped.json ]]
printf '%s\n' 'Oversized export was rejected and reconciled'
