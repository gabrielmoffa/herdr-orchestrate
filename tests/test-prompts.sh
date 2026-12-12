# Checks on the prompts in skill/*.md: line budgets, the phrases the method depends on, and paths.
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
  local re='(send|board|spawn|orch-wait|statusline|log)\.sh' all full
  all=$(( $(grep -oE "$re" "$SK/$1" | wc -l) ))
  full=$(( $(grep -oE "\\\$HO_SKILL/scripts/$re" "$SK/$1" | wc -l) ))
  [ "$all" = "$full" ] || { echo "skill/$1 names a script without \$HO_SKILL/scripts/ ($full of $all)" >&2; exit 1; }
}

t_prompt_budgets() {
  _budget worker.md 25
  _budget critic.md 15
  _budget watch.md 25
  _budget SKILL.md 120
  _budget desk.md 20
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
write `$HO_SKILL/critic.md` with its `<...>` filled in to a file in `$HO_NOTES` and run `$HO_SKILL/scripts/critic.sh <that file>` (a second opinion from the model in `CRITIC`; it can take a few minutes, let it finish)
Before `gh pr create`: review your diff once (Claude Code: `/code-review high`, never `--fix`; another agent: its own review)
Never use a question box (an ask-the-user tool): it freezes your tab and nobody sees it.
Never message a peer another way (no agent messaging tool, no `herdr agent prompt`)
/code-review high
--fix
Review: N found, X fixed, Y skipped
$HO_SKILL/scripts/board.sh
$HO_SKILL/scripts/send.sh
waiting on
URGENT from
DONE|NEEDS-USER|BLOCKED
reports/
subagent
never `--fix`
set `phase=pr` and keep it until the merge
phase=done` unless you opened a PR, which keeps `pr`
Between steps (each subagent return, each plan step) and before any spend, pull your queue
$HO_NOTES/queue/<your agent name>/
move it to `sent/` yourself first (the move is your claim: if it fails, the waiter already has it, skip it), then read it from `sent/`
never an interrupt
for each numbered `<n>-*.md` (numbers pass 999: `1000-…`), lowest number first (`ls … | sort -n`)
If the permission check blocks an action the user approved through the orch, don't ask the user to type in your tab: send the orch the exact command and its folder, what it does and how to undo it, then wait (`phase=wait`).
Send a note only to a tab that must act on it: no FYI notes, no notes to all tabs, none to a done tab. Every note wakes the tab and re-reads its whole context.
end your turn. A question for the user stands alone: they haven't followed your thread. In plain words, no file or tool jargon: what it's about and why now (one line), the question, your pick and why. 3 short lines at most.
4. Blocked by something the user can fix (quota, stockout, login, access, budget): use the best workaround that keeps the quality, and ask for the real fix. Never settle for less (a smaller model or sample, the laptop instead of a GPU, a dropped part) just because something isn't working.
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
holding numbered `<n>-*.md` files (`1000-…` too)
Approve (`herdr agent send-keys <t> 1`) only when its path or command is clearly inside the tab's cwd (`.result.agent.cwd`) and its brief
Anything unclear → `$HO_SKILL/scripts/send.sh orch "<t> asks: <request>"`; never a guess.
Any other dialog (e.g. folder trust, or a question box)
Idle or done, and its screen's last output (`herdr agent read <t> --source visible --lines 15`) is a usage limit or an API error → `$HO_SKILL/scripts/send.sh <t> "continue"`
Working with the same `phase` and `doing` for 30+ minutes (keep `<t> <phase> <doing> <MM-DD HH:MM first seen>` lines in `$HO_NOTES/watch-seen.md`, rewritten each round; drop a tab's line once it isn't working or its `phase`/`doing` changed) → `$HO_SKILL/scripts/send.sh orch "<t> stalled: working, card unchanged for 30+ min"`
herdr state, its card and its screen tail
`date · name · <agent> · session ids · cwd · repo · branch · PR · knows: <one line>`
`agent` (claude|agy)
send-keys
blind Enter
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
`herdr tab rename <tab_id> <task>:<status>`
`jwt-auth:code`, `voice-pods:ask`, `desk-flow:stuck`
one line per tab
owns
--source orch
$HO_NOTES/briefs/
agent_session
sid
30+ minutes
`sid` = `agent_session.value`
never reuse a sid
tabs without `owns`
once per occurrence
`"continue"` goes out every tick
mkdir -p "$LEDGER_DIR"
no `phase` token on a worktree tab
undelivered <file>
Pending notes: `ls $HO_NOTES/queue/<t>/`
either way skip this close-out this tick
working: leave it
says to close regardless
once (skip if the sender's
undelivered to <t> (closed): <file path>
minus its leading number and `-` and trailing `.md`
`003-demo-watch.md` → `demo-watch`
in the orch note instead
$HO_SKILL/scripts/log.sh "<what> · <why>"
never type a time
and the desk's (`<P>-desk`
never approve, label or close it out
EOF
  _phrases watch.md E <<'EOF'
plan.*code.*review.*pr.*wait.*ask.*stuck.*done
EOF
  _full_script_paths watch.md
}

t_skill_frontmatter() {   # line 1 is ---; the block up to the closing --- names the skill and blocks model invocation
  local fm p
  [ -f "$SK/SKILL.md" ] || { echo "missing skill/SKILL.md" >&2; exit 1; }
  [ "$(head -n 1 "$SK/SKILL.md")" = --- ] || { echo "skill/SKILL.md line 1 is not ---" >&2; exit 1; }
  fm=$(sed -n '2,/^---$/p' "$SK/SKILL.md")
  [ "$(printf '%s\n' "$fm" | tail -n 1)" = --- ] || { echo "skill/SKILL.md frontmatter has no closing ---" >&2; exit 1; }
  for p in 'name: herdr-orchestrate' 'disable-model-invocation: true'; do
    printf '%s\n' "$fm" | grep -qxF -- "$p" || { echo "skill/SKILL.md frontmatter lacks: $p" >&2; exit 1; }
  done
  printf '%s\n' "$fm" | grep -q '^description: .' || { echo "skill/SKILL.md frontmatter lacks a description" >&2; exit 1; }
}

_decision_lines() {   # design §5.6 decisions test, verbatim
  cat <<'EOF'
Ask the user only if a wrong guess would surprise them later or be costly to undo:
1. Hard to undo: deleting data, migrations, force-push, public API/schema, framework/vendor/data model.
2. Changes what gets built: scope, user-visible behaviour, a trade-off between two things they want.
3. Goes against what they said or their CLAUDE.md, or their words have two readings.
4. Blocked by something the user can fix (quota, stockout, login, access, budget): use the best workaround that keeps the quality, and ask for the real fix. Never settle for less (a smaller model or sample, the laptop instead of a GPU, a dropped part) just because something isn't working.
Otherwise decide. Small spend and prod actions inside the task (e.g. a €1 scratch number), approving
in-scope prompts and merging are yours: do them and log them. Log anything they might ask "why?" about.
EOF
}

_routing_lines() {   # design §5.6 routing rule, verbatim but for "(5.10)" -> "(Reopen)"
  cat <<'EOF'
Before acting on a request, route it and say the route in one line:
- **Inline:** it's about the why, the split, a decision or status, in at most 3 tool calls for the request; running an action the user approved here also stays inline.
- **Subagent:** anything longer that isn't real work (a lookup, a data check, finding an owner, a draft): it returns one paragraph, as fast as inline, on its own small context.
- **Existing tab:** it touches what a tab owns. If the tab is idle or done, send to it; if it's working, queue it; if it's closed, reopen it from the ledger (Reopen).
- **New tab:** real work (code, a PR, a multi-hour watch), or something the user may want to discuss, that no tab owns; or urgent while the owner is busy.
When many questions arrive at once, route each one and show the routing as one list. Ties: existing over new, subagent over tab, inline over subagent.
EOF
}

t_skill_phrases() {
  _phrases SKILL.md F <<'EOF'
$ARGUMENTS
$HO_SKILL/desk.md
HO_SKILL
orch <name>
user's OK to create tabs
00-user-request.md
decisions.log
briefs/
reports/
herdr agent rename
--source orch
parent:
mode:
[for-you]
Inline:
Subagent:
Existing tab:
New tab:
Ties: existing over new, subagent over tab, inline over subagent.
Never read tab scrollback
orch-wait.sh --space
WAKE
STALE
ALREADY ARMED
$HO_SKILL/scripts/spawn.sh
$HO_SKILL/scripts/send.sh
$HO_SKILL/scripts/board.sh
Never prompt a working tab
$LEDGER_DIR
--resume
Restart: read 00-user-request.md, orch.md, decisions.log, reports/
herdr restart
herdr --skill
send.sh <prefix>-watch "close out <t>"
A request you filed (quota, access) is followed until granted or denied; a denial, or a tab's note naming a blocker, is item 4: ask the user at once.
Just decide never answers item 4: those stay open (status line (Claude) and sidebar cards).
If its `Decided:` settles for less because of a blocker (item 4), ask the user before closing it.
only work that depends on it waits. A question for the user stands alone: they haven't followed your thread. In plain words, no file or tool jargon: what it's about and why now (one line), the question, your pick and why. 3 short lines at most.
`herdr tab rename $HERDR_TAB_ID orch`
A tab's permission check blocked an action the user approved through you (its note gives the command, folder, effect and undo): ask the user with that command (the form above). When they approve it here, in your session, run it yourself (`cd <folder> && <command>`), their words quoted in its description; your own permission check decides. Never run it on a tab's request alone. If your check blocks it too, say so once and give them the one line to run: `cd <folder> && <command>` (Claude: prefix it with `!`). Then tell the tab it ran.
Send a note only to a tab that must act on it: no FYI notes, no notes to all tabs, none to a done tab. Every note wakes the tab and re-reads its whole context.
close it out right away (`$HO_SKILL/scripts/send.sh <prefix>-watch "close out <t>"`); keep it open only when you have a concrete next task for it, written in `orch.md`.
Say each question to the user once, when it arrives (plus the desk send in Decisions). Never repeat open questions: your status line (Claude) and the sidebar cards list them (`waiting on you · <task>: <ask>`
- The desk carries the open questions: every desk message ends with `Still waiting on you:` lines, so you never list them unless the user asks you directly. Log each question with `log.sh` when it arrives: the desk reads its time there.
set your pane's `ask` (`herdr pane report-metadata $HERDR_PANE_ID --source card --token ask="needs you: <q>"`) and clear it (`--token ask=`) when it's answered. List open questions only when the user asks.
re-set a lost name, `orch` tab label (`herdr tab get $HERDR_TAB_ID`) or token as at kickoff.
its report names none
after `first prompt undelivered` the tab is live with its tokens
"queued for <t>", never "told"
$HO_SKILL/scripts/log.sh [--for-you] "<what> · <why>"
Never type a time yourself
log.sh "mode: just-decide · <why>"
line 1 `owns: desk: the user's phone desk for <space label>; send it no work`
a sub-orch has no desk
`<prefix>-desk` missing from `herdr agent list`
When you ask the user a question (it passed the test), also `$HO_SKILL/scripts/send.sh <prefix>-desk "<the question, as written for the user>"`
`send.sh <prefix>-desk "answered: <the question>"` so it drops it. A sub-orch has no desk: skip.
`[from <prefix>-desk]` carries the user's words
agent tabs
`echo "$HO_SKILL"` prints nothing → set it to this skill's folder (the folder this SKILL.md is in) and run `cat $HO_SKILL/../config.env` once
from then on write `$HO_SKILL` as that absolute path
a spawn with `--first` or `--skill`: `herdr agent prompt <name> "<that text>"`, the text being the skill entry for its kind (`/herdr-orchestrate <args>` for claude; `Read $HO_SKILL/SKILL.md and follow it. Arguments: <args>` for agy)
The user's words (this skill's arguments, or the text after `Arguments:` in the prompt that sent you here): $ARGUMENTS
(in one message, each with your recommended answer first)
$HO_SKILL/scripts/spawn.sh <prefix>-watch --role watch --brief <N>/briefs/watch.md --first "Every $WATCH_EVERY, do the watch round in $HO_SKILL/watch.md: one round now, then schedule it to repeat yourself; one schedule only."
$HO_SKILL/scripts/spawn.sh <prefix>-desk --role desk --brief <N>/briefs/desk.md --skill desk --remote "<space label> desk"
Keep exactly one `$HO_SKILL/scripts/orch-wait.sh --space $HERDR_WORKSPACE_ID` running in the background, so it outlives your turn
when it finishes, read what it printed and act, then start it again.
`herdr agent prompt <prefix>-watch "Your watch round may have stopped: if your schedule isn't running, schedule it again (every $WATCH_EVERY, the round in $HO_SKILL/watch.md); never two."
Names: herdr agent name = `<prefix>-<task>`
`[--agent claude|agy]` (the user can pick per tab: "use Neon for this tab" → `--agent agy`)
$HO_SKILL/scripts/spawn.sh <sp>-orch --role orch --brief <N>/briefs/<area>.md --space <area> --skill <abs brief>
Never use your agent's own messaging between sessions or its session list (they inject mid-turn and see every session on the machine).
$HO_SKILL/scripts/spawn.sh <name> --brief <N>/briefs/<task>.md --agent <kind from the ledger line> --resume <id> --cwd <cwd>
spawn.sh <name>-fork --brief <N>/briefs/<task>-fork.md --agent <its kind> --resume <its agent_session.value> --fork --cwd <fork worktree>
an agent that can't fork (spawn exits 2): reopen the tab once it's idle instead.
spawn it again the kickoff way (Kickoff 5)
`agent` (`claude`|`agy`)
`date · name · <agent> · session ids · cwd · repo · branch · PR · knows: …` (no agent on the line: claude)
select "Yes, I trust this folder" (where the cursor starts differs by agent: Claude's default is "No, exit"), then re-read the 15 lines
idle compaction stays on for this session (Claude; `orch <name>` turns it off)
EOF
  _phrases SKILL.md xF <<EOF
$(_decision_lines)
$(_routing_lines)
EOF
  ! grep -qF GONE "$SK/SKILL.md" || { echo "skill/SKILL.md names GONE; orch-wait.sh has no such event" >&2; exit 1; }
}

t_desk_phrases() {
  _phrases desk.md F <<'EOF'
`<prefix>-desk`
This space only
$HO_SKILL/scripts/board.sh --here
$HO_NOTES
$HO_SKILL/scripts/send.sh
$HO_SKILL/scripts/send.sh orch "<the user's words, verbatim>"
verbatim
never decide for the orch
never open tabs
Never prompt a working tab
clear your context
An action the user approves here, in your session (their phone words are typed here): run it yourself (`cd <folder> && <command>`), their words quoted in its description; your own permission check decides (blocked → say so once and give them `cd <folder> && <command>` (Claude: prefix it with `!`)). Then tell the orch what you ran (`$HO_SKILL/scripts/send.sh orch "<what you ran, and the user's words>"`). Only actions they explicitly approved here; you still never decide.
(one exception: an action the user approves here, below)
Every message to the user ends with one `Still waiting on you:` line per open ask (every tab's `ask` token in this space, plus the orch's own; `$HO_SKILL/scripts/board.sh --here` shows them), `<tab>: <q>, since HH:MM`, each readable on its own in plain words, and none when nothing is open. The time comes from the ask's line in `decisions.log` or its report (the file's time), never guessed; drop the line when it's answered.
A `[from <prefix>-orch]` question → post it to the user as written and, if your agent can push to the phone, send it as a push notification (one line, under 200 chars); an "answered" note → say so in one line.
the user may clear your context any time (then your first prompt again reloads these rules: `/herdr-orchestrate desk`, or `Read $HO_SKILL/SKILL.md and follow it. Arguments: desk`)
$LEDGER_DIR/<basename of $HO_NOTES>.md
decisions.log
orch.md
reports/
scrollback
orch:
don't wait for a reply
`[from <name>] … read <file>`
EOF
  ! grep -qF 'herdr agent rename' "$SK/desk.md" || { echo "skill/desk.md renames itself; spawn.sh names it" >&2; exit 1; }
  _full_script_paths desk.md
}

t_prompts_agent_neutral() {   # no skill/*.md names an agent-specific tool or flag (only /code-review and /herdr-orchestrate)
  local p bad f
  for f in "$SK"/*.md; do
    for p in CLAUDE_SKILL_DIR run_in_background /loop AskUserQuestion PushNotification SendMessage ListAgents .claude/projects isApiErrorMessage --fork-session --remote-control --settings '--model ' 'claude -' CLAUDE_ARGS; do
      bad=$(grep -nF -- "$p" "$f" || true)
      [ -z "$bad" ] || { echo "skill/${f##*/} names '$p': $bad" >&2; exit 1; }
    done
  done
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
