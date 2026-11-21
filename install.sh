#!/usr/bin/env bash
# install.sh [--dry-run]   link the skill and the orch launcher, merge the status line and the herdr card.
# Idempotent. Backs up each file it changes. Checks everything first; changes nothing if any check fails.
# Exit: 0 ok · 1 missing tool or herdr rejects the merge · 2 usage · 3 a target needs a hand merge.
set -euo pipefail

dry=0
case "${1:-}" in
  "") ;;
  --dry-run) dry=1 ;;
  *) echo "usage: install.sh [--dry-run]" >&2; exit 2 ;;
esac
[ $# -le 1 ] || { echo "usage: install.sh [--dry-run]" >&2; exit 2; }

for c in jq herdr claude; do
  command -v "$c" >/dev/null 2>&1 || { echo "install: $c not found on PATH" >&2; exit 1; }
done

case $0 in */*) here=${0%/*} ;; *) here=. ;; esac
repo=$(cd -P "$here" && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/ho-install.XXXXXX")
trap 'rm -rf "$T"' EXIT
ts=$(date +%Y%m%d-%H%M%S)

conflict() { echo "install: $1: $2; merge by hand" >&2; exit 3; }

# ---- preflight: decide everything, write nothing under $HOME ----

link_check() {   # <link> <target> -> LINK_ST=ok|new, or exit 3
  if [ -L "$1" ]; then
    [ "$(readlink "$1")" = "$2" ] || conflict "$1" "is a symlink to $(readlink "$1"), not $2"
    LINK_ST=ok
  elif [ -e "$1" ]; then
    conflict "$1" "exists and is not our symlink"
  else
    LINK_ST=new
  fi
}

skill_link=$HOME/.claude/skills/herdr-orchestrate skill_to=$repo/skill
orch_link=$HOME/.local/bin/orch orch_to=$repo/skill/scripts/orch
link_check "$skill_link" "$skill_to"; skill_st=$LINK_ST
link_check "$orch_link" "$orch_to"; orch_st=$LINK_ST

# settings.json
sfile=$HOME/.claude/settings.json
want=$(jq -c --arg r "$repo" '.statusLine.command |= sub("__REPO__"; $r) | .statusLine' "$repo/claude/settings.json")
if [ ! -e "$sfile" ]; then
  s_st=create
  jq -n --argjson s "$want" '{statusLine: $s}' > "$T/settings.json"
else
  jq -e 'type == "object"' "$sfile" >/dev/null 2>&1 || conflict "$sfile" "is not a JSON object"
  if jq -e 'has("statusLine")' "$sfile" >/dev/null; then
    jq -e --argjson s "$want" '.statusLine == $s' "$sfile" >/dev/null \
      || conflict "$sfile" "already has a different statusLine"
    s_st=ok
  else
    s_st=merge
    jq --argjson s "$want" '. + {statusLine: $s}' "$sfile" > "$T/settings.json"
  fi
fi

# herdr config: text merge of herdr/card.toml (top-level tables only)
card=$repo/herdr/card.toml
hfile=${HERDR_CONFIG_PATH:-$HOME/.config/herdr/config.toml}
re_ui='^\[ui\][[:space:]]*(#.*)?$'
re_agents='^\[ui\.sidebar\.agents\][[:space:]]*(#.*)?$'
re_sidebar='^\[ui\.sidebar\]'
re_dotted='^ui[[:space:]]*\.'
re_inline='^ui[[:space:]]*=[[:space:]]*\{'
re_key='^(agent_panel_sort|sidebar_width)[[:space:]]*=[[:space:]]*(.*[^[:space:]])[[:space:]]*$'

agents_of() { awk '/^\[ui\.sidebar\.agents\][ \t]*(#.*)?$/{on=1; print; next} on&&/^\[/{exit} on{print}' "$1"; }
cardkey() { sed -n "s/^$1[[:space:]]*=[[:space:]]*//p" "$card"; }

has_ui=0 has_agents=0 in= kept= missing=
sort_has=0 sort_val= width_has=0 width_val=
: > "$T/config.toml"
if [ -e "$hfile" ]; then
  cp "$hfile" "$T/config.toml"
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in
      "["*)
        in=other
        if [[ $line =~ $re_ui ]]; then in=ui; has_ui=1
        elif [[ $line =~ $re_agents ]]; then has_agents=1
        elif [[ $line =~ $re_sidebar ]]; then conflict "$hfile" "has a [ui.sidebar] table"
        fi ;;
      *)
        if [[ $line =~ $re_dotted ]]; then conflict "$hfile" "has a dotted ui. key"
        elif [[ $line =~ $re_inline ]]; then conflict "$hfile" "has ui = { ... }"
        elif [ "$in" = ui ] && [[ $line =~ $re_key ]]; then
          if [ "${BASH_REMATCH[1]}" = sidebar_width ]; then
            [ "$width_has" = 1 ] || { width_has=1; width_val=${BASH_REMATCH[2]}; }
          else
            [ "$sort_has" = 1 ] || { sort_has=1; sort_val=${BASH_REMATCH[2]}; }
          fi
        fi ;;
    esac
  done < "$hfile"
  if [ "$has_agents" = 1 ] && [ "$(agents_of "$hfile")" != "$(agents_of "$card")" ]; then
    conflict "$hfile" "has a [ui.sidebar.agents] table that is not ours"
  fi
