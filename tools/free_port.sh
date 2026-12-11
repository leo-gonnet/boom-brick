#!/usr/bin/env bash
# Usage: tools/free_port.sh   Prints a base port N where ports N to N+99 are all unused, for one test run.
# Random blocks, so test runs started at the same time almost never pick the same one.
set -euo pipefail
used="$(ss -Htuan 2>/dev/null | awk '{ n = split($5, a, ":"); print a[n] }' | sort -un)"
for _ in $(seq 1 50); do
	base=$((20000 + RANDOM % 400 * 100))
	if ! awk -v low="$base" -v high=$((base + 99)) '$1 >= low && $1 <= high { found = 1 } END { exit !found }' <<<"$used"; then
		echo "$base"
		exit 0
	fi
done
echo "free_port.sh: no free block of 100 ports found" >&2
exit 1
