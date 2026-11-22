# Tests for skill/scripts/spawn.sh and the orch launcher.
. "$HO_REPO/skill/scripts/lib.sh" || return 1
sandbox_start spawn
SPAWN=$HO_REPO/skill/scripts/spawn.sh
ORCH=$HO_REPO/skill/scripts/orch
SETTINGS='{"idleCompaction":false}'

_tabs() { herdr tab list | jq '.result.tabs | length'; }
_brief() {   # <notes dir> [first line] -> brief path
  mkdir -p "$1/briefs"
  printf '%s\nDo the thing.\n' "${2-owns: toy research}" > "$1/briefs/b.md"
  echo "$1/briefs/b.md"
}
_toy() {   # <root> : <root>/toy with a local bare origin on main
  local g="git -C $1/toy -c user.name=t -c user.email=t@t"
  mkdir -p "$1/toy"
  $g init -q -b main
  $g commit -q --allow-empty -m init
  git clone -q --bare "$1/toy" "$1/origin.git"
  $g remote add origin "$1/origin.git"
  $g fetch -q origin
  $g remote set-head origin main >/dev/null
}
_spawn() { HERDR_WORKSPACE_ID=$HO_WS "$SPAWN" "$@"; }

t_orch_launcher_args() {
  tmp_config
  local out; out=$(PATH=$HO_REPO/tests/bin-claude:$PATH "$ORCH")
  assert_eq "-n
orch
--settings
$SETTINGS
--permission-mode
auto
HO_SKILL=$HO_REPO/skill" "$out"
}

t_orch_launcher_named() {
  tmp_config
  local out; out=$(PATH=$HO_REPO/tests/bin-claude:$PATH "$ORCH" sc-orch | sed -n 2p)
  assert_eq sc-orch "$out"
}

t_orch_launcher_bad_name() {
  tmp_config
  assert_exit 2 env PATH="$HO_REPO/tests/bin-claude:$PATH" "$ORCH" Bad
}

t_orch_launcher_via_symlink() {
  tmp_config
  ln -s "$ORCH" "$HO_TMP/orch-link"
  local out; out=$(PATH=$HO_REPO/tests/bin-claude:$PATH "$HO_TMP/orch-link" | tail -1)
  assert_eq "HO_SKILL=$HO_REPO/skill" "$out"
}

t_spawn_validation() {
  tmp_config
  local n b nobrief before
  n=$(mktemp -d "$HO_TMP/notes.XXXXXX")
  b=$(_brief "$n")
  nobrief=$(_brief "$n/x" "no owns here")
  before=$(_tabs)
  assert_exit 2 _spawn Bad --brief "$b"
  assert_exit 2 _spawn ho-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --brief "$b"
  assert_exit 2 _spawn ho-m --brief "$n/briefs/missing.md"
  assert_exit 2 _spawn ho-m --brief "$nobrief"
  assert_exit 2 "$SPAWN" ho-m --brief "$b"
  assert_exit 2 _spawn ho-m -- --brief "$b"   # after `--` every word is claude's
  assert_eq "$before" "$(_tabs)" "tab count"
}

t_spawn_taken_name_no_side_effects() {
  tmp_config
  local r n b before err rc=0
  r=$(mktemp -d "$HO_TMP/root.XXXXXX"); _toy "$r"
  n=$r/notes; b=$(_brief "$n")
  fake_agent ho-x deaf >/dev/null
  before=$(_tabs)
  err=$(_spawn ho-x --brief "$b" --worktree "$r/toy" 2>&1) || rc=$?
  assert_eq 2 "$rc"
  assert_match 'name taken' "$err"
  assert_eq "$before" "$(_tabs)" "tab count"
  assert_no_file "$r/toy-x"
  assert_eq "" "$(git -C "$r/toy" branch --list x ho-x)"
}

t_spawn_rolls_back_on_start_failure() {
  tmp_config CLAUDE_ARGS=--no-such-flag
  local r n b before rc=0
  r=$(mktemp -d "$HO_TMP/root.XXXXXX"); _toy "$r"
  n=$r/notes; b=$(_brief "$n")
  before=$(_tabs)
  _spawn ho-rb --brief "$b" --worktree "$r/toy" >/dev/null 2>&1 || rc=$?
  assert_eq 1 "$rc"
  assert_eq "$before" "$(_tabs)" "tab count"
  assert_no_file "$r/toy-rb"
  assert_eq "" "$(git -C "$r/toy" branch --list rb)"
  assert_eq "" "$(git -C "$r/toy" worktree list | grep toy-rb || true)"
}

