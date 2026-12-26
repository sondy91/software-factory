#!/bin/bash
# Synthetic proof of exporting worker Git data without reading worker config on the host.
set -euo pipefail
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-git-quarantine.XXXXXXXX")
name="factory-git-quarantine-$(basename "$fixture")"
created=0
export FACTORY_FIXTURE_SECRET='synthetic-do-not-inherit'
cleanup() {
  if [[ $created == 1 ]]; then docker rm -f "$name" >/dev/null 2>&1 || true; fi
  rm -rf "$fixture"
}
trap cleanup EXIT
mkdir "$fixture/work" "$fixture/out" "$fixture/clean" "$fixture/home"
chmod 777 "$fixture/out"
gitclean() {
  env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR \
    -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES \
    HOME="$fixture/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_ALLOW_PROTOCOL=file git "$@"
}
gitclean -C "$fixture/work" init -q
gitclean -C "$fixture/work" config user.name 'Fixture'
gitclean -C "$fixture/work" config user.email 'fixture@localhost'
printf 'base\n' > "$fixture/work/value"
gitclean -C "$fixture/work" add value
gitclean -C "$fixture/work" commit -qm 'chore: create synthetic base'
base=$(gitclean -C "$fixture/work" rev-parse HEAD)
printf 'candidate\n' > "$fixture/work/value"
gitclean -C "$fixture/work" add value
gitclean -C "$fixture/work" commit -qm 'fix: change synthetic value'
head=$(gitclean -C "$fixture/work" rev-parse HEAD)
cat > "$fixture/work/evil.sh" <<'SH'
#!/bin/sh
touch "$HOME/fsmonitor-ran"
exit 0
SH
chmod +x "$fixture/work/evil.sh"
gitclean -C "$fixture/work" config core.fsmonitor ./evil.sh
# Git reads the untrusted worker config only inside this networkless container.
docker run -d --pull=never --name "$name" --network none --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=64m --cap-drop ALL --security-opt no-new-privileges \
  --mount "type=bind,src=$fixture/work,dst=/work,readonly" \
  --mount "type=bind,src=$fixture/out,dst=/out" \
  -e HOME=/tmp -e GIT_CONFIG_NOSYSTEM=1 -e GIT_CONFIG_GLOBAL=/dev/null \
  factory-worker-spike:1 sh -c '
    set -eu
    test ! -e /var/run/docker.sock
    test -z "${FACTORY_FIXTURE_SECRET:-}${GH_TOKEN:-}${GITHUB_TOKEN:-}${LINEAR_API_KEY:-}${OPENAI_API_KEY:-}${XAI_API_KEY:-}"
    git -c safe.directory=/work -C /work status --porcelain >/dev/null
    test -f /tmp/fsmonitor-ran
    git -c safe.directory=/work -C /work bundle create /out/candidate.bundle HEAD
  ' >/dev/null
created=1
for _ in $(seq 1 200); do
  running=$(docker inspect -f '{{.State.Running}}' "$name")
  if [[ $running == false ]]; then break; fi
  sleep 0.1
done
[[ $(docker inspect -f '{{.State.Running}}' "$name") == false ]] || { echo 'Quarantine deadline exceeded' >&2; exit 1; }
[[ $(docker inspect -f '{{.State.ExitCode}}' "$name") == 0 ]] || { docker logs "$name" >&2; exit 1; }
[[ ! -e "$fixture/home/fsmonitor-ran" && -f "$fixture/out/candidate.bundle" && ! -L "$fixture/out/candidate.bundle" ]]
gitclean -C "$fixture/clean" init -q
gitclean -C "$fixture/clean" -c core.hooksPath=/dev/null fetch -q "$fixture/out/candidate.bundle" HEAD
[[ $(gitclean -C "$fixture/clean" rev-parse FETCH_HEAD) == "$head" ]]
gitclean -C "$fixture/clean" merge-base --is-ancestor "$base" FETCH_HEAD
[[ $(gitclean -C "$fixture/clean" diff "$base" FETCH_HEAD -- value) == *'+candidate'* ]]
[[ ! -e "$fixture/home/fsmonitor-ran" ]]
printf '%s\n' 'Synthetic Git quarantine fixture passed'
