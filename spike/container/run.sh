#!/bin/bash
# Spike runner: one Codex attempt in an ephemeral container.
# Usage: run.sh <workspace> <bare-remote> <codex-home-copy> <prompt>
# Hardening: read-only root fs, tmpfs only for /tmp and cache, no caps,
# no-new-privileges, no network. Push targets are local mounts only;
# remote GitHub access needs the broker/egress work in ADR 0006.
set -euo pipefail
workspace=$1
bare=$2
codex_home=$3
prompt=$4
image=${FACTORY_WORKER_IMAGE:-factory-worker-spike:1}

docker run --rm \
  --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=256m \
  --tmpfs /home/worker/.cache:rw,noexec,nosuid,size=64m \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --network none \
  -v "$workspace:/work" \
  -v "$bare:/bare" \
  -v "$codex_home:/codexhome" \
  -e CODEX_HOME=/codexhome \
  -e HOME=/home/worker \
  "$image" codex --ask-for-approval never exec \
  --sandbox danger-full-access \
  --json -C /work "$prompt" < /dev/null
