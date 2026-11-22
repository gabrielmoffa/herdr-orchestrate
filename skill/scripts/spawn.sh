#!/usr/bin/env bash
# spawn.sh <name> --brief <file> [--first "<text>"] [--worktree <repo> [--branch <b>]] [--space <label>] [-- <claude args...>]
# Opens a tab, starts claude in it, sets the routing tokens, sends the first prompt.
# Words after `--` go to claude after $CLAUDE_ARGS, one argument each (e.g. -- --remote-control "ml desk").
# Prints: <name> <tab_id> <pane_id> <sid> <cwd>
set -euo pipefail
_s=${BASH_SOURCE[0]}
while [ -L "$_s" ]; do
  _t=$(readlink "$_s")
  case $_t in /*) _s=$_t ;; *) _s=$(dirname "$_s")/$_t ;; esac
done
. "$(cd -P "$(dirname "$_s")" && pwd -P)/lib.sh"

die() { echo "spawn.sh: $1" >&2; exit "${2:-2}"; }

[ $# -ge 1 ] || die "usage: spawn.sh <name> --brief <file> [--first <text>] [--worktree <repo> [--branch <b>]] [--space <label>] [-- <claude args>]"
name=$1; shift
brief= first= repo= branch= space= cargs=()
while [ $# -gt 0 ]; do
  if [ "$1" = -- ]; then shift; cargs=("$@"); break; fi
  [ $# -ge 2 ] || die "$1 needs a value"
  case $1 in
    --brief) brief=$2 ;;
    --first) first=$2 ;;
    --worktree) repo=$2 ;;
    --branch) branch=$2 ;;
    --space) space=$2 ;;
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
[ -z "$branch" ] || [ -n "$repo" ] || die "--branch needs --worktree"
if [ -n "$repo" ]; then
  [ -d "$repo" ] && repo=$(cd -P "$repo" && pwd -P) && git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 \
    || die "not a git repo: $repo"
fi
ho_load_config

# 2. folders
brief_dir=$(cd -P "$(dirname "$brief")" && pwd -P)
abs_brief=$brief_dir/$(basename "$brief")
notes=$(cd -P "$brief_dir/.." && pwd -P)
task=${name#*-}
cwd=$notes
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
sid=$(uuidgen | tr A-Z a-z)
read -ra extra <<<"${CLAUDE_ARGS:-}"
rc=0
errf=$(mktemp)
out=$(herdr agent start "$name" --kind claude --pane "$pane" --timeout 60000 -- \
  -n "$name" --session-id "$sid" --settings '{"idleCompaction":false}' ${extra[@]+"${extra[@]}"} ${cargs[@]+"${cargs[@]}"} 2>"$errf") || rc=$?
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
ho_set_tokens "$pane" orch "owns=$owns" "notes=$notes" "orch=$(ho_me)" "sid=$sid"

# 6. first prompt
[ -n "$first" ] || first="Read $abs_brief and $HO_SKILL/worker.md, then follow them."
ho_deliver "$name" "$first" || die "first prompt undelivered" 1

echo "$name $tab $pane $sid $cwd"
