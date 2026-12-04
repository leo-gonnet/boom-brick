#!/usr/bin/env bash
# Export the game. Usage: tools/build.sh <preset> [release|debug]   (e.g. Linux, Android debug)
# Android release builds need a private release keystore; use debug until one exists.
set -euo pipefail
preset="${1:?usage: tools/build.sh <preset name from game/export_presets.cfg> [release|debug]}"
mode="${2:-release}"
[[ "$mode" == release || "$mode" == debug ]] || { echo "Mode must be release or debug" >&2; exit 1; }
root="$(cd "$(dirname "$0")/.." && pwd)"
path="$(awk -v p="$preset" '
  /^\[preset\.[0-9]+\]$/ {inp=0}
  $0=="name=\"" p "\"" {inp=1}
  inp && /^export_path=/ {gsub(/^export_path="|"$/, ""); print; exit}
' "$root/game/export_presets.cfg")"
[[ -n "$path" ]] || { echo "Unknown preset: $preset" >&2; exit 1; }
mkdir -p "$(dirname "$root/game/$path")"
godot --headless --path "$root/game" --export-"$mode" "$preset"
echo "Built: $(realpath "$root/game/$path")"
