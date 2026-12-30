#!/bin/bash
# Container dispatch: one Codex attempt behind the egress proxy, with
# push access only through the host-side broker.
# Usage: container_dispatch.sh <root> <workspace> <issue-id> <issue-key> \
#        <repo> <base> <base-sha> <model:cloud|mtplx|ollama> [mtplx-model] [ollama-model]
set -euo pipefail

# Fail closed until worker credentials and publication approval are isolated.
echo "Container dispatch disabled: worker can access broker credentials and publish without operator approval" >&2
exit 1
root=$1 workspace=$2 issue_id=$3 issue_key=$4 repo=$5 base=$6 base_sha=$7 model=${8:-cloud} mtplx_model=${9:-} ollama_model=${10:-}
factory_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
run_id=$(printf '%s' "$root" | shasum -a 256 | cut -d ' ' -f 1)
broker_dir="$root/.broker"
codex_home_dir="$root/.codexhome"
mkdir -p "$broker_dir" "$codex_home_dir"
chmod 700 "$broker_dir" "$codex_home_dir"

# Preflight (host-side credentials) and issue description for the prompt.
node "$factory_root/scripts/factory-preflight.mjs" "$issue_id" --queue-mode >/dev/null
issue_json=$(node "$factory_root/scripts/factory-preflight.mjs" --description "$issue_id")
title=$(node -e 'console.log(JSON.parse(process.argv[1]).title)' "$issue_json")
description=$(node -e 'console.log(JSON.parse(process.argv[1]).description)' "$issue_json")

# Model config inside the container only. Cloud: copy auth from the
# dedicated host profile. Local backends: point Codex at the host
# endpoint; the model itself never runs in the container. Fail before
# starting the container if the selected local model is not loaded.
if [[ $model == mtplx || $model == ollama ]]; then
  case "$model" in
    mtplx) slug=$mtplx_model; port=8000; check_url="http://127.0.0.1:8000/v1/models" ;;
    ollama) slug=$ollama_model; port=11434; check_url="http://127.0.0.1:11434/api/ps" ;;
  esac
  [[ -n $slug ]] || { echo "A model slug is required for $model dispatch" >&2; exit 2; }
  curl -fs -m 5 "$check_url" | grep -qF "$slug" ||
    { echo "$model model '$slug' is not loaded on port $port" >&2; exit 1; }
  "$factory_root/scripts/write_codex_config.sh" "$codex_home_dir" "$model" "$slug"
elif [[ $model == cloud ]]; then
  cp "${CODEX_HOME:-$HOME/.software-factory/codex}/auth.json" "$codex_home_dir/auth.json"
  [[ -f "${CODEX_HOME:-$HOME/.software-factory/codex}/config.toml" ]] &&
    cp "${CODEX_HOME:-$HOME/.software-factory/codex}/config.toml" "$codex_home_dir/config.toml" || true
else
  echo "Unknown model backend: $model" >&2
  exit 2
fi

# Egress proxy on an internal network plus an upstream network.
docker network inspect factory-egress >/dev/null 2>&1 ||
  docker network create --internal factory-egress >/dev/null
docker network inspect factory-upstream >/dev/null 2>&1 ||
  docker network create factory-upstream >/dev/null
docker rm -f factory-egress-proxy factory-broker >/dev/null 2>&1 || true
trap 'docker rm -f factory-egress-proxy factory-broker >/dev/null 2>&1 || true' EXIT
docker run -d --name factory-egress-proxy --network factory-egress \
  --network factory-upstream -e EGRESS_PORT=3128 factory-egress-proxy:1 >/dev/null
for _ in $(seq 1 30); do
  docker exec factory-egress-proxy python3 -c \
    "import socket; socket.create_connection(('127.0.0.1', 3128), 1).close()" \
    2>/dev/null && break
  sleep 1
done
proxy_ip=$(docker inspect -f '{{(index .NetworkSettings.Networks "factory-egress").IPAddress}}' factory-egress-proxy)

# Broker sidecar: holds the per-run deploy key and GitHub token,
# validates push requests, and pushes through the proxy. The worker
# never sees either secret; it only gets a per-run broker token.
[[ -n ${FACTORY_GH_TOKEN:-} ]] || { echo "FACTORY_GH_TOKEN is required for container dispatch" >&2; exit 2; }
# Derive the gh token with ambient GH_TOKEN/GITHUB_TOKEN scrubbed so a
# stale export cannot poison key registration or draft PR creation.
FACTORY_GH_TOKEN=$(env -u GH_TOKEN -u GITHUB_TOKEN gh auth token) ||
  { echo "Could not obtain a GitHub token from gh auth" >&2; exit 1; }
