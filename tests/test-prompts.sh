# Checks on the tab prompts in skill/*.md: line budgets, the phrases the method depends on, and paths.
SK=$HO_REPO/skill

_budget() {   # <file> <max lines>
  local n
  [ -f "$SK/$1" ] || { echo "missing skill/$1" >&2; exit 1; }
  n=$(( $(wc -l < "$SK/$1") ))
  [ "$n" -le "$2" ] || { echo "skill/$1 has $n lines, budget $2" >&2; exit 1; }
}

_phrases() {   # <file> <grep flag> ; phrases on stdin, one per line
  local p
  [ -f "$SK/$1" ] || { echo "missing skill/$1" >&2; exit 1; }
  while IFS= read -r p; do
    grep -q"$2" -- "$p" "$SK/$1" || { echo "skill/$1 lacks: $p" >&2; exit 1; }
  done
}

_full_script_paths() {   # <file>: every skill script it names is called as $HO_SKILL/scripts/<x> (none is on PATH)
  local re='(send|board|spawn|orch-wait|statusline)\.sh' all full
  all=$(( $(grep -oE "$re" "$SK/$1" | wc -l) ))
  full=$(( $(grep -oE "\\\$HO_SKILL/scripts/$re" "$SK/$1" | wc -l) ))
  [ "$all" = "$full" ] || { echo "skill/$1 names a script without \$HO_SKILL/scripts/ ($full of $all)" >&2; exit 1; }
}

t_prompt_budgets() {
  _budget worker.md 25
  _budget critic.md 15
  _budget watch.md 25
}

t_worker_phrases() {
  _phrases worker.md F <<'EOF'
[from orch]
report-metadata $HERDR_PANE_ID --source card
herdr pane report-metadata $HERDR_PANE_ID --source card --token phase=code --token doing="JWT tests" --token ask=
phase=pr
ask=
wrong guess would surprise them later or be costly to undo
$HO_SKILL/critic.md
/code-review high
--fix
Review: N found, X fixed, Y skipped
$HO_SKILL/scripts/board.sh
$HO_SKILL/scripts/send.sh
waiting on
SendMessage
URGENT from
DONE|NEEDS-USER|BLOCKED
reports/
subagent
never `--fix`
set `phase=pr` and keep it until the merge
EOF
  _full_script_paths worker.md
}

_critic_lines() {   # design §5.9, verbatim
  cat <<'EOF'
You are a thinking partner. You challenge; the tab decides.
Goal (user's words): <...>. Plan: <...>. Contract, if any: <file>.
Challenge the plan's key decisions: a simpler path, a wrong assumption, a missed risk.
At most 3 points, worst first. Each: what fails, for whom, how likely, cost of
ignoring it, cost of changing course. "Nothing important" is a good answer.
Also name up to 2 things to cut (steps or guards nobody asked for).
A new guard needs a named, likely, costly failure; "could happen" is not enough.
One pass, no second round.
EOF
}

t_critic_verbatim() {   # a title line, then exactly the 8 design lines
  _phrases critic.md xF <<EOF
$(_critic_lines)
EOF
  case $(head -n 1 "$SK/critic.md") in "# "?*) ;; *) echo "skill/critic.md line 1 is not a title" >&2; exit 1 ;; esac
  [ "$(tail -n +2 "$SK/critic.md")" = "$(_critic_lines)" ] ||
    { echo "skill/critic.md is not exactly a title plus the 8 design lines" >&2; exit 1; }
}

t_watch_phrases() {
  _phrases watch.md F <<'EOF'
$HO_SKILL/scripts/board.sh --here
send-keys
blind Enter
isApiErrorMessage
"continue"
30
gh pr view
statusCheckRollup
CI failed:
$LEDGER_DIR
herdr tab close
worktree remove
send.sh --kick
notification show
decisions.log
herdr tab rename
one line per tab
owns
--source orch
$HO_NOTES/briefs/
agent_session
sid
30+ minutes
`sid` = `agent_session.value`
tabs without `owns`
once per occurrence
`"continue"` goes out every tick
mkdir -p "$LEDGER_DIR"
EOF
  _phrases watch.md E <<'EOF'
plan.*code.*review.*pr.*wait.*ask.*stuck.*done
EOF
  _full_script_paths watch.md
}

t_prompt_paths_exist() {   # every $HO_SKILL/<path> and ${CLAUDE_SKILL_DIR}/<path> names a real skill/<path>
  local f p n=0
  for f in "$SK"/*.md; do
    [ -f "$f" ] || { echo "no skill/*.md" >&2; exit 1; }
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      p=${p#*/}
      while :; do case $p in *[.,\)]) p=${p%?} ;; *) break ;; esac; done
      [ -e "$SK/$p" ] || { echo "${f##*/} names missing skill/$p" >&2; exit 1; }
      n=$((n + 1))
    done <<EOF
$(grep -oE '(\$HO_SKILL|\$\{CLAUDE_SKILL_DIR\})/[A-Za-z0-9_./-]+' "$f")
EOF
  done
  [ "$n" -gt 0 ] || { echo "no \$HO_SKILL or \${CLAUDE_SKILL_DIR} paths found" >&2; exit 1; }
}
