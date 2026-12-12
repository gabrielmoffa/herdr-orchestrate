#!/usr/bin/env bash
# send.sh <to> "<note>"|<file>   queue a message; a detached waiter delivers a pointer when <to> is idle
# send.sh --kick <to>            start the waiter unless one is alive
# send.sh --waiter <to>          internal delivery loop
set -euo pipefail
_s=${BASH_SOURCE[0]}
while [ -L "$_s" ]; do
  _t=$(readlink "$_s")
  case $_t in /*) _s=$_t ;; *) _s=$(dirname "$_s")/$_t ;; esac
done
. "$(cd -P "$(dirname "$_s")" && pwd -P)/lib.sh"
SELF=$(cd -P "$(dirname "$_s")" && pwd -P)/$(basename "$_s")

die() { echo "send.sh: $*" >&2; exit 2; }
usage() { echo "usage: send.sh $*" >&2; exit 2; }

queue_of() {   # <to> -> queue dir; empty if the agent or its notes token is missing
  local notes
  notes=$(ho_token "$1" notes)
  [ -z "$notes" ] || echo "$notes/queue/$1"
}

alive() {   # <.waiter file>: its PID is a live send.sh waiter (empty/garbage/reused PID = dead)
  local p; p=$(cat "$1" 2>/dev/null) || return 1
  case $p in ''|*[!0-9]*) return 1 ;; esac
  case $(ps -p "$p" -o command= 2>/dev/null) in *--waiter*) return 0 ;; *) return 1 ;; esac
}

kick() {   # <to>
  local q; q=$(queue_of "$1")
  [ -n "$q" ] || return 0
  alive "$q/.waiter" && return 0
  ( nohup perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV' "$SELF" --waiter "$1" >/dev/null 2>&1 & )
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do   # return once it holds .waiter
    [ -s "$q/.waiter" ] && return 0
    sleep 0.1
  done
}

waiter() {   # <to>
  local to=$1 q f s base from rc
  q=$(queue_of "$to")
  [ -n "$q" ] || exit 0
  mkdir -p "$q/sent"
  acquire() {
    ( set -o noclobber; echo $$ > "$q/.waiter" ) 2>/dev/null && return 0
    mkdir "$q/.steal" 2>/dev/null || return 1   # one stale-lock remover at a time
    local ok=1
    if ! alive "$q/.waiter"; then
      rm -f "$q/.waiter"
      ( set -o noclobber; echo $$ > "$q/.waiter" ) 2>/dev/null && ok=0
    fi
    rmdir "$q/.steal"
    return $ok
  }
  release() { if [ "$(cat "$q/.waiter" 2>/dev/null)" = "$$" ]; then rm -f "$q/.waiter"; fi; }
  first() {   # f = the lowest-numbered pending note; numbers grow past 999 (1000-…), so compare them as numbers
    local g k min=
    f=
    for g in "$q"/[0-9]*-*.md; do
      [ -e "$g" ] || continue
      k=${g##*/}; k=${k%%-*}
      case $k in ''|*[!0-9]*) continue ;; esac
      k=$((10#$k))
      if [ -z "$min" ] || [ "$k" -lt "$min" ]; then min=$k f=$g; fi
    done
    return 0
  }
  acquire || exit 0
  trap release EXIT
  while :; do
    first
    if [ -z "$f" ]; then
      release; first
      [ -z "$f" ] && exit 0
      acquire || exit 0
      continue
    fi
    # wait until idle/done; a closed tab never wakes the wait, so poll and check the agent still exists
    until herdr agent wait "$to" --until idle --until done --timeout 2000 >/dev/null 2>&1; do
      herdr agent get "$to" >/dev/null 2>&1 || exit 0
    done
    base=${f##*/}
    s=$q/sent/$base
    mv "$f" "$s" 2>/dev/null || { [ -e "$f" ] && exit 1; continue; }   # gone = the tab pulled it itself: skip
    from=${base#*-}; from=${from%.md}
    rc=0
    ho_deliver "$to" "[from $from] New message, not a reply to anything you asked: read $s" || rc=$?
    if [ "$rc" = 1 ]; then mv "$s" "$q/UNDELIVERED-$base"; exit 0; fi
    if [ "$rc" = 2 ]; then mv "$s" "$f"; sleep 5; fi
  done
}

case ${1:-} in
  --kick) [ $# = 2 ] || usage '--kick <to>'; kick "$2"; exit 0 ;;
  --waiter) [ $# = 2 ] || usage '--waiter <to>'; waiter "$2"; exit 0 ;;
esac

[ $# = 2 ] || usage '<to> "<note>"|<file>'
to=$1 note=$2
me=$(ho_me)
[ -n "$me" ] || die 'caller has no herdr agent name'
if [ "$to" = orch ]; then
  to=$(ho_token "$HERDR_PANE_ID" orch)
  [ -n "$to" ] || die "no orch token on $me (herdr restarted? the watch tab re-sets it next tick)"
fi
ho_pane_of "$to" >/dev/null 2>&1 || die "no agent $to"
q=$(queue_of "$to")
[ -n "$q" ] || die "no notes token on $to (herdr restarted? the watch tab re-sets it next tick)"
mkdir -p "$q/sent"

n=0
for f in "$q"/[0-9]*-*.md "$q"/sent/[0-9]*-*.md "$q"/UNDELIVERED-[0-9]*-*.md; do   # %03d grows past 999: 1000-…
  [ -e "$f" ] || continue
  b=${f##*/}; b=${b#UNDELIVERED-}; b=${b%%-*}
  case $b in ''|*[!0-9]*) continue ;; esac
  b=$((10#$b))
  [ "$b" -gt "$n" ] && n=$b
done
tmp=$q/.tmp.$$
trap 'rm -f "$tmp"' EXIT
if [ -f "$note" ]; then cat "$note" > "$tmp" 2>/dev/null; else printf '%s' "$note" > "$tmp" 2>/dev/null; fi ||
  { echo "send.sh: cannot write $q" >&2; exit 1; }
while :; do
  n=$((n + 1))
  out=$q/$(printf '%03d' "$n")-$me.md
  ln "$tmp" "$out" 2>/dev/null && break   # atomic, never overwrites
  [ -e "$out" ] || { echo "send.sh: cannot write $out" >&2; exit 1; }
done
rm -f "$tmp"
kick "$to"
echo "$out"
