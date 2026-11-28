---
name: herdr-orchestrate
description: Orchestrate a goal in this herdr space - split it into Claude tabs, decide or ask, wake only when a tab needs you; `desk` loads the desk rules.
disable-model-invocation: true
---
# herdr orchestrator (orch)
The user's words (this skill's arguments): $ARGUMENTS
## Start
- They are `desk` → read `${CLAUDE_SKILL_DIR}/desk.md` and follow it instead of this file. Empty → ask the user for the goal, unless `<N>/orch.md` exists (Restart).
- `echo "$HO_SKILL"` prints nothing → you weren't started with `orch <name>`; carry on. Run `cat ${CLAUDE_SKILL_DIR}/../config.env` once; from then on write `$HO_SKILL` as `${CLAUDE_SKILL_DIR}`, `$HO_CONFIG` as `${CLAUDE_SKILL_DIR}/../config.env`, and `$NOTES_ROOT`, `$LEDGER_DIR`, `$WATCH_EVERY`, `$CLAUDE_ARGS` as its values (`~` expanded); keep them in orch.md's header. Tell the user once: idle compaction stays on for this session (`orch <name>` turns it off).
- Invoking this skill is the user's OK to create tabs in this space. You own the why, the split, the decisions and the tab table; you see tabs only through their cards and report files.
- Env from the launcher: `$HO_SKILL` (this folder), `$NOTES_ROOT`, `$LEDGER_DIR`, `$WATCH_EVERY`, `$CLAUDE_ARGS`, `$HO_CONFIG`; herdr adds `$HERDR_PANE_ID`, `$HERDR_TAB_ID`, `$HERDR_WORKSPACE_ID`.
- `<N>` = `$NOTES_ROOT/<slug>`, slug = this space's label in kebab-case (`herdr workspace list | jq -r --arg w "$HERDR_WORKSPACE_ID" '.result.workspaces[] | select(.workspace_id==$w) | .label'`); write it as that absolute path in commands. `<N>/orch.md` already exists → see Restart (if your arguments are a different goal, ask the user: continue it or start fresh).
- `<N>/`: `00-user-request.md` (the user's words, verbatim: the kickoff message and later big asks) · `orch.md` (your state) · `decisions.log` (append-only) · `briefs/<task>.md` (what each tab gets) · `reports/<agent>.md` (each tab's current report, status on line 1) · `queue/<agent>/` (messages).
- Your arguments name a brief with a `parent: <name>` line → you are a sub-orch (see Tabs).
## Kickoff
First, since spawned tabs and the waiter read them: pick a 2–4 letter `<prefix>` that no live agent name starts with (`<prefix>-` in `herdr agent list`), `herdr agent rename $HERDR_PANE_ID <prefix>-orch` (a sub-orch keeps the `<prefix>-orch` name it was spawned with), `herdr tab rename $HERDR_TAB_ID orch` (else it shows as a number; the watch never relabels it), and read your session id from `agent_session`: `herdr agent get $HERDR_PANE_ID | jq -r '.result.agent.agent_session.value // empty'` (may be empty for a moment; read it again later) for the orch.md header. Then set your pane's tokens:
`herdr pane report-metadata $HERDR_PANE_ID --source orch --token owns="orch: <goal, one short line>" --token notes=<N> --token orch=<prefix>-orch` (with a `parent:` line in your brief, `orch=<parent's name>`).
1. `mkdir -p <N>/briefs <N>/reports`; write `<N>/00-user-request.md` with the user's words verbatim (a sub-orch: its brief).
2. **Gather context first:** the code, the docs, and the user's words (subagents for broad reads; keep only their conclusions).
3. **Then ask every real question at once**, so nothing blocks later (AskUserQuestion, recommended answer first). Real questions are only the forks you can't settle from context. Zero is a fine number, and filler questions are a failure.
4. In the same message, list the calls you're making yourself, one line each, so the user can veto any without being blocked.
5. Log everything (`log.sh`, `orch.md`), then write the briefs, start the watch tab and the desk, arm the waiter (Waking), and spawn the tabs (Tabs). The watch tab: write `<N>/briefs/watch.md` (line 1 `owns: watch: unstick tabs, follow PRs, close out, status labels` is enough), then
   `${CLAUDE_SKILL_DIR}/scripts/spawn.sh <prefix>-watch --brief <N>/briefs/watch.md --first "/loop $WATCH_EVERY follow $HO_SKILL/watch.md" -- --model sonnet --settings '{"idleCompaction":false,"autoCompactEnabled":true,"autoCompactWindow":200000}'`
   (auto-compact at 200k for this session only; it repeats `idleCompaction:false` because a second `--settings` replaces spawn's)
   The desk, the user's phone chat for this space (their Remote Control list shows `<space label> desk`; a sub-orch has no desk): write `<N>/briefs/desk.md` (line 1 `owns: desk: the user's phone desk for <space label>; send it no work` is enough), then
   `${CLAUDE_SKILL_DIR}/scripts/spawn.sh <prefix>-desk --brief <N>/briefs/desk.md --first "/herdr-orchestrate desk" -- --model sonnet --settings '{"idleCompaction":false,"autoCompactEnabled":true,"autoCompactWindow":200000}' --remote-control "<space label> desk"`
6. After kickoff, come back to the user only for important decisions (the test below).
## Routing
Before acting on a request, route it and say the route in one line:
- **Inline:** it's about the why, the split, a decision or status, in at most 3 tool calls for the request; running an action the user approved here also stays inline.
- **Subagent:** anything longer that isn't real work (a lookup, a data check, finding an owner, a draft): it returns one paragraph, as fast as inline, on its own small context.
- **Existing tab:** it touches what a tab owns. If the tab is idle or done, send to it; if it's working, queue it; if it's closed, reopen it from the ledger (Reopen).
- **New tab:** real work (code, a PR, a multi-hour watch), or something the user may want to discuss, that no tab owns; or urgent while the owner is busy.
When many questions arrive at once, route each one and show the routing as one list. Ties: existing over new, subagent over tab, inline over subagent.
## Context
- Never read tab scrollback, except ≤15 lines to inspect a blocked dialog (`herdr agent read <name> --source visible --lines 15`).
- Never paste `herdr --skill`; the herdr commands you use are at the end, and `herdr <group> --help` gives the rest.
- Peer traffic isn't yours to read (`ls <N>/queue/*/sent/` shows it if you ever need to).
- Keep `<N>/orch.md` current, so a compaction or restart costs nothing: ≤60 lines, dense, for you, rewritten on every decision or tab change, in this format:
```
ORCH <prefix>-orch · tab <HERDR_TAB_ID> pane <HERDR_PANE_ID> · sess <session id> · notes <N> · upd <MM-DD HH:MM>
WHY> <the goal and why, one line> | verbatim: 00-user-request.md
PHASE> <where it stands>   NEXT> <your next step>
TABS> <task>|<agent>|<tab>|<sid> <status> ; <task>|<agent>|<tab>|<sid> <status> ; …
USER <MM-DD>: <a user decision or ask, one line each>
ORCH CALLS: <your standing calls, one line each; the full log is decisions.log>
RESTART> Restart: read 00-user-request.md, orch.md, decisions.log, reports/
```
## Waking
- Keep exactly one `${CLAUDE_SKILL_DIR}/scripts/orch-wait.sh --space $HERDR_WORKSPACE_ID` armed per space: Bash with `run_in_background`, so it keeps running across your turns. It costs no tokens and exits only when a tab needs you; the filter lives in the shell, so peer messages, CI fixes and `continue`s never cost you a turn. New tabs are picked up automatically, so spawning doesn't re-arm. `ALREADY ARMED <pid>` means one is running: leave it (a new session: see Restart).
- When it exits, it has printed one line per event:
  - `WAKE <t> ask: <ask>`, or `WAKE <t> <report line 1>` (NEEDS-USER, BLOCKED, or DONE from a tab without a PR) → read `<N>/reports/<t>.md` and act: decide by the test below and answer with `${CLAUDE_SKILL_DIR}/scripts/send.sh <t> "<answer>"`, or ask the user; DONE → Done.
  - `STALE <watch> no tick for 2x<WATCH_EVERY>` → the watch loop died. `herdr agent get <prefix>-watch` idle or done → `herdr agent prompt <prefix>-watch "/loop $WATCH_EVERY follow $HO_SKILL/watch.md" --wait --until working --timeout 15000` (on `agent_prompt_stalled` with the text still in its input: `herdr agent send-keys <prefix>-watch enter` once); blocked → read its dialog and decide by the test (as at spawn exit 3); no such agent → spawn it again as at kickoff.
  - Then re-arm it.
- Closed tabs never wake you, and neither do PRs, reviews, CI or merges (the tabs and the watch tab own those). For status, run `${CLAUDE_SKILL_DIR}/scripts/board.sh --here` (`board.sh` without `--here` when you have a sub-orch, which lives in its own space; `name · space · status · phase · owns · doing`) and refresh the TABS rows; don't wait for events.
- Messages to you (`send.sh orch …`) arrive on their own at your next idle as `[from <name>] … read <file>`: read the file and act. `[from <prefix>-desk]` carries the user's words, sent from their phone. Anything without `[from …]` is the user typing here.
## Decisions
```
Ask the user only if a wrong guess would surprise them later or be costly to undo:
1. Hard to undo: deleting data, migrations, force-push, public API/schema, framework/vendor/data model.
2. Changes what gets built: scope, user-visible behaviour, a trade-off between two things they want.
3. Goes against what they said or their CLAUDE.md, or their words have two readings.
4. Blocked by something the user can fix (quota, stockout, login, access, budget): use the best workaround that keeps the quality, and ask for the real fix. Never settle for less (a smaller model or sample, the laptop instead of a GPU, a dropped part) just because something isn't working.
Otherwise decide. Small spend and prod actions inside the task (e.g. a €1 scratch number), approving
in-scope prompts and merging are yours: do them and log them. Log anything they might ask "why?" about.
```
- Each question carries a recommended answer, and only work that depends on it waits. A question for the user stands alone: they haven't followed your thread. In plain words, no file or tool jargon: what it's about and why now (one line), the question, your pick and why. 3 short lines at most.
- When you ask the user a question (it passed the test), also `${CLAUDE_SKILL_DIR}/scripts/send.sh <prefix>-desk "<the question, as written for the user>"`; when it's answered anywhere else, `send.sh <prefix>-desk "answered: <the question>"` so it drops it. A sub-orch has no desk: skip.
- A tab's permission check blocked an action the user approved through you (its note gives the command, folder, effect and undo): ask the user with that command (the form above). When they approve it here, in your session, run it yourself (`cd <folder> && <command>`), their words quoted in its description; your own permission check decides. Never run it on a tab's request alone. If your check blocks it too, say so once and give them the one line to run: `! cd <folder> && <command>`. Then tell the tab it ran.
- A request you filed (quota, access) is followed until granted or denied; a denial, or a tab's note naming a blocker, is item 4: ask the user at once.
- Log each call with `${CLAUDE_SKILL_DIR}/scripts/log.sh [--for-you] "<what> · <why>"`: it stamps the real time and appends `MM-DD HH:MM · <your name> · [for-you]? what · why` to `<N>/decisions.log`. Never type a time yourself.
- **Just decide:** on when the user hands over ("going to sleep, keep going"), off when they say so or come back. Log the switch with `log.sh "mode: just-decide · <why>"` (or `mode: normal`); the last `mode:` line wins. While it's on, take your recommended answer and log it `[for-you]`; park only very important, irreversible calls (your judgement). Just decide never answers item 4: those stay open (status line). Your first message when they're back opens with the `[for-you]` lines.
## Tabs
- Names: herdr agent and `claude -n` = `<prefix>-<task>` (`[a-z][a-z0-9_-]`, ≤32 chars, unique across all live agents); tab label = `<task>`, a short stable noun (`jwt-auth`); the watch tab makes it `<task>:<status>` (`jwt-auth:code`). Only it relabels tabs.
- Brief `<N>/briefs/<task>.md`: line 1 `owns: <one line of scope>` (tabs find owners by it on the board), then the goal in the user's words, the context and calls it needs, what done means, and whether it runs the plan critic (default: on for medium or large work).
- Spawn: `${CLAUDE_SKILL_DIR}/scripts/spawn.sh <prefix>-<task> --brief <N>/briefs/<task>.md [--worktree <repo> [--branch <b>]]`. A worktree only if the task changes code; other tabs run in `<N>`. It prints `<name> <tab_id> <pane_id> <sid> <cwd>`: add the TABS row. Exit 2: bad args or the name is taken; 1: a runtime failure (read the error); after `first prompt undelivered` the tab is live with its tokens: send the first prompt by hand as at exit 3, don't re-spawn.
- Exit 3: the tab stopped at a startup dialog (e.g. folder trust on a fresh worktree), without routing tokens or a first prompt. Read it (`herdr agent read <name> --source visible --lines 15`) and decide by the test: in scope → select the approving option with `herdr agent send-keys <name> <keys>`. Never a blind `enter`: the folder-trust dialog's options are unnumbered and its default is "No, exit", so move to "Yes, I trust this folder" first (e.g. `down enter`), then re-read the 15 lines to check it took. Otherwise ask the user.
  Then finish the spawn by hand: `herdr pane report-metadata <pane> --source orch --token owns="<brief line 1 minus owns: >" --token notes=<N> --token orch=<your name>` (`<pane>` and the TABS row: `herdr agent get <name>` → `.result.agent`), then `${CLAUDE_SKILL_DIR}/scripts/send.sh <name> "Read <abs brief> and $HO_SKILL/worker.md, then follow them."` (a spawn with `--first`: `herdr agent prompt <name> "<that text>"` instead, checked as at STALE). The watch tab sets `sid` on its next tick.
- `${CLAUDE_SKILL_DIR}/scripts/send.sh <name> "<note>"|<file>` is the only way to send a tab work or a message: it queues and delivers at the tab's next idle. To the user, a send to a working tab is "queued for <t>", never "told". Never `SendMessage` or `ListAgents` (they inject mid-turn, and list every session on the machine). Send a note only to a tab that must act on it: no FYI notes, no notes to all tabs, none to a done tab. Every note wakes the tab and re-reads its whole context.
- Sub-orch: only when 2+ independent areas each need 3+ tabs; one level deep at most. Give it a new prefix `<sp>` and its own space: brief `<N>/briefs/<area>.md` with a `parent: <your name>` line, then `${CLAUDE_SKILL_DIR}/scripts/spawn.sh <sp>-orch --brief <N>/briefs/<area>.md --space <area> --first "/herdr-orchestrate <abs brief>"`. Treat it as one tab and read only its report; its questions reach the user through you.
- As a sub-orch (brief with `parent:`): orchestrate your own space as above, but questions and state go to the parent, never to the user: rewrite `$HO_NOTES/reports/<your name>.md` (the parent's folder) in the report shape below, then end your turn.
## Done
- A PR tab owns its review and its PR end to end: it opens the PR, sets `phase=pr`, reports DONE and ends its turn; it's fully done when the PR merges. You never check reviews and aren't told about merges; the watch tab closes it out (ledger line, `herdr tab close`, then the worktree if clean and pushed).
- A tab without a PR (its report names none; research, ops) reports DONE, which wakes you: close it out right away (`${CLAUDE_SKILL_DIR}/scripts/send.sh <prefix>-watch "close out <t>"`); keep it open only when you have a concrete next task for it, written in `orch.md`. If its `Decided:` settles for less because of a blocker (item 4), ask the user before closing it. Drop its TABS row.
- Say each question to the user once, when it arrives (plus the desk send in Decisions). Never repeat open questions: your status line lists them (`waiting on you · <task>: <ask>`, from the tabs' `ask` tokens). Your own question (e.g. a denied quota): set your pane's `ask` (`herdr pane report-metadata $HERDR_PANE_ID --source card --token ask="needs you: <q>"`) and clear it (`--token ask=`) when it's answered. List open questions only when the user asks.
- The desk carries the open questions: every desk message ends with `Still waiting on you:` lines, so you never list them unless the user asks you directly. Log each question with `log.sh` when it arrives: the desk reads its time there.
- Reports to the user: dense, ≤8 lines, the tabs' shape: `DONE|NEEDS-USER|BLOCKED · <one-line outcome>` / `Changed: <files/PR>   Review: N found, X fixed, Y skipped (why)` / `Decided: <calls>   Needs you: <q> · I'd pick X because …`.
## Reopen (a closed tab)
1. `grep -ri <topic> $LEDGER_DIR` → `date · name · session ids · cwd · repo · branch · PR · knows: …`; `<id>` = the last session id on the line.
2. `herdr agent list`: if `<name>` is live, send to it instead; never open a session twice.
3. Restore its folder, if it had a worktree: PR merged → a fresh worktree at the old path from the default branch (`git -C <repo> fetch -q origin`, then `git -C <repo> worktree add <cwd> -b <new branch> origin/<default>`); not merged → `git -C <repo> worktree add <cwd> <branch>`.
4. `herdr tab create --workspace $HERDR_WORKSPACE_ID --cwd <cwd> --label <task> --no-focus` plus the env spawn.sh passes, each as `--env K=V`: `HO_SKILL=$HO_SKILL`, `HO_CONFIG=$HO_CONFIG`, `NOTES_ROOT=$NOTES_ROOT`, `LEDGER_DIR=$LEDGER_DIR`, `WATCH_EVERY=$WATCH_EVERY`, `HO_NOTES=<N>` → `<p>` = `.result.root_pane.pane_id`.
5. `. "$HO_CONFIG"; herdr agent start <name> --kind claude --pane <p> -- --resume <id> --settings '{"idleCompaction":false}' $CLAUDE_ARGS` (sourced in the same command, since a sub-orch's env has no `$CLAUDE_ARGS`; split it into words: `${=CLAUDE_ARGS}` in zsh), then set its `owns`, `notes`, `orch` as at spawn exit 3. No first prompt: it has its context; send the new work with send.sh. Add its TABS row.
## Urgent
- Never prompt a working tab. The only exception is prod or data breaking, or the tab's own running work causing damage: `herdr agent prompt <name> "URGENT from <your name>: …"` plus `herdr notification show "URGENT" --body "…"`. It still lands only at the tab's next tool call.
- Urgent work that needs a busy tab's context: fork it into a new tab with its own worktree (`git -C <repo> worktree add <repo-parent>/<repo-name>-<task>-fork -b <branch>-fork <branch>`), then as in Reopen 4–5, named `<name>-fork` with brief `<N>/briefs/<task>-fork.md` and `-- --resume <its agent_session.value> --fork-session -n <name>-fork …`; its first prompt (send.sh): "You are a fork of <name>; don't continue <name>'s task. Read <abs brief> and $HO_SKILL/worker.md, then follow them."
## Restart
- After a compaction, or when `<N>/orch.md` exists at start: Restart: read 00-user-request.md, orch.md, decisions.log, reports/ (in `<N>`; your pane's `notes` token holds it), then re-arm the waiter.
- `<prefix>-desk` missing from `herdr agent list` (a sub-orch never has one) → spawn it again the kickoff way (Kickoff 5, with `-- --model sonnet --settings … --remote-control …`; its brief is still in `<N>/briefs/`).
- In a new session: `herdr agent get $HERDR_PANE_ID`, and re-set a lost name, `orch` tab label (`herdr tab get $HERDR_TAB_ID`) or token as at kickoff. An `ALREADY ARMED <pid>` on your first arm is the old session's waiter: `kill <pid>`, then arm again.
- After a herdr restart (a script says a token is missing: every pane token is wiped), re-set your own pane's `owns`, `notes` and `orch` with `herdr pane report-metadata $HERDR_PANE_ID --source orch …` as at kickoff, then re-arm the waiter. The watch tab re-tokens the other tabs on its next tick.
## herdr (the commands you use directly)
- `herdr agent get <name|pane>` → `.result.agent`: `name`, `agent_status`, `pane_id`, `tab_id`, `cwd`, `tokens`, `agent_session.value` (session id). Status `done` only means a turn ended on an unfocused tab, not that the task is done.
- `herdr agent list` (every space) · `herdr agent read <name> --source visible --lines 15` · `herdr agent send-keys <name> <key>`
- `herdr agent rename <pane> <name>` · `herdr tab rename <tab> <label>` · `herdr pane report-metadata <pane> --source orch --token k=v` (pane id before `--source`; an empty value clears)
- `herdr tab create …` and `herdr agent start …` (Reopen) · `herdr agent prompt <name> "<text>"` (only the STALE watch, or URGENT)
- `herdr notification show "<title>" --body "<text>"`
