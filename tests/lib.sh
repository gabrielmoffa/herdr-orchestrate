# Test helpers. Sourced by tests/run.sh (never executed).
HO_REPO=$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
HO_TMP=$(mktemp -d)
HO_SANDBOX=
HO_SANDBOX_PID=
HO_WS=
: > "$HO_TMP/tabs"

assert_eq() {   # <exp> <act> [msg]
  [ "$1" = "$2" ] && return 0
  echo "${3:-assert_eq}: expected [$1] got [$2]" >&2; exit 1
}
assert_match() {   # <ere> <str>
  [[ $2 =~ $1 ]] && return 0
  echo "assert_match: [$2] !~ [$1]" >&2; exit 1
}
assert_file() { [ -e "$1" ] && return 0; echo "assert_file: missing $1" >&2; exit 1; }
assert_no_file() { [ ! -e "$1" ] && return 0; echo "assert_no_file: exists $1" >&2; exit 1; }
assert_exit() {   # <code> <cmd...>
  local want=$1 rc=0
  shift
  "$@" >/dev/null 2>&1 || rc=$?
  [ "$rc" = "$want" ] && return 0
  echo "assert_exit: [$*] exited $rc, wanted $want" >&2; exit 1
}
eventually() {   # <secs> <cmd...>
  local n=$(( $1 * 2 )) i=0
  shift
  while [ "$i" -lt "$n" ]; do
    "$@" >/dev/null 2>&1 && return 0
    sleep 0.5; i=$((i + 1))
  done
  echo "eventually: timed out: $*" >&2; return 1
}

tmp_config() {   # [KEY=VAL...]
  local f kv
  f=$(mktemp "$HO_TMP/config.XXXXXX")
  {
    echo 'NOTES_ROOT=~/Desktop/repos/orch'
    echo 'LEDGER_DIR=~/.claude/tab-ledger'
    echo 'WATCH_EVERY=10m'
    echo 'CLAUDE_ARGS="--permission-mode auto"'
    echo 'AGENT_ORCH=claude'
    echo 'AGENT_TAB=claude'
    echo 'AGENT_WATCH=claude'
    echo 'AGENT_DESK=claude'
    echo "CLAUDE_START='--permission-mode auto --settings {\"idleCompaction\":false}'"
    echo "AGY_START='--mode auto'"
    echo "CLAUDE_LIGHT='--model sonnet --settings {\"idleCompaction\":false,\"autoCompactEnabled\":true,\"autoCompactWindow\":200000}'"
    echo "AGY_LIGHT=''"
    echo "CLAUDE_RESUME='--resume'"
    echo "AGY_RESUME='--conversation'"
    echo "CLAUDE_FORK='--fork-session'"
    echo "AGY_FORK=''"
    echo "CRITIC='claude -p'"
    for kv in "$@"; do printf '%s\n' "$kv"; done
  } > "$f"
  export HO_CONFIG=$f
}

sandbox_start() {   # <x>
  local name="ho-test-$1-$$" sock i
  sock="$HOME/.config/herdr/sessions/$name/herdr.sock"
  if [ "$sock" = "$HOME/.config/herdr/herdr.sock" ]; then
    echo "sandbox_start: refusing the live socket" >&2; exit 1
  fi
  env -u HERDR_SOCKET_PATH -u HERDR_PANE_ID -u HERDR_TAB_ID -u HERDR_WORKSPACE_ID \
    herdr --session "$name" server >"$HO_TMP/server.log" 2>&1 &
  HO_SANDBOX_PID=$!
  HO_SANDBOX=$name
  export HERDR_SOCKET_PATH=$sock
  unset HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID
  for i in $(seq 1 20); do
    if [ -S "$sock" ] && herdr workspace list >/dev/null 2>&1; then
      HO_WS=$(sandbox_ws base | cut -d' ' -f1)   # tab create needs a workspace
      return 0
    fi
    sleep 0.5
  done
  echo "sandbox_start: no socket at $sock within 10 s" >&2
  sandbox_stop; exit 1
}

