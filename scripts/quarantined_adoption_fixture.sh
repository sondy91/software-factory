#!/bin/bash
# Synthetic quarantined adoption; never uses a real worker or publishes.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-adopt.XXXXXXXX")
image=sha256:216792844093cdacdccaf5815aa8c0e110d0df8e674b4323c38dd132e186c26a
worker=''
unrelated=''
failed=''
run_id=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
export FACTORY_FIXTURE_SECRET='synthetic-do-not-inherit'
cleanup() {
  for cidfile in "$fixture"/parent/factory-quarantine-export-*/export-container.id; do
    if [[ -f $cidfile ]]; then
      id=$(cat "$cidfile")
      if [[ $id =~ ^[0-9a-f]{64}$ ]]; then
        docker unpause "$id" >/dev/null 2>&1 || true
        docker rm -f "$id" >/dev/null 2>&1 || true
      fi
    fi
  done
  if [[ -n $worker ]]; then docker rm -f "$worker" >/dev/null 2>&1 || true; fi
  if [[ -n $unrelated ]]; then docker rm -f "$unrelated" >/dev/null 2>&1 || true; fi
  if [[ -n $failed ]]; then docker rm -f "$failed" >/dev/null 2>&1 || true; fi
  for cidfile in "$fixture"/parent/state*/container.id; do
    if [[ -f $cidfile ]]; then
      id=$(cat "$cidfile")
      if [[ $id =~ ^[0-9a-f]{64}$ ]]; then docker rm -f "$id" >/dev/null 2>&1 || true; fi
    fi
  done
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
  --label "com.softwarefactory.run=$run_id" \
  --label "com.softwarefactory.project=11111111-1111-1111-1111-111111111111" \
  --label "com.softwarefactory.repository=fixture/project" \
  --label "com.softwarefactory.issue=22222222-2222-2222-2222-222222222222" \
  --label "com.softwarefactory.base=$base" \
  --mount "type=bind,src=$fixture/work,dst=/work" \
  "$image" sh -c 'while [ ! -f /work/fixture-stop ]; do sleep 0.1; done')
[[ $worker =~ ^[0-9a-f]{64}$ ]]
if python3 "$root/scripts/adopt_quarantined_candidate.py" \
  --workspace "$fixture/work" --state-dir "$fixture/parent/state-running" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" \
  --candidate "$head" --handoff "$fixture/handoff.json" --worker-container "$worker" --run-id "$run_id"; then
  echo 'Running worker unexpectedly adopted' >&2; exit 1
fi
touch "$fixture/work/fixture-stop"
[[ $(docker wait "$worker") == 0 ]]
[[ $(docker inspect -f '{{.State.Running}}' "$worker") == false ]]
unrelated=$(docker run -d --pull=never --network none --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=16m --cap-drop ALL --security-opt no-new-privileges \
  "$image" sh -c 'exit 0')
for _ in $(seq 1 50); do
  [[ $(docker inspect -f '{{.State.Running}}' "$unrelated") == false ]] && break
  sleep 0.1
done
if python3 "$root/scripts/adopt_quarantined_candidate.py" \
  --workspace "$fixture/work" --state-dir "$fixture/parent/state-unrelated" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" \
  --candidate "$head" --handoff "$fixture/handoff.json" --worker-container "$unrelated" --run-id "$run_id"; then
  echo 'Unrelated stopped container unexpectedly adopted' >&2; exit 1
fi
[[ ! -e "$fixture/parent/state-unrelated" ]]
if python3 "$root/scripts/adopt_quarantined_candidate.py" \
  --workspace "$fixture/work" --state-dir "$fixture/parent/state-wrong-project" \
  --project 33333333-3333-3333-3333-333333333333 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" \
  --candidate "$head" --handoff "$fixture/handoff.json" --worker-container "$worker" --run-id "$run_id"; then
  echo 'Wrong project unexpectedly adopted' >&2; exit 1
fi
[[ ! -e "$fixture/parent/state-wrong-project" ]]
failed=$(docker run -d --pull=never --network none --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=16m --cap-drop ALL --security-opt no-new-privileges \
  --label "com.softwarefactory.run=$run_id" \
  --label "com.softwarefactory.project=11111111-1111-1111-1111-111111111111" \
  --label "com.softwarefactory.repository=fixture/project" \
  --label "com.softwarefactory.issue=22222222-2222-2222-2222-222222222222" \
  --label "com.softwarefactory.base=$base" \
  --mount "type=bind,src=$fixture/work,dst=/work" \
  "$image" sh -c 'exit 1')
[[ $(docker wait "$failed") == 1 ]]
if python3 "$root/scripts/adopt_quarantined_candidate.py" \
  --workspace "$fixture/work" --state-dir "$fixture/parent/state-failed" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" \
  --candidate "$head" --handoff "$fixture/handoff.json" --worker-container "$failed" --run-id "$run_id"; then
  echo 'Failed worker unexpectedly adopted' >&2; exit 1
fi
[[ ! -e "$fixture/parent/state-failed" ]]
if python3 "$root/scripts/adopt_quarantined_candidate.py" \
  --workspace "$fixture/work" --state-dir "$fixture/parent/state-mismatch" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" \
  --candidate 0000000000000000000000000000000000000000 --handoff "$fixture/handoff.json" \
  --worker-container "$worker" --run-id "$run_id"; then
  echo 'Mismatched candidate unexpectedly adopted' >&2; exit 1