t_spawn_passes_claude_args() {   # `-- <args>` reach `agent start` after CLAUDE_ARGS, one argv element each
  tmp_config
  local n b bin real before rc=0
  n=$(mktemp -d "$HO_TMP/notes.XXXXXX"); b=$(_brief "$n")
  bin=$(mktemp -d "$HO_TMP/bin.XXXXXX"); real=$(command -v herdr)
  # herdr shim: records `agent start`'s argv and fails it like a claude that exits at once; the rest is the real herdr
  cat > "$bin/herdr" <<EOF
#!/usr/bin/env bash
if [ "\${1:-} \${2:-}" = "agent start" ]; then printf '%s\n' "\$@" > "$bin/argv"; echo '{"error":{"code":"timeout"}}'; exit 1; fi
exec "$real" "\$@"
EOF
  chmod +x "$bin/herdr"
  before=$(_tabs)
  PATH=$bin:$PATH HERDR_WORKSPACE_ID=$HO_WS "$SPAWN" ho-ca --brief "$b" -- --remote-control "ml desk" >/dev/null 2>&1 || rc=$?
  assert_eq 1 "$rc"
  assert_eq "$before" "$(_tabs)" "tab count"
  assert_eq "--settings
$SETTINGS
--permission-mode
auto
--remote-control
ml desk" "$(tail -n 6 "$bin/argv")"
}

_has_session() { [ "$(herdr agent get "$1" | jq -r '.result.agent.agent_session.value // empty')" = "$2" ]; }
_pane_cwd() { herdr pane get "$1" | jq -r .result.pane.cwd; }

tc_spawn_research_tab() {
  local root o out tab pane sid cwd f
  root=$(paid_root spawn)
  tmp_config 'CLAUDE_ARGS="--permission-mode auto --model haiku"'
  o=$(fake_agent ho-o deaf)
  _brief "$root/notes/sp" "owns: toy research" >/dev/null
  printf 'owns: toy research\nRun `echo "$HO_SKILL|$NOTES_ROOT|$WATCH_EVERY|$HO_NOTES" > %s/env.txt`, then reply OK and stop.\n' "$root" > "$root/notes/sp/briefs/b.md"
  out=$(HERDR_PANE_ID=$o _spawn ho-r --brief "$root/notes/sp/briefs/b.md")
  echo "$out" >&2
  read -r f tab pane sid cwd <<<"$out"
  echo "$tab" >> "$HO_TMP/tabs"
  assert_eq 5 "$(wc -w <<<"$out" | tr -d ' ')" "fields"
  assert_eq ho-r "$f"
  assert_eq "$root/notes/sp" "$cwd"
  assert_eq r "$(herdr tab get "$tab" | jq -r .result.tab.label)"
  assert_eq "toy research" "$(ho_token "$pane" owns)"
  assert_eq "$root/notes/sp" "$(ho_token "$pane" notes)"
  assert_eq ho-o "$(ho_token "$pane" orch)"
  assert_eq "$sid" "$(ho_token "$pane" sid)"
  eventually 60 _has_session ho-r "$sid"
  eventually 30 test -e "$root/env.txt"
  ls "$HOME"/.claude/projects/*/"$sid".jsonl >/dev/null
  assert_eq "$HO_REPO/skill|$HOME/Desktop/repos/orch|10m|$root/notes/sp" "$(cat "$root/env.txt")"
}

tc_spawn_exit3_on_trust_dialog() {
  local d before rc=0 out tab
  d=$(mktemp -d /private/tmp/ho-trust.XXXXXX)
  tmp_config 'CLAUDE_ARGS="--permission-mode auto --model haiku"'
  _brief "$d" >/dev/null
  before=$(_tabs)
  out=$(_spawn ho-tr --brief "$d/briefs/b.md" 2>&1) || rc=$?
  tab=$(herdr agent get ho-tr 2>/dev/null | jq -r '.result.agent.tab_id // empty') || true
  [ -z "$tab" ] || echo "$tab" >> "$HO_TMP/tabs"
  rm -rf "$d"
  echo "$out" >&2
  assert_eq 3 "$rc"
  assert_eq "spawn.sh: ho-tr blocked at startup; inspect: herdr agent read ho-tr --source visible --lines 15" "$out"
  assert_eq $((before + 1)) "$(_tabs)" "tab count"
  assert_eq blocked "$(herdr agent get ho-tr | jq -r .result.agent.agent_status)"
}

tc_spawn_worktree_tab() {
  local root o out tab pane sid cwd f
  root=$(paid_root spawn)
  tmp_config 'CLAUDE_ARGS="--permission-mode auto --model haiku"'
  _toy "$root"
  o=$(fake_agent ho-o deaf)
  _brief "$root/notes/sp" "owns: toy worktree" >/dev/null
  out=$(HERDR_PANE_ID=$o _spawn ho-w --brief "$root/notes/sp/briefs/b.md" --worktree "$root/toy" --branch ho-w-br) || {
    herdr agent read ho-w --source visible --lines 15 >&2 || true   # trust dialog evidence
    return 1
  }
  echo "$out" >&2
  read -r f tab pane sid cwd <<<"$out"
  echo "$tab" >> "$HO_TMP/tabs"
  assert_eq "$root/toy-w" "$cwd"
  assert_eq ho-w-br "$(git -C "$root/toy-w" rev-parse --abbrev-ref HEAD)"
  assert_eq "$(git -C "$root/toy" rev-parse origin/main)" "$(git -C "$root/toy-w" rev-parse HEAD)"
  assert_eq "$root/toy-w" "$(_pane_cwd "$pane")"
  eventually 60 _has_session ho-w "$sid"
}
