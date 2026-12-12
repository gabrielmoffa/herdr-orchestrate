# Tests for skill/scripts/send.sh (queue + detached waiter).
. "$HO_REPO/skill/scripts/lib.sh" || return 1
sandbox_start send
SEND=$HO_REPO/skill/scripts/send.sh

# Per test: N = fresh notes dir, S = sender (orch=ho-o), R = recipient ho-r with notes=N.
_setup() {
  N=$(mktemp -d "$HO_TMP/notes.XXXXXX")
  S=$(fake_agent ho-s deaf)
  ho_set_tokens "$S" orch orch=ho-o
  R=$(fake_agent ho-r auto "$N")
  Q=$N/queue/ho-r
}
_send() { HERDR_PANE_ID=$S "$SEND" "$@"; }
_inbox_lines() { wc -l < "$(inbox_of "$1")" | tr -d ' '; }
_inbox_has() { [ "$(_inbox_lines "$1")" -ge "$2" ]; }
_dead() { ! kill -0 "$1" 2>/dev/null; }
_ptr() { echo "[from $1] New message, not a reply to anything you asked: read $2"; }
_no_pending() { ! ls "$Q"/[0-9]*-*.md >/dev/null 2>&1; }
_no_waiter() { [ ! -e "$Q/.waiter" ]; }

t_send_writes_pending_file() {
  _setup
  fake_state "$R" working
  local out; out=$(_send ho-r hi)
  assert_eq "$Q/001-ho-s.md" "$out"
  assert_eq hi "$(cat "$Q/001-ho-s.md")"
  assert_file "$Q/.waiter"
  kill -0 "$(cat "$Q/.waiter")"
}

t_send_numbers_continue_after_sent() {
  _setup
  _send ho-r one >/dev/null
  eventually 10 _no_pending
  eventually 5 _no_waiter
  assert_eq "$Q/002-ho-s.md" "$(_send ho-r two)"
}

t_queue_past_999_in_number_order() {   # live queues are in the hundreds: 999 → 1000 → 1001, delivered lowest number first
  _setup
  mkdir -p "$Q/sent"; echo old > "$Q/sent/998-ho-x.md"
  fake_state "$R" working
  assert_eq "$Q/999-ho-s.md" "$(_send ho-r a)"
  assert_eq "$Q/1000-ho-s.md" "$(_send ho-r b)"
  assert_eq "$Q/1001-ho-s.md" "$(_send ho-r c)"
  fake_state "$R" idle
  eventually 20 _inbox_has "$R" 3
  eventually 10 _no_pending
  assert_eq "$(_ptr ho-s "$Q/sent/999-ho-s.md")" "$(sed -n 1p "$(inbox_of "$R")")"
  assert_eq "$(_ptr ho-s "$Q/sent/1000-ho-s.md")" "$(sed -n 2p "$(inbox_of "$R")")"
  assert_eq "$(_ptr ho-s "$Q/sent/1001-ho-s.md")" "$(sed -n 3p "$(inbox_of "$R")")"
}

t_send_file_argument() {
  _setup
  fake_state "$R" working
  printf 'a\n\nb \\ "q"\n' > "$HO_TMP/n.md"
  _send ho-r "$HO_TMP/n.md" >/dev/null
  cmp "$HO_TMP/n.md" "$Q/001-ho-s.md"
}

t_send_orch_shorthand() {
  _setup
  local o; o=$(fake_agent ho-o deaf "$N")
  assert_eq "$N/queue/ho-o/001-ho-s.md" "$(_send orch x)"
}

t_send_missing_token_error() {
  _setup
  local p err rc=0
  p=$(fake_agent ho-nn deaf)
  err=$(_send ho-nn x 2>&1) || rc=$?
  assert_eq 2 "$rc"
  assert_match 'no notes token on ho-nn' "$err"
  rc=0; err=$(HERDR_PANE_ID=$R "$SEND" orch x 2>&1) || rc=$?
  assert_eq 2 "$rc"
  assert_match 'no orch token on ho-r' "$err"
  assert_no_file "$Q/001-ho-s.md"
}

