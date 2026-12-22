#!/bin/bash
# Egress spike: worker on an internal network, proxy sidecar on both
# the internal network and the default bridge. The worker can only
# reach the proxy; the proxy allowlists upstream hosts.
# Usage: run-egress.sh <workspace> <bare-remote> <codex-home-copy> <prompt>
set -euo pipefail
workspace=$1
bare=$2
codex_home=$3
prompt=$4
worker_image=${FACTORY_WORKER_IMAGE:-factory-worker-spike:1}
proxy_image=${FACTORY_PROXY_IMAGE:-factory-egress-proxy:1}
network=factory-egress
upstream_network=factory-upstream
proxy_name=factory-egress-proxy

docker network inspect "$network" >/dev/null 2>&1 ||
  docker network create --internal "$network" >/dev/null
docker network inspect "$upstream_network" >/dev/null 2>&1 ||
  docker network create "$upstream_network" >/dev/null
docker rm -f "$proxy_name" >/dev/null 2>&1 || true
docker run -d --name "$proxy_name" --network "$network" \
  --network "$upstream_network" \
  -e EGRESS_PORT=3128 \
  "$proxy_image" >/dev/null
trap 'docker rm -f "$proxy_name" >/dev/null 2>&1 || true' EXIT
for _ in $(seq 1 30); do
  docker exec "$proxy_name" python3 -c \
    "import socket; socket.create_connection(('127.0.0.1', 3128), 1).close()" \
    2>/dev/null && break
  sleep 1
done
proxy_ip=$(docker inspect -f '{{(index .NetworkSettings.Networks "factory-egress").IPAddress}}' \
  "$proxy_name")

docker run --rm \
  --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=256m \
  --tmpfs /home/worker/.cache:rw,noexec,nosuid,size=64m \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --network "$network" \
  -v "$workspace:/work" \
  -v "$bare:/bare" \
  -v "$codex_home:/codexhome" \
  -e CODEX_HOME=/codexhome \
  -e HOME=/home/worker \
  -e HTTPS_PROXY="http://$proxy_ip:3128" \
  -e HTTP_PROXY="http://$proxy_ip:3128" \
  -e https_proxy="http://$proxy_ip:3128" \
  -e http_proxy="http://$proxy_ip:3128" \
  "$worker_image" codex --ask-for-approval never exec \
  --sandbox danger-full-access \
  --json -C /work "$prompt" < /dev/null
