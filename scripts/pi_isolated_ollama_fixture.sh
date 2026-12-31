#!/bin/bash
# Disposable local-only Pi integration. Never used by Factory dispatch.
set -euo pipefail
factory_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$factory_root/scripts/factory_claim.sh"
pi_package=${1:-/opt/homebrew/lib/node_modules/@earendil-works/pi-coding-agent}
model=qwen4:35b-155k
[[ $pi_package == /* && $pi_package != *,* && -f "$pi_package/dist/bundle/cli.js" ]] || {
  echo 'Provide an absolute Pi package directory without commas' >&2; exit 2;
}
[[ $(cd "$pi_package" && pwd -P) == /opt/homebrew/lib/node_modules/@earendil-works/pi-coding-agent ]] || {
  echo 'Quarantined Pi fixture requires the installed Pi package path' >&2; exit 2;
}
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-pi-isolation.XXXXXXXX")
id=$(basename "$fixture")
internal="factory-pi-internal-$id" upstream="factory-pi-upstream-$id"
gateway="factory-pi-gateway-$id" worker="factory-pi-worker-$id"
internal_created=0 upstream_created=0 gateway_created=0 worker_created=0
cleanup() {
  for cidfile in "$fixture"/factory-quarantine-export-*/export-container.id "$fixture"/state/container.id; do
    if [[ -f $cidfile ]]; then
      cid=$(cat "$cidfile")
      if [[ $cid =~ ^[0-9a-f]{64}$ ]]; then docker rm -f "$cid" >/dev/null 2>&1 || true; fi
    fi
  done
  if [[ $worker_created == 1 ]]; then docker rm -f "$worker" >/dev/null 2>&1 || true; fi
  if [[ $gateway_created == 1 ]]; then docker rm -f "$gateway" >/dev/null 2>&1 || true; fi
  if [[ $upstream_created == 1 ]]; then docker network rm "$upstream" >/dev/null 2>&1 || true; fi
  if [[ $internal_created == 1 ]]; then docker network rm "$internal" >/dev/null 2>&1 || true; fi
  rm -rf "$fixture"
}
trap cleanup EXIT
mkdir "$fixture/work"
chmod 777 "$fixture/work"
issue=22222222-2222-2222-2222-222222222222
project=11111111-1111-1111-1111-111111111111
run_id=$(printf '%s' "$id" | shasum -a 256 | cut -d ' ' -f 1)
base=$(docker run --rm --pull=never --network none --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=32m --cap-drop ALL --security-opt no-new-privileges \
  --mount "type=bind,src=$fixture/work,dst=/work" \
  -e HOME=/tmp -e GIT_CONFIG_NOSYSTEM=1 -e GIT_CONFIG_GLOBAL=/dev/null \
  factory-worker-spike:1 sh -c '
    set -eu
    cd /work
    git init -q
    printf %s '\''{"scripts":{"test":"node -e 1"}}'\'' > package.json
    git add package.json
    git -c user.name=Fixture -c user.email=fixture@localhost commit -qm "test: create synthetic base"
    git rev-parse HEAD
  ')
[[ $base =~ ^[0-9a-f]{40}$ ]]
cat > "$fixture/handoff.json" <<'JSON'
{"acceptanceCriteria":["Write a synthetic fixture file"],"unresolvedFindings":[],"nextAction":"Independent review"}
JSON
factory_claim_acquire "$fixture/claims" "$issue" "$fixture/work" "$$"
factory_claim_bind_run "$fixture/claims/$issue" "$run_id"
if factory_claim_acquire "$fixture/claims" "$issue" "$fixture/work" "$$" 2>/dev/null; then
  echo 'Duplicate synthetic claim unexpectedly succeeded' >&2; exit 1
fi
export FACTORY_FIXTURE_SECRET='synthetic-do-not-inherit'
docker network create --internal "$internal" >/dev/null
internal_created=1
docker network create "$upstream" >/dev/null
upstream_created=1
docker run -d --pull=never --name "$gateway" --network "$internal" --network "$upstream" \
  --read-only --tmpfs /tmp:rw,noexec,nosuid,size=16m --cap-drop ALL \
  --security-opt no-new-privileges \
  --mount "type=bind,src=$factory_root/scripts/ollama_worker_gateway.py,dst=/gateway.py,readonly" \
  factory-egress-proxy:1 python3 /gateway.py --model "$model" >/dev/null
gateway_created=1
host_ip=$(docker exec "$gateway" python3 -c 'import socket; print(socket.gethostbyname("host.docker.internal"))')
docker run -d --pull=never --name "$worker" --network "$internal" --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=64m --cap-drop ALL --security-opt no-new-privileges \
  --memory 3g --pids-limit 256 --cpus 2 \
  --mount "type=bind,src=$pi_package,dst=/opt/pi,readonly" \
  --mount "type=bind,src=$factory_root/scripts/pi_rpc_adapter.mjs,dst=/opt/pi_rpc_adapter.mjs,readonly" \
  --mount "type=bind,src=$fixture/work,dst=/work" \
  --label "com.softwarefactory.issue=$issue" --label "com.softwarefactory.project=$project" \
  --label "com.softwarefactory.repository=fixture/pi" --label "com.softwarefactory.base=$base" \
  --label "com.softwarefactory.run=$run_id" \
  -e HOME=/tmp -e PI_CODING_AGENT_DIR=/tmp/pi -e GATEWAY="$gateway" -e MODEL="$model" -e HOST_IP="$host_ip" \
  factory-worker-spike:1 sh -c '
    set -eu
    test ! -e /var/run/docker.sock
    test ! -e /run/factory/gh-token
    test -z "${FACTORY_FIXTURE_SECRET:-}${GH_TOKEN:-}${GITHUB_TOKEN:-}${LINEAR_API_KEY:-}${OPENAI_API_KEY:-}${XAI_API_KEY:-}${ANTHROPIC_API_KEY:-}"
    node -e '\''const net=require("net");let s=net.connect(11434,process.env.HOST_IP);s.setTimeout(2000);s.on("connect",()=>process.exit(1));s.on("error",()=>process.exit(0));s.on("timeout",()=>process.exit(1))'\''
    node -e '\''const net=require("net");let s=net.connect(443,"1.1.1.1");s.setTimeout(2000);s.on("connect",()=>process.exit(1));s.on("error",()=>process.exit(0));s.on("timeout",()=>process.exit(1))'\''
    node -e '\''const http=require("http");const checks=[["/api/delete",{model:process.env.MODEL},404],["/v1/chat/completions",{model:"not-allowed"},400]];(async()=>{for(const [path,body,expected] of checks){const code=await new Promise((resolve,reject)=>{let data=JSON.stringify(body);let r=http.request({host:process.env.GATEWAY,port:8788,path,method:"POST",headers:{"Content-Length":Buffer.byteLength(data)}},s=>{s.resume();s.on("end",()=>resolve(s.statusCode))});r.on("error",reject);r.end(data)});if(code!==expected)process.exit(1)}})().catch(()=>process.exit(1))'\''
    mkdir -p /tmp/pi
    node -e '\''require("fs").writeFileSync("/tmp/pi/models.json",JSON.stringify({providers:{ollama:{baseUrl:`http://${process.env.GATEWAY}:8788/v1`,api:"openai-completions",apiKey:"ollama",models:[{id:process.env.MODEL,maxTokens:512}]}}}))'\''
    node /opt/pi/dist/bundle/cli.js --provider ollama --model "$MODEL" --no-session --no-tools --no-extensions --no-skills --no-prompt-templates --no-mcp -p "Reply exactly FACTORY_LOCAL_OK" > /work/result
    grep -qx FACTORY_LOCAL_OK /work/result
    cd /work
    printf %s "Use the write tool to create /work/fixture.txt containing the exact text FACTORY_PI_WRITE_OK with no punctuation. Then use the write tool to create /work/.factory-worker-report.json with exactly this JSON: {\"issue\":\"AS-999\",\"status\":\"ready\",\"summary\":\"Created synthetic fixture\",\"tests\":\"Not run\",\"improvement\":\"Controller verifies fixture\"}. Then briefly report what you changed." | node /opt/pi_rpc_adapter.mjs > /work/worker-events.json
    test "$(cat /work/fixture.txt)" = "FACTORY_PI_WRITE_OK"
    node -e '\''const fs=require("fs");const attempt=JSON.parse(fs.readFileSync("/work/worker-events.json","utf8"));if(attempt.harness!=="pi"||attempt.provider!=="ollama"||attempt.model!==process.env.MODEL||!attempt.sessionId||!attempt.finalText.trim()||attempt.authMode!=="local-none"||attempt.resume!==false||!attempt.events.some(e=>e.type==="tool_execution_end"&&e.toolName==="write"&&e.isError===false)||!attempt.events.some(e=>e.type==="agent_settled"&&e.aborted===false))process.exit(1)'\''
    git add -- fixture.txt
    git -c user.name=Fixture -c user.email=fixture@localhost commit -qm "test: write synthetic fixture"
  ' >/dev/null
worker_created=1
for _ in $(seq 1 900); do
  running=$(docker inspect -f '{{.State.Running}}' "$worker")
  if [[ $running == false ]]; then
    status=$(docker inspect -f '{{.State.ExitCode}}' "$worker")
    if [[ $status != 0 ]]; then docker logs "$worker" >&2; docker logs "$gateway" >&2; echo 'Worker failed' >&2; exit 1; fi
    python3 - "$fixture/work/.factory-worker-report.json" "$fixture/report.json" <<'PYTEST'
import os, stat, sys
fd = os.open(sys.argv[1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
try:
    info = os.fstat(fd)
    if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= 16384:
        raise ValueError("worker report is not a bounded regular file")
    data = os.read(fd, 16385)
    if len(data) != info.st_size:
        raise ValueError("worker report changed while reading")
finally:
    os.close(fd)
with open(sys.argv[2], "xb") as out:
    out.write(data)
PYTEST
    FACTORY_RUN_TEST=1 elixir -r "$factory_root/scripts/factory_run.exs" -e \
      'report = System.argv() |> hd() |> File.read!() |> JSON.decode!(); FactoryRun.validate_worker_report!(report, "AS-999"); if report["status"] != "ready", do: raise("Worker did not report ready")' \
      "$fixture/report.json"
    candidate=$(docker run --rm --pull=never --network none --read-only \
      --tmpfs /tmp:rw,noexec,nosuid,size=32m --cap-drop ALL --security-opt no-new-privileges \
      --mount "type=bind,src=$fixture/work,dst=/work,readonly" \
      -e HOME=/tmp -e GIT_CONFIG_NOSYSTEM=1 -e GIT_CONFIG_GLOBAL=/dev/null \
      factory-worker-spike:1 git -c safe.directory=/work -C /work rev-parse HEAD)
    [[ $candidate =~ ^[0-9a-f]{40}$ && $candidate != "$base" ]]
    container_id=$(docker inspect -f '{{.Id}}' "$worker")
    if python3 "$factory_root/scripts/adopt_quarantined_candidate.py" \
      --workspace "$fixture/work" --state-dir "$fixture/state-reject" --project "$project" \
      --repo fixture/pi --issue "$issue" --base "$base" --candidate "$candidate" \
      --handoff "$fixture/handoff.json" --worker-container "$container_id" --run-id "$run_id"; then
      echo 'Pi mounts unexpectedly passed without the Pi harness binding' >&2; exit 1
    fi
    [[ ! -e "$fixture/state-reject" ]]
    python3 "$factory_root/scripts/adopt_quarantined_candidate.py" \
      --workspace "$fixture/work" --state-dir "$fixture/state" --project "$project" \
      --repo fixture/pi --issue "$issue" --base "$base" --candidate "$candidate" \
      --handoff "$fixture/handoff.json" --worker-container "$container_id" --run-id "$run_id" --harness pi --issue-key AS-999
    python3 - "$fixture/state/review-checkpoint.json" "$candidate" <<'PYTEST'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f: checkpoint = json.load(f)
assert checkpoint["status"] == "awaiting_controller_claim"
assert checkpoint["candidateBinding"]["candidate"] == sys.argv[2]
assert checkpoint["candidateBinding"]["files"] == ["fixture.txt"]
assert checkpoint["candidateBinding"]["test"]["exitCode"] == 0
assert checkpoint["workerProvenance"]["status"] == "observed_stopped"
assert checkpoint["workerProvenance"]["version"] == 2
assert checkpoint["workerProvenance"]["harness"] == "pi"
assert checkpoint["workerProvenance"]["issueKey"] == "AS-999"
PYTEST
    [[ $(cat "$fixture/claims/$issue/run-id") == "$run_id" ]]
    python3 - "$fixture/state/review-checkpoint.json" "$run_id" <<'PYTEST'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f: checkpoint = json.load(f)
assert checkpoint["workerProvenance"]["runId"] == sys.argv[2]
PYTEST
    cp -R "$fixture/state" "$fixture/state-report-tamper"
    rm "$fixture/state-report-tamper/review-checkpoint.json"
    printf x >> "$fixture/state-report-tamper/worker-report.json"
    if python3 "$factory_root/scripts/candidate_checkpoint.py" --state-dir "$fixture/state-report-tamper" --handoff "$fixture/handoff.json"; then
      echo 'Tampered Pi report unexpectedly produced a checkpoint' >&2; exit 1
    fi
    [[ ! -e "$fixture/state-report-tamper/review-checkpoint.json" ]]
    cp -R "$fixture/state" "$fixture/state-claim-reject"
    rm "$fixture/state-claim-reject/review-checkpoint.json"
    if python3 "$factory_root/scripts/candidate_checkpoint.py" \
      --state-dir "$fixture/state-claim-reject" --handoff "$fixture/handoff.json" \
      --verify-finstrel-claim --workspace "$fixture/work"; then
      echo 'Synthetic project unexpectedly passed Finstrel claim verification' >&2; exit 1
    fi
    [[ ! -e "$fixture/state-claim-reject/review-checkpoint.json" ]]
    mkdir -m 700 "$fixture/work/inside-state"
    cp -R "$fixture/state/." "$fixture/work/inside-state/"
    rm "$fixture/work/inside-state/review-checkpoint.json"
    if python3 "$factory_root/scripts/candidate_checkpoint.py" \
      --state-dir "$fixture/work/inside-state" --handoff "$fixture/handoff.json" \
      --verify-finstrel-claim --workspace "$fixture/work"; then
      echo 'Controller state inside the worker workspace unexpectedly passed' >&2; exit 1
    fi
    [[ ! -e "$fixture/work/inside-state/review-checkpoint.json" ]]
    cp -R "$fixture/state" "$fixture/state-claim-wiring"
    rm "$fixture/state-claim-wiring/review-checkpoint.json"
    PYTHONPATH="$factory_root/scripts" python3 - "$fixture/state-claim-wiring" "$fixture/handoff.json" "$fixture/work" "$run_id" <<'PYTEST'
import json, sys
from unittest import mock
import candidate_checkpoint

state, handoff, workspace, run_id = sys.argv[1:]
def verify(binding, provenance, criteria, supplied_workspace):
    assert provenance["runId"] == run_id
    assert criteria == ["Write a synthetic fixture file"]
    assert supplied_workspace == workspace
    return {"runId": run_id, "ownerPid": 123, "targetSha256": "a" * 64}
with mock.patch("verify_finstrel_claim.verify_claim", side_effect=verify), mock.patch.object(
    sys, "argv", ["candidate_checkpoint.py", "--state-dir", state, "--handoff", handoff,
                  "--verify-finstrel-claim", "--workspace", workspace]
):
    assert candidate_checkpoint.main() == 0
with open(state + "/review-checkpoint.json", encoding="utf-8") as f: checkpoint = json.load(f)
assert checkpoint["status"] == "awaiting_independent_review"
assert checkpoint["controllerClaim"]["runId"] == run_id
PYTEST
    wiring_digest=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["checkpointSha256"])' "$fixture/state-claim-wiring/review-checkpoint.json")
    if python3 "$factory_root/scripts/candidate_publication_gate.py" --state-dir "$fixture/state-claim-wiring" \
      --candidate "$candidate" --checkpoint-sha256 "$wiring_digest"; then
      echo 'Unreviewed claim unexpectedly passed the publication gate' >&2; exit 1
    fi
    factory_claim_release "$fixture/claims/$issue" "$$"
    printf '%s\n' 'Pi isolated local-model fixture passed'
    exit 0
  fi
  sleep 0.1
done
echo 'Worker deadline exceeded; inspect containers before retrying' >&2
exit 1