t_send_usage_and_unknown() {
  _setup
  local out rc=0 err
  err=$(_send ho-r 2>&1) || rc=$?
  assert_eq 2 "$rc"
  assert_eq 'usage: send.sh <to> "<note>"|<file>' "$err"
  rc=0; err=$(_send nobody x 2>&1) || rc=$?
  assert_eq 2 "$rc"
  assert_eq 'send.sh: no agent nobody' "$err"
  out=$(herdr tab create --workspace "$HO_WS" --label plain --no-focus)
  jq -r .result.tab.tab_id <<<"$out" >> "$HO_TMP/tabs"
  rc=0; err=$(HERDR_PANE_ID=$(jq -r .result.root_pane.pane_id <<<"$out") "$SEND" ho-r x 2>&1) || rc=$?
  assert_eq 2 "$rc"
  assert_eq 'send.sh: caller has no herdr agent name' "$err"
}

t_send_note_special_chars() {
  _setup
  local note=$'/clear it\'s "x"\nline2 $(rm -rf ~)'
  _send ho-r "$note" >/dev/null
  eventually 10 _inbox_has "$R" 1
  printf '%s' "$note" | cmp - "$Q/sent/001-ho-s.md"
  assert_match '^\[from ho-s\]' "$(head -1 "$(inbox_of "$R")")"
}

t_waiter_delivers_to_idle_at_once() {
  _setup
  _send ho-r hi >/dev/null
  eventually 5 _inbox_has "$R" 1
  assert_eq "$(_ptr ho-s "$Q/sent/001-ho-s.md")" "$(cat "$(inbox_of "$R")")"
  eventually 5 _no_waiter
  _no_pending
}

t_waiter_holds_while_working() {
  _setup
  fake_state "$R" working
  _send ho-r hi >/dev/null
  sleep 5
  assert_eq 0 "$(_inbox_lines "$R")"
  assert_file "$Q/001-ho-s.md"
  fake_state "$R" idle
  eventually 5 _inbox_has "$R" 1
}

t_two_senders_one_waiter_in_order() {
  local S2 t1 t2
  N=$(mktemp -d "$HO_TMP/notes.XXXXXX")
  S=$(fake_agent ho-s deaf)
  S2=$(fake_agent ho-s2 deaf)
  R=$(FAKE_TURN=3 fake_agent ho-r auto "$N")
  Q=$N/queue/ho-r
  fake_state "$R" working
  _send ho-r a >/dev/null
  HERDR_PANE_ID=$S2 "$SEND" ho-r b >/dev/null
  assert_eq 1 "$(pgrep -f "send.sh --waiter ho-r" | wc -l | tr -d ' ')"
  fake_state "$R" idle
  eventually 5 _inbox_has "$R" 1
  t1=$(date +%s)
  sleep 1
  assert_eq 1 "$(_inbox_lines "$R")"   # still inside the 3 s turn
  eventually 15 _inbox_has "$R" 2
  t2=$(date +%s)
  [ $((t2 - t1)) -ge 2 ] || { echo "second arrived after only $((t2 - t1)) s" >&2; exit 1; }
  assert_eq "$(_ptr ho-s "$Q/sent/001-ho-s.md")" "$(sed -n 1p "$(inbox_of "$R")")"
  assert_eq "$(_ptr ho-s2 "$Q/sent/002-ho-s2.md")" "$(sed -n 2p "$(inbox_of "$R")")"
}

t_waiter_survives_sender_tab_close() {
  _setup
  fake_state "$R" working
  local out tab pane
  out=$(herdr tab create --workspace "$HO_WS" --label sender --no-focus)
  tab=$(jq -r .result.tab.tab_id <<<"$out"); pane=$(jq -r .result.root_pane.pane_id <<<"$out")
  echo "$tab" >> "$HO_TMP/tabs"
  herdr pane run "$pane" "HERDR_SOCKET_PATH=$HERDR_SOCKET_PATH HERDR_PANE_ID=$S $SEND ho-r hi" >/dev/null
  eventually 10 test -e "$Q/001-ho-s.md"
  eventually 5 test -s "$Q/.waiter"
  herdr tab close "$tab" >/dev/null
  sleep 1
  kill -0 "$(cat "$Q/.waiter")"
  fake_state "$R" idle
  eventually 5 _inbox_has "$R" 1
}

