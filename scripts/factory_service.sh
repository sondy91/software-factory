#!/bin/bash
set -euo pipefail
umask 077

root="${FACTORY_SERVICE_ROOT:-"$HOME/Library/Application Support/SoftwareFactory/service"}"
[[ "$root" == /* ]] || { echo "Service root must be absolute." >&2; exit 2; }
mkdir -p -- "$root"
root="$(cd -- "$root" && pwd -P)"
script="$(cd -- "$(dirname -- "$0")" && pwd -P)/factory_service.exs"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.local/bin"
export GIT_TERMINAL_PROMPT=0
# Keep BEAM crash dumps out of revision checkouts: child elixir runs with
# cd set to a revision, and an untracked erl_crash.dump there fails the
# clean-checkout verification on every later tick.
export ERL_CRASH_DUMP="$root/erl_crash.dump"
runner=(mise exec erlang@28 elixir@1.19.5-otp-28 -- elixir "$script" "$root")

case "${1:-}" in
  status|pause|resume) exec "${runner[@]}" "$@" ;;
  *) exec /usr/bin/lockf -k -t 0 "$root/service.lock" "${runner[@]}" "$@" ;;
esac
