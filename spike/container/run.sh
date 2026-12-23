#!/bin/bash
# Git-layer smoke: proves the hardened container can commit and push to a
# mounted bare remote. This is NOT a Codex runner: --network none blocks
# model transport, so Codex attempts go through run-egress.sh (proxy).
# Usage: run.sh <workspace> <bare-remote>
# Hardening: read-only root fs, tmpfs only for /tmp and cache, no caps,
# no-new-privileges, no network. Push targets are local mounts only.
set -euo pipefail
workspace=$1
bare=$2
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
  -e HOME=/home/worker \
  "$image" sh -c '
    set -e
    cd /work
    git init -q -b main .
    git config user.email worker@localhost
    git config user.name "Factory Worker"
    git add -A
    git commit -qm "fix: update f value"
    git remote add origin /bare 2>/dev/null || git remote set-url origin /bare
    git push -q origin HEAD:main
    git log --oneline -1
  '
