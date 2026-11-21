#!/usr/bin/env bash
# board.sh [--here] : one line per orchestrated pane (has an `owns` token).
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

here=
case "${1:-}" in
  "") ;;
  --here)
    [ -n "${HERDR_WORKSPACE_ID:-}" ] || { echo "board.sh: --here needs HERDR_WORKSPACE_ID" >&2; exit 2; }
    here=$HERDR_WORKSPACE_ID ;;
  *) echo "usage: board.sh [--here]" >&2; exit 2 ;;
esac

panes=$(herdr pane list) && agents=$(herdr agent list) && spaces=$(herdr workspace list) \
  || { echo "board.sh: herdr failed" >&2; exit 1; }

jq -rn --argjson p "$panes" --argjson a "$agents" --argjson w "$spaces" --arg here "$here" '
  def dash: if . == null or . == "" then "-" else . end;
  ($a.result.agents | map(select((.name // "") != "") | {key: .pane_id, value: .name}) | from_entries) as $name
  | ($w.result.workspaces | map({key: .workspace_id, value: .label}) | from_entries) as $space
  | [ $p.result.panes[]
      | select((.tokens.owns // "") != "")
      | select($here == "" or .workspace_id == $here)
      | { name: ($name[.pane_id] // .pane_id),
          space: ($space[.workspace_id] // "" | dash),
          status: (.agent_status | dash),
          phase: (.tokens.phase | dash),
          owns: .tokens.owns,
          doing: ((if (.tokens.ask // "") != "" then .tokens.ask else .tokens.doing end) | dash) } ]
  | sort_by([.space, .name])[]
  | [.name, .space, .status, .phase, .owns, .doing] | join(" · ")'
