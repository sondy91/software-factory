#!/bin/bash
# Exercise a synthetic, credential-free worker. This is not a dispatch path.
set -euo pipefail
image=${FACTORY_WORKER_IMAGE:-factory-worker-spike:1}
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-isolation.XXXXXXXX")
name="factory-isolation-$(basename "$fixture")"
created=0
cleanup() {
  if [[ $created == 1 ]]; then
    docker rm -f "$name" >/dev/null 2>&1 || true
  fi
  rm -rf "$fixture"
}
trap cleanup EXIT
mkdir "$fixture/work"
chmod 777 "$fixture/work"
printf 'host-only\n' > "$fixture/host-secret"
export FACTORY_FIXTURE_SECRET='synthetic-do-not-inherit'

docker run -d --name "$name" --network none --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=16m \
  --cap-drop ALL --security-opt no-new-privileges \
  --mount "type=bind,src=$fixture/work,dst=/work" \
  -e HOME=/tmp "$image" sh -c '
    set -eu
    test -z "${FACTORY_FIXTURE_SECRET:-}"
    test ! -e /run/factory/gh-token
    test ! -e /run/factory/ssh-key
    test ! -e /var/run/docker.sock
    test ! -e /host-secret
    if touch /root/forbidden 2>/dev/null; then exit 1; fi
    printf "ok\n" > /work/result
    node -e '\''const n=require("net");const s=n.connect(443,"1.1.1.1");s.setTimeout(2000);s.on("connect",()=>process.exit(1));s.on("error",()=>process.exit(0));s.on("timeout",()=>process.exit(1))'\''
    touch /work/ready
    exec sleep 300
  ' >/dev/null
created=1
for _ in $(seq 1 50); do
  [[ -f "$fixture/work/ready" ]] && break
  [[ $(docker inspect -f '{{.State.Running}}' "$name") == true ]] || {
    docker logs "$name" >&2
    echo 'Worker exited before completing isolation checks' >&2
    exit 1
  }
  sleep 0.1
done
[[ -f "$fixture/work/ready" && $(cat "$fixture/work/result") == ok ]] || {
  echo 'Worker did not finish checks before deadline' >&2
  exit 1
}
docker rm -f "$name" >/dev/null
created=0
if docker inspect "$name" >/dev/null 2>&1; then
  echo 'Worker cancellation could not be confirmed' >&2
  exit 1
fi
printf '%s\n' 'Synthetic worker isolation and cancellation checks passed'
