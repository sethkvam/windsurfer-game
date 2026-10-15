# 45: Simplify GameEvents around telemetry and rider events

State: closed
Status: needs-triage
Category: enhancement
Created: 2026-10-13
Source: Architecture review, 2026-10-13, candidate 7 (Speculative)

## Problem and proposal

`godot/core/game_events.gd` combines a useful telemetry schema and rider moments
with potentially unused or single-producer/single-consumer signals. The review
also found guarded event dispatch that silently drops unknown names, and manual
audio connections alongside an audio event table.

Inventory actual producers and consumers before changing the bus. Consider
direct connections for proven local pairs and table-driven audio wiring in
`godot/audio/audio_director.gd` and `audio_tuning.gd`. Inspect dispatch in
`godot/player/wind_surfer.gd` and course updates in `course_director.gd`.

## Context and artifacts

[Detailed inventory notes and evidence limits](../review-2026-10-13.md#candidate-7--event-seam-inventory) ·
[Original before/after diagram](../artifacts/2026-10-13/architecture-review.html#events)

The report named `foil_breached`, `landing_scored`, `course_updated`,
`skill_trial_updated` and `style_applied` as inventory candidates. Recheck its
listener counts across runtime, tests, dynamic string dispatch and scenes.
`WindSurfer._emit_event` currently ignores an unknown name via `has_signal`;
the review did not demonstrate an actual misspelling or lost player event.

Keep the canonical detached telemetry contract and broadcast rider moments.
Compare AudioDirector's manual wiring with `AudioTuning.EVENTS`; use a table
only if it represents real handler arguments and connection lifetime simply.
Record why each proposed direct connection reduces coupling before adopting it.

## Acceptance criteria

- [x] Record a producer/consumer inventory, including tests and dynamic signal
      connections, and justify each removal or direct connection.
- [x] Preserve telemetry schema and broadcast rider events used across systems.
- [x] Unknown rider event names produce an actionable development failure.
- [x] Course/trial UI and audio subscriptions connect and disconnect correctly
      across activity changes and scene teardown.
- [x] Focused checks verify affected event delivery and audio mappings; retain
      the current structure wherever a proposed change adds coupling.

## Inventory (2026-10-14)

Baseline: `a310422`; `git merge --ff-only main` reported `Already up to date.`
Inspected every declared signal with `rg -n '\b<signal>\b' godot`, then
cross-checked `emit_signal`, `connect`, `disconnect`, `has_signal`, `callv`,
`_emit_event`, `_listen`, `_connect_event`, `_disconnect_event`,
`event_emitted`, `publish_telemetry` and `AudioTuning.EVENTS` across `godot/`.
`rg -n '^\[connection|GameEvents' godot --glob '*.tscn'` found no scene
connections or GameEvents references. No additional dynamic name tables publish
or subscribe to this bus. `AudioTuning.EVENTS.trigger` is descriptive UI text,
not executable signal wiring; `PlayerProfile`'s `lap_completed` string is a
challenge identifier, not a subscription.

Paths below are relative to `godot/`; class names identify the matching script
(e.g. `AudioDirector` = `audio/audio_director.gd`). Test names are files under
`tests/`, with `.gd` omitted. `Sim` means `player/rider_sim.gd` emits through
`event_emitted` and `WindSurfer._emit_event` forwards it to GameEvents. **Sim
observer** explicitly means a test/tool listens upstream, not to GameEvents.
**Inject** means a test emits a synthetic bus event and checks its runtime
consumer, not a separate test subscription. Test-only observers count for the
requested keep/remove decision; they are not evidence of a runtime subscriber.
The table records the pre-change inventory, excluding the new regression test.

| signal | producers | consumers (runtime) | consumers (tests) | verdict (keep / direct-connect / remove) | reason |
| --- | --- | --- | --- | --- | --- |
| `telemetry_updated` | `GameEvents.publish_telemetry` from `WindSurfer._emit_telemetry`; injectors: `telemetry_observation_test`, `presentation_test`, `integration_smoke_test`, `playtest_director_test`, `adaptive_audio_test`, `capture_visual` | `main.gd`, `GameHUD`, `AudioDirector`, `AdaptiveMusic`, `AudioAmbience`, `PlaytestDirector` | `telemetry_observation_test`, `test_wind_surfer`, `integration_smoke_test`, `trick_system_test`, `playtest_realism`; inject: `adaptive_audio_test`, `presentation_test`, `playtest_director_test`, `capture_visual` | keep | Canonical detached schema-v1 broadcast, including shared units and derivations. |
| `gust_arrived` | `WindSurfer._emit_wind_events`; test injection | `AudioDirector`, `AdaptiveMusic`, `HapticsDirector` | inject: `adaptive_audio_test` | keep | Cross-system wind moment. |
| `planing_changed` | `WindSurfer._update_planing`; test injection | `SpringFollowCamera` (dynamic), `AudioDirector`, `AdaptiveMusic`, `HapticsDirector`, `SkillTrialDirector` | `planing_feedback_test`; inject: `camera_polish_test`, `adaptive_audio_test` | keep | Cross-system plane entry/exit. |
| `sail_pumped` | Sim `_update_pump` | `AudioDirector` | None specifically subscribes | keep | Sim-to-audio crosses owners; direct wiring would couple audio to the presented rider or its headless sim. |
| `harness_hooked` | Sim `_set_hooked` | `AudioDirector` | Sim observer: `harness_test` | keep | Same sim/presentation/audio boundary; bool selects hook or unhook cue. |
| `foil_breached` | Sim `_update_foil`; bridge forwards to bus | None on GameEvents | **Sim observer only:** `foil_test` counts breaches separately from wipeouts | keep | Retain the tested rider event under the requested test-inclusive count. No bus subscriber exists; removing only its declaration would break unconditional forwarding and the new unknown-name assertion. Removing the sim event would remove a real test observer. |
| `maneuver_started` | Sim `_begin_maneuver` | `SkillTrialDirector`; `tools/maneuver_probe.gd` is a Sim observer | `test_wind_surfer`, `rider_input_trials` | keep | Trial ownership differs from sim; probes and tests also observe the named moment. |
| `maneuver_completed` | Sim `_complete_maneuver`; test injection | `SkillTrialDirector`, `PlaytestDirector`, `TutorialCard` (dynamic); maneuver probe is a Sim observer | `test_wind_surfer`, `rider_input_trials`, `playtest_realism`; inject: `presentation_test`, `playtest_director_test` | keep | Broadcast achievement used by trial, tutorial and playtest tracking. |
| `wipeout_started` | Sim `begin_wipeout`; test injection | `SpringFollowCamera` (dynamic), `RecoveryFeedback`, `AudioDirector`, `AdaptiveMusic`, `HapticsDirector`, `SkillTrialDirector`, `PlaytestDirector`, `TutorialCard` (dynamic); maneuver probe is a Sim observer | `test_wind_surfer`, `rig_body_physics_test`, `rider_input_trials`, `trick_trial`; Sim observers: `foil_test`, `harness_test`, `rider_sim_test`, `rider_stance_test`, `maneuver_sequence_test`; inject: `presentation_test`, `planing_feedback_test`, `playtest_director_test`, `recovery_feedback_test`, `adaptive_audio_test`, `camera_polish_test` | keep | Cross-system crash moment. |
| `recovery_phase_changed` | Sim `_announce_recovery_phase`; test injection | `RecoveryFeedback`, `AudioDirector`, `ProfileDirector`, `PlaytestDirector`, `TutorialCard` (dynamic) | `rider_input_trials`; Sim observer: `rider_sim_test`; inject: `profile_director_test`, `presentation_test`, `playtest_director_test`, `recovery_feedback_test` | keep | Recovery animation/audio/tutorial/profile share phase transitions. |
| `jump_started` | Sim `_integrate_vertical` | `AudioDirector` | Sim observer: `rider_sim_test` | keep | Separate simulation and audio owners; direct reference adds coupling. |
| `water_impact` | Sim `_integrate_vertical`; test injection | `SpringFollowCamera` (dynamic), `RecoveryFeedback`, `AudioDirector`, `HapticsDirector` | `wave_runtime_test`; Sim observer: `rider_sim_test`; inject: `first_person_test` | keep | Tick-accurate closing speed feeds distinct effects. |
| `landing_scored` | Sim `_integrate_vertical`; test injection | None | `wave_runtime_test`, `trick_system_test`; Sim observer: `rider_sim_test`; `camera_polish_test` injects it to verify it does not kick the camera | keep | Real regression observers distinguish a clean landing from a trick bail; zero runtime listeners does not make it unused. |
| `trick_state_updated` | Sim `_on_trick_state_updated`; test injection | `ProfileDirector`, `TrickPanel` (dynamic) | inject: `presentation_test`, `profile_director_test` | keep | Shared trick state for persistence and HUD. |
| `trick_landed` | `TrickController.landed` → Sim `_on_trick_landed`; test injection | `SpringFollowCamera` (dynamic), `AudioDirector`, `AdaptiveMusic`, `PlaytestDirector`, `EventToast`, `TutorialCard` (dynamic) | `trick_trial`; inject: `presentation_test`, `adaptive_audio_test`, `playtest_director_test`, `camera_polish_test` | keep | Broadcast scored trick moment. |
| `trick_bailed` | `TrickController.bailed` → Sim `_on_trick_bailed` | `SpringFollowCamera` (dynamic), `AudioDirector`, `AdaptiveMusic`, `EventToast` (dynamic) | `trick_system_test`, `trick_trial` | keep | Shared loss-of-combo feedback. |
| `grind_started` | `TrickController.grind_started` → Sim `_on_grind_started`; test injection | `SpringFollowCamera` (dynamic), `AudioDirector`, `EventToast` (dynamic) | inject: `camera_polish_test`; `trick_system_test` observes TrickController upstream | keep | Cross-system rail entry. |
| `grind_ended` | `TrickController.grind_ended` → Sim `_on_grind_ended` | `SpringFollowCamera` (dynamic), `AudioDirector`, `AdaptiveMusic`, `EventToast` (dynamic) | `trick_system_test` observes TrickController upstream | keep | Cross-system scored or bailed rail exit. |
| `signature_trick_started` | `TrickController.signature_started` → Sim `_on_signature_started`; test injection | `SpringFollowCamera` (dynamic), `AudioDirector`, `EventToast` (dynamic) | inject: `camera_polish_test`; `trick_system_test` observes TrickController upstream | keep | Shared camera, sound and HUD moment. |
| `course_updated` | `CourseDirector._emit_course_update` via dynamic `_emit_event`; test injection | `CoursePanel` via `HudPanel._listen` | `course_director_test`; inject: `presentation_test` | keep | Gameplay director and HUD panel have independent ownership/lifetimes; a direct link adds a course dependency to HUD construction or a UI dependency to gameplay. |
| `gate_cleared` | `CourseDirector._clear_expected_gate` via dynamic `_emit_event`; test injection | `SpringFollowCamera` (dynamic), `AudioDirector`, `SkillTrialDirector`, `PlaytestDirector`, `EventToast`, `TutorialCard` (dynamic) | `course_director_test`; inject: `presentation_test`, `playtest_director_test`, `recovery_feedback_test` | keep | Cross-system progress moment. |
| `lap_completed` | `CourseDirector._complete_lap` via dynamic `_emit_event`; test injection | `SpringFollowCamera` (dynamic), `AudioDirector`, `ActivityDirector`, `ProfileDirector`, `PlaytestDirector`, `EventToast` (dynamic) | `course_director_test`; inject: `profile_director_test`, `playtest_director_test`, `daily_circuit_test`, `recovery_feedback_test`, `activity_director_test` | keep | Shared activity completion, records and feedback. |
| `style_applied` | `StyleDirector._apply_snapshot` | `GameHUD._on_settings_changed` | No direct test subscriber; presentation/integration tests exercise style application | keep | StyleDirector applies world visuals and HUD refreshes independently; direct wiring adds ownership/lifetime plumbing for one existing notification. |
| `run_reset` | Sim `reset_to_spawn`; test `emit_signal("run_reset")` | `SpringFollowCamera` (dynamic), `CourseDirector` (string `has_signal`/`connect`), `SkillTrialDirector`, `HapticsDirector`, `AdaptiveMusic`; maneuver probe is a Sim observer | Sim observer: `rider_sim_test`; inject: `course_director_test` | keep | Shared reset boundary. |
| `skill_trial_updated` | `SkillTrialDirector._publish` | `SkillTrialPanel` via `HudPanel._listen` | No direct subscriber; `skill_trial_test` exercises panel delivery | keep | Same gameplay/HUD ownership split as course updates; a direct link needs new activity/HUD plumbing. |

### Decisions from the inventory

- Keep all 25 signals, including the headless-test-observed `foil_breached` and
  bus-test-observed `landing_scored`. No event name has zero producers or zero
  consumers when the requested test observers are included. The foil row
  explicitly distinguishes upstream consumption from bus subscription.
- Keep direct-connect candidates `sail_pumped`, `harness_hooked`,
  `jump_started`, `maneuver_started`, `course_updated`, `skill_trial_updated`
  and `style_applied` on the bus. None is a local pair whose direct connection
  removes an ownership dependency; each needs a new cross-owner reference.
- Keep AudioDirector's guarded, typed connections. `AudioTuning.EVENTS` has 18
  cue rows for 15 moment signals: planing and harness each split by bool;
  recovery splits by string phase and ignores other phases. Its `trigger`
  strings are labels such as `planing_changed(true)`, not callables. Handlers
  consume zero to four arguments, ignore some arguments, scale volume/pitch
  from strength, speed, score, combo, gate fraction or personal-best, and
  suppress zero-score grind exits. Telemetry drives continuous loops outside
  the cue table. Executable rows would need filters and calculation callbacks
  or a trigger parser plus deduplication, retaining the handlers anyway.
  The current table remains cue/mix tuning and the code remains delivery.
- Preserve subscription lifetime: HUD panels listen once in `_ready`, stay
  connected while activity context changes their visibility, and disappear
  with their HUD. Godot frees object-bound connections with the target.
  AudioDirector, AdaptiveMusic and AudioAmbience have the same node lifetime;
  camera explicitly disconnects its event hooks on exit. No lifecycle wiring
  changes are justified here.
- Unknown names at `WindSurfer._emit_event` will assert with the offending name
  after finding GameEvents, then explicitly return on that path for release
  builds. An absent optional bus retains its existing no-op behavior.
  `run_tests.gd` captures `Logger.ERROR_TYPE_SCRIPT`; `push_error` alone does
  not satisfy that gate. Godot 4.7 documents assertions as debug/editor-only:
  [assert](https://docs.godotengine.org/en/4.7/classes/class_@gdscript.html#class-gdscript-method-assert),
  [Logger](https://docs.godotengine.org/en/4.7/classes/class_logger.html),
  [Signal lifetime](https://docs.godotengine.org/en/4.7/classes/class_signal.html#class-signal-method-connect).

## Comments

2026-10-13 — Speculative cleanup, pending evidence of a simpler ownership model.
A single listener alone does not establish that a signal should be removed.

2026-10-13 — Preserved the original event candidates as hypotheses requiring
inventory, with current dispatch evidence and the report linked for context.


2026-10-14 — Implementation and verification (branch `simplify-game-events`).

- Added the 25-signal inventory above, including dynamic names, scene search,
  audio trigger labels, synthetic injections and upstream Sim observers.
  Retained all signals under the requested test-inclusive count. In particular,
  `foil_breached` has an upstream test consumer but no GameEvents subscriber;
  `landing_scored` has real bus test consumers. Kept the single-consumer
  candidates and manual audio wiring for the ownership and argument reasons
  recorded above. The telemetry schema and connection lifetimes are unchanged.
- `WindSurfer._emit_event` now asserts with the unknown name and an instruction
  to fix the producer/declaration. The explicit return remains when assertions
  are stripped in release builds. An absent bus still returns immediately.
- Added `rider_event_dispatch_test.gd` (and its generated UID). It checks
  unchanged, once-only Sim → GameEvents delivery with zero, one and four
  arguments. It invokes the real suite runner in a child process for the
  intentional unknown event, checks exit 1, checks the named assertion, and
  checks the runner's `script error` failure classification. This keeps the
  main runner's strict error gate intact. No existing producer typo was found.
- Godot: `4.7.2.stable.mono.official.ed1daf0bf`; project declares 4.7.
  The initial sandboxed focused launch could not write `user://logs/godot.log`
  and reported `Could not find type "Kit" in the current scope.` It was
  terminated after 86.44s. The pre-import host retry also lacked the class
  cache and timed out after 45.01s. The requested one-time host import passed
  in 4.47s with no script/parse errors; subsequent runs used approved host
  runtime access.
- Focused batch: **11/11 passed**, exit 0, **12.88s wall time** (runner 12.5s).
  This includes telemetry schema/immutability, rider delivery, audio mappings,
  recovery, camera, course events, activity/rematch/exit, trial runs and foil
  breach checks. The new dispatch test passed in 0.5s within that batch.
- Full suite: **75/75 passed**, exit 0, **81.10s wall time** (runner 80.8s),
  with no `SCRIPT ERROR`, `Parse Error` or `Compile Error`. At engine shutdown
  it reported `200 ObjectDB instances were leaked at exit`,
  `13 resources still in use at exit`, and
  `Pages in use exist at exit in PagedAllocator: N12VariantPools12BucketMediumE`.
  Their origin is unverified; this result is a passing suite with teardown
  diagnostics, not a clean engine shutdown.
- Main-scene smoke: exit 0, **1.27s**, no script/parse errors or other errors.
  Trick trial: **6/6 sail_grab cases passed**, exit 0, **2.77s wall time**
  (trial 2.02s), no script/parse errors or other errors.
- `git diff --check` passed. Only this issue, `wind_surfer.gd`, and the new
  test/UID are in scope. `State:` and `Status:` remain unchanged. No push or PR.
  Release export and human playtesting were not performed.

Exact successful commands (absolute paths):

```sh
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-02063c08/godot --import
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-02063c08/godot --fixed-fps 60 --script res://tests/run_tests.gd -- rider_event_dispatch_test telemetry_observation_test test_wind_surfer adaptive_audio_test recovery_feedback_test camera_polish_test course_director_test activity_director_test activity_hud_test skill_trial_test foil_test
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-02063c08/godot --fixed-fps 60 --script res://tests/run_tests.gd
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-02063c08/godot --quit-after 30
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-02063c08/godot --script res://tests/trick_trial.gd
```

The regression test's child command (expected exit 1, captured and asserted by
its passing parent test):

```sh
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --fixed-fps 60 --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-02063c08/godot/ --script res://tests/run_tests.gd -- rider_event_dispatch_test --unknown-rider-event-probe
```

Local raw logs for reviewer inspection: `/tmp/windfall-45-import.log`,
`/tmp/windfall-45-focused.log`, `/tmp/windfall-45-full.log`,
`/tmp/windfall-45-smoke.log`, `/tmp/windfall-45-trick.log`.
These temporary logs are not committed; the commands, results, limitations
and wall times above are the repository record.

2026-10-15 — Closed: merged to main in PR #40 (`2fdb95a`, merge `3c79801`). Every acceptance criterion is covered by the inventory and the 2026-10-14 implementation notes above.
