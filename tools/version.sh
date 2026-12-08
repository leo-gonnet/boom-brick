#!/usr/bin/env bash
# Prints the build version from git, the only source of truth (never edited by hand).
#   tools/version.sh        -> 0.2.0 on a commit tagged v0.2.0; 0.2.0-5-g630c9d4 five commits later;
#                              "-dirty" appended when the work tree has uncommitted changes
#   tools/version.sh code   -> Android version code: the commit count, so it always goes up
# Only tags shaped vMAJOR.MINOR.PATCH count (not v0-legacy). Without one: 0.0.0-<commits>-g<hash>.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" == code ]]; then
	git rev-list --count HEAD
	exit 0
fi
if described="$(git describe --tags --match 'v[0-9]*.[0-9]*.[0-9]*' --dirty 2>/dev/null)"; then
	echo "${described#v}"
else
	dirty=""
	[[ -z "$(git status --porcelain)" ]] || dirty="-dirty"
	echo "0.0.0-$(git rev-list --count HEAD)-g$(git rev-parse --short HEAD)$dirty"
fi
