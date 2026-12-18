#!/bin/bash
set -euo pipefail
if [[ $# == 6 ]]; then
  source "$(dirname -- "${BASH_SOURCE[0]}")/factory_claim.sh"
  registry="$HOME/Library/Application Support/SoftwareFactory/claims"
  factory_claim_acquire "$registry" "$6" "$5" "$$"
  mkdir -- "$5/.controller-lock"
elif [[ $# != 4 ]]; then
  exit 2
fi
model="$3"
port=11434
if [[ "$model" == mtplx/* ]]; then
  model="${model#mtplx/}"
  port=8000
fi
env -i PATH="$PATH" HOME="$HOME" CODEX_HOME="$2" \
  codex --ask-for-approval never exec --ephemeral \
  -c 'model_provider="local"' -c "model_providers.local.base_url=\"http://127.0.0.1:${port}/v1/\"" \
  -m "$model" --sandbox workspace-write -c sandbox_workspace_write.network_access=false \
  -C "$1" "$4" </dev/null
if [[ $# == 6 ]]; then
  rmdir -- "$5/.controller-lock"
  factory_claim_release "$registry/$6" "$$"
fi