t_waiter_exits_when_recipient_closed() {
  _setup
  fake_state "$R" working
  _send ho-r hi >/dev/null
  local w tab; w=$(cat "$Q/.waiter")
  tab=$(herdr pane get "$R" | jq -r .result.pane.tab_id)
  herdr tab close "$tab" >/dev/null
  eventually 5 _dead "$w"
  _no_waiter
  assert_file "$Q/001-ho-s.md"
}

t_undelivered_marks_file() {
  local N S R Q w
  N=$(mktemp -d "$HO_TMP/notes.XXXXXX")
  S=$(fake_agent ho-s deaf)
  R=$(fake_agent ho-r deaf "$N")
  Q=$N/queue/ho-r
  _send ho-r hi >/dev/null
  w=$(cat "$Q/.waiter")
  eventually 25 test -e "$Q/UNDELIVERED-001-ho-s.md"
  eventually 5 _dead "$w"
  "$SEND" --kick ho-r
  sleep 3
  assert_file "$Q/UNDELIVERED-001-ho-s.md"
  assert_no_file "$Q/.waiter"
  assert_eq 1 "$(grep -c '^\[from' "$(inbox_of "$R")")"   # the deaf fake also logs the lone enter
}

t_kick_restarts_dead_waiter() {
  _setup
  mkdir -p "$Q/sent"
  echo hi > "$Q/001-ho-s.md"
  echo 999999 > "$Q/.waiter"
  "$SEND" --kick ho-r
  eventually 5 _inbox_has "$R" 1
}

t_send_unreadable_file_exits_1() {
  _setup
  fake_state "$R" working
  echo x > "$HO_TMP/secret.md"; chmod 000 "$HO_TMP/secret.md"
  local rc=0
  _send ho-r "$HO_TMP/secret.md" >/dev/null 2>&1 || rc=$?
  chmod 600 "$HO_TMP/secret.md"
  assert_eq 1 "$rc"
  assert_eq 0 "$(ls -A "$Q" | grep -vc '^sent$')"
}

t_kick_ignores_live_unrelated_pid() {
  _setup
  mkdir -p "$Q/sent"
  echo hi > "$Q/001-ho-s.md"
  sleep 60 & local sp=$!
  echo "$sp" > "$Q/.waiter"
  "$SEND" --kick ho-r
  kill "$sp" 2>/dev/null || true
  eventually 5 _inbox_has "$R" 1
}

t_waiter_skips_note_pulled_by_tab() {
  _setup
  fake_state "$R" working
  _send ho-r hi >/dev/null
  local w; w=$(cat "$Q/.waiter")
  mv "$Q/001-ho-s.md" "$Q/sent/001-ho-s.md"   # the tab pulled it itself
  fake_state "$R" idle
  eventually 10 _dead "$w"
  _no_waiter
  sleep 1
  assert_eq 0 "$(_inbox_lines "$R")"
  assert_file "$Q/sent/001-ho-s.md"
  _no_pending
}

t_waiter_goes_on_after_pulled_note() {
  _setup
  fake_state "$R" working
  _send ho-r a >/dev/null
  _send ho-r b >/dev/null
  mv "$Q/001-ho-s.md" "$Q/sent/001-ho-s.md"
  fake_state "$R" idle
  eventually 10 _inbox_has "$R" 1
  assert_eq "$(_ptr ho-s "$Q/sent/002-ho-s.md")" "$(cat "$(inbox_of "$R")")"
  assert_file "$Q/sent/001-ho-s.md"
  eventually 5 _no_waiter
}
