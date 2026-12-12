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
--permission-mode
auto
--settings
$SETTINGS
HO_SKILL=$HO_REPO/skill" "$out"
}

t_orch_launcher_agy() {
  tmp_config AGENT_ORCH=agy
  local out; out=$(PATH=$HO_REPO/tests/bin-agy:$PATH "$ORCH")
  assert_eq "--mode
auto
-i
Read $HO_REPO/skill/SKILL.md and follow it. Arguments: 
HO_SKILL=$HO_REPO/skill" "$out"
}

t_critic_runs_config_command() {
  local f=$HO_TMP/p.txt out
  printf 'a "quoted" $(x) line\n' > "$f"
  tmp_config "CRITIC='$HO_REPO/tests/bin-agy/agy -p'"
  out=$("$HO_REPO/skill/scripts/critic.sh" "$f")
  assert_eq '-p
a "quoted" $(x) line
HO_SKILL='"$HO_REPO/skill" "$out"
}

t_critic_usage() {
  local c=$HO_REPO/skill/scripts/critic.sh
  tmp_config
  assert_exit 2 "$c"
  assert_exit 2 "$c" "$HO_TMP/nope.txt"
  : > "$HO_TMP/e.txt"
  tmp_config CRITIC=
  assert_exit 2 env PATH="$HO_REPO/tests/bin-claude:$PATH" "$c" "$HO_TMP/e.txt"   # a slip hits the stub, never a paid claude -p
}

