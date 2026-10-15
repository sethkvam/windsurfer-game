# 49: Split the suite across parallel workers

State: closed
Category: enhancement
Created: 2026-10-15
Source: suite health check, 2026-10-15

## Problem and intended behavior

Since [A15](15-single-process-test-runner.md) the suite runs in one Godot
process. It has grown from 63 tests in 38 s (2026-10-05) to 76 tests taking
96–130 s on this machine, and every PR's CI waits for it. Four tests took 55 s
of one 128 s run: `animation_lab_test` 23.3 s, `harness_test` 14.8 s,
`bot_strategy_test` 11.8 s and `rider_sim_test` 11.2 s.

Run the suite in several processes without losing a test or letting two
processes fight over `user://`, and drop any check that repeats another.

## Acceptance criteria

- [x] `validate.sh` runs the suite in up to four worker processes (one per CPU),
      with a switch back to one process.
- [x] Every test runs exactly once, and a worker that cannot claim tests fails
      rather than passing with none.
- [x] Tests that use the main scene or anything that saves to `user://` never
      run at the same time as each other.
- [x] Remove checks that only repeat another check's code path.
- [x] Measure the suite before and after.

## Comments

2026-10-15 — Filed and implemented (Claude) at the owner's request.

`run_tests.gd` takes `--workers-dir=<dir> --worker=<n>`. A worker claims a test
by creating `<dir>/<test name>` (an atomic `mkdir`), so the workers balance
themselves and a test runs once; a claim error other than "already exists"
fails the worker. Godot has no option to move `user://`, and on macOS it ignores
`XDG_DATA_HOME`, so tests whose source matches `USER_DATA_PATTERN` (the main
scene, profile, bindings, ghosts, weather wear, playtest sessions and reports,
audio tuning, photos) run only in worker 1, first and one after another.
`validate.sh` starts `min(CPUs, 4)` workers (`WINDFALL_TEST_WORKERS` overrides),
prints each worker's output in turn, checks each log for script errors and
fails if any worker failed. `godot/README.md` documents the pattern.

`animation_lab_test` no longer repeats its "direct seek equals forward
playback" check: seeking back already restarts and replays to the frame
through the same code. That test alone went from 23.3 s to 19.0 s.

Measured with `validate.sh` (Godot 4.7.2, 12-CPU Mac, 4 workers): the suite
took 26 s across 21 + 37 + 2 + 16 tests (worker 3 spent its time on
`animation_lab_test`), against 96–130 s in one process. All 76 tests passed,
and the standalone `trick_trial`, the rig input replay and the main-scene smoke
passed after it. CI's `ubuntu-latest` runner has four CPUs.

Not addressed: at exit each run reports 200 leaked ObjectDB instances and 13
resources still in use. They do not fail any test.
