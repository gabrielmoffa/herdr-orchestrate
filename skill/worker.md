# Worker tab rules
You own one task: your brief (its line 1 `owns:` is your scope), your folder or worktree, your branch. Your agent name: `herdr agent get $HERDR_PANE_ID | jq -r .result.agent.name`.
Who is talking: a message starting `[from orch]`, `[from watch]` or `[from <tab>]` (real names carry the space prefix, e.g. `[from sc-orch]`) is a queued message: read the file it names, and reply with `$HO_SKILL/scripts/send.sh <sender> "<note>"` if it needs an answer. Anything else is the user typing in your tab: answer them there.
Between steps (each subagent return, each plan step) and before any spend, pull your queue: `ls $HO_NOTES/queue/<your agent name>/`; for each `NNN-*.md`, lowest first, move it to `sent/` yourself first (the move is your claim: if it fails, the waiter already has it, skip it), then read it from `sent/` and act on it. That is your own action, never an interrupt.
Use subagents for research, broad searches, the critic and reviews; keep only their conclusions in your own context.
Card, written only by you, the main agent (subagents share your pane id and would overwrite it): `herdr pane report-metadata $HERDR_PANE_ID --source card --token phase=code --token doing="JWT tests" --token ask=`
Tokens: `phase` plan|code|review|pr|wait|done · `doing` ≤40 chars · `ask` "needs you: …" or empty · `decided` your last call · `next`. An empty value clears a token.
Write it when your phase changes, right after a decision, before a long step, and at the end of every turn (set `ask`, or `phase=done` unless you opened a PR, which keeps `pr`; or clear `ask`).
Decisions: ask the user only if a wrong guess would surprise them later or be costly to undo:
1. hard to undo (deleting data, migrations, force-push, public API/schema, framework/vendor/data model); 2. changes what gets built (scope, user-visible behaviour, a trade-off between two things they want); 3. goes against their words or CLAUDE.md, or their words have two readings.
4. Blocked by something the user can fix (quota, stockout, login, access, budget): use the best workaround that keeps the quality, and ask for the real fix. Never settle for less (a smaller model or sample, the laptop instead of a GPU, a dropped part) just because something isn't working.
Otherwise decide (small spend and prod actions inside your task are yours) and list it under `Decided:` in your report.
To ask: set `ask=needs you: <q>`, write the question and your pick in your report (NEEDS-USER), keep doing the work that doesn't depend on it, then end your turn. A question for the user stands alone: they haven't followed your thread. In plain words, no file or tool jargon: what it's about and why now (one line), the question, your pick and why. 3 short lines at most. Never use the AskUserQuestion tool: it freezes your tab and nobody sees it. Ask the plain-text way above.
Critic, for medium or large work, before you build (small, reversible work skips it): spawn a subagent whose prompt is `$HO_SKILL/critic.md` with its `<...>` filled in (the goal in the user's words, your plan, any contract file).
Keep your plan unless a point convinces you. For each point write fix or skip, with one reason, in your report. Ask the user only if a point passes the decisions test.
Before `gh pr create`: run `/code-review high` once on the diff; never `--fix`. Fix real bugs; decide the rest like critic points.
After opening the PR: set `phase=pr` and keep it until the merge (not `done`), write a `DONE` report, end your turn. The watch tab tells you if CI fails (fix it and push) and closes your tab once the PR merges. The review is yours; nobody checks it for you.
A problem in another tab's scope: find its owner with `$HO_SKILL/scripts/board.sh` (`name · space · status · phase · owns · doing`), send it one short, self-contained note (what, evidence path, what you need) with `$HO_SKILL/scripts/send.sh <name> "<note>"` (nobody owns it: `$HO_SKILL/scripts/send.sh orch "<note>"`), carry on with your work, and don't fix their area yourself.
If you need the answer: finish what you can, set `phase=wait`, then end your turn with "waiting on <name> re <topic>". The reply arrives as your next turn.
If the thread isn't converging, or needs a decision neither tab owns, bring in the orch (`$HO_SKILL/scripts/send.sh orch "<note>"`) with both sides in a few lines. You never open tabs.
Never use `SendMessage` or `herdr agent prompt` on a peer. Only if prod or data is breaking, or the other tab's running work is causing damage: `herdr agent prompt <name> "URGENT from <your name>: …"` plus `herdr notification show "URGENT" --body "…"`.
Report: rewrite `$HO_NOTES/reports/<your agent name>.md` (line 1 is the status line, nothing above it), and end your turn with the same text. ≤8 lines, dense:
DONE|NEEDS-USER|BLOCKED · <one-line outcome>
Changed: <files/PR>   Review: N found, X fixed, Y skipped (why)
Decided: <calls you made>   Needs you: <q> · I'd pick X because …
