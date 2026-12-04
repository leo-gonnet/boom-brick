#!/usr/bin/env bash
# Export a release build of the game. Usage: tools/build.sh <preset>   (e.g. Linux)
set -euo pipefail
preset="${1:?usage: tools/build.sh <preset name from game/export_presets.cfg>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
path="$(awk -v p="$preset" '
  /^\[preset\.[0-9]+\]$/ {inp=0}
  $0=="name=\"" p "\"" {inp=1}
  inp && /^export_path=/ {gsub(/^export_path="|"$/, ""); print; exit}
' "$root/game/export_presets.cfg")"
[[ -n "$path" ]] || { echo "Unknown preset: $preset" >&2; exit 1; }
mkdir -p "$(dirname "$root/game/$path")"
godot --headless --path "$root/game" --export-release "$preset"
echo "Built: $(realpath "$root/game/$path")"
