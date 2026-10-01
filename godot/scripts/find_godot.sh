# Sourced by go.sh and validate.sh: sets godot_bin to the Godot 4 executable.
# Order: $GODOT_BIN, godot4 or godot on PATH, then the macOS app bundles.
if [[ -n "${GODOT_BIN:-}" ]]; then
  godot_bin="$GODOT_BIN"
elif command -v godot4 >/dev/null 2>&1; then
  godot_bin="$(command -v godot4)"
elif command -v godot >/dev/null 2>&1; then
  godot_bin="$(command -v godot)"
elif [[ -x /Applications/Godot_mono.app/Contents/MacOS/Godot ]]; then
  godot_bin=/Applications/Godot_mono.app/Contents/MacOS/Godot
elif [[ -x /Applications/Godot.app/Contents/MacOS/Godot ]]; then
  godot_bin=/Applications/Godot.app/Contents/MacOS/Godot
else
  echo "Godot 4 was not found. Set GODOT_BIN to the engine executable." >&2
  exit 1
fi