umask 077
printf '%s' "$FACTORY_GH_TOKEN" > "$broker_dir/gh-token"
printf '%s' "$(openssl rand -hex 32)" > "$broker_dir/broker-token"
broker_token=$(cat "$broker_dir/broker-token")
ssh-keygen -t ed25519 -N "" -C "factory-broker-$run_id" -f "$broker_dir/ssh-key" -q
export GH_TOKEN="$FACTORY_GH_TOKEN"
deploy_key_id=$(gh api "repos/$repo/keys" -X POST -f title="factory-broker-$run_id" -f key="$(cat "$broker_dir/ssh-key.pub")" --jq '.id') ||
  { echo "Could not register per-run deploy key" >&2; exit 1; }
trap 'docker rm -f factory-egress-proxy factory-broker >/dev/null 2>&1 || true; GH_TOKEN="$FACTORY_GH_TOKEN" gh api "repos/$repo/keys/$deploy_key_id" -X DELETE >/dev/null 2>&1 || true' EXIT
docker run -d --name factory-broker --network factory-egress \
  -v "$workspace:/work" \
  -v "$broker_dir/gh-token:/run/secret/gh-token:ro" \
  -v "$broker_dir/broker-token:/run/secret/broker-token:ro" \
  -v "$broker_dir/ssh-key:/run/secret/ssh-key:ro" \
  -e HOME=/tmp \
  -e FACTORY_SSH_PROXY="http://$proxy_ip:3128" \
  -e HTTPS_PROXY="http://$proxy_ip:3128" \
  -e HTTP_PROXY="http://$proxy_ip:3128" \
  -e https_proxy="http://$proxy_ip:3128" \
  -e http_proxy="http://$proxy_ip:3128" \
  factory-broker-spike:1 \
  --port 8787 --repo "$repo" --run-id "$run_id" --issue-id "$issue_id" \
  --base "$base" --workspace /work --token-file /run/secret/broker-token --gh-token-file /run/secret/gh-token --ssh-key-file /run/secret/ssh-key >/dev/null
broker_ip=$(docker inspect -f '{{(index .NetworkSettings.Networks "factory-egress").IPAddress}}' factory-broker)

expires=$(( $(date +%s) + 3600 ))
cat > "$root/prompt.txt" <<EOF
Issue: $issue_key
Title: $title

$description

Work in /work on branch factory-eval/$issue_id. Commit atomically and
often, one logical change per commit, with semantic conventional
messages (<type>: <description>, imperative mood). Run the relevant
local tests after each checkpoint.

Do NOT push directly and do NOT use GitHub or Linear credentials: you
have none. To publish, call the broker client exactly:

  node /opt/factory/broker-client.mjs '{"operation":"push","request_id":"req-0001","run_id":"$run_id","issue_id":"$issue_id","repo":"$repo","base":"$base","branch":"factory-eval/$issue_id","sha":"<HEAD SHA>","expires_at":'$expires'}'

Only after the broker confirms the push, call it again with
"operation":"open_draft_pr" and a "title" and "body" for the draft PR.
Never push to $base, never force-push, never merge.

Before finishing, write .factory-worker-report.json in /work with
exactly these JSON fields: issue ($issue_key), status (ready or
blocked), summary, tests, improvement. Use short strings, include no
credentials or sensitive data, and do not add it to Git.

Also write .factory-outcome.json in /work with exactly:
{"issue_id": "$issue_id", "outcome": "finished"}
EOF

cp "$factory_root/scripts/broker-client.mjs" "$root/.broker/broker-client.mjs"
docker run --rm \
  --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=256m \
  --tmpfs /home/worker/.cache:rw,noexec,nosuid,size=64m \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --network factory-egress \
  -v "$workspace:/work" \
  -v "$broker_dir:/run/factory" \
  -v "$factory_root/scripts/broker-client.mjs:/opt/factory/broker-client.mjs:ro" \
  -v "$codex_home_dir:/codexhome" \
  -v "$root/prompt.txt:/prompt.txt:ro" \
  -e CODEX_HOME=/codexhome \
  -e HOME=/home/worker \
  -e FACTORY_BROKER_HOST="$broker_ip" \
  -e FACTORY_BROKER_PORT=8787 \
  -e FACTORY_BROKER_TOKEN="$broker_token" \
  -e HTTPS_PROXY="http://$proxy_ip:3128" \
  -e HTTP_PROXY="http://$proxy_ip:3128" \
  -e https_proxy="http://$proxy_ip:3128" \
  -e http_proxy="http://$proxy_ip:3128" \
  factory-worker-spike:1 codex --ask-for-approval never exec \
  --sandbox danger-full-access \
  --json -C /work "Read /prompt.txt and follow it exactly. Work in /work." < /dev/null \
  > "$root/container-output.jsonl" 2>&1

# Outcome is validated at the work root, outside the workspace mount.
[[ -f "$workspace/.factory-outcome.json" ]] &&
  mv "$workspace/.factory-outcome.json" "$(dirname "$workspace")/.factory-outcome.json" || true
