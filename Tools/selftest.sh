#!/bin/bash
# Runs the self-test and prints a one-line summary and the list of FAILs at the end. Usage:
#   Tools/selftest.sh [path/to/DockDock.app]
#
# Two passes, both in throwaway support folders:
#   1. the logic checks (--selftest-group=logic): no lock, so several agents can run them at once;
#   2. the timing checks (--selftest-group=timing: the idle budgets), one at a time across all worktrees/agents under
#      a lock, because they measure the app's own CPU, wakeups and frames and a second heavy run still disturbs them.
# `DockDock --selftest` on its own (no group) runs everything in one go and is what the autopilot gate prints PASS for.
# On CI (CI=true) the checks that need a display or timing are skipped by the app and listed in the log.
APP="${1:-build/DockDock.app}"
BIN="$APP/Contents/MacOS/DockDock"
LOCK=/tmp/dockdock-selftest.lock
LOG=$(mktemp -t dockdock-selftest)
START=$(date +%s)
rc=0

run_pass() {   # $1 = group
  local d; d=$(mktemp -d)
  DOCKDOCK_SUPPORT_DIR="$d" "$BIN" --selftest "--selftest-group=$1" 2>&1 | tee -a "$LOG"
  [ "${PIPESTATUS[0]}" -eq 0 ] || rc=1
  rm -rf "$d"
}

echo "== logic checks =="
run_pass logic

if [ "$CI" = "true" ]; then
  echo "== timing checks: skipped on CI (the app lists what else it skips) =="
  fail=$(grep -c '^FAIL ' "$LOG"); ok=$(grep -c '^ok ' "$LOG"); skip=$(grep -c '^skip ' "$LOG")
  [ "$fail" -gt 0 ] && { echo "FAILED checks:"; grep '^FAIL ' "$LOG" | sed 's/^/  /'; }
  if [ "$rc" -eq 0 ] && [ "$fail" -eq 0 ] && grep -q '^selftest: PASS' "$LOG"; then
    echo "selftest: PASS on CI, logic checks only ($ok ok, $fail failed, $skip skipped, $(( $(date +%s) - START ))s)"; exit 0
  fi
  echo "selftest: FAIL on CI ($ok ok, $fail failed, $skip skipped)"; exit 1
fi
echo "== timing checks (waiting for the machine-wide lock) =="
while ! mkdir "$LOCK" 2>/dev/null; do
  # A lock older than 15 minutes belongs to a dead run.
  if [ -d "$LOCK" ] && [ $(( $(date +%s) - $(stat -f %m "$LOCK") )) -gt 900 ]; then rmdir "$LOCK" 2>/dev/null; fi
  sleep 3
done
trap 'rmdir "$LOCK" 2>/dev/null' EXIT
run_pass timing
rmdir "$LOCK" 2>/dev/null; trap - EXIT

# Summary: a pass needs both passes to exit 0 and each to have printed its PASS line.
ok=$(grep -c '^ok ' "$LOG"); fail=$(grep -c '^FAIL ' "$LOG"); skip=$(grep -c '^skip ' "$LOG")
passes=$(grep -c '^selftest: PASS' "$LOG")
secs=$(( $(date +%s) - START ))
echo
if [ "$fail" -gt 0 ]; then
  echo "FAILED checks:"
  grep '^FAIL ' "$LOG" | sed 's/^/  /'
fi
if [ "$rc" -eq 0 ] && [ "$fail" -eq 0 ] && [ "$passes" -eq 2 ]; then
  echo "selftest: PASS ($ok ok, $fail failed, $skip skipped, ${secs}s)"
  rm -f "$LOG"
  exit 0
fi
echo "selftest: FAIL ($ok ok, $fail failed, $skip skipped, ${secs}s; log $LOG)"
exit 1
