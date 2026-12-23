#!/usr/bin/env bash
# Check that every organization in access/allowed-orgs.txt exists on GitHub with
# exactly that spelling, because Coder compares names case-sensitively.
# Usage: scripts/check-allowed-orgs.sh [list file]     needs gh and GH_TOKEN

set -euo pipefail

file="${1:-access/allowed-orgs.txt}"

# This also checks the format, duplicates and required organizations
CONFIG_DIR=/nonexistent "$(dirname "$0")/update-allowed-orgs" --check --file "$file" > /dev/null

failed=false
while IFS= read -r org; do
  if ! login=$(gh api "orgs/${org}" --jq .login 2>&1); then
    echo "Error: could not find the organization ${org}: ${login}" >&2
    failed=true
  elif [ "$login" != "$org" ]; then
    echo "Error: GitHub spells ${org} as ${login}" >&2
    failed=true
  fi
done < <(sed -E 's/#.*//; s/[[:space:]]//g; /^$/d' "$file")

if [ "$failed" = "true" ]; then
  exit 1
fi
echo "Every organization exists"
