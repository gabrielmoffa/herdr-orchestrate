# Tests for skill/scripts/log.sh (decisions.log lines stamped with the real time).
. "$HO_REPO/skill/scripts/lib.sh" || return 1
sandbox_start log
LOG=$HO_REPO/skill/scripts/log.sh

_setup() {   # N = notes dir, A = agent ho-me with notes=N
  N=$(mktemp -d "$HO_TMP/notes.XXXXXX")
  A=$(fake_agent ho-me auto "$N")
}
_log() { HERDR_PANE_ID=$A "$LOG" "$@"; }
_stamp_ok() {   # <line>: starts with a stamp within a minute of now
  local line=$1 now prev
  now=$(date +'%m-%d %H:%M'); prev=$(date -v-1M +'%m-%d %H:%M')
  case $line in "$now · "*|"$prev · "*) return 0 ;; esac
  echo "stale or missing stamp: [$line] (now $now)" >&2; return 1
}

t_log_line_shape_and_stamp() {
  _setup
  local out; out=$(_log "chose X · cheaper")
  _stamp_ok "$out"
  assert_match '^[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} · ho-me · chose X · cheaper$' "$out"
  assert_eq "$out" "$(cat "$N/decisions.log")"
  _log "second · why" >/dev/null
  assert_eq 2 "$(wc -l < "$N/decisions.log" | tr -d ' ')"
}

t_log_for_you() {
  _setup
  local out; out=$(_log --for-you "picked Y · user away")
  assert_match '^[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} · ho-me · \[for-you\] picked Y · user away$' "$out"
  assert_eq "$out" "$(cat "$N/decisions.log")"
}

t_log_mode_line() {
  _setup
  local out; out=$(_log "mode: just-decide · user asleep")
  assert_match ' · ho-me · mode: just-decide · user asleep$' "$out"
}

t_log_env_notes_wins() {
  _setup
  local E; E=$(mktemp -d "$HO_TMP/notes.XXXXXX")
  HO_NOTES=$E _log "via env · why" >/dev/null
  assert_file "$E/decisions.log"
  assert_no_file "$N/decisions.log"
}

t_log_literal_text() {
  _setup
  _log 'say "hi" $(touch '"$N"'/pwned) `x` \n · why' >/dev/null
  assert_no_file "$N/pwned"
  assert_match '"hi" \$\(touch .*/pwned\) `x` \\n · why$' "$(cat "$N/decisions.log")"
}

t_log_usage_and_no_notes() {
  _setup
  assert_exit 2 _log
  assert_exit 2 _log --for-you
  assert_exit 2 _log a b
  local P; P=$(fake_agent ho-bare auto)   # no notes token, no HO_NOTES
  assert_exit 2 env -u HO_NOTES HERDR_PANE_ID=$P "$LOG" "x · y"
  local err; err=$(env -u HO_NOTES HERDR_PANE_ID=$P "$LOG" "x · y" 2>&1 >/dev/null) || true
  assert_eq 1 "$(printf '%s\n' "$err" | wc -l | tr -d ' ')"
}
