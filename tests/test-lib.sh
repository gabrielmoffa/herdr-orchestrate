# Tests for skill/scripts/lib.sh and the harness itself.
. "$HO_REPO/skill/scripts/lib.sh" || return 1
sandbox_start lib

t_config_defaults() {
  unset HO_CONFIG
  ho_load_config
  assert_eq "$HOME/Desktop/repos/orch" "$NOTES_ROOT" NOTES_ROOT
  assert_eq "$HOME/.claude/tab-ledger" "$LEDGER_DIR" LEDGER_DIR
  assert_eq 10m "$WATCH_EVERY" WATCH_EVERY
  assert_eq claude "$AGENT_TAB" AGENT_TAB
  assert_eq "$HO_REPO/skill" "$HO_SKILL" HO_SKILL
}

t_config_agent_lines() {
  export HO_CONFIG=$HO_REPO/config.env
  ho_load_config
  assert_eq claude "$AGENT_ORCH" AGENT_ORCH
  assert_eq claude "$AGENT_TAB" AGENT_TAB
  assert_eq claude "$AGENT_WATCH" AGENT_WATCH
  assert_eq claude "$AGENT_DESK" AGENT_DESK
  assert_eq '--permission-mode auto --settings {"idleCompaction":false}' "$CLAUDE_START" CLAUDE_START
  assert_eq '--mode auto' "$AGY_START" AGY_START
  assert_eq '--model sonnet --settings {"idleCompaction":false,"autoCompactEnabled":true,"autoCompactWindow":200000}' "$CLAUDE_LIGHT" CLAUDE_LIGHT
  assert_eq '' "$AGY_LIGHT" AGY_LIGHT
  assert_eq '--resume' "$CLAUDE_RESUME" CLAUDE_RESUME
  assert_eq '--conversation' "$AGY_RESUME" AGY_RESUME
  assert_eq '--fork-session' "$CLAUDE_FORK" CLAUDE_FORK
  assert_eq '' "$AGY_FORK" AGY_FORK
  assert_eq 'claude -p' "$CRITIC" CRITIC
  assert_eq '' "${CLAUDE_ARGS:-}" 'CLAUDE_ARGS unset'
  local v w
  for v in CLAUDE_START AGY_START CLAUDE_LIGHT AGY_LIGHT CLAUDE_RESUME AGY_RESUME CLAUDE_FORK AGY_FORK; do
    for w in ${!v}; do
      case $w in "{"*) jq -e . >/dev/null <<<"$w" || { echo "$v: word '$w' is not valid JSON (inner space?)" >&2; return 1; } ;; esac
    done
  done
}

t_agent_args_roles() {
  tmp_config
  ho_load_config
  AGENT_TAB=agy AGENT_ORCH=claude
  assert_eq agy "$(ho_agent_kind tab)" "kind tab"
  assert_eq claude "$(ho_agent_kind orch)" "kind orch"
  assert_exit 2 ho_agent_kind bogus
  AGENT_TAB=gpt
  assert_exit 2 ho_agent_kind tab
  unset AGENT_WATCH
  assert_eq claude "$(ho_agent_kind watch)" "missing AGENT_WATCH is claude"
  AGENT_WATCH=
  assert_eq claude "$(ho_agent_kind watch)" "empty AGENT_WATCH is claude"
  assert_eq "$(printf '%s\n' --permission-mode auto --settings '{"idleCompaction":false}')" "$(ho_agent_args claude tab)" "claude tab"
  assert_eq "$(printf '%s\n' --permission-mode auto --settings '{"idleCompaction":false}' --model sonnet --settings '{"idleCompaction":false,"autoCompactEnabled":true,"autoCompactWindow":200000}')" "$(ho_agent_args claude watch)" "claude watch"
  AGY_LIGHT='--model m'
  assert_eq "$(printf '%s\n' --mode auto --model m)" "$(ho_agent_args agy desk)" "agy desk"
}

t_agent_args_no_glob() {   # a config word with * stays a word, whatever files the cwd holds
  tmp_config "CLAUDE_START='--allowedTools Bash(git:*)'"
  ho_load_config
  local d; d=$(mktemp -d "$HO_TMP/glob.XXXXXX"); : > "$d/Bash(git:status)"
  assert_eq "$(printf '%s\n' --allowedTools 'Bash(git:*)')" "$(cd "$d" && ho_agent_args claude tab)" "glob word kept"
}

t_entry() {
  assert_eq "/herdr-orchestrate desk" "$(ho_entry claude desk)" "claude entry"
  assert_eq "Read /s/SKILL.md and follow it. Arguments: /n/briefs/a.md" "$(HO_SKILL=/s ho_entry agy "/n/briefs/a.md")" "agy entry"
}

t_config_override() {
  tmp_config NOTES_ROOT=/x
  ho_load_config
  assert_eq /x "$NOTES_ROOT"
  assert_eq "$HO_CONFIG" "$(printenv HO_CONFIG)" "HO_CONFIG exported"
}

t_ms() {
  assert_eq 600000 "$(ho_ms 10m)"
  assert_eq 2000 "$(ho_ms 2s)"
  assert_eq 3600000 "$(ho_ms 1h)"
  assert_eq 5000 "$(ho_ms 5)"
  assert_exit 2 ho_ms 1d
}

t_valid_name() {
  assert_exit 0 ho_valid_name sc-voice-pods
  assert_exit 0 ho_valid_name a
  assert_exit 1 ho_valid_name Sc-x
  assert_exit 1 ho_valid_name 1ab
  assert_exit 1 ho_valid_name "a$(printf 'b%.0s' $(seq 1 32))"
  assert_exit 1 ho_valid_name "a b"
}

