#!/usr/bin/env bash
# Fail with the setup step that failed inside a CI workspace.
#
# The startup script always exits 0 and records each step in
# ~/SETUP_STATUS.txt, so without this check a failed setup shows up later as
# an unrelated error, such as a missing web root.
#
# Usage:
#   ci-check-setup-status.sh <workspace-name>
#
# Run it after `coder ssh --wait=yes`, when the startup script has finished.
set -euo pipefail

WORKSPACE="${1:?usage: ci-check-setup-status.sh <workspace-name>}"

if ! status=$(coder ssh "$WORKSPACE" -- cat /home/coder/SETUP_STATUS.txt); then
  echo "::error::Could not read SETUP_STATUS.txt in $WORKSPACE"
  exit 1
fi
status=${status//$'\r'/}
echo "$status"

if failed=$(grep '^✗' <<<"$status"); then
  while IFS= read -r line; do
    echo "::error::Workspace setup failed: ${line#✗ }"
  done <<<"$failed"
  exit 1
fi
if ! grep -q '^Completed:' <<<"$status"; then
  echo "::error::Workspace setup did not finish"
  exit 1
fi
