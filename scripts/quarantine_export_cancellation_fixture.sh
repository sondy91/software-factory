#!/bin/bash
# Test export reconciliation with synthetic containers only.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/factory-export-cancel.XXXXXXXX")
cleanup() {
  for state in "$fixture"/state-*; do
    if [[ -f "$state/export-container.id" ]]; then
      id=$(cat "$state/export-container.id")
      if [[ $id =~ ^[0-9a-f]{64}$ ]]; then docker rm -f "$id" >/dev/null 2>&1 || true; fi
    fi
  done
  rm -rf "$fixture"
}
trap cleanup EXIT
image=sha256:216792844093cdacdccaf5815aa8c0e110d0df8e674b4323c38dd132e186c26a
context=$(docker context show)
endpoint=$(docker context inspect --format '{{.Endpoints.docker.Host}}' "$context")
create_state() {
  local state=$1 label=$2 recorded=$3
  mkdir -m 700 "$state"
  touch "$state/control.lock"
  chmod 600 "$state/control.lock"
  python3 - "$state/export-record.json" "$context" "$endpoint" "$recorded" "$image" <<'PY'
import json, sys
with open(sys.argv[1], 'x', encoding='utf-8') as f:
    json.dump({'version':1,'context':sys.argv[2],'endpoint':sys.argv[3],'exportId':sys.argv[4],'image':sys.argv[5]}, f)
PY
  chmod 600 "$state/export-record.json"
  docker --context "$context" run -d --pull=never --cidfile "$state/export-container.id" \
    --label "com.softwarefactory.quarantine-export=$label" --network none --read-only \
    --tmpfs /tmp:rw,noexec,nosuid,size=16m --cap-drop ALL --security-opt no-new-privileges \
    "$image" sh -c 'exec sleep 300' >/dev/null
}
first=11111111111111111111111111111111
second=22222222222222222222222222222222
create_state "$fixture/state-wrong" "$first" "$second"
if python3 "$root/scripts/reconcile_quarantine_export.py" --export-root "$fixture/state-wrong"; then
  echo 'Mismatched exporter unexpectedly stopped' >&2; exit 1
fi
id=$(cat "$fixture/state-wrong/export-container.id")
[[ $(docker --context "$context" inspect -f '{{.State.Running}}' "$id") == true ]]
create_state "$fixture/state-valid" "$first" "$first"
python3 "$root/scripts/reconcile_quarantine_export.py" --export-root "$fixture/state-valid"
id=$(cat "$fixture/state-valid/export-container.id")
[[ $(docker --context "$context" inspect -f '{{.State.Status}} {{.State.Running}}' "$id") == 'exited false' ]]
[[ -f "$fixture/state-valid/export-stop-requested.json" && -f "$fixture/state-valid/export-stopped.json" ]]
python3 "$root/scripts/reconcile_quarantine_export.py" --export-root "$fixture/state-valid"
printf '%s\n' 'Quarantine export cancellation fixture passed'
