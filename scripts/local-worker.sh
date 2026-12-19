#!/bin/bash
set -euo pipefail
[[ $# == 4 ]] || exit 2
model="$3"
port=11434
if [[ "$model" == mtplx/* ]]; then
  model="${model#mtplx/}"
  port=8000
fi
env -i PATH="$PATH" HOME="$HOME" CODEX_HOME="$2" \
  codex --ask-for-approval never exec --ephemeral --ignore-user-config --disable plugins --disable apps --disable multi_agent -c 'web_search="disabled"' \
  -c 'model_provider="local"' -c 'model_providers.local.name="Local"' -c 'model_providers.local.wire_api="responses"' -c "model_providers.local.base_url=\"http://127.0.0.1:${port}/v1/\"" \
  -m "$model" --sandbox workspace-write -c sandbox_workspace_write.network_access=false \
  -C "$1" "$4" </dev/null
