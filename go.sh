#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

source "$script_dir/godot/scripts/find_godot.sh"

exec "$godot_bin" \
  --path "$script_dir/godot" \
  "$@"