fi
[[ ! -e "$fixture/home/fsmonitor-ran" ]]
if ! python3 "$root/scripts/adopt_quarantined_candidate.py" \
  --workspace "$fixture/work" --state-dir "$fixture/parent/state" \
  --project 11111111-1111-1111-1111-111111111111 --repo fixture/project \
  --issue 22222222-2222-2222-2222-222222222222 --base "$base" \
  --candidate "$head" --handoff "$fixture/handoff.json" --worker-container "$worker" --run-id "$run_id"; then
  for diagnostic in "$fixture"/parent/factory-quarantine-export-*/copy-diagnostic.log; do
    if [[ -f $diagnostic ]]; then cat "$diagnostic" >&2; fi
  done
  exit 1
fi
[[ ! -e "$fixture/home/fsmonitor-ran" ]]
python3 - "$fixture/parent/state/review-checkpoint.json" "$head" <<'PYTEST'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f: checkpoint = json.load(f)
assert checkpoint['status'] == 'awaiting_controller_claim'
assert checkpoint['candidateBinding']['candidate'] == sys.argv[2]
assert checkpoint['candidateBinding']['test']['command'] == 'npm-test'
assert checkpoint['candidateBinding']['test']['exitCode'] == 0
assert checkpoint['workerProvenance']['status'] == 'observed_stopped'
assert checkpoint['workerProvenance']['candidate'] == sys.argv[2]
print(checkpoint['checkpointSha256'])
PYTEST
cp -R "$fixture/parent/state" "$fixture/parent/state-provenance-bad"
chmod 700 "$fixture/parent/state-provenance-bad"
rm "$fixture/parent/state-provenance-bad/review-checkpoint.json"
python3 - "$fixture/parent/state-provenance-bad/worker-provenance.json" <<'PYTEST'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f: record = json.load(f)
record['runId'] = 'f' * 64
with open(sys.argv[1], 'w', encoding='utf-8') as f: json.dump(record, f)
PYTEST
if python3 "$root/scripts/candidate_checkpoint.py" --state-dir "$fixture/parent/state-provenance-bad" --handoff "$fixture/handoff.json"; then
  echo 'Tampered worker provenance unexpectedly passed' >&2; exit 1
fi
[[ ! -e "$fixture/parent/state-provenance-bad/review-checkpoint.json" ]]
digest=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["checkpointSha256"])' "$fixture/parent/state/review-checkpoint.json")
if python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/state" \
  --candidate "$head" --checkpoint-sha256 "$digest"; then
  echo 'Unreviewed candidate unexpectedly passed the publication gate' >&2; exit 1
fi
if python3 "$root/scripts/candidate_independent_review.py" --state-dir "$fixture/parent/state" \
  --candidate "$head" --checkpoint-sha256 "$digest" --verdict pass --reviewer fixture-reviewer; then
  echo 'Unclaimed candidate unexpectedly accepted a review' >&2; exit 1
fi
[[ ! -e "$fixture/parent/state/independent-review.json" ]]
# Simulate a legacy checkpoint to verify that unverified attestations remain fenced.
cp -R "$fixture/parent/state" "$fixture/parent/state-legacy"
python3 - "$fixture/parent/state-legacy/review-checkpoint.json" <<'PYTEST'
import hashlib, json, sys
path = sys.argv[1]
with open(path, encoding='utf-8') as f: checkpoint = json.load(f)
checkpoint.pop('checkpointSha256')
checkpoint['status'] = 'awaiting_independent_review'
checkpoint['checkpointSha256'] = hashlib.sha256(json.dumps(checkpoint, separators=(',', ':'), ensure_ascii=False).encode()).hexdigest()
with open(path, 'w', encoding='utf-8') as f: json.dump(checkpoint, f)
PYTEST
legacy_digest=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["checkpointSha256"])' "$fixture/parent/state-legacy/review-checkpoint.json")
python3 "$root/scripts/candidate_independent_review.py" --state-dir "$fixture/parent/state-legacy" \
  --candidate "$head" --checkpoint-sha256 "$legacy_digest" --verdict pass --reviewer fixture-reviewer
if python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/state" \
  --candidate "$head" --checkpoint-sha256 0000000000000000000000000000000000000000000000000000000000000000; then
  echo 'Wrong checkpoint digest unexpectedly passed the publication gate' >&2; exit 1
fi
if python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/state-legacy" \
  --candidate "$head" --checkpoint-sha256 "$legacy_digest"; then
  echo 'Unverified reviewer attestation unexpectedly passed' >&2; exit 1
fi
if python3 "$root/scripts/candidate_publication_gate.py" --state-dir "$fixture/parent/state-legacy" \
  --candidate "$head" --checkpoint-sha256 "$legacy_digest" --approve "$legacy_digest"; then
  echo 'Unverified reviewer attestation unexpectedly authorized a plan' >&2; exit 1
fi
[[ ! -e "$fixture/parent/state-legacy/publication-plan.json" ]]
if python3 "$root/scripts/import_verified_candidate.py" --state-dir "$fixture/parent/state" \
  --destination "$fixture/parent/clean" --candidate "$head" \
  --plan-sha256 0000000000000000000000000000000000000000000000000000000000000000; then
  echo 'Host import unexpectedly passed' >&2; exit 1
fi
[[ ! -e "$fixture/parent/clean" && ! -e "$fixture/home/fsmonitor-ran" ]]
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
