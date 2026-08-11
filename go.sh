#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

exec /Applications/Godot_mono.app/Contents/MacOS/Godot \
  --path "$script_dir/godot" \
  "$@"
