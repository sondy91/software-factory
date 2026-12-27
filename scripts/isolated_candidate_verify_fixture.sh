#!/bin/bash
# Synthetic end-to-end tests; does not use a real worker or repository.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-candidate-verify.XXXXXXXX")
export FACTORY_FIXTURE_SECRET='synthetic-do-not-inherit'
cleanup() {
  for state in "$fixture"/state-*; do
    if [[ -f "$state/container.id" ]]; then
      id=$(cat "$state/container.id")
      if [[ $id =~ ^[0-9a-f]{64}$ ]]; then docker rm -f "$id" >/dev/null 2>&1 || true; fi
    fi
  done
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
printf 'base\n' > "$fixture/work/value"
cat > "$fixture/work/package.json" <<'JSON'
{"scripts":{"test":"node test-fixture.js"}}
JSON
cat > "$fixture/work/test-fixture.js" <<'JS'
const fs = require("fs");
const net = require("net");
if (process.env.GH_TOKEN || process.env.LINEAR_API_KEY || process.env.FACTORY_FIXTURE_SECRET || fs.existsSync("/var/run/docker.sock")) process.exit(1);
if (process.getuid() !== 10001 || process.getgid() !== 10001 || !/^CapEff:\s+0+$/m.test(fs.readFileSync("/proc/self/status", "utf8")) || !/^NoNewPrivs:\s+1$/m.test(fs.readFileSync("/proc/self/status", "utf8"))) process.exit(1);
try { process.setuid(0); process.exit(1); } catch (error) { if (error.code !== "EPERM") process.exit(1); }
try { fs.chmodSync("value", 0o666); process.exit(1); } catch (error) { if (!["EACCES", "EPERM", "EROFS"].includes(error.code)) process.exit(1); }
try { fs.writeFileSync("value", "must-not-write"); process.exit(1); }
catch (error) { if (!["EACCES", "EPERM", "EROFS"].includes(error.code)) process.exit(1); }
const socket = net.connect(443, "1.1.1.1");
socket.setTimeout(2000);
socket.on("connect", () => process.exit(1));
socket.on("timeout", () => process.exit(1));
socket.on("error", () => console.log("synthetic isolated test passed"));
JS
gitclean -C "$fixture/work" add value package.json test-fixture.js
gitclean -C "$fixture/work" commit -qm 'chore: create base'
base=$(gitclean -C "$fixture/work" rev-parse HEAD)
printf 'candidate\n' > "$fixture/work/value"
gitclean -C "$fixture/work" add value
gitclean -C "$fixture/work" commit -qm 'fix: change value'
head1=$(gitclean -C "$fixture/work" rev-parse HEAD)
gitclean -C "$fixture/work" bundle create "$fixture/first.bundle" HEAD
gitclean -C "$fixture/work" commit --amend -qm 'fix: use different commit identity'
head2=$(gitclean -C "$fixture/work" rev-parse HEAD)
gitclean -C "$fixture/work" bundle create "$fixture/second.bundle" HEAD
[[ $head1 != "$head2" ]]
project=11111111-1111-1111-1111-111111111111
issue=22222222-2222-2222-2222-222222222222
verify() {
  python3 "$root/scripts/isolated_candidate_verify.py" --bundle "$1" --state-dir "$2" \
    --project "$project" --repo fixture/project --issue "$issue" --base "$base" --candidate "$3"
}
verify "$fixture/first.bundle" "$fixture/state-first" "$head1"
verify "$fixture/second.bundle" "$fixture/state-second" "$head2"
cat > "$fixture/handoff.json" <<'JSON'
{"acceptanceCriteria":["Synthetic value changes"],"unresolvedFindings":[],"nextAction":"Independent review"}
JSON
if python3 "$root/scripts/candidate_checkpoint.py" --state-dir "$fixture/state-first" --handoff "$fixture/handoff.json"; then
  echo 'Untested candidate unexpectedly produced a checkpoint' >&2; exit 1
fi
if ! python3 "$root/scripts/isolated_candidate_verify.py" --bundle "$fixture/first.bundle" --state-dir "$fixture/state-test" \
  --project "$project" --repo fixture/project --issue "$issue" --base "$base" --candidate "$head1" --test npm-test; then
  if [[ -f "$fixture/state-test/diagnostics.log" ]]; then cat "$fixture/state-test/diagnostics.log" >&2; fi
  exit 1
fi
python3 - "$fixture/state-test/candidate-verification.json" "$fixture/state-test/test-output.log" "$fixture/state-test/candidate.diff" <<'PYTEST'
import hashlib, json, sys
with open(sys.argv[1], encoding='utf-8') as f: receipt = json.load(f)
with open(sys.argv[2], 'rb') as f: output = f.read()
assert receipt['test']['command'] == 'npm-test'
assert receipt['test']['exitCode'] == 0
assert receipt['test']['outputSha256'] == hashlib.sha256(output).hexdigest()
assert b'synthetic isolated test passed' in output
with open(sys.argv[3], 'rb') as f: diff = f.read()
assert receipt['diffSha256'] == hashlib.sha256(diff).hexdigest()
assert b'+candidate' in diff
PYTEST
python3 "$root/scripts/candidate_checkpoint.py" --state-dir "$fixture/state-test" --handoff "$fixture/handoff.json"
python3 - "$fixture/state-test/review-checkpoint.json" "$head1" <<'PYTEST'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f: checkpoint = json.load(f)
assert checkpoint['status'] == 'awaiting_worker_provenance'
assert checkpoint['workerProvenance'] is None
assert checkpoint['candidateBinding']['candidate'] == sys.argv[2]
assert checkpoint['acceptanceCriteria'] == ['Synthetic value changes']
assert checkpoint['unresolvedFindings'] == []
PYTEST
cp -R "$fixture/state-test" "$fixture/state-tamper"
chmod 700 "$fixture/state-tamper"
rm "$fixture/state-tamper/review-checkpoint.json"
printf 'tampered' >> "$fixture/state-tamper/candidate.diff"
if python3 "$root/scripts/candidate_checkpoint.py" --state-dir "$fixture/state-tamper" --handoff "$fixture/handoff.json"; then
  echo 'Tampered diff unexpectedly produced a checkpoint' >&2; exit 1
fi
[[ ! -e "$fixture/state-tamper/review-checkpoint.json" ]]
cp -R "$fixture/state-test" "$fixture/state-badlog"
chmod 700 "$fixture/state-badlog"
rm "$fixture/state-badlog/review-checkpoint.json"
printf 'tampered' >> "$fixture/state-badlog/test-output.log"
if python3 "$root/scripts/candidate_checkpoint.py" --state-dir "$fixture/state-badlog" --handoff "$fixture/handoff.json"; then
  echo 'Tampered test evidence unexpectedly produced a checkpoint' >&2; exit 1
fi
[[ ! -e "$fixture/state-badlog/review-checkpoint.json" ]]
cp -R "$fixture/state-test" "$fixture/state-badreceipt"
chmod 700 "$fixture/state-badreceipt"
rm "$fixture/state-badreceipt/review-checkpoint.json"
python3 - "$fixture/state-badreceipt/candidate-verification.json" <<'PYTEST'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f: receipt = json.load(f)
receipt['candidate'] = 'f' * 40
with open(sys.argv[1], 'w', encoding='utf-8') as f: json.dump(receipt, f)
PYTEST
if python3 "$root/scripts/candidate_checkpoint.py" --state-dir "$fixture/state-badreceipt" --handoff "$fixture/handoff.json"; then
  echo 'Tampered candidate identity unexpectedly produced a checkpoint' >&2; exit 1
fi
[[ ! -e "$fixture/state-badreceipt/review-checkpoint.json" ]]
python3 - "$fixture/state-first/candidate-verification.json" "$fixture/state-second/candidate-verification.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f: first = json.load(f)
with open(sys.argv[2], encoding='utf-8') as f: second = json.load(f)
assert first['diffSha256'] == second['diffSha256']
assert first['candidate'] != second['candidate']
assert first['bindingSha256'] != second['bindingSha256']
assert first['files'] == ['value']
PY
if verify "$fixture/first.bundle" "$fixture/state-mismatch" "$head2"; then
  echo 'Mismatched candidate unexpectedly passed' >&2; exit 1
fi
python3 "$root/scripts/isolated_candidate_verify.py" --bundle "$fixture/first.bundle" --state-dir "$fixture/state-other-project" \
  --project 33333333-3333-3333-3333-333333333333 --repo fixture/project --issue "$issue" --base "$base" --candidate "$head1"
python3 - "$fixture/state-first/candidate-verification.json" "$fixture/state-other-project/candidate-verification.json" <<'PYTEST'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f: first = json.load(f)
with open(sys.argv[2], encoding='utf-8') as f: second = json.load(f)
assert first['bindingSha256'] != second['bindingSha256']
PYTEST
ln -s "$fixture/first.bundle" "$fixture/linked.bundle"
if verify "$fixture/linked.bundle" "$fixture/state-linked" "$head1"; then
  echo 'Symlink bundle unexpectedly passed' >&2; exit 1
fi
printf '%s\n' '{"scripts":{"test":"exit 7"}}' > "$fixture/work/package.json"
gitclean -C "$fixture/work" add package.json
gitclean -C "$fixture/work" commit -qm 'test: simulate failing test'
failed_head=$(gitclean -C "$fixture/work" rev-parse HEAD)
gitclean -C "$fixture/work" bundle create "$fixture/failing.bundle" HEAD
if python3 "$root/scripts/isolated_candidate_verify.py" --bundle "$fixture/failing.bundle" --state-dir "$fixture/state-failing" \
  --project "$project" --repo fixture/project --issue "$issue" --base "$base" --candidate "$failed_head" --test npm-test; then
  echo 'Failing isolated test unexpectedly passed' >&2; exit 1
fi
[[ ! -e "$fixture/state-failing/candidate-verification.json" ]]
printf '%s\n' '{"scripts":{"test":"node mutate.js"}}' > "$fixture/work/package.json"
printf '%s\n' 'require("fs").writeFileSync("value", "changed during test")' > "$fixture/work/mutate.js"
gitclean -C "$fixture/work" add package.json mutate.js
gitclean -C "$fixture/work" commit -qm 'test: simulate test mutation'
mutate_head=$(gitclean -C "$fixture/work" rev-parse HEAD)
gitclean -C "$fixture/work" bundle create "$fixture/mutate.bundle" HEAD
if python3 "$root/scripts/isolated_candidate_verify.py" --bundle "$fixture/mutate.bundle" --state-dir "$fixture/state-mutate" \
  --project "$project" --repo fixture/project --issue "$issue" --base "$base" --candidate "$mutate_head" --test npm-test; then
  echo 'Workspace-mutating test unexpectedly passed' >&2; exit 1
fi
[[ ! -e "$fixture/state-mutate/candidate-verification.json" ]]
ln -s value "$fixture/work/unsafe-link"
gitclean -C "$fixture/work" add unsafe-link
gitclean -C "$fixture/work" commit -qm 'test: add unsafe link'
head3=$(gitclean -C "$fixture/work" rev-parse HEAD)
gitclean -C "$fixture/work" bundle create "$fixture/unsafe.bundle" HEAD
if verify "$fixture/unsafe.bundle" "$fixture/state-unsafe" "$head3"; then
  echo 'Symlink candidate unexpectedly passed' >&2; exit 1
fi
printf '%s\n' 'Isolated candidate verification fixture passed'
