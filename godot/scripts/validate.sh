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

# Fails the run if Godot logged a script-load or runtime script error, in
# the given log or the shared one.
check_log() {
  local log="${2:-$validation_log}"
  if grep -Eq 'SCRIPT ERROR:|Parse Error:|Compile Error:|Failed to load script' "$log"; then
    echo "Godot reported a script error in $1." >&2
    tail -80 "$log" >&2
    exit 1
  fi
}

echo "Godot: $($godot_bin --version)"

# Every script under tests/ that extends tests/test_case.gd. Workers share the
# suite by claiming tests from one directory (see run_tests.gd); worker 1 also
# runs every test that uses user://. WINDFALL_TEST_WORKERS=1 runs it in one
# process. --fixed-fps 60 keeps 1/60 s frames but drops real-time pacing, so
# tests that await physics frames run as fast as the CPU allows.
cpus="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)"
workers="${WINDFALL_TEST_WORKERS:-$(( cpus < 4 ? cpus : 4 ))}"
suite_started=$SECONDS
if [[ "$workers" -le 1 ]]; then
  echo "==> suite tests (one process)"
  "$godot_bin" --headless --audio-driver Dummy --fixed-fps 60 --path "$project_dir" \
    --log-file "$validation_log" --script res://tests/run_tests.gd
  check_log "the suite tests"
else
  echo "==> suite tests ($workers workers)"
  workers_dir="$(mktemp -d "${TMPDIR:-/tmp}/windfall-suite.XXXXXX")"
  trap 'rm -rf "$workers_dir"' EXIT
  pids=()
  for worker in $(seq 1 "$workers"); do
    "$godot_bin" --headless --audio-driver Dummy --fixed-fps 60 --path "$project_dir" \
      --log-file "$workers_dir/worker-$worker.log" --script res://tests/run_tests.gd -- \
      --workers-dir="$workers_dir/claims" --worker="$worker" \
      >"$workers_dir/worker-$worker.out" 2>&1 &
    pids+=("$!")
  done
  failed=0
  for worker in $(seq 1 "$workers"); do
    wait "${pids[$((worker - 1))]}" || failed=1
    echo "--- worker $worker"
    cat "$workers_dir/worker-$worker.out"
  done
  for worker in $(seq 1 "$workers"); do
    check_log "the suite tests (worker $worker)" "$workers_dir/worker-$worker.log"
  done
  if [[ "$failed" -ne 0 ]]; then
    echo "Suite tests failed." >&2
    exit 1
  fi
  rm -rf "$workers_dir"
fi
echo "Suite tests finished in $(( SECONDS - suite_started )) s."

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
