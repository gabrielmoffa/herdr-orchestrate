#!/usr/bin/env bash
# tests/run.sh [area...] : runs tests/test-<area>.sh (default all). t_* always; tc_* when HO_TEST_CLAUDE=1.
# Default-deny herdr BEFORE sourcing anything: only sandbox_start may point it at a server.
export HERDR_SOCKET_PATH=/nonexistent/ho-test.sock
unset HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID

here=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
. "$here/lib.sh"
trap 'sandbox_stop; rm -rf "$HO_TMP"' EXIT
trap 'exit 130' INT TERM

areas=("$@")
if [ ${#areas[@]} -eq 0 ]; then
  for f in "$here"/test-*.sh; do a=${f##*/test-}; areas+=("${a%.sh}"); done
fi

pass=0 fail=0
for area in "${areas[@]}"; do
  if ! . "$here/test-$area.sh"; then
    echo "FAIL $area: cannot load tests/test-$area.sh"; fail=$((fail + 1)); continue
  fi
  pat='^t_'; [ "${HO_TEST_CLAUDE:-}" = 1 ] && pat='^tc?_'
  for t in $(declare -F | awk '{print $3}' | grep -E "$pat"); do
    rc=0; out=$( set -e; "$t" 2>&1 ) || rc=$?
    if [ "$rc" = 0 ]; then echo "PASS $t"; pass=$((pass + 1))
    else echo "FAIL $t: $(printf '%s' "$out" | tr '\n' '|')"; fail=$((fail + 1)); fi
    fake_cleanup
  done
  unset -f $(declare -F | awk '{print $3}' | grep -E '^tc?_')
  sandbox_stop
done
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
