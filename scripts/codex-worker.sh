#!/bin/bash
# Start the Codex app server for one worker with an allowlisted environment.
set -euo pipefail

: "${CODEX_HOME:?CODEX_HOME is required}"
: "${HOME:?HOME is required}"
codex_bin="${FACTORY_EVAL_CODEX_BIN:-$(command -v codex || true)}"
if [[ "$codex_bin" != /* || ! -x "$codex_bin" ]]; then
  echo "Codex executable not found" >&2
  exit 2
fi

allowed=()
for name in PATH HOME USER LOGNAME SHELL TMPDIR LANG LC_ALL LC_CTYPE TERM CODEX_HOME \
  FACTORY_EVAL_LOCAL_MODEL FACTORY_EVAL_CODEX_MODEL FACTORY_EVAL_CODEX_EFFORT FACTORY_EVAL_RUN_BINDING FACTORY_EVAL_LAUNCH_CONFIRMATION FACTORY_EVAL_HEX_PROJECT FACTORY_EVAL_HEX_BUNDLE \
  FACTORY_EVAL_HEX_INSTALLER HEX_HOME HEX_MIRROR_URL HEX_OFFLINE; do
  if [[ -n "${!name:-}" ]]; then allowed+=("$name=${!name}"); fi
done

node_bin="$(command -v node || true)"
if [[ "$node_bin" != /* ]]; then
  echo "Node executable not found" >&2
  exit 2
fi
relay="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/codex-sandbox.mjs"

exec /usr/bin/env -i "${allowed[@]}" "$node_bin" "$relay" "$codex_bin" app-server \
  --disable apps --disable plugins --disable remote_plugin --disable plugin_sharing \
  --disable hooks --disable browser_use --disable computer_use --disable multi_agent \
  -c 'web_search="disabled"'
