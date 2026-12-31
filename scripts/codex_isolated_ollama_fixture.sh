#!/bin/bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d /tmp/codex-local-smoke.XXXXXXXX)
id=$(basename "$fixture")
internal="codex-internal-$id" upstream="codex-upstream-$id" gateway="codex-gateway-$id" worker="codex-worker-$id"
cleanup() {
  docker rm -f "$worker" "$gateway" >/dev/null 2>&1 || true
  docker network rm "$upstream" "$internal" >/dev/null 2>&1 || true
  rm -rf "$fixture"
}
trap cleanup EXIT
mkdir "$fixture/work"
chmod 777 "$fixture/work"
docker network create --internal "$internal" >/dev/null
docker network create "$upstream" >/dev/null
docker run -d --pull=never --name "$gateway" --network "$internal" --network "$upstream" \
  --read-only --tmpfs /tmp:rw,noexec,nosuid,size=16m --cap-drop ALL --security-opt no-new-privileges \
  --mount "type=bind,src=$root/scripts/ollama_worker_gateway.py,dst=/gateway.py,readonly" \
  factory-egress-proxy:1 python3 /gateway.py --model muse-glimmer-1.5:30b-nvfp4-262k >/dev/null
host_ip=$(docker exec "$gateway" python3 -c 'import socket; print(socket.gethostbyname("host.docker.internal"))')
docker run -d --pull=never --name "$worker" --network "$internal" --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=128m --cap-drop ALL --security-opt no-new-privileges \
  --memory 1g --pids-limit 128 --cpus 2 --mount "type=bind,src=$fixture/work,dst=/work" \
  -e HOME=/tmp -e CODEX_HOME=/tmp/codex -e GATEWAY="$gateway" -e HOST_IP="$host_ip" \
  factory-worker-spike:1 sh -c '
    set -eu
    test ! -e /var/run/docker.sock
    test -z "${GH_TOKEN:-}${GITHUB_TOKEN:-}${LINEAR_API_KEY:-}${OPENAI_API_KEY:-}${XAI_API_KEY:-}${ANTHROPIC_API_KEY:-}"
    node -e '\''const net=require("net");let s=net.connect(11434,process.env.HOST_IP);s.setTimeout(2000);s.on("connect",()=>process.exit(1));s.on("error",()=>process.exit(0));s.on("timeout",()=>process.exit(1))'\''
    node -e '\''const net=require("net");let s=net.connect(443,"1.1.1.1");s.setTimeout(2000);s.on("connect",()=>process.exit(1));s.on("error",()=>process.exit(0));s.on("timeout",()=>process.exit(1))'\''
    mkdir -p "$CODEX_HOME"
    exec codex --ask-for-approval never exec --ignore-user-config --ephemeral --no-subagents --disable plugins --disable apps \
      -c '\''web_search="disabled"'\'' -c '\''model_provider="local"'\'' -c '\''model_providers.local.name="Local"'\'' \
      -c "model_providers.local.base_url=\"http://$GATEWAY:8788/v1/\"" -c '\''model_providers.local.wire_api="responses"'\'' \
      -m muse-glimmer-1.5:30b-nvfp4-262k -s danger-full-access --skip-git-repo-check --json -C /work \
      "Create /work/codex-smoke.txt with exactly CODEX_LOCAL_OK and then report the change."
  ' >/dev/null
for _ in $(seq 1 900); do
  running=$(docker inspect -f '{{.State.Running}}' "$worker")
  if [[ $running == false ]]; then
    status=$(docker inspect -f '{{.State.ExitCode}}' "$worker")
    if [[ $status != 0 ]]; then docker logs "$worker" >&2; echo "Codex smoke failed" >&2; exit 1; fi
    docker logs "$worker" > "$fixture/events.jsonl" 2>/dev/null
    if ! rg -q 'CODEX_LOCAL_OK' "$fixture/events.jsonl"; then echo 'Expected Codex output absent' >&2; exit 1; fi
    [[ $(cat "$fixture/work/codex-smoke.txt") == CODEX_LOCAL_OK ]] || { echo 'Expected synthetic file absent' >&2; exit 1; }
    echo 'Isolated Codex local smoke passed'
    exit 0
  fi
  sleep 0.1
done
echo 'Codex smoke timed out' >&2
exit 1
