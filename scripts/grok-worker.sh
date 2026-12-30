#!/bin/bash
# Start the Grok adapter for one worker with an allowlisted environment.
set -euo pipefail

: "${HOME:?HOME is required}"
: "${FACTORY_EVAL_WORK_ROOT:?FACTORY_EVAL_WORK_ROOT is required}"

allowed=()
for name in PATH HOME USER FACTORY_EVAL_WORK_ROOT FACTORY_EVAL_RUN_BINDING; do
  if [[ -n "${!name:-}" ]]; then allowed+=("$name=${!name}"); fi
done

node_bin="$(command -v node || true)"
if [[ "$node_bin" != /* ]]; then
  echo "Node executable not found" >&2
  exit 2
fi
adapter="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/grok-worker.mjs"

exec /usr/bin/env -i "${allowed[@]}" "$node_bin" --no-warnings "$adapter"
