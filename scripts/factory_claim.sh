#!/bin/bash
# Local, single-account claim. Direct callers must use the same registry.

factory_claim_acquire() {
  local registry="$1" issue="$2" work="$3" owner="$4" claim
  [[ "$issue" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || return 2
  [[ "$work" == /* && "$owner" =~ ^[0-9]+$ ]] || return 2
  umask 077
  mkdir -p -- "$registry" || return
  claim="$registry/$issue"
  if ! mkdir -- "$claim" 2>/dev/null; then
    echo "Issue already claimed; inspect $claim and reconcile before retrying." >&2
    return 1
  fi
  # A partial record remains claimed if the host stops here.
  printf '%s\n' "$work" > "$claim/work-root" || return
  printf '%s\n' "$owner" > "$claim/launcher-pid" || return
}

factory_claim_release() {
  local claim="$1" owner="$2"
  [[ -f "$claim/launcher-pid" && "$(cat "$claim/launcher-pid")" == "$owner" ]] || return 1
  # Remove only records we own; unexpected contents retain the claim.
  [[ "$(ls -A "$claim" | wc -l | tr -d ' ')" == 2 && -f "$claim/work-root" ]] || return 1
  rm -- "$claim/work-root" "$claim/launcher-pid" || return
  rmdir -- "$claim"
}

# Acquire only after the selected Finstrel issue and exact remote base pass.
# Repeat the check while holding the claim; no worker may start before return.
factory_claim_finstrel() {
  [[ $# -eq 4 && ${BASH_SUBSHELL:-1} -eq 0 && ${HOME:-} == /* ]] || return 2
  local registry="$HOME/Library/Application Support/SoftwareFactory/claims" issue="$1" key="$2" base="$3" work="$4" owner="$$" factory_root
  [[ "$work" == /* && "$issue" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ && "$key" =~ ^AS-[0-9]+$ && "$base" =~ ^[0-9a-f]{40}$ ]] || return 2
  factory_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)" || return 1
  node "$factory_root/scripts/factory-preflight.mjs" --finstrel-target "$issue" "$key" "$base" >/dev/null || return 1
  factory_claim_acquire "$registry" "$issue" "$work" "$owner" || return 1
  if ! node "$factory_root/scripts/factory-preflight.mjs" --finstrel-target "$issue" "$key" "$base" >/dev/null; then
    factory_claim_release "$registry/$issue" "$owner" || echo "Claim retained for reconciliation: $registry/$issue" >&2
    return 1
  fi
}

factory_claim_reconcile() {
  local registry="$1" issue="$2" note="$3" claim pid archive guard
  [[ "$issue" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ && -n "$note" ]] || return 2
  claim="$registry/$issue"
  guard="$registry/.reconcile-$issue"
  if ! mkdir -- "$guard" 2>/dev/null; then
    echo "Another reconciliation is active or requires inspection: $guard" >&2
    return 1
  fi
  if [[ ! -d "$claim" || -L "$claim" ]]; then rmdir -- "$guard"; return 1; fi
  if [[ -f "$claim/launcher-pid" ]]; then
    pid="$(cat "$claim/launcher-pid")"
    if [[ ! "$pid" =~ ^[0-9]+$ ]]; then rmdir -- "$guard"; return 1; fi
    if kill -0 "$pid" 2>/dev/null; then
      echo "Recorded launcher PID is still present; inspect it before reconciliation." >&2
      rmdir -- "$guard"
      return 1
    fi
  fi
  mkdir -p -- "$registry/archive" || { rmdir -- "$guard"; return 1; }
  archive="$(mktemp -d "$registry/archive/$issue.XXXXXXXX")" || { rmdir -- "$guard"; return 1; }
  printf '%s\n' "$note" > "$archive/operator-evidence" || { rmdir -- "$guard"; return 1; }
  mv -- "$claim" "$archive/claim" || { rmdir -- "$guard"; return 1; }
  rmdir -- "$guard" || return
  echo "Claim archived at $archive"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  if [[ $# -ne 4 || "$1" != reconcile || "$3" != --confirmed-stopped-and-reviewed ]]; then
    echo 'Usage: bash scripts/factory_claim.sh reconcile ISSUE_UUID --confirmed-stopped-and-reviewed "evidence"' >&2
    exit 2
  fi
  factory_claim_reconcile "$HOME/Library/Application Support/SoftwareFactory/claims" "$2" "$4"
fi
