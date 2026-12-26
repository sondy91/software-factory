#!/bin/bash
# Write the container CODEX_HOME config for one model backend.
# Usage: write_codex_config.sh <codexhome> <cloud|mtplx|ollama> [slug]
set -euo pipefail
codexhome=$1 model=$2 slug=${3:-}
mkdir -p "$codexhome"
case "$model" in
  mtplx)
    [[ -n $slug ]] || { echo "A model slug is required for mtplx" >&2; exit 2; }
    cat > "$codexhome/config.toml" <<EOF
model = "$slug"
model_provider = "local"

[model_providers.local]
name = "Local"
base_url = "http://host.docker.internal:8000/v1/"
wire_api = "responses"
EOF
    ;;
  ollama)
    [[ -n $slug ]] || { echo "A model slug is required for ollama" >&2; exit 2; }
    cat > "$codexhome/config.toml" <<EOF
model = "$slug"
model_provider = "local"

[model_providers.local]
name = "Local"
base_url = "http://host.docker.internal:11434/v1/"
wire_api = "responses"
EOF
    ;;
  cloud)
    # Auth is copied by the caller from the dedicated host CODEX_HOME.
    ;;
  *)
    echo "Unknown model backend: $model" >&2
    exit 2
    ;;
esac
