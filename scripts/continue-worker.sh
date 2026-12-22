#!/bin/bash
set -euo pipefail
# Trusted operator launcher, never a worker-selected command.
source "$(dirname -- "${BASH_SOURCE[0]}")/factory_claim.sh"
CODEX_HOME="${CODEX_HOME:-$HOME/.software-factory/codex}"
[[ "$CODEX_HOME" == /* && -d "$CODEX_HOME" && "$CODEX_HOME" != "$HOME/.codex" ]] || { echo "Use an existing absolute, dedicated CODEX_HOME directory (default: \$HOME/.software-factory/codex). Do not use ~/.codex." >&2; exit 2; }
registry="$HOME/Library/Application Support/SoftwareFactory/claims"
factory_claim_acquire "$registry" "$3" "$2" "$$"
claim="$registry/$3"
# On any error or signal retain both fences for manual reconciliation.
mkdir -- "$2/.controller-lock"
for checkout in "$1"; do
  if [[ -e "$checkout/.git" ]]; then
    gitdir="$(git -C "$checkout" rev-parse --absolute-git-dir)"
    [[ ! -e "$gitdir/local-writer.lock" ]] || { rmdir -- "$2/.controller-lock"; factory_claim_release "$claim" "$$"; echo "Local writer requires reconciliation" >&2; exit 1; }
  fi
done
env -i PATH="$PATH" HOME="$HOME" CODEX_HOME="$CODEX_HOME" \
  codex --ask-for-approval never exec \
  --sandbox workspace-write -c sandbox_workspace_write.network_access=false \
  --json -C "$1" "$4" < /dev/null
rmdir -- "$2/.controller-lock"
factory_claim_release "$claim" "$$"
