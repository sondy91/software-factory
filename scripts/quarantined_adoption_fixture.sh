#!/bin/bash
# Synthetic quarantined adoption; never uses a real worker or publishes.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-adopt.XXXXXXXX")
image=sha256:216792844093cdacdccaf5815aa8c0e110d0df8e674b4323c38dd132e186c26a
worker=''
export FACTORY_FIXTURE_SECRET='synthetic-do-not-inherit'
cleanup() {
  if [[ -n $worker ]]; then docker rm -f "$worker" >/dev/null 2>&1 || true; fi
  if [[ -f "$fixture/parent/state/container.id" ]]; then
    id=$(cat "$fixture/parent/state/container.id")
    if [[ $id =~ ^[0-9a-f]{64}$ ]]; then docker rm -f "$id" >/dev/null 2>&1 || true; fi
  fi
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
cat > "$fixture/work/package.json" <<'JSON'
{"scripts":{"test":"node test-fixture.js"}}
JSON
cat > "$fixture/work/test-fixture.js" <<'JS'
const fs = require("fs");
if (process.env.GH_TOKEN || process.env.LINEAR_API_KEY || process.env.FACTORY_FIXTURE_SECRET) process.exit(1);
if (fs.existsSync("/var/run/docker.sock")) process.exit(1);
console.log("synthetic isolated test passed");
JS
gitclean -C "$fixture/work" add value package.json test-fixture.js
gitclean -C "$fixture/work" commit -qm 'chore: create base'
base=$(gitclean -C "$fixture/work" rev-parse HEAD)
printf 'candidate\n' > "$fixture/work/value"
gitclean -C "$fixture/work" add value
gitclean -C "$fixture/work" commit -qm 'fix: change value'
head=$(gitclean -C "$fixture/work" rev-parse HEAD)
cat > "$fixture/work/evil.sh" <<'SH'
#!/bin/sh
touch "$HOME/fsmonitor-ran"
exit 0
SH
chmod +x "$fixture/work/evil.sh"
gitclean -C "$fixture/work" config core.fsmonitor ./evil.sh
cat > "$fixture/handoff.json" <<'JSON'
{"acceptanceCriteria":["Synthetic value changes"],"unresolvedFindings":[],"nextAction":"Independent review"}
JSON
worker=$(docker run -d --pull=never --network none --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=16m --cap-drop ALL --security-opt no-new-privileges \
  "$image" sh -c 'exec sleep 300')
[[ $worker =~ ^[0-9a-f]{64}$ ]]
if python3 "$root/scripts/adopt_quarantined_candidate.py" \
  --workspace "$fixture/work" --state-dir "$fixture/parent/state-running" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" \
  --candidate "$head" --handoff "$fixture/handoff.json" --worker-container "$worker"; then
  echo 'Running worker unexpectedly adopted' >&2; exit 1
fi
docker stop --time 2 "$worker" >/dev/null
[[ $(docker inspect -f '{{.State.Running}}' "$worker") == false ]]
if python3 "$root/scripts/adopt_quarantined_candidate.py" \
  --workspace "$fixture/work" --state-dir "$fixture/parent/state" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" \
  --candidate 0000000000000000000000000000000000000000 --handoff "$fixture/handoff.json" \
  --worker-container "$worker"; then
  echo 'Mismatched candidate unexpectedly adopted' >&2; exit 1
fi
[[ ! -e "$fixture/home/fsmonitor-ran" ]]
python3 "$root/scripts/adopt_quarantined_candidate.py" \
  --workspace "$fixture/work" --state-dir "$fixture/parent/state" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" \
  --candidate "$head" --handoff "$fixture/handoff.json" --worker-container "$worker"
[[ ! -e "$fixture/home/fsmonitor-ran" ]]
python3 - "$fixture/parent/state/review-checkpoint.json" "$head" <<'PYTEST'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f: checkpoint = json.load(f)
assert checkpoint['status'] == 'awaiting_independent_review'
assert checkpoint['candidateBinding']['candidate'] == sys.argv[2]
assert checkpoint['candidateBinding']['test']['command'] == 'npm-test'
assert checkpoint['candidateBinding']['test']['exitCode'] == 0
print(checkpoint['checkpointSha256'])
PYTEST
digest=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["checkpointSha256"])' "$fixture/parent/state/review-checkpoint.json")
if python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/state" \
  --candidate "$head" --checkpoint-sha256 "$digest"; then
  echo 'Unreviewed candidate unexpectedly passed the publication gate' >&2; exit 1
fi
python3 "$root/scripts/candidate_independent_review.py" --state-dir "$fixture/parent/state" \
  --candidate "$head" --checkpoint-sha256 "$digest" --verdict pass --reviewer fixture-reviewer
if python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/state" \
  --candidate "$head" --checkpoint-sha256 0000000000000000000000000000000000000000000000000000000000000000; then
  echo 'Wrong checkpoint digest unexpectedly passed the publication gate' >&2; exit 1
fi
python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/state" \
  --candidate "$head" --checkpoint-sha256 "$digest"
[[ ! -e "$fixture/parent/state/publication-plan.json" ]]
if python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/state" \
  --candidate "$head" --checkpoint-sha256 "$digest" \
  --approve 0000000000000000000000000000000000000000000000000000000000000000; then
  echo 'Wrong approval hash unexpectedly recorded a publication plan' >&2; exit 1
fi
python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/state" \
  --candidate "$head" --checkpoint-sha256 "$digest" --approve "$digest"
[[ -f "$fixture/parent/state/publication-plan.json" ]]
plan=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["planSha256"])' "$fixture/parent/state/publication-plan.json")
if python3 "$root/scripts/import_verified_candidate.py" --state-dir "$fixture/parent/state" \
  --destination "$fixture/parent/clean-wrong" --candidate "$head" \
  --plan-sha256 0000000000000000000000000000000000000000000000000000000000000000; then
  echo 'Wrong plan digest unexpectedly imported a candidate' >&2; exit 1
fi
python3 "$root/scripts/import_verified_candidate.py" --state-dir "$fixture/parent/state" \
  --destination "$fixture/parent/clean" --candidate "$head" --plan-sha256 "$plan"
[[ $(gitclean -C "$fixture/parent/clean" rev-parse HEAD) == "$head" ]]
[[ ! -e "$fixture/home/fsmonitor-ran" ]]
mkdir -m 700 "$fixture/parent/cancel-state"
touch "$fixture/parent/cancel-state/control.lock"
python3 - "$fixture/parent/cancel-state" <<'PY'
import json, os, sys
from pathlib import Path
state = Path(sys.argv[1])
(state / "cancel-requested.json").write_text(json.dumps({"verificationId": "1" * 32}), encoding="utf-8")
os.chmod(state / "cancel-requested.json", 0o600)
PY
if python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/cancel-state" \
  --candidate "$head" --checkpoint-sha256 "$digest"; then
  echo 'Unreconciled cancellation unexpectedly passed the publication gate' >&2; exit 1
fi
python3 - "$fixture/parent/cancel-state" <<'PY'
import json, os, sys
from pathlib import Path
state = Path(sys.argv[1])
(state / "cancelled.json").write_text(json.dumps({"verificationId": "1" * 32, "status": "exited"}), encoding="utf-8")
os.chmod(state / "cancelled.json", 0o600)
PY
if python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/cancel-state" \
  --candidate "$head" --checkpoint-sha256 "$digest"; then
  echo 'Cancelled attempt unexpectedly passed the publication gate' >&2; exit 1
fi
printf '%s\n' 'Quarantined adoption fixture passed'
