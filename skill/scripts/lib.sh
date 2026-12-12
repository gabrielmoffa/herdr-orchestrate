# Shared helpers. Sourced by every script, never executed.

_ho_src=${BASH_SOURCE[0]}
while [ -L "$_ho_src" ]; do
  _ho_t=$(readlink "$_ho_src")
  case $_ho_t in /*) _ho_src=$_ho_t ;; *) _ho_src=$(dirname "$_ho_src")/$_ho_t ;; esac
done
_HO_ROOT=$(cd -P "$(dirname "$_ho_src")/../.." && pwd -P)
unset _ho_src _ho_t

ho_root() { printf '%s\n' "$_HO_ROOT"; }

ho_load_config() {
  local cfg=${HO_CONFIG:-$_HO_ROOT/config.env}
  case $cfg in /*) ;; *) cfg=$PWD/$cfg ;; esac
  [ -r "$cfg" ] || { echo "ho_load_config: cannot read $cfg" >&2; return 1; }
  . "$cfg"
  case $NOTES_ROOT in "~"*) NOTES_ROOT=$HOME${NOTES_ROOT#"~"} ;; esac
  case $LEDGER_DIR in "~"*) LEDGER_DIR=$HOME${LEDGER_DIR#"~"} ;; esac
  HO_CONFIG=$cfg
  HO_SKILL=$_HO_ROOT/skill
  export NOTES_ROOT LEDGER_DIR WATCH_EVERY HO_CONFIG HO_SKILL
  export AGENT_ORCH AGENT_TAB AGENT_WATCH AGENT_DESK CLAUDE_START AGY_START CLAUDE_LIGHT AGY_LIGHT
  export CLAUDE_RESUME AGY_RESUME CLAUDE_FORK AGY_FORK CRITIC
}

ho_agent_kind() {   # <tab|watch|desk|orch> -> claude|agy
  local var kind
  case ${1:-} in tab|watch|desk|orch) ;; *) echo "ho_agent_kind: unknown role '${1:-}'" >&2; return 2 ;; esac
  var=AGENT_$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')
  kind=${!var:-claude}
  case $kind in claude|agy) echo "$kind" ;; *) echo "ho_agent_kind: $var='$kind' is not claude or agy" >&2; return 2 ;; esac
}

ho_agent_args() {   # <claude|agy> <role> -> launch words, one per line
  local up var w arr
  up=$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')
  var=${up}_START
  read -ra arr <<<"${!var:-}"
  for w in ${arr[@]+"${arr[@]}"}; do printf '%s\n' "$w"; done
  case ${2:-} in watch|desk)
    var=${up}_LIGHT
    read -ra arr <<<"${!var:-}"
    for w in ${arr[@]+"${arr[@]}"}; do printf '%s\n' "$w"; done ;;
  esac
}

ho_entry() {   # <claude|agy> <args> -> the skill entry prompt
  case $1 in
    claude) echo "/herdr-orchestrate $2" ;;
    *) echo "Read $HO_SKILL/SKILL.md and follow it. Arguments: $2" ;;
  esac
}

ho_ms() {   # <N|Ns|Nm|Nh> -> milliseconds
  local re='^([0-9]+)([smh]?)$' mul
  [[ ${1:-} =~ $re ]] || { echo "ho_ms: bad duration '${1:-}'" >&2; return 2; }
  case ${BASH_REMATCH[2]} in m) mul=60000 ;; h) mul=3600000 ;; *) mul=1000 ;; esac
  echo $(( ${BASH_REMATCH[1]} * mul ))
}

ho_valid_name() {
  local re='^[a-z][a-z0-9_-]{0,31}$'
  [[ ${1:-} =~ $re ]]
}

ho_pane_of() {   # <agent|pane> -> pane id; 1 if not found
  local re='^[A-Za-z0-9]+:p[0-9A-Fa-f]+$'
  if [[ $1 =~ $re ]]; then echo "$1"; return 0; fi
  herdr agent get "$1" 2>/dev/null | jq -er '.result.agent.pane_id'
}

ho_token() {   # <agent|pane> <key> -> value or empty
  local p
  p=$(ho_pane_of "$1") || return 0
  herdr pane get "$p" 2>/dev/null | jq -r --arg k "$2" '.result.pane.tokens[$k] // empty' || true
}

ho_set_tokens() {   # <pane> <source> <k=v>...
  local pane=$1 src=$2 args=() kv
  shift 2
  for kv in "$@"; do args+=(--token "$kv"); done
  herdr pane report-metadata "$pane" --source "$src" ${args[@]+"${args[@]}"}
}

ho_me() {
  [ -n "${HERDR_PANE_ID:-}" ] || return 0
  herdr agent get "$HERDR_PANE_ID" 2>/dev/null | jq -r '.result.agent.name // empty' || true
}

# 0 once the agent is working/blocked or its completion_seq passed $2, polling 1 s up to $3 times.
_ho_started() {   # <agent> <c0> <tries>
  local i=0 out st seq
  while [ "$i" -lt "$3" ]; do
    out=$(herdr agent get "$1" 2>/dev/null | jq -r '[.result.agent.agent_status // "", (.result.agent.completion_seq // 0)] | @tsv') || out=
    read -r st seq <<<"$out"
    case $st in working|blocked) return 0 ;; esac
    [ "${seq:-0}" -gt "$2" ] && return 0
    sleep 1; i=$((i + 1))
  done
  return 1
}

_ho_in_view() {   # <text> <screen>: the text's last 40 non-space chars (all of a shorter one) are on the screen.
  # Whitespace is dropped from both, since wrapping only moves it. bash 3.2's ${t: -40} is empty for short t: not used.
  local t s
  t=$(printf '%s' "$1" | tr -d '[:space:]')
  if [ "${#t}" -gt 40 ]; then t=${t:${#t}-40}; fi
  [ -n "$t" ] || return 1
  s=$(printf '%s' "$2" | tr -d '[:space:]')
  case $s in *"$t"*) return 0 ;; esac
  return 1
}

ho_deliver() {   # <agent> <text> -> 0 delivered | 1 undelivered | 2 refused
  local c0 vis
  c0=$(herdr agent get "$1" 2>/dev/null | jq -r '.result.agent.completion_seq // 0') || c0=0
  herdr agent prompt "$1" "$2" >/dev/null 2>&1 || return 2
  _ho_started "$1" "${c0:-0}" 10 && return 0
  # one Enter, only when our text is visibly typed in and no dialog is up (a blind Enter would answer it)
  [ "$(herdr agent get "$1" 2>/dev/null | jq -r '.result.agent.agent_status // empty')" != blocked ] || return 1
  vis=$(herdr agent read "$1" --source visible --lines 40 2>/dev/null) || return 1
  _ho_in_view "$2" "$vis" || return 1
  herdr agent send-keys "$1" enter >/dev/null 2>&1 || return 1
  _ho_started "$1" "${c0:-0}" 10
}
