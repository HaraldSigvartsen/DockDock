#!/bin/bash
# Runs the self-test once at a time across all worktrees/agents (idle-budget checks are timing-sensitive and
# flake when two self-tests or renders run together). Usage: Tools/selftest.sh [path/to/DockDock.app]
LOCK=/tmp/dockdock-selftest.lock
while ! mkdir "$LOCK" 2>/dev/null; do
  # A lock older than 15 minutes belongs to a dead run.
  if [ -d "$LOCK" ] && [ $(( $(date +%s) - $(stat -f %m "$LOCK") )) -gt 900 ]; then rmdir "$LOCK" 2>/dev/null; fi
  sleep 5
done
trap 'rmdir "$LOCK" 2>/dev/null' EXIT
D=$(mktemp -d)
DOCKDOCK_SUPPORT_DIR="$D" "${1:-build/DockDock.app}/Contents/MacOS/DockDock" --selftest
