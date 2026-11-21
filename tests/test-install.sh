# install.sh tests. Every test runs with HOME=<tmp> and the stub herdr; the real ~/.claude and ~/.config/herdr must not change.

_real_sum() {
  local f
  for f in "$REAL_HOME/.claude/settings.json" "$REAL_HOME/.config/herdr/config.toml"; do
    stat -f '%m %z' "$f" 2>&1
    cksum < "$f" 2>&1
  done
}

_inst_setup() {
  REAL_HOME=$HOME
  REAL_SUM=$(_real_sum)
  HOME=$(mktemp -d "$HO_TMP/home.XXXXXX")
  export HOME
  unset HERDR_CONFIG_PATH FAKE_HERDR_CHECK
  export FAKE_HERDR_LOG=$HO_TMP/herdr.log
  : > "$FAKE_HERDR_LOG"
  export PATH="$HO_REPO/tests/bin-herdr:$HO_REPO/tests/bin-claude:$PATH"
  CFG=$HOME/.config/herdr/config.toml
  SET=$HOME/.claude/settings.json
}

_inst_end() {   # the real files are untouched
  assert_eq "$REAL_SUM" "$(_real_sum)" "real ~/.claude or ~/.config/herdr changed"
}

_inst() {   # args to install.sh -> RC, OUT, ERR
  RC=0
  OUT=$("$HO_REPO/install.sh" "$@" 2>"$HO_TMP/inst.err") || RC=$?
  ERR=$(cat "$HO_TMP/inst.err")
}

_put_cfg() { mkdir -p "$(dirname "$CFG")"; printf '%b' "$1" > "$CFG"; }
_count() { grep -c -- "$1" "$2" || true; }
_baks() { ls "$HOME/.claude/settings.json.bak-"* "$HOME/.config/herdr/config.toml.bak-"* 2>/dev/null || true; }
_herdr_ok() { HERDR_CONFIG_PATH=$1 command herdr config check >/dev/null 2>&1; }
_ours() { sed "s#__REPO__#$HO_REPO#" "$HO_REPO/claude/settings.json" | jq -c .; }

t_install_fresh_home() {
  _inst_setup
  _inst
  assert_eq 0 "$RC" "$ERR"
  assert_eq "$HO_REPO/skill" "$(readlink "$HOME/.claude/skills/herdr-orchestrate")"
  assert_eq "$HO_REPO/skill/scripts/orch" "$(readlink "$HOME/.local/bin/orch")"
  assert_eq "$(_ours)" "$(jq -c . "$SET")"
  cmp "$HO_REPO/herdr/card.toml" "$CFG"
  _herdr_ok "$CFG"
  grep -q 'server reload-config' "$FAKE_HERDR_LOG"
  assert_eq "" "$(_baks)"
  _inst_end
}

t_install_preserves_settings() {
  _inst_setup
  mkdir -p "$HOME/.claude"
  echo '{"model":"x","hooks":{"SessionStart":[1]}}' > "$SET"
  cp "$SET" "$HO_TMP/orig.json"
  _inst
  assert_eq 0 "$RC" "$ERR"
  assert_eq x "$(jq -r .model "$SET")"
  assert_eq '{"SessionStart":[1]}' "$(jq -c .hooks "$SET")"
  assert_eq "$(_ours | jq -c .statusLine)" "$(jq -c .statusLine "$SET")"
  cmp "$HO_TMP/orig.json" "$(ls "$SET".bak-* | head -1)"
  assert_eq 1 "$(ls "$SET".bak-* | wc -l | tr -d ' ')"
  _inst_end
}

t_install_stops_on_foreign_statusline() {
  _inst_setup
  mkdir -p "$HOME/.claude"
  echo '{"statusLine":{"type":"command","command":"/other.sh"}}' > "$SET"
  cp "$SET" "$HO_TMP/orig.json"
  _inst
  assert_eq 3 "$RC"
  assert_match 'merge by hand' "$ERR"
  cmp "$HO_TMP/orig.json" "$SET"
  assert_no_file "$HOME/.local/bin/orch"
  assert_no_file "$HOME/.claude/skills/herdr-orchestrate"
  assert_no_file "$CFG"
  _inst_end
}

t_install_stops_on_real_skill_dir() {
  _inst_setup
  mkdir -p "$HOME/.claude/skills/herdr-orchestrate"
  echo mine > "$HOME/.claude/skills/herdr-orchestrate/f"
  _inst
  assert_eq 3 "$RC"
  assert_match 'merge by hand' "$ERR"
  [ ! -L "$HOME/.claude/skills/herdr-orchestrate" ]
  assert_eq mine "$(cat "$HOME/.claude/skills/herdr-orchestrate/f")"
  assert_no_file "$HOME/.local/bin/orch"
  assert_no_file "$SET"
  assert_no_file "$CFG"
  _inst_end
}

