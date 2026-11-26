#!/usr/bin/env bash
# Claude status line: print the tab's card (one `key: value` per set token). In the orch's pane (`owns` starts
# with `orch:`), also one `waiting on you · <task>: <ask>` line per other agent in this space with an `ask`.
# Silent on any error.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cat >/dev/null || true
[ -n "${HERDR_PANE_ID:-}" ] || exit 0
me=$(herdr pane get "$HERDR_PANE_ID" 2>/dev/null) || exit 0
jq -r '.result.pane.tokens // {} | . as $t
       | ["ask","phase","doing","decided","next"][] | select(($t[.] // "") != "") | "\(.): \($t[.])"' \
  <<<"$me" 2>/dev/null || true
case $(jq -r '.result.pane.tokens.owns // ""' <<<"$me" 2>/dev/null) in
  orch:*)
    herdr agent list 2>/dev/null \
      | jq -r --arg ws "$(jq -r .result.pane.workspace_id <<<"$me")" --arg self "$HERDR_PANE_ID" '
          [ .result.agents[] | select(.workspace_id == $ws and .pane_id != $self and (.tokens.ask // "") != "") ]
          | sort_by(.name // .pane_id)[]
          | "waiting on you · \((.name // .pane_id) | sub("^[^-]*-"; "")): \(.tokens.ask | sub("^needs you: *"; ""))"' \
        2>/dev/null || true ;;
esac
exit 0
