#!/usr/bin/env bash
# orch-wait.sh --space <ws>   poll herdr (zero tokens) and exit 0 only when a watched tab needs the orch
# Run with Bash run_in_background. Prints WAKE <agent> <reason> / STALE <watch> ... lines, one per event.
set -euo pipefail
_s=${BASH_SOURCE[0]}
while [ -L "$_s" ]; do
  _t=$(readlink "$_s")
  case $_t in /*) _s=$_t ;; *) _s=$(dirname "$_s")/$_t ;; esac
done
. "$(cd -P "$(dirname "$_s")" && pwd -P)/lib.sh"

die() { echo "orch-wait.sh: $*" >&2; exit 2; }

[ $# = 2 ] && [ "$1" = --space ] || { echo "usage: orch-wait.sh --space <ws>" >&2; exit 2; }
space=$2
ho_load_config
me=$(ho_me)
[ -n "$me" ] || die 'caller has no herdr agent name'
N=$(ho_token "$me" notes)
[ -n "$N" ] || die "no notes token on $me"
S=$N/.orch-wait
mkdir -p "$S"
poll=${HO_POLL_SECS:-15}
stale=$(( 2 * $(ho_ms "$WATCH_EVERY") / 1000 ))

alive() {   # <.pid file>: its PID is a live orch-wait.sh (empty/garbage/reused PID = dead)
  local p; p=$(cat "$1" 2>/dev/null) || return 1
  case $p in ''|*[!0-9]*) return 1 ;; esac
  case $(ps -p "$p" -o command= 2>/dev/null) in *orch-wait.sh*) return 0 ;; *) return 1 ;; esac
}
lock() {
  ( set -o noclobber; echo $$ > "$S/.pid" ) 2>/dev/null && return 0
  mkdir "$S/.steal" 2>/dev/null || return 1   # one stale-lock remover at a time
  local ok=1
  if ! alive "$S/.pid"; then
    rm -f "$S/.pid"
    ( set -o noclobber; echo $$ > "$S/.pid" ) 2>/dev/null && ok=0
  fi
  rmdir "$S/.steal"
  return $ok
}
sp=
release() {
  [ -z "$sp" ] || kill "$sp" 2>/dev/null || true
  if [ "$(cat "$S/.pid" 2>/dev/null)" = "$$" ]; then rm -f "$S/.pid"; fi
}

lock || { echo "ALREADY ARMED $(cat "$S/.pid")"; exit 0; }
trap release EXIT
trap 'exit 143' TERM INT HUP

wfield() { sed -n "s/^$1=//p" "$S/_watch" 2>/dev/null || true; }

watch_check() {   # <listed name or empty> <status> <seq>; appends to $out
  local now wn seq tick reason r
  now=$(date +%s)
  if [ -n "$1" ]; then
    wn=$1; seq=$(wfield seq); tick=$(wfield tick); reason=$(wfield reason)
    if [ "$(wfield name)" != "$1" ]; then tick=$now; seq=$3; reason=
    else
      case $2 in working) tick=$now; seq=$3 ;; *) if [ "$3" != "$seq" ]; then tick=$now; seq=$3; fi ;; esac
    fi
  else
    wn=$(wfield name); [ -n "$wn" ] || return 0   # never seen: nothing to age
    seq=$(wfield seq); tick=$(wfield tick); reason=$(wfield reason)
  fi
  r=
  if [ $((now - tick)) -gt "$stale" ]; then r="STALE $wn no tick for 2x$WATCH_EVERY"; fi
  printf 'name=%s\nseq=%s\ntick=%s\nreason=%s\n' "$wn" "$seq" "$tick" "$r" > "$S/_watch"
  if [ -n "$r" ] && [ "$r" != "$reason" ]; then out="$out$r"$'\n'; fi
}

while :; do
  a=$(herdr agent list 2>/dev/null) && p=$(herdr pane list 2>/dev/null) &&
  rows=$(jq -nr --arg ws "$space" --arg me "$me" --arg self "${HERDR_PANE_ID:-}" \
    --argjson a "$a" --argjson p "$p" '
    ($p.result.panes | map({key: .pane_id, value: (.tokens // {})}) | from_entries) as $tk
    | $a.result.agents[]
    | select(.name != null and .pane_id != $self)
    | ($tk[.pane_id] // {}) as $t
    | select(((.workspace_id == $ws) and (($t.owns // "") != "")) or (($t.orch // "") == $me))
    | [.name, .agent_status, (.completion_seq // 0), ($t.phase // "-"), ($t.ask // "")] | @tsv' 2>/dev/null) ||
    { sleep "$poll" & sp=$!; wait "$sp" || true; continue; }   # herdr unreachable: stay silent
  out= wname= wst= wseq=
  while IFS=$'\t' read -r name st seq phase ask; do
    [ -n "$name" ] || continue
    case $name in *-watch) wname=$name wst=$st wseq=$seq ;; esac
    case $st in idle|done) ;; *) continue ;; esac
    rep=
    [ ! -r "$N/reports/$name.md" ] || IFS= read -r rep < "$N/reports/$name.md" || true
    oask=$(sed -n 1p "$S/$name" 2>/dev/null) || oask=
    orep=$(sed -n 2p "$S/$name" 2>/dev/null) || orep=
    printf '%s\n%s\n' "$ask" "$rep" > "$S/$name"   # last ask / report line 1, recorded on every evaluation
    if [ -n "$ask" ] && [ "$ask" != "$oask" ]; then out="${out}WAKE $name ask: $ask"$'\n'; fi
    if [ "$rep" != "$orep" ]; then
      case $rep in
        NEEDS-USER*|BLOCKED*) out="${out}WAKE $name $rep"$'\n' ;;
        DONE*) [ "$phase" = pr ] || out="${out}WAKE $name $rep"$'\n' ;;
      esac
    fi
  done <<<"$rows"
  watch_check "$wname" "$wst" "$wseq"
  if [ -n "$out" ]; then printf '%s' "$out"; exit 0; fi
  sleep "$poll" & sp=$!; wait "$sp" || true
done