sandbox_stop() {
  local n=$HO_SANDBOX
  [ -n "$n" ] || return 0
  case $n in
    ho-test-?*) ;;
    *) echo "sandbox_stop: refusing session '$n' (not ho-test-*)" >&2; return 1 ;;
  esac
  env -u HERDR_SOCKET_PATH -u HERDR_PANE_ID -u HERDR_TAB_ID -u HERDR_WORKSPACE_ID \
    herdr session stop "$n" >/dev/null 2>&1 || true
  [ -n "$HO_SANDBOX_PID" ] && kill "$HO_SANDBOX_PID" 2>/dev/null || true
  [ -n "$HO_SANDBOX_PID" ] && wait "$HO_SANDBOX_PID" 2>/dev/null || true
  env -u HERDR_SOCKET_PATH -u HERDR_PANE_ID -u HERDR_TAB_ID -u HERDR_WORKSPACE_ID \
    herdr session delete "$n" >/dev/null 2>&1 || true
  HO_SANDBOX= HO_SANDBOX_PID=
  export HERDR_SOCKET_PATH=/nonexistent/ho-test.sock
}

sandbox_ws() {   # <label> -> "<workspace id> <root pane id>"
  herdr workspace create --label "$1" --no-focus \
    | jq -r '"\(.result.workspace.workspace_id) \(.result.root_pane.pane_id)"'
}

inbox_of() { echo "$HO_TMP/inbox-${1//:/_}"; }

fake_state() {   # <pane> <idle|working|blocked>
  herdr pane report-agent "$1" --source fake --agent claude --state "$2" >/dev/null
}

_is_claude_argv0() {
  herdr pane process-info --pane "$1" | jq -e '.result.process_info.foreground_processes[] | select(.argv[0]=="claude")'
}

fake_agent() {   # <name> [auto|deaf|mute] [notes] -> pane id (mute = deaf with the tty echo off)
  local name=$1 mode=${2:-auto} notes=${3:-} out tab pane pre=
  [ "$mode" = mute ] && pre='stty -echo; '
  out=$(herdr tab create --workspace "$HO_WS" --label "$name" --no-focus)
  tab=$(jq -r .result.tab.tab_id <<<"$out")
  pane=$(jq -r .result.root_pane.pane_id <<<"$out")
  echo "$tab" >> "$HO_TMP/tabs"
  : > "$(inbox_of "$pane")"
  herdr pane run "$pane" "${pre}FAKE_TURN=${FAKE_TURN:-1} HERDR_SOCKET_PATH=$HERDR_SOCKET_PATH exec -a claude bash $HO_REPO/tests/fake-agent.sh $mode $pane $(inbox_of "$pane")" >/dev/null
  eventually 10 _is_claude_argv0 "$pane" || return 1
  herdr pane report-agent "$pane" --source fake --agent claude --state idle >/dev/null
  herdr agent rename "$pane" "$name" >/dev/null
  # herdr swallows a completion (idle, no completion_seq) that lands within ~1 s of the agent appearing.
  sleep 1.5
  [ -z "$notes" ] || herdr pane report-metadata "$pane" --source orch --token "notes=$notes" >/dev/null
  echo "$pane"
}

fake_cleanup() {   # close every tab fake_agent made
  local t
  while IFS= read -r t; do
    herdr tab close "$t" >/dev/null 2>&1 || true
  done < "$HO_TMP/tabs"
  : > "$HO_TMP/tabs"
  if [ -f "$HO_TMP/roots" ]; then
    while IFS= read -r t; do
      case $t in "$HOME"/Desktop/repos/ho-test-?*) rm -rf "$t" ;; esac
    done < "$HO_TMP/roots"
    rm -f "$HO_TMP/roots"
  fi
}

paid_root() {   # <x> -> a fresh ~/Desktop/repos/ho-test-<x>-<pid> that fake_cleanup removes
  local r=$HOME/Desktop/repos/ho-test-$1-$$
  mkdir -p "$r"; echo "$r" >> "$HO_TMP/roots"; echo "$r"
}
