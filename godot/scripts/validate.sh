#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project_dir="$(cd "$script_dir/.." && pwd)"

if [[ -n "${GODOT_BIN:-}" ]]; then
  godot_bin="$GODOT_BIN"
elif command -v godot4 >/dev/null 2>&1; then
  godot_bin="$(command -v godot4)"
elif command -v godot >/dev/null 2>&1; then
  godot_bin="$(command -v godot)"
elif [[ -x /Applications/Godot_mono.app/Contents/MacOS/Godot ]]; then
  godot_bin=/Applications/Godot_mono.app/Contents/MacOS/Godot
else
  echo "Godot 4 was not found. Set GODOT_BIN to the engine executable." >&2
  exit 1
fi

validation_log="${TMPDIR:-/tmp}/windfall-godot-validation.log"
tests=(
  test_wind_physics.gd
  weather_wind_field_test.gd
  sailing_dynamics_test.gd
  sailing_realism_test.gd
  wave_contact_test.gd
  water_overhaul_test.gd
  wave_runtime_test.gd
  weather_sailing_integration_test.gd
  telemetry_observation_test.gd
  tutorial_controller_test.gd
  activity_controller_test.gd
  activity_hud_test.gd
  activity_director_test.gd
  player_profile_test.gd
  profile_hud_test.gd
  profile_director_test.gd
  input_bindings_test.gd
  input_remap_hud_test.gd
  input_director_test.gd
  playtest_session_test.gd
  playtest_director_test.gd
  network_contract_test.gd
  multiplayer_session_test.gd
  combat_authority_test.gd
  mode_authority_test.gd
  warboard_authority_test.gd
  native_game_server_test.gd
  local_input_source_test.gd
  multiplayer_hud_test.gd
  test_wind_surfer.gd
  rider_intent_test.gd
  rider_sim_test.gd
  rider_stance_test.gd
  rider_presentation_test.gd
  rig_body_physics_test.gd
  rig_body_contact_repro.gd
  rider_contact_test.gd
  rider_transfer_clearance_test.gd
  trick_system_test.gd
  course_director_test.gd
  grind_rail_course_test.gd
  camera_polish_test.gd
  first_person_test.gd
  recovery_feedback_test.gd
  world_structure_test.gd
  asset_import_test.gd
  board_asset_quality_test.gd
  board_surface_material_test.gd
  rider_customization_test.gd
  model_texture_asset_test.gd
  model_texture_runtime_test.gd
  weather_condition_test.gd
  weather_presentation_test.gd
  graphics_fx_test.gd
  presentation_test.gd
  integration_smoke_test.gd
)

echo "Godot: $($godot_bin --version)"
for test_script in "${tests[@]}"; do
  echo "==> $test_script"
  "$godot_bin" --headless --audio-driver Dummy --path "$project_dir" \
    --log-file "$validation_log" --script "res://tests/$test_script"
  if grep -Eq 'SCRIPT ERROR:|Parse Error:|Compile Error:|Failed to load script' "$validation_log"; then
    echo "Godot reported a script-load failure in $test_script." >&2
    tail -80 "$validation_log" >&2
    exit 1
  fi
done

echo "==> supported rig input replay (six rolling-swell cases)"
"$godot_bin" --headless --audio-driver Dummy --path "$project_dir" \
  --log-file "$validation_log" --script res://tests/rider_input_trials.gd -- \
  rig-contact-validation --subset --sea=2 --view=normal \
  --output-dir="${TMPDIR:-/tmp}/windfall-rig-validation"
if grep -Eq 'SCRIPT ERROR:|Parse Error:|Compile Error:|Failed to load script' "$validation_log"; then
  echo "Godot reported a script-load failure in the rig input replay." >&2
  tail -80 "$validation_log" >&2
  exit 1
fi

echo "==> main scene runtime smoke"
"$godot_bin" --headless --audio-driver Dummy --path "$project_dir" \
  --log-file "$validation_log" --quit-after 30
if grep -Eq 'SCRIPT ERROR:|Parse Error:|Compile Error:|Failed to load script' "$validation_log"; then
  echo "Godot reported a script-load failure in the main-scene smoke test." >&2
  tail -80 "$validation_log" >&2
  exit 1
fi

echo "All Windfall Godot checks passed."
