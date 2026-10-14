#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

source "$script_dir/godot/scripts/find_godot.sh"

# Refresh imported assets and script classes after pulls before starting the game.
"$godot_bin" --headless --path "$script_dir/godot" --import --quiet

exec "$godot_bin" \
  --path "$script_dir/godot" \
  "$@"
