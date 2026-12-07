#!/usr/bin/env bash
# Run from a folder that holds project directories; flags code that is not on GitHub.
set -euo pipefail

echo "Scanning $(pwd)..."
status=0
for dir in */; do
	name="${dir%/}"
	if [ ! -d "$dir.git" ]; then
		echo "🚫 $name - not a Git repo (code here is not tracked anywhere)"
		status=1
		continue
	fi
	if ! git -C "$dir" remote get-url origin >/dev/null 2>&1; then
		echo "⚠️  $name - no origin remote"
		status=1
	fi
	if [ -n "$(git -C "$dir" log --branches --not --remotes --oneline 2>/dev/null)" ]; then
		echo "⚠️  $name - has unpushed commits"
		status=1
	fi
	if [ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]; then
		echo "⚠️  $name - has uncommitted changes"
		status=1
	fi
done
exit $status
