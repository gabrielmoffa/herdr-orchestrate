# Tests for skill/scripts/orch-wait.sh (polling waiter that wakes the orch).
. "$HO_REPO/skill/scripts/lib.sh" || return 1
sandbox_start wait
WAIT=$HO_REPO/skill/scripts/orch-wait.sh
export HO_POLL_SECS=1

# Per test: caller O (ho-o, notes=N) in workspace SA; owned auto fakes T=ho-t, U=ho-u, W=ho-watch in SA.
# ho-watch is driven into a turn every second unless the test passes "nodrive" or drives it itself.
_setup() {
  N=$(mktemp -d "$HO_TMP/notes.XXXXXX")
  OUT=$N/out; DRV=; WP=
  SA=$(sandbox_ws sa | cut -d' ' -f1)
  HO_WS=$SA
  O=$(fake_agent ho-o deaf "$N")
  T=$(fake_agent ho-t auto); U=$(fake_agent ho-u auto); W=$(fake_agent ho-watch auto)
  local p
  for p in "$T" "$U" "$W"; do ho_set_tokens "$p" orch owns=x; done
  trap _teardown EXIT
  [ "${1:-}" = nodrive ] || _drive "$W" 0.6
}
_teardown() {
  [ -z "$DRV" ] || kill $DRV 2>/dev/null || true
  [ -z "$WP" ] || kill "$WP" 2>/dev/null || true
  return 0
}
_drive() {   # <pane> <idle secs>: turn every 0.4 + idle secs
  ( while :; do fake_state "$1" working; sleep 0.4; fake_state "$1" idle; sleep "$2"; done ) >/dev/null 2>&1 &
  DRV="$DRV $!"
}
_start() {   # (re)arm the waiter in the background; output to $OUT
  : > "$OUT"
  HERDR_PANE_ID=$O "$WAIT" --space "$SA" >"$OUT" 2>&1 &
  WP=$!
}
_turn() { fake_state "$1" working; fake_state "$1" idle; }
_ask() { ho_set_tokens "$1" card "ask=$2"; }
_report() { mkdir -p "$N/reports"; printf '%s\n' "$2" > "$N/reports/$1.md"; }
_exited() { ! kill -0 "$WP" 2>/dev/null; }
_running() { kill -0 "$WP" 2>/dev/null; }
_still_running() { sleep "$1"; _running; }
_armed() { [ -s "$N/.orch-wait/.pid" ]; }
_wake_ok() {   # <exit secs> <expected output>
  eventually "$1" _exited
  local rc=0; wait "$WP" || rc=$?
  assert_eq 0 "$rc" "exit code"
  assert_eq "$2" "$(cat "$OUT")"
}

t_wait_wakes_on_ask() {
  _setup
  _start
  _ask "$T" "needs you: pick db"; _turn "$T"
  _wake_ok 3 "WAKE ho-t ask: needs you: pick db"
}

t_wait_wakes_on_needs_user() {
  _setup
  _start
  _report ho-t "NEEDS-USER · which db"; _turn "$T"
  _wake_ok 3 "WAKE ho-t NEEDS-USER · which db"
}

t_wait_wakes_on_blocked_report() {
  _setup
  _start
  _report ho-t "BLOCKED · no creds"; _turn "$T"
  _wake_ok 3 "WAKE ho-t BLOCKED · no creds"
}

t_wait_wakes_on_done_without_pr() {
  _setup
  ho_set_tokens "$T" card phase=code
  _start
  _report ho-t "DONE · notes written"; _turn "$T"
  _wake_ok 3 "WAKE ho-t DONE · notes written"
}

t_wait_silent_on_done_with_pr() {
  _setup
  ho_set_tokens "$T" card phase=pr
  _start
  _report ho-t "DONE · PR #3 open"; _turn "$T"
  _still_running 4
  assert_eq "" "$(cat "$OUT")"
}

t_wait_silent_on_plain_turn() {
  _setup
  _start
  _turn "$T"
  _still_running 4
  assert_eq "" "$(cat "$OUT")"
}

t_wait_silent_while_working() {
  _setup
  _start
  fake_state "$T" working; _ask "$T" "needs you: x"
  _still_running 4
  fake_state "$T" idle
  _wake_ok 3 "WAKE ho-t ask: needs you: x"
}

