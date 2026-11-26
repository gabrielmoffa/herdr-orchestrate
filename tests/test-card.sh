# Tests for skill/scripts/statusline.sh, board.sh and herdr/card.toml.
. "$HO_REPO/skill/scripts/lib.sh" || return 1
sandbox_start card
HO_SA=$HO_WS
herdr workspace rename "$HO_SA" sa >/dev/null
HO_SB=$(sandbox_ws sb | cut -d' ' -f1)
SL=$HO_REPO/skill/scripts/statusline.sh
BOARD=$HO_REPO/skill/scripts/board.sh

_plain_pane() {   # -> pane id of a shell tab (no agent)
  local out; out=$(herdr tab create --workspace "$HO_WS" --label plain --no-focus)
  jq -r .result.tab.tab_id <<<"$out" >> "$HO_TMP/tabs"
  jq -r .result.root_pane.pane_id <<<"$out"
}

t_statusline_full_card() {
  local p; p=$(fake_agent ho-a deaf)
  ho_set_tokens "$p" card ask="needs you: db" phase=code doing="JWT tests" decided=x next=y
  local out; out=$(echo '{}' | HERDR_PANE_ID=$p "$SL")
  assert_eq "$(printf 'ask: needs you: db\nphase: code\ndoing: JWT tests\ndecided: x\nnext: y')" "$out"
}

t_statusline_skips_empty() {
  local p; p=$(fake_agent ho-a deaf)
  ho_set_tokens "$p" card phase=plan
  assert_eq "phase: plan" "$(echo '{}' | HERDR_PANE_ID=$p "$SL")"
}

t_statusline_silent_without_pane() {
  local out; out=$(echo '{}' | env -u HERDR_PANE_ID "$SL")
  assert_eq "" "$out"
}

t_statusline_silent_no_tokens() {
  local p; p=$(_plain_pane)
  assert_eq "" "$(echo '{}' | HERDR_PANE_ID=$p "$SL")"
}

t_statusline_silent_herdr_down() {
  local t0 t1 out
  t0=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
  out=$(echo '{}' | HERDR_PANE_ID=w1:p1 HERDR_SOCKET_PATH=/nonexistent/sock "$SL")
  t1=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
  assert_eq "" "$out"
  [ $((t1 - t0)) -lt 1000 ] || { echo "took $((t1 - t0)) ms" >&2; exit 1; }
}

t_statusline_orch_lists_asks() {   # this space's other asks, sorted, `needs you:` dropped; not its own, not other spaces'
  local o a b c out
  o=$(fake_agent ho-orch deaf); a=$(fake_agent ho-zeta deaf); b=$(fake_agent ho-greet deaf); fake_agent ho-idle deaf >/dev/null
  HO_WS=$HO_SB; c=$(fake_agent hx-far deaf); HO_WS=$HO_SA
  ho_set_tokens "$o" orch owns="orch: toy"
  ho_set_tokens "$o" card ask="needs you: my own q"
  ho_set_tokens "$a" card ask="needs you: raise GPU quota?"
  ho_set_tokens "$b" card ask="formal or casual?" phase=plan
  ho_set_tokens "$c" card ask="needs you: other space"
  out=$(echo '{}' | HERDR_PANE_ID=$o "$SL")
  assert_eq "$(printf 'ask: needs you: my own q\nwaiting on you · greet: formal or casual?\nwaiting on you · zeta: raise GPU quota?')" "$out"
  ho_set_tokens "$b" card ask=
  assert_eq "$(printf 'ask: needs you: my own q\nwaiting on you · zeta: raise GPU quota?')" "$(echo '{}' | HERDR_PANE_ID=$o "$SL")"
}

t_statusline_worker_no_asks() {   # a worker's line is its card only, whatever the others ask
  local w b
  w=$(fake_agent ho-w deaf); b=$(fake_agent ho-greet deaf)
  ho_set_tokens "$w" orch owns="auth api"
  ho_set_tokens "$w" card phase=code
  ho_set_tokens "$b" card ask="needs you: x"
  assert_eq "phase: code" "$(echo '{}' | HERDR_PANE_ID=$w "$SL")"
}

t_board_lists_only_owned() {
  local p; p=$(fake_agent ho-a deaf)
  ho_set_tokens "$p" orch owns="auth api"
  ho_set_tokens "$p" card phase=code doing="JWT tests"
  fake_agent ho-b deaf >/dev/null
  assert_eq "ho-a · sa · idle · code · auth api · JWT tests" "$("$BOARD")"
}

t_board_ask_wins() {
  local p; p=$(fake_agent ho-a deaf)
  ho_set_tokens "$p" orch owns=auth
  ho_set_tokens "$p" card ask="needs you: x" doing=busy
  assert_eq "needs you: x" "$("$BOARD" | awk -F' · ' '{print $6}')"
}

t_board_all_spaces_and_here() {
  local pb pa
  HO_WS=$HO_SB; pb=$(fake_agent ho-b deaf)
  HO_WS=$HO_SA; pa=$(fake_agent ho-a deaf)
  ho_set_tokens "$pb" orch owns=y
  ho_set_tokens "$pa" orch owns=x
  local out; out=$("$BOARD")
  assert_eq 2 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
  assert_match '^ho-a · sa · ' "$(printf '%s\n' "$out" | sed -n 1p)"
  assert_match '^ho-b · sb · ' "$(printf '%s\n' "$out" | sed -n 2p)"
  out=$(HERDR_WORKSPACE_ID=$HO_SB "$BOARD" --here)
  assert_match '^ho-b · sb · idle · - · y · -$' "$out"
}

t_board_here_needs_workspace() {
  assert_exit 2 env -u HERDR_WORKSPACE_ID "$BOARD" --here
}

t_card_toml_valid() {
  assert_file "$HO_REPO/herdr/card.toml"
  assert_eq "config: ok" "$(HERDR_CONFIG_PATH=$HO_REPO/herdr/card.toml herdr config check)"
}