t_install_herdr_no_ui() {
  _inst_setup
  _put_cfg '[theme]\nname = "catppuccin"\n'
  _inst
  assert_eq 0 "$RC" "$ERR"
  assert_eq 1 "$(_count '^\[theme\]$' "$CFG")"
  assert_eq 1 "$(_count '^\[ui\]$' "$CFG")"
  assert_eq 1 "$(_count '^\[ui.sidebar.agents\]$' "$CFG")"
  grep -q '^agent_panel_sort = "priority"$' "$CFG"
  grep -q '^name = "catppuccin"$' "$CFG"
  _herdr_ok "$CFG"
  assert_eq 1 "$(ls "$CFG".bak-* | wc -l | tr -d ' ')"
  _inst_end
}

t_install_herdr_ui_merge() {
  _inst_setup
  _put_cfg '[ui]\nsidebar_width = 40\n[keys]\nprefix = "ctrl+b"\n'
  _inst
  assert_eq 0 "$RC" "$ERR"
  assert_match 'kept your ui.sidebar_width = 40' "$OUT"
  assert_eq 1 "$(_count '^\[ui\]$' "$CFG")"
  assert_eq 1 "$(_count 'sidebar_width' "$CFG")"
  grep -q '^sidebar_width = 40$' "$CFG"
  assert_eq '[ui]|agent_panel_sort = "priority"|sidebar_width = 40|[keys]' "$(sed -n '1,4p' "$CFG" | tr '\n' '|' | sed 's/|$//')"
  assert_eq 1 "$(_count '^\[ui.sidebar.agents\]$' "$CFG")"
  _herdr_ok "$CFG"
  _inst_end
}

t_install_herdr_rows_conflict() {
  _inst_setup
  _put_cfg '[ui.sidebar.agents]\nrows = [["tab"]]\n'
  cp "$CFG" "$HO_TMP/orig.toml"
  _inst
  assert_eq 3 "$RC"
  assert_match 'merge by hand' "$ERR"
  cmp "$HO_TMP/orig.toml" "$CFG"
  assert_no_file "$HOME/.local/bin/orch"
  assert_eq "" "$(_baks)"
  _inst_end
}

t_install_bad_merge_aborts() {
  _inst_setup
  _put_cfg '[theme]\nname = "catppuccin"\n'
  cp "$CFG" "$HO_TMP/orig.toml"
  FAKE_HERDR_CHECK=fail _inst
  assert_eq 1 "$RC"
  cmp "$HO_TMP/orig.toml" "$CFG"
  assert_eq "" "$(_baks)"
  ! grep -q 'reload-config' "$FAKE_HERDR_LOG"
  _inst_end
}

t_install_idempotent() {
  _inst_setup
  _put_cfg '[ui]\nsidebar_width = 40\n'
  _inst
  assert_eq 0 "$RC" "$ERR"
  local before after baks
  baks=$(_baks)
  before=$(cd "$HOME" && find . -type f -o -type l | sort | xargs -I{} sh -c 'cksum "{}"; ls -ld "{}"' 2>&1)
  : > "$FAKE_HERDR_LOG"
  _inst
  assert_eq 0 "$RC" "$ERR"
  assert_eq "" "$(printf '%s\n' "$OUT" | grep -v '^ok: ' || true)"
  assert_match '^ok: ' "$OUT"
  ! grep -q 'reload-config' "$FAKE_HERDR_LOG"
  after=$(cd "$HOME" && find . -type f -o -type l | sort | xargs -I{} sh -c 'cksum "{}"; ls -ld "{}"' 2>&1)
  assert_eq "$before" "$after"
  assert_eq "$baks" "$(_baks)" "new backup"
  assert_eq 1 "$(printf '%s\n' "$baks" | wc -l | tr -d ' ')"   # the first run backed up the config only
  _inst_end
}

t_install_dry_run_writes_nothing() {
  _inst_setup
  _put_cfg '[theme]\nname = "catppuccin"\n'
  mkdir -p "$HOME/.claude"
  echo '{"model":"x"}' > "$SET"
  local before after
  before=$(cd "$HOME" && find . | sort | xargs -I{} sh -c 'cksum "{}" 2>&1; ls -ld "{}"')
  _inst --dry-run
  assert_eq 0 "$RC" "$ERR"
  assert_match 'would' "$OUT"
  assert_match '\+agent_panel_sort' "$OUT"
  after=$(cd "$HOME" && find . | sort | xargs -I{} sh -c 'cksum "{}" 2>&1; ls -ld "{}"')
  assert_eq "$before" "$after"
  _inst_end
}

t_install_missing_jq() {
  _inst_setup
  local nojq=$HO_TMP/nojq
  mkdir -p "$nojq"
  RC=0
  ERR=$(PATH=$nojq /bin/bash "$HO_REPO/install.sh" 2>&1 >/dev/null) || RC=$?
  assert_eq 1 "$RC"
  assert_match 'jq' "$ERR"
  assert_no_file "$HOME/.local/bin/orch"
  _inst_end
}

t_install_orch_symlink_runs() {
  _inst_setup
  _inst
  assert_eq 0 "$RC" "$ERR"
  assert_eq "HO_SKILL=$HO_REPO/skill" "$("$HOME/.local/bin/orch" | tail -1)"
  _inst_end
}
