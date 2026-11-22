#!/usr/bin/env bash
# log.sh [--for-you] "<what> · <why>" : append `MM-DD HH:MM · <me> · [for-you]? <what> · <why>` to decisions.log
# in $HO_NOTES (else this pane's `notes` token) and print it. The time is stamped here, never guessed.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

fy=
if [ "${1:-}" = --for-you ]; then fy='[for-you] '; shift; fi
[ $# -eq 1 ] && [ -n "$1" ] || { echo 'usage: log.sh [--for-you] "<what> · <why>"' >&2; exit 2; }

me=$(ho_me)
[ -n "$me" ] || { echo "log.sh: not running in a herdr agent pane" >&2; exit 1; }
notes=${HO_NOTES:-$(ho_token "$me" notes)}
[ -d "$notes" ] || { echo "log.sh: no notes folder (set HO_NOTES or the notes token)" >&2; exit 2; }

line="$(date +'%m-%d %H:%M') · $me · $fy$1"
printf '%s\n' "$line" >> "$notes/decisions.log"
printf '%s\n' "$line"