t_wait_no_repeat_wake() {
  _setup
  _start
  _ask "$T" X; _turn "$T"
  _wake_ok 3 "WAKE ho-t ask: X"
  _start                      # re-arm, X still set
  _still_running 4
  _ask "$T" Y
  eventually 3 _exited
  assert_eq "WAKE ho-t ask: Y" "$(cat "$OUT")"
  _start
  _ask "$T" ""; sleep 2       # cleared for a couple of polls
  _still_running 0
  _ask "$T" Y                 # same value again after a clear
  eventually 3 _exited
  assert_eq "WAKE ho-t ask: Y" "$(cat "$OUT")"
}

t_wait_catches_event_while_unarmed() {
  _setup
  _ask "$T" "needs you: early"; _turn "$T"
  sleep 1
  _start
  _wake_ok 2 "WAKE ho-t ask: needs you: early"
}

t_wait_close_does_not_exit() {
  _setup
  _start
  herdr tab close "$(herdr pane get "$U" | jq -r .result.pane.tab_id)" >/dev/null   # idle
  _still_running 2
  _turn "$T"
  fake_state "$T" working
  herdr tab close "$(herdr pane get "$T" | jq -r .result.pane.tab_id)" >/dev/null   # mid-turn
  _still_running 4
  assert_eq "" "$(cat "$OUT")"
  local t3; t3=$(fake_agent ho-t3 auto); ho_set_tokens "$t3" orch owns=x
  _ask "$t3" "needs you: later"; _turn "$t3"
  _wake_ok 3 "WAKE ho-t3 ask: needs you: later"
}

t_wait_two_events_one_exit() {
  _setup
  _ask "$T" a; _ask "$U" b; _turn "$T"; _turn "$U"
  sleep 1
  _start
  _wake_ok 3 "$(printf 'WAKE ho-t ask: a\nWAKE ho-u ask: b')"
}

t_wait_watch_stale() {
  _setup nodrive
  tmp_config WATCH_EVERY=2s
  _start
  _wake_ok 7 "STALE ho-watch no tick for 2x2s"
  _start
  _still_running 4
  assert_eq "" "$(cat "$OUT")"
}

t_wait_watch_tick_keeps_waiting() {
  _setup nodrive
  tmp_config WATCH_EVERY=2s
  _drive "$W" 2.6
  _start
  _still_running 10
  assert_eq "" "$(cat "$OUT")"
}

t_wait_other_spaces() {
  _setup
  local sb x s
  sb=$(sandbox_ws sb | cut -d' ' -f1)
  HO_WS=$sb
  x=$(fake_agent ho-x auto); ho_set_tokens "$x" orch owns=x
  s=$(fake_agent ho-sub auto); ho_set_tokens "$s" orch orch=ho-o
  _start
  _ask "$x" "needs you: nope"; _turn "$x"
  _still_running 4
  _report ho-sub "NEEDS-USER · x"; _turn "$s"
  _wake_ok 3 "WAKE ho-sub NEEDS-USER · x"
}

t_wait_single_instance() {
  _setup
  _start
  eventually 5 _armed
  local out rc=0
  out=$(HERDR_PANE_ID=$O "$WAIT" --space "$SA") || rc=$?
  assert_eq 0 "$rc"
  assert_eq "ALREADY ARMED $WP" "$out"
  _running
}

t_wait_report_not_rewoken_by_ask_change() {
  _setup
  _start
  _report ho-t "NEEDS-USER · which db"; _turn "$T"
  _wake_ok 3 "WAKE ho-t NEEDS-USER · which db"
  _start
  _ask "$T" "needs you: z"; _turn "$T"
  _wake_ok 3 "WAKE ho-t ask: needs you: z"
  _start
  _ask "$T" ""; _turn "$T"          # ask cleared, report unchanged
  _still_running 4
  assert_eq "" "$(cat "$OUT")"
}

t_wait_pr_report_not_woken_by_phase_flip() {
  _setup
  ho_set_tokens "$T" card phase=pr
  _start
  _report ho-t "DONE · PR #3 open"; _turn "$T"
  _still_running 3
  ho_set_tokens "$T" card phase=code; _turn "$T"   # CI-fix turn, report unchanged
  _still_running 4
  assert_eq "" "$(cat "$OUT")"
}

t_wait_watch_blocked_goes_stale() {
  _setup nodrive
  tmp_config WATCH_EVERY=2s
  fake_state "$W" blocked
  _start
  _wake_ok 7 "STALE ho-watch no tick for 2x2s"
}