fi

append_file() {   # <file>: add it to the candidate, after a blank line if the candidate has content
  if [ -s "$T/config.toml" ]; then
    [ -z "$(tail -c1 "$T/config.toml")" ] || echo >> "$T/config.toml"
    [ -z "$(tail -n1 "$T/config.toml")" ] || echo >> "$T/config.toml"
  fi
  cat "$1" >> "$T/config.toml"
}

if [ "$has_ui" = 0 ]; then
  if [ "$has_agents" = 0 ]; then
    append_file "$card"
  else
    awk '/^\[ui\.sidebar\.agents\]/{exit} {print}' "$card" > "$T/card.ui"
    append_file "$T/card.ui"
  fi
else
  ours_sort=$(cardkey agent_panel_sort) ours_width=$(cardkey sidebar_width)
  [ "$sort_has" = 1 ] || missing="${missing}agent_panel_sort = $ours_sort"$'\n'
  [ "$width_has" = 1 ] || missing="${missing}sidebar_width = $ours_width"$'\n'
  [ "$sort_has" = 0 ] || [ "$sort_val" = "$ours_sort" ] || kept="${kept}kept your ui.agent_panel_sort = $sort_val"$'\n'
  [ "$width_has" = 0 ] || [ "$width_val" = "$ours_width" ] || kept="${kept}kept your ui.sidebar_width = $width_val"$'\n'
  if [ -n "$missing" ]; then
    done_ui=0
    : > "$T/merged"
    while IFS= read -r line || [ -n "$line" ]; do
      printf '%s\n' "$line" >> "$T/merged"
      if [ "$done_ui" = 0 ] && [[ $line =~ $re_ui ]]; then printf '%s' "$missing" >> "$T/merged"; done_ui=1; fi
    done < "$T/config.toml"
    mv "$T/merged" "$T/config.toml"
  fi
  if [ "$has_agents" = 0 ]; then
    agents_of "$card" > "$T/card.agents"
    append_file "$T/card.agents"
  fi
fi

if [ -e "$hfile" ] && cmp -s "$T/config.toml" "$hfile"; then
  h_st=ok
else
  h_st=merge
  if ! HERDR_CONFIG_PATH="$T/config.toml" herdr config check >"$T/check.out" 2>&1; then
    cat "$T/check.out" >&2
    echo "install: herdr config check rejected the merged config; nothing was changed" >&2
    exit 1
  fi
fi

# ---- apply (or describe, with --dry-run) ----

case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "install: warning: $HOME/.local/bin is not on PATH; add it to run 'orch'" >&2 ;; esac

do_link() {   # <state> <link> <target>
  if [ "$1" = ok ]; then echo "ok: $2 (already)"; return; fi
  if [ "$dry" = 1 ]; then echo "would link $2 -> $3"; return; fi
  mkdir -p "$(dirname "$2")"
  ln -s "$3" "$2"
  echo "linked $2 -> $3"
}

write_file() {   # <new> <dest>: back up an existing dest, then replace it
  mkdir -p "$(dirname "$2")"
  if [ -e "$2" ]; then cp -p "$2" "$2.bak-$ts"; fi
  cp "$T/$1" "$2.new.$$"
  mv "$2.new.$$" "$2"
}

do_link "$skill_st" "$skill_link" "$skill_to"
do_link "$orch_st" "$orch_link" "$orch_to"

case $s_st in
  ok) echo "ok: statusLine (already)" ;;
  *)
    if [ "$dry" = 1 ]; then echo "would add statusLine to $sfile"
    else write_file settings.json "$sfile"; echo "added statusLine"; fi ;;
esac

if [ "$h_st" = ok ]; then
  echo "ok: herdr card (already)"
else
  [ -z "$kept" ] || printf '%s' "$kept"
  if [ "$dry" = 1 ]; then
    echo "would merge herdr card into $hfile"
    echo "would reload herdr"
  else
    write_file config.toml "$hfile"
    echo "merged herdr card"
    if herdr server reload-config >/dev/null 2>&1; then echo "reloaded herdr"
    else echo "install: warning: herdr server reload-config failed (is the server running?); restart herdr to load the card" >&2; fi
  fi
fi

if [ "$dry" = 1 ]; then
  if [ "$s_st" != ok ]; then
    if [ -e "$sfile" ]; then diff -u "$sfile" "$T/settings.json" || true; else diff -u /dev/null "$T/settings.json" || true; fi
  fi
  if [ "$h_st" != ok ]; then
    if [ -e "$hfile" ]; then diff -u "$hfile" "$T/config.toml" || true; else diff -u /dev/null "$T/config.toml" || true; fi
  fi
fi