t_critic_unsets_herdr_env() {   # the critic must not report its session onto the worker's pane
  local f=$HO_TMP/p2.txt out s=$HO_TMP/stub.sh
  printf 'x\n' > "$f"
  printf '#!/usr/bin/env bash\necho "HERDR_PANE_ID=${HERDR_PANE_ID-}"\n' > "$s"; chmod +x "$s"
  tmp_config "CRITIC='$s'"
  out=$(HERDR_PANE_ID=w1:p1 HERDR_ENV=1 "$HO_REPO/skill/scripts/critic.sh" "$f")
  assert_eq "HERDR_PANE_ID=" "$out"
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
  tmp_config CLAUDE_START=--no-such-flag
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

_shim() {   # -> bin dir whose herdr records `agent start` argv in $bin/argv and fails it; the rest is the real herdr
  local bin real
  bin=$(mktemp -d "$HO_TMP/bin.XXXXXX"); real=$(command -v herdr)
  cat > "$bin/herdr" <<EOF
#!/usr/bin/env bash
if [ "\${1:-} \${2:-}" = "agent start" ]; then printf '%s\n' "\$@" > "$bin/argv"; echo '{"error":{"code":"timeout"}}'; exit 1; fi
exec "$real" "\$@"
EOF
  chmod +x "$bin/herdr"
  echo "$bin"
}
_argv() {   # <name> <extra spawn args...>: spawn against the shim, print the recorded argv
  local n b bin rc=0
  n=$(mktemp -d "$HO_TMP/notes.XXXXXX"); b=$(_brief "$n"); bin=$(_shim)
  PATH=$bin:$PATH HERDR_WORKSPACE_ID=$HO_WS "$SPAWN" "$1" --brief "$b" "${@:2}" >/dev/null 2>&1 || rc=$?
  [ "$rc" = 1 ] || { echo "spawn exit $rc" >&2; return 1; }
  cat "$bin/argv"
}
_after_dashes() { sed -n '/^--$/,$p' | tail -n +2; }

t_spawn_agent_argv() {
  tmp_config
  local before out n b err rc=0
  before=$(_tabs)
  out=$(_argv ho-a1 --role watch)
  assert_eq "$before" "$(_tabs)" "tab count"
  assert_eq "--kind
claude" "$(grep -x -A1 -e --kind <<<"$out")"
  assert_eq "--permission-mode
auto
--settings
$SETTINGS
--model
sonnet
--settings
{\"idleCompaction\":false,\"autoCompactEnabled\":true,\"autoCompactWindow\":200000}" "$(_after_dashes <<<"$out")"
  out=$(_argv ho-a2 --agent agy --remote "ml desk")
  assert_eq "--kind
agy" "$(grep -x -A1 -e --kind <<<"$out")"
  assert_eq "--mode
auto
--remote-control" "$(_after_dashes <<<"$out")"
  out=$(_argv ho-a3 --remote "ml desk")
  assert_eq "--remote-control
ml desk" "$(tail -n 2 <<<"$out")"
  out=$(_argv ho-a4 --resume abc --fork)
  assert_eq "--resume
abc
--fork-session" "$(tail -n 3 <<<"$out")"
  out=$(_argv ho-a5 --resume abc)
  assert_eq "--resume
abc" "$(tail -n 2 <<<"$out")"
  n=$(mktemp -d "$HO_TMP/notes.XXXXXX"); b=$(_brief "$n")
  err=$(_spawn ho-a6 --brief "$b" --agent agy --resume abc --fork 2>&1) || rc=$?
  assert_eq 2 "$rc"
  assert_match "agy can't fork" "$err"
  assert_eq "$before" "$(_tabs)" "tab count"
}

t_spawn_empty_launch_words() {   # AGY_START= leaves no words: spawn still starts the agent
  tmp_config AGY_START=
  local out
  out=$(_argv ho-e1 --agent agy)
  assert_eq "--kind
agy" "$(grep -x -A1 -e --kind <<<"$out")"
  assert_eq "" "$(_after_dashes <<<"$out")" "no words after --"
}

t_spawn_glob_word_kept() {
  tmp_config "CLAUDE_START='--allowedTools Bash(git:*)'" "CLAUDE_RESUME='--resume'"
  local d out
  d=$(mktemp -d "$HO_TMP/glob.XXXXXX"); : > "$d/Bash(git:status)"
  out=$(cd "$d" && _argv ho-g1)
  assert_eq "--allowedTools
Bash(git:*)" "$(_after_dashes <<<"$out")"
}

t_spawn_bad_agent_and_role() {
  tmp_config
  local n b before
  n=$(mktemp -d "$HO_TMP/notes.XXXXXX"); b=$(_brief "$n"); before=$(_tabs)
  assert_exit 2 _spawn ho-b1 --brief "$b" --agent gemini
  assert_exit 2 _spawn ho-b2 --brief "$b" --role boss
  assert_eq "$before" "$(_tabs)" "tab count"
}

t_spawn_legacy_args() {
  tmp_config
  local before out
  before=$(_tabs)
  out=$(_argv ho-lg --first "/loop 10m follow x" -- --model sonnet --settings '{"a":1}')
  assert_eq "$before" "$(_tabs)" "tab count"
  assert_eq "--permission-mode
auto
--settings
$SETTINGS
--model
sonnet
--settings
{\"a\":1}" "$(_after_dashes <<<"$out")"
}

t_spawn_skill_and_first_exclusive() {
  tmp_config
  local n b before
  n=$(mktemp -d "$HO_TMP/notes.XXXXXX"); b=$(_brief "$n"); before=$(_tabs)
  assert_exit 2 _spawn ho-ex --brief "$b" --first hi --skill "desk"
  assert_eq "$before" "$(_tabs)" "tab count"
}

t_spawn_cwd_needs_resume() {
  tmp_config
  local n b before
  n=$(mktemp -d "$HO_TMP/notes.XXXXXX"); b=$(_brief "$n"); before=$(_tabs)
  assert_exit 2 _spawn ho-cw --brief "$b" --cwd /tmp
  assert_exit 2 _spawn ho-cw --brief "$b" --resume abc --cwd /no/such/dir
  assert_eq "$before" "$(_tabs)" "tab count"
}

_okshim() {   # [session value] -> bin dir whose herdr fakes the agent calls: `agent start` argv goes to argv, `agent prompt` text to prompts, `pane report-metadata` args to meta; `agent get` reports the session value, if given
  local bin real
  bin=$(mktemp -d "$HO_TMP/bin.XXXXXX"); real=$(command -v herdr)
  cat > "$bin/herdr" <<EOF
#!/usr/bin/env bash
case "\${1:-} \${2:-}" in
  "agent start") printf '%s\n' "\$@" > "$bin/argv"; echo '{"result":{"type":"agent_started"}}'; touch "$bin/started" ;;
  "agent prompt") printf '%s\n' "\$4" >> "$bin/prompts"; echo '{"result":{}}' ;;
  "agent get") [ -e "$bin/started" ] || exit 1; echo '{"result":{"agent":{"agent_status":"working","completion_seq":0,"agent_session":{"value":"${1:-}"}}}}' ;;
  "pane report-metadata") printf '%s\n' "\$@" >> "$bin/meta"; exec "$real" "\$@" ;;
  *) exec "$real" "\$@" ;;
