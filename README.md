# herdr orchestration

## What

A Claude Code skill plus a few short scripts for running a medium or large project as one herdr space: an orchestrator tab and one Claude tab per subtask.

- The orchestrator keeps the why, the split, the decisions and one line per tab. Everything else goes to files, so its context stays small.
- Tabs keep themselves unblocked and talk to each other through a small queue (`send.sh`) that never interrupts a working tab.
- You get the main decisions: every real question at kickoff, then only the important calls. The rest is decided and logged.
- Each tab shows its phase, what it is doing and whether it needs you, in the herdr sidebar and the Claude status line.
- A finished tab can be reopened later: its session id is in a ledger file.

Everything lives in this folder. Design and evidence: `research/design.md`.

## Install

Needs macOS, `jq`, `herdr` and `claude` on PATH.

```
git clone <this repo> && cd herdr-orchestration
./install.sh --dry-run    # prints what would change and a diff; writes nothing
./install.sh
```

It changes four things and prints one line for each:

1. `~/.claude/skills/herdr-orchestrate` becomes a symlink to `skill/`.
2. `~/.local/bin/orch` becomes a symlink to `skill/scripts/orch`. Put `~/.local/bin` on your PATH if it isn't.
3. `~/.claude/settings.json` gets a `statusLine` entry.
4. `~/.config/herdr/config.toml` (or `$HERDR_CONFIG_PATH`) gets the `[ui]` block from `herdr/card.toml`. Your own `[ui]` values are kept and reported. The result is checked with `herdr config check` before it replaces your file, then herdr reloads its config.

Safe to re-run: what is already in place prints `ok: … (already)`. Before changing anything it checks every target; if one holds something of yours that it can't merge (a real folder at the skill path, a different `statusLine`, a different `[ui.sidebar.agents]` table), it stops with exit 3 and changes nothing.

To undo: delete the two symlinks, and copy each `settings.json.bak-<time>` and `config.toml.bak-<time>` back over its file. A backup exists only for a file the installer actually changed.

## 5-minute tour

1. Open a herdr space (a workspace) for the project. In its first tab run `orch <prefix>-orch` (prefix is 2 to 4 letters; plain `orch` also works), then type `/herdr-orchestrate <goal>`.
2. The orchestrator asks its questions, then opens tabs with `spawn.sh`. You will see:
   - a watch tab that wakes every `WATCH_EVERY` and sets tab labels to `<task>:<status>`, e.g. `jwt-auth:code` (status: plan, code, review, pr, wait, ask, stuck, done);
   - a `desk` tab, your phone chat for this space: its Claude runs with Remote Control, so the Claude app's Remote Control list shows `<space> desk` (e.g. `ml desk`). Ask it "what's going on?" or "get X done"; it answers from this space's board and notes and passes work on with `send.sh`. After a `/clear` in it, send `/herdr-orchestrate desk` to reload its rules. (`spawn.sh` passes the words after `--` to claude: here `-- --model sonnet --settings '{…"autoCompactEnabled":true,"autoCompactWindow":200000}' --remote-control "<space> desk"`; the watch gets the same `--model` and `--settings`, so both auto-compact at 200k without touching your global settings.)
   - a sidebar card per tab: the ask (amber), then what it is doing;
   - the status line inside each tab: `ask`, `phase`, `doing`, `decided`, `next`; in the orch's tab also one `waiting on you · <task>: <ask>` line per open question in its space, so the orch never repeats them;
   - `skill/scripts/board.sh`: one line per orchestrated tab (`--here` limits it to the current space);
   - `skill/scripts/log.sh`: appends a `decisions.log` line stamped with the real time (`log.sh [--for-you] "<what> · <why>"`);
   - a notes folder per space, `$NOTES_ROOT/<space-slug>/`, with briefs and `decisions.log`;
   - a ledger, `$LEDGER_DIR/<space-slug>.md`, one line per tab with its session ids, for resuming later.

Where to tweak:

- `config.env`: `NOTES_ROOT`, `LEDGER_DIR`, `WATCH_EVERY`, `AGENT_ORCH|TAB|WATCH|DESK` (claude or agy), `CLAUDE_`/`AGY_` `START|LIGHT|RESUME|FORK`, `CRITIC`.
- The prompts in `skill/`: `SKILL.md` (orchestrator), `worker.md`, `watch.md`, `critic.md`, `desk.md`.

## Agents

Each role runs on Claude Code (`claude`) or Antigravity (`agy`): set `AGENT_ORCH`, `AGENT_TAB`, `AGENT_WATCH`, `AGENT_DESK` in `config.env`. The orch picks one tab's agent with `spawn.sh --agent` ("use Neon for this tab"). Start an orch on agy with `AGENT_ORCH=agy orch`. Claude-only: the status line, the desk's phone push, the compaction window.

Tests: `tests/run.sh` (free; `install` for just the installer tests). `HO_TEST_CLAUDE=1` also runs the paid `tc_*` tests.

## Known limits

- Don't restart or update herdr mid-run. A restart wipes every pane token, the name the orch sets for itself, the desk's Remote Control, and each tab's `HO_*` env (herdr relaunches a tab as a bare `claude --resume <id>`, so the watch and the desk also fall back from Sonnet to your default model, and lose their per-session auto-compact (200k), until re-spawned, like the other lost launch args). The watch re-sets the routing tokens; the rest needs a fresh `orch` or spawn (the desk: close its tab and tell the orch, which re-spawns a missing desk).
- The orch may decline to restart a watch `/loop` it thinks you cancelled (it wakes with `STALE` and asks). Tell it "restart the watch loop".
