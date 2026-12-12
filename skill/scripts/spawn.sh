#!/usr/bin/env bash
# spawn.sh <name> --brief <file> [--role tab|watch|desk|orch] [--agent claude|agy] [--first "<text>" | --skill "<args>"]
#          [--worktree <repo> [--branch <b>]] [--space <label>] [--remote "<name>"] [--resume <id> [--fork] [--cwd <dir>]] [-- <agent args...>]
# Opens a tab, starts the role's agent in it (claude or agy, from config.env), sets the routing tokens, sends the first prompt.
# The agent's words: its <KIND>_START (+ <KIND>_LIGHT for watch/desk), the resume/remote words, then the words after `--`.
# --skill sends the agent's skill entry; with --resume and no --first/--skill no first prompt is sent.
# Prints: <name> <tab_id> <pane_id> <sid> <cwd>
set -euo pipefail
_s=${BASH_SOURCE[0]}
while [ -L "$_s" ]; do
  _t=$(readlink "$_s")
  case $_t in /*) _s=$_t ;; *) _s=$(dirname "$_s")/$_t ;; esac
done
. "$(cd -P "$(dirname "$_s")" && pwd -P)/lib.sh"

die() { echo "spawn.sh: $1" >&2; exit "${2:-2}"; }

[ $# -ge 1 ] || die "usage: spawn.sh <name> --brief <file> [--role tab|watch|desk|orch] [--agent claude|agy] [--first <text> | --skill <args>] [--worktree <repo> [--branch <b>]] [--space <label>] [--remote <name>] [--resume <id> [--fork] [--cwd <dir>]] [-- <agent args>]"
name=$1; shift
brief= first= skill= repo= branch= space= role=tab agent= remote= resume= fork= rcwd= cargs=()
while [ $# -gt 0 ]; do
  if [ "$1" = -- ]; then shift; cargs=("$@"); break; fi
  if [ "$1" = --fork ]; then fork=1; shift; continue; fi
  [ $# -ge 2 ] || die "$1 needs a value"
  case $1 in
    --brief) brief=$2 ;;
    --first) first=$2 ;;
    --worktree) repo=$2 ;;
    --branch) branch=$2 ;;
    --space) space=$2 ;;
    --role) role=$2 ;;
    --agent) agent=$2 ;;
    --skill) skill=$2 ;;
    --remote) remote=$2 ;;
    --resume) resume=$2 ;;
    --cwd) rcwd=$2 ;;
    *) die "unknown option $1" ;;
  esac
  shift 2
done

# 1. validate (no side effects)
ho_valid_name "$name" || die "bad name '$name'"
herdr agent get "$name" >/dev/null 2>&1 && die "name taken: $name"
[ -n "$brief" ] && [ -f "$brief" ] || die "no brief file '$brief'"
owns=$(head -n 1 "$brief")
[[ $owns =~ ^owns:\ .+ ]] || die "brief line 1 must match 'owns: <what>'"
owns=${owns#owns: }
[ -n "${HERDR_WORKSPACE_ID:-}" ] || [ -n "$space" ] || die "no workspace: run inside herdr or pass --space"
[ -z "$first" ] || [ -z "$skill" ] || die "--first and --skill are exclusive"
[ -z "$fork" ] || [ -n "$resume" ] || die "--fork needs --resume"
[ -z "$rcwd" ] || [ -n "$resume" ] || die "--cwd needs --resume"
[ -z "$rcwd" ] || { [ -d "$rcwd" ] && [ -z "$repo" ]; } || die "--cwd '$rcwd' must be a directory, and not combined with --worktree"
[ -z "$branch" ] || [ -n "$repo" ] || die "--branch needs --worktree"
if [ -n "$repo" ]; then
  [ -d "$repo" ] && repo=$(cd -P "$repo" && pwd -P) && git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 \
    || die "not a git repo: $repo"
fi
ho_load_config
case $agent in
  "") agent=$(ho_agent_kind "$role") || die "bad role or agent config for '$role'" ;;
  claude|agy) ho_agent_kind "$role" >/dev/null || die "bad role '$role'" ;;
  *) die "--agent must be claude or agy" ;;
esac
up=$(printf '%s' "$agent" | tr '[:lower:]' '[:upper:]')
words=()
while IFS= read -r w; do words+=("$w"); done < <(ho_agent_args "$agent" "$role")
if [ -n "$resume" ]; then
  var=${up}_RESUME; for w in ${!var:-}; do words+=("$w"); done
  words+=("$resume")
  if [ -n "$fork" ]; then
    var=${up}_FORK; [ -n "${!var:-}" ] || die "$agent can't fork"
    for w in ${!var}; do words+=("$w"); done
  fi
fi
if [ -n "$remote" ]; then
  case $agent in claude) words+=(--remote-control "$remote") ;; *) words+=(--remote-control) ;; esac
fi
words+=(${cargs[@]+"${cargs[@]}"})

# 2. folders
brief_dir=$(cd -P "$(dirname "$brief")" && pwd -P)
abs_brief=$brief_dir/$(basename "$brief")
notes=$(cd -P "$brief_dir/.." && pwd -P)
task=${name#*-}
cwd=${rcwd:-$notes}
[ -z "$rcwd" ] || cwd=$(cd -P "$rcwd" && pwd -P)
wt=
if [ -n "$repo" ]; then
  branch=${branch:-$task}
  wt=$(dirname "$repo")/$(basename "$repo")-$task
  def=$(git -C "$repo" symbolic-ref --short refs/remotes/origin/HEAD) || die "no origin/HEAD in $repo" 1
  git -C "$repo" fetch -q origin || die "git fetch failed in $repo" 1
  git -C "$repo" worktree add -q "$wt" -b "$branch" "$def" || die "git worktree add failed" 1
  cwd=$wt
fi

rollback() {
  herdr "${close[@]}" >/dev/null 2>&1 || true
  if [ -n "$wt" ]; then
    git -C "$repo" worktree remove --force "$wt" >/dev/null 2>&1 || true
    git -C "$repo" branch -D "$branch" >/dev/null 2>&1 || true
  fi
}

# 3. tab
envs=(--env "HO_SKILL=$HO_SKILL" --env "HO_CONFIG=$HO_CONFIG" --env "NOTES_ROOT=$NOTES_ROOT"
      --env "LEDGER_DIR=$LEDGER_DIR" --env "WATCH_EVERY=$WATCH_EVERY" --env "HO_NOTES=$notes")
close=()
if [ -n "$space" ]; then
  out=$(herdr workspace create --cwd "$cwd" --label "$space" --no-focus "${envs[@]}") || out=
  close=(workspace close "$(jq -r '.result.workspace.workspace_id // empty' <<<"$out" 2>/dev/null)")
else
  out=$(herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$cwd" --label "$task" --no-focus "${envs[@]}") || out=
  close=(tab close "$(jq -r '.result.tab.tab_id // empty' <<<"$out" 2>/dev/null)")
fi
tab=$(jq -r '.result.tab.tab_id // empty' <<<"$out" 2>/dev/null) || tab=
pane=$(jq -r '.result.root_pane.pane_id // empty' <<<"$out" 2>/dev/null) || pane=
if [ -z "$tab" ] || [ -z "$pane" ]; then
  rollback; die "could not create the tab" 1
fi

# 4. agent
rc=0
errf=$(mktemp)
out=$(herdr agent start "$name" --kind "$agent" --pane "$pane" --timeout 60000 -- "${words[@]}" 2>"$errf") || rc=$?
if [ "$rc" != 0 ]; then
  # herdr prints the error JSON on stderr (some versions on stdout): look in both
  code=$({ printf '%s\n' "$out"; cat "$errf"; } | jq -R -r 'fromjson? | .error.code // empty' 2>/dev/null | head -n1) || true
  err=$(cat "$errf"); rm -f "$errf"
  if [ "$code" = agent_not_ready ]; then
    die "$name blocked at startup; inspect: herdr agent read $name --source visible --lines 15" 3
  fi
  rollback; die "agent start failed: $out$err" 1
fi
rm -f "$errf"

# 5. tokens
ho_set_tokens "$pane" orch "owns=$owns" "notes=$notes" "orch=$(ho_me)"

# 6. first prompt
if [ -n "$skill" ]; then first=$(ho_entry "$agent" "$skill")
elif [ -z "$first" ] && [ -z "$resume" ]; then first="Read $abs_brief and $HO_SKILL/worker.md, then follow them."
fi
if [ -n "$first" ]; then ho_deliver "$name" "$first" || die "first prompt undelivered" 1; fi

# 7. session id: the agent reports it once it has one
sid=-
i=0
while [ "$i" -lt "${HO_SID_WAIT:-30}" ]; do
  v=$(herdr agent get "$name" 2>/dev/null | jq -r '.result.agent.agent_session.value // empty') || v=
  if [ -n "$v" ]; then sid=$v; break; fi
  sleep 1; i=$((i + 1))
done
[ "$sid" = - ] || ho_set_tokens "$pane" orch "owns=$owns" "notes=$notes" "orch=$(ho_me)" "sid=$sid"   # one source's tokens are set together

echo "$name $tab $pane $sid $cwd"
