#!/bin/bash
# Disposable local-only Pi integration. Never used by Factory dispatch.
set -euo pipefail
factory_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$factory_root/scripts/factory_claim.sh"
pi_package=${1:-/opt/homebrew/lib/node_modules/@earendil-works/pi-coding-agent}
model=qwen4-pi:175k
[[ $pi_package == /* && $pi_package != *,* && -f "$pi_package/dist/bundle/cli.js" ]] || {
  echo 'Provide an absolute Pi package directory without commas' >&2; exit 2;
}
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-pi-isolation.XXXXXXXX")
id=$(basename "$fixture")
internal="factory-pi-internal-$id" upstream="factory-pi-upstream-$id"
gateway="factory-pi-gateway-$id" worker="factory-pi-worker-$id"
internal_created=0 upstream_created=0 gateway_created=0 worker_created=0
cleanup() {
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
factory_claim_acquire "$fixture/claims" "$issue" "$fixture/work" "$$"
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
  --mount "type=bind,src=$pi_package,dst=/opt/pi,readonly" \
  --mount "type=bind,src=$factory_root/scripts/pi_rpc_adapter.mjs,dst=/opt/pi_rpc_adapter.mjs,readonly" \
  --mount "type=bind,src=$fixture/work,dst=/work" \
  --label "com.softwarefactory.issue=$issue" \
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
    printf %s "Use the write tool to create /work/fixture.txt containing the exact text FACTORY_PI_WRITE_OK with no punctuation. Then use the write tool to create /work/.factory-worker-report.json with exactly this JSON: {\"issue\":\"AS-999\",\"status\":\"blocked\",\"summary\":\"Created synthetic fixture\",\"tests\":\"Not run\",\"improvement\":\"Controller verifies fixture\"}. Then briefly report what you changed." | node /opt/pi_rpc_adapter.mjs > /work/worker-events.json
    test "$(cat /work/fixture.txt)" = "FACTORY_PI_WRITE_OK"
    node -e '\''const fs=require("fs");const attempt=JSON.parse(fs.readFileSync("/work/worker-events.json","utf8"));if(attempt.harness!=="pi"||attempt.provider!=="ollama"||attempt.model!==process.env.MODEL||!attempt.sessionId||!attempt.finalText.trim()||attempt.authMode!=="local-none"||attempt.resume!==false||!attempt.events.some(e=>e.type==="tool_execution_end"&&e.toolName==="write"&&e.isError===false)||!attempt.events.some(e=>e.type==="agent_settled"&&e.aborted===false))process.exit(1)'\''
  ' >/dev/null
worker_created=1
for _ in $(seq 1 900); do
  running=$(docker inspect -f '{{.State.Running}}' "$worker")
  if [[ $running == false ]]; then
    status=$(docker inspect -f '{{.State.ExitCode}}' "$worker")
    if [[ $status != 0 ]]; then docker logs "$worker" >&2; docker logs "$gateway" >&2; echo 'Worker failed' >&2; exit 1; fi
    FACTORY_RUN_TEST=1 elixir -r "$factory_root/scripts/factory_run.exs" -e \
      'report = System.argv() |> hd() |> File.read!() |> JSON.decode!(); FactoryRun.validate_worker_report!(report, "AS-999")' \
      "$fixture/work/.factory-worker-report.json"
    factory_claim_release "$fixture/claims/$issue" "$$"
    printf '%s\n' 'Pi isolated local-model fixture passed'
    exit 0
  fi
  sleep 0.1
done
echo 'Worker deadline exceeded; inspect containers before retrying' >&2
exit 1
