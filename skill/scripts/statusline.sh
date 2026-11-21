#!/usr/bin/env bash
# Claude status line: print the tab's card (one `key: value` per set token). Silent on any error.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cat >/dev/null || true
[ -n "${HERDR_PANE_ID:-}" ] || exit 0
herdr pane get "$HERDR_PANE_ID" 2>/dev/null \
  | jq -r '.result.pane.tokens // {} | . as $t
           | ["ask","phase","doing","decided","next"][] | select(($t[.] // "") != "") | "\(.): \($t[.])"' \
  2>/dev/null || true
exit 0
