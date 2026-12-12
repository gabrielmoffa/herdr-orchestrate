#!/usr/bin/env bash
# critic.sh <prompt file> : run the configured CRITIC once with the file's content as its last argument; print its answer.
set -euo pipefail
_s=${BASH_SOURCE[0]}
while [ -L "$_s" ]; do
  _t=$(readlink "$_s")
  case $_t in /*) _s=$_t ;; *) _s=$(dirname "$_s")/$_t ;; esac
done
. "$(cd -P "$(dirname "$_s")" && pwd -P)/lib.sh"

[ $# -eq 1 ] && [ -r "$1" ] && [ -f "$1" ] || { echo 'usage: critic.sh <prompt file>' >&2; exit 2; }
ho_load_config
read -ra cmd <<<"${CRITIC:-}"
[ ${#cmd[@]} -gt 0 ] || { echo 'critic.sh: set CRITIC in config.env' >&2; exit 2; }
exec env -u HERDR_PANE_ID -u HERDR_ENV -u HERDR_SOCKET_PATH "${cmd[@]}" "$(cat "$1")" </dev/null
