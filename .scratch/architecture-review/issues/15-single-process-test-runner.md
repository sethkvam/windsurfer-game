# 15: Run the test suite in one Godot process (A15)

Legacy ID: A15
State: closed
Status: ready-for-agent
Category: enhancement
Finding: F5
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f5-test-and-tooling-gaps)

## What to build

Single-process test runner with a shared base test class

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Acceptance criteria

- [x] Run the test suite in one Godot process with a shared base test class.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: the suite is 63 scripts plus a replay, each a separate Godot launch. A single runner speeds every later change in the backlog.

2026-10-05 — Built. Suite tests now start with `extends "res://tests/test_case.gd"`, a Node base that mirrors the SceneTree members they already used (`root`, `process_frame`, `physics_frame`, `paused`, `quit`, `get_root`, `get_nodes_in_group`, `create_timer`), so test bodies only changed on their first line. `tests/run_tests.gd` discovers every script under `tests/` that extends the base and runs them in one process; adding a test needs no list edit. Pass names to run a subset (`--script res://tests/run_tests.gd -- rider_sim_test`); `-` options pass through to the tests (`-- big_wave_runtime_test --capture`). `validate.sh` runs the runner, then `trick_trial.gd`, the rig input replay and the main-scene smoke, and still fails on `SCRIPT ERROR`/`Parse Error`. The how-to is in `godot/README.md` under "Writing tests".

Library choice: GUT and gdUnit4 both run a whole suite in one process headlessly, but either means vendoring a large addon and rewriting all 62 tests into `test_` methods and framework asserts. The tests only lacked a shared process, so a ~40-line base and ~140-line runner is the simpler fit.

Failures stay clear. Each test still prints its own assertions. The runner fails a test that quits non-zero, logs a script error (caught with a `Logger` and attributed to that test), or does not quit within 300 s. It reports every failure at the end instead of stopping at the first. A `*_test.gd` that still extends SceneTree fails the run with a message to extend the base, so a test merged from an older branch cannot be skipped silently. Probes for a failing assertion, a runtime null call, a parse error and a leftover SceneTree test each produced a named failure.

Isolation: between tests the runner frees what the test added to the root, unpauses the tree, and restores `GameSettings`, the input map (also releasing all actions) and the `Engine` time scale and physics rates. All 62 suite tests pass in one process, in real-time and fixed-fps runs.

Kept in their own process: `trick_trial.gd`, because the Animation Lab launches it with its own options and rendered views (listed in `validate.sh`'s `standalone_tests`). `sail_window_render_test.gd` and `wave_render_test.gd` render through a real display and were never in `validate.sh` (`STANDALONE` in `run_tests.gd`). The capture, playtest, benchmark and `rider_input_trials.gd` tools are unchanged.

Speed: `validate.sh` passes `--fixed-fps 60`, which keeps 1/60 s frames but drops real-time pacing, so tests that await physics frames no longer wait in real time. Every simulation result the tests print was identical to the real-time run. Only wall-time-sampled counters differed (telemetry packets 61→57, wind samples 558→338), and those tests only assert that the counts are above zero. Wall clock on this Mac (Godot 4.7.2, run bare):
- Old: 63 tests in one process each, 120.3 s.
- One process with real-time pacing: 94.2 s.
- One process with `--fixed-fps 60`: 47.4 s for 62 tests, plus `trick_trial.gd` 2.9 s.
- Full new validate steps, including the 2.7 s replay and 1.0 s smoke: 54.0 s, against about 124 s before.

The slowest remaining test is `animation_lab_test` (11.6 s, CPU-bound).

Caveats:
- Three tests had a helper named `_input`, which clashes with `Node._input`; it is renamed `_step_input`.
- The docs commands for `animation_lab_test`, `big_wave_runtime_test --capture` and `rig_body_contact_repro` now go through the runner.
- A branch that adds a test line to the old `tests=(...)` array will conflict with this change. To resolve it, drop the line and change that test's first line to extend the base.