t_root_via_symlink() {
  local d; d=$(mktemp -d "$HO_TMP/sym.XXXXXX")
  ln -s "$HO_REPO/skill" "$d/skill"
  assert_eq "$HO_REPO" "$(bash -c '. "$1" && ho_root' _ "$d/skill/scripts/lib.sh")"
}

_seq_of() { herdr agent get "$1" | jq -r '.result.agent.completion_seq // 0'; }
_seq_gt() { [ "$(_seq_of "$1")" -gt "$2" ]; }

t_fake_agent_smoke() {
  local p; p=$(fake_agent ho-f auto)
  assert_eq idle "$(herdr agent get ho-f | jq -r .result.agent.agent_status)"
  local c0; c0=$(_seq_of ho-f)
  herdr agent prompt ho-f hello >/dev/null
  eventually 5 grep -qx hello "$(inbox_of "$p")"
  eventually 5 _seq_gt ho-f "$c0"
  assert_exit 0 herdr agent wait ho-f --until idle --until done --timeout 2000
}

t_token_sources_merge() {
  local p; p=$(fake_agent ho-t deaf)
  ho_set_tokens "$p" orch owns=a
  ho_set_tokens "$p" card phase=code doing=x
  ho_set_tokens "$p" card phase=pr
  assert_eq a "$(ho_token ho-t owns)"
  assert_eq pr "$(ho_token ho-t phase)"
  assert_eq x "$(ho_token ho-t doing)"
}

t_me() {
  local p; p=$(fake_agent ho-f deaf)
  assert_eq ho-f "$(HERDR_PANE_ID=$p ho_me)"
}

t_deliver_ok() {
  local p rc=0; p=$(fake_agent ho-d auto)
  ho_deliver ho-d "hello there" || rc=$?
  assert_eq 0 "$rc"
  assert_eq "hello there" "$(head -n1 "$(inbox_of "$p")")"
}

t_deliver_fast_turn() {
  local p rc=0; p=$(FAKE_TURN=0 fake_agent ho-q auto)
  ho_deliver ho-q "quick one" || rc=$?
  assert_eq 0 "$rc"
}

t_deliver_undelivered() {
  local p rc=0 f; p=$(fake_agent ho-u deaf); f=$(inbox_of "$p")
  ho_deliver ho-u "nobody home" || rc=$?
  assert_eq 1 "$rc"
  assert_eq 2 "$(wc -l < "$f" | tr -d ' ')" "inbox lines"
  assert_eq "nobody home" "$(sed -n 1p "$f")"
  assert_eq "" "$(sed -n 2p "$f")" "the single enter"
}

t_deliver_hidden_text_no_enter() {   # a short text that never shows on screen gets no blind Enter
  local p rc=0 f; p=$(fake_agent ho-m mute); f=$(inbox_of "$p")
  ho_deliver ho-m "nobody home" || rc=$?
  assert_eq 1 "$rc"
  sleep 1
  assert_eq 1 "$(wc -l < "$f" | tr -d ' ')" "inbox lines: the prompt's own line, no extra Enter"
}

t_in_view() {   # whitespace-free match of the text's last 40 non-space chars; short texts whole
  local long; long="read /Users/x/Desktop/repos/orch/demo/queue/demo-train/sent/1000-demo-orch.md"
  assert_exit 0 _ho_in_view "nobody home" "$(printf '  \xe2\x9d\xaf nobody home\n')"
  assert_exit 1 _ho_in_view "nobody home" "$(printf 'something else\n\xe2\x9d\xaf \n')"
  assert_exit 1 _ho_in_view "" "anything"
  assert_exit 0 _ho_in_view "$long" "$(printf '\xe2\x9d\xaf read /Users/x/Desktop/repos/orch/demo/queue/demo-tr\n  ain/sent/1000-demo-orch.md\n')"
  assert_exit 1 _ho_in_view "$long" "$(printf '\xe2\x9d\xaf read /Users/x/Desktop/repos/orch/demo/queue/\n')"
  assert_exit 0 _ho_in_view "$(printf 'line one\nlast line here')" "$(printf '  line one\n  last line\n  here\n')"
}

t_deliver_refused() {
  local p rc=0; p=$(fake_agent ho-r auto)
  fake_state "$p" blocked
  ho_deliver ho-r "no way" || rc=$?
  assert_eq 2 "$rc"
  assert_eq 0 "$(wc -c < "$(inbox_of "$p")" | tr -d ' ')" "inbox must stay empty"
}

t_me_token_empty_under_strict() {
  local out tab pane
  out=$(herdr tab create --workspace "$HO_WS" --label plain --no-focus)
  echo "$(jq -r .result.tab.tab_id <<<"$out")" >> "$HO_TMP/tabs"
  pane=$(jq -r .result.root_pane.pane_id <<<"$out")
  assert_eq "[][]" "$(bash -c 'set -euo pipefail; . "$1"
    a=$(HERDR_PANE_ID=$2 ho_me); b=$(ho_token w9:p9 phase); echo "[$a][$b]"' _ "$HO_REPO/skill/scripts/lib.sh" "$pane")"
}

t_fake_agent_notes() {
  local p; p=$(fake_agent ho-n auto /some/dir)
  assert_match '^w[0-9A-Fa-f]+:p[0-9A-Fa-f]+$' "$p"
  assert_eq /some/dir "$(ho_token "$p" notes)"
}
