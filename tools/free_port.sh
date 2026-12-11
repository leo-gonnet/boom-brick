#!/usr/bin/env bash
# Usage: source tools/free_port.sh; free_port   Sets PORT to a base port N where ports N to N+99 are unused.
# Blocks stay below 32768, where Linux picks its own outgoing ports.
# Each block has a lock file, held until the caller and every program it started have exited:
# test runs started at the same time never share a block.
free_port() {
	local used base lock fd
	used="$(ss -Htuan 2>/dev/null | awk '{ n = split($5, a, ":"); print a[n] }' | sort -un)"
	for _ in $(seq 1 50); do
		base=$((10000 + RANDOM % 227 * 100))
		if awk -v low="$base" -v high=$((base + 99)) '$1 >= low && $1 <= high { found = 1 } END { exit !found }' <<<"$used"; then
			continue
		fi
		lock="${TMPDIR:-/tmp}/boom-brick-port-$base.lock"
		exec {fd}>>"$lock"
		if flock -n "$fd"; then
			PORT="$base"
			return 0
		fi
		exec {fd}>&-
	done
	echo "free_port: no free block of 100 ports found" >&2
	return 1
}
