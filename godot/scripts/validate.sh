#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project_dir="$(cd "$script_dir/.." && pwd)"
repo_dir="$(cd "$project_dir/.." && pwd)"

echo "==> tracked GDScript UIDs"
missing_uids=0
while IFS= read -r -d '' script_path; do
  if ! git -C "$repo_dir" ls-files --error-unmatch -- "$script_path.uid" >/dev/null 2>&1; then
    echo "Missing tracked Godot UID: $script_path.uid" >&2
    missing_uids=1
  fi
done < <(git -C "$repo_dir" ls-files -z -- 'godot/*.gd')
if [[ "$missing_uids" -ne 0 ]]; then
  echo "Run Godot --headless --path godot --import and add the generated .gd.uid files with their scripts." >&2
  exit 1
fi

source "$script_dir/find_godot.sh"

validation_log="${TMPDIR:-/tmp}/windfall-godot-validation.log"

# Fails the run if Godot logged a script-load or runtime script error.
check_log() {
  if grep -Eq 'SCRIPT ERROR:|Parse Error:|Compile Error:|Failed to load script' "$validation_log"; then
    echo "Godot reported a script error in $1." >&2
    tail -80 "$validation_log" >&2
    exit 1
  fi
}

echo "Godot: $($godot_bin --version)"

# Every script under tests/ that extends tests/test_case.gd, in one process.
# --fixed-fps 60 keeps 1/60 s frames but drops real-time pacing, so tests that
# await physics frames run as fast as the CPU allows.
echo "==> suite tests (one process)"
"$godot_bin" --headless --audio-driver Dummy --fixed-fps 60 --path "$project_dir" \
  --log-file "$validation_log" --script res://tests/run_tests.gd
check_log "the suite tests"

# Tools with their own command line keep their own process.
standalone_tests=(
  trick_trial.gd
)
for test_script in "${standalone_tests[@]}"; do
  echo "==> $test_script"
  "$godot_bin" --headless --audio-driver Dummy --path "$project_dir" \
    --log-file "$validation_log" --script "res://tests/$test_script"
  check_log "$test_script"
done

echo "==> supported rig input replay (six rolling-swell cases)"
"$godot_bin" --headless --audio-driver Dummy --path "$project_dir" \
  --log-file "$validation_log" --script res://tests/rider_input_trials.gd -- \
  rig-contact-validation --subset --sea=2 --view=normal \
  --output-dir="${TMPDIR:-/tmp}/windfall-rig-validation"
check_log "the rig input replay"

echo "==> main scene runtime smoke"
"$godot_bin" --headless --audio-driver Dummy --path "$project_dir" \
  --log-file "$validation_log" --quit-after 30
check_log "the main-scene smoke test"

echo "All Windfall Godot checks passed."