esac
EOF
  chmod +x "$bin/herdr"
  echo "$bin"
}
_okspawn() {   # <bin> <name> <spawn args...>: run spawn against the shim, register its tab for cleanup, print its output
  local n b out
  n=$(mktemp -d "$HO_TMP/notes.XXXXXX"); b=$(_brief "$n")
  out=$(PATH=$1:$PATH HO_SID_WAIT=1 HERDR_WORKSPACE_ID=$HO_WS "$SPAWN" "$2" --brief "$b" "${@:3}")
  awk '{print $2}' <<<"$out" >> "$HO_TMP/tabs"
  echo "$out"
}

t_spawn_sid_dash_when_unknown() {   # agent start works but herdr never reports a session id: field 4 is `-`
  tmp_config
  local out
  out=$(_okspawn "$(_okshim)" ho-sd --first hi)
  assert_eq - "$(awk '{print $4}' <<<"$out")"
}

t_spawn_sid_found() {   # herdr reports the session: field 4 and the sid token carry it
  tmp_config
  local bin out
  bin=$(_okshim sess-123)
  out=$(_okspawn "$bin" ho-sf --first hi)
  assert_eq sess-123 "$(awk '{print $4}' <<<"$out")"
  assert_eq 1 "$(grep -cx -e 'sid=sess-123' "$bin/meta")" "sid token reported"
}

t_spawn_first_prompt_choice() {
  tmp_config
  local bin
  bin=$(_okshim); _okspawn "$bin" ho-p1 --skill desk >/dev/null
  assert_eq "/herdr-orchestrate desk" "$(cat "$bin/prompts")" "--skill sends the entry"
  bin=$(_okshim); _okspawn "$bin" ho-p2 --resume abc >/dev/null
  assert_no_file "$bin/prompts"
  bin=$(_okshim); _okspawn "$bin" ho-p3 --resume abc --first "go on" >/dev/null
  assert_eq "go on" "$(cat "$bin/prompts")" "--first with --resume"
  bin=$(_okshim); _okspawn "$bin" ho-p4 >/dev/null
  assert_match '^Read .*b\.md and .*worker\.md, then follow them\.$' "$(cat "$bin/prompts")"
}

t_spawn_role_orch_uses_agent_orch() {
  tmp_config AGENT_ORCH=agy
  local out
  out=$(_argv ho-ro --role orch)
  assert_eq "--kind
agy" "$(grep -x -A1 -e --kind <<<"$out")"
  assert_eq "--mode
auto" "$(_after_dashes <<<"$out")"
}

t_spawn_spaced_word_after_dashes_kept() {
  tmp_config
  local out
  out=$(_argv ho-sp -- --remote-control "ml desk")
  assert_eq "--remote-control
ml desk" "$(tail -n 2 <<<"$out")"
}

_has_session() { [ "$(herdr agent get "$1" | jq -r '.result.agent.agent_session.value // empty')" = "$2" ]; }
_pane_cwd() { herdr pane get "$1" | jq -r .result.pane.cwd; }

tc_spawn_research_tab() {
  local root o out tab pane sid cwd f
  root=$(paid_root spawn)
  tmp_config 'CLAUDE_START="--permission-mode auto --model haiku"'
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
  _has_session ho-r "$sid"
  eventually 30 test -e "$root/env.txt"
  assert_eq "$HO_REPO/skill|$HOME/Desktop/repos/orch|10m|$root/notes/sp" "$(cat "$root/env.txt")"
}

tc_spawn_exit3_on_trust_dialog() {
  local d before rc=0 out tab
  d=$(mktemp -d /private/tmp/ho-trust.XXXXXX)
  tmp_config 'CLAUDE_START="--permission-mode auto --model haiku"'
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
  tmp_config 'CLAUDE_START="--permission-mode auto --model haiku"'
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
  _has_session ho-w "$sid"
}
