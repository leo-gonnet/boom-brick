#!/usr/bin/env bash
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
if [[ "$preset" == Android && "$mode" == release && -z "${GODOT_ANDROID_KEYSTORE_RELEASE_PATH:-}" ]]; then
  echo "Android release builds need a keystore: set GODOT_ANDROID_KEYSTORE_RELEASE_PATH," >&2
  echo "GODOT_ANDROID_KEYSTORE_RELEASE_USER and GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD (or use 'debug')." >&2
  exit 1
fi
mkdir -p "$(dirname "$root/game/$path")"
godot --headless --path "$root/game" --export-"$mode" "$preset"
echo "Built: $(realpath "$root/game/$path")"
