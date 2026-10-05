# 13: Reduce telemetry copying and publication frequency (A13)

Legacy ID: A13
State: closed
Status: ready-for-agent
Category: enhancement
Finding: F4
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f4-avoidable-per-tick-work)

## What to build

Drop the second telemetry deep copy; publish HUD telemetry at 20–30 Hz

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Acceptance criteria

- [x] Remove the second telemetry deep copy.
- [x] Publish HUD telemetry at 20–30 Hz.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: done together with A14, because the HUD panels consume the telemetry snapshot.

2026-10-05 — Built. Both deep copies are gone. `GameEvents.publish_telemetry()` builds the observation fresh from value types, calls `make_read_only()` on it, and gives that one Dictionary to every listener and to the caller. `WindSurfer` publishes every second physics tick (`TELEMETRY_HZ = 30`). It also publishes at once when the recovery phase changes, so the reported phase never trails the rider. Gusts, planing, pumps, landings and other moments stay per-tick GameEvents signals. The other two F4 items (`get_nodes_in_group("grind_rail")` every airborne tick and rebuilding the sailing-tuning dictionary every tick) belong to [12-cache-rails-tuning](12-cache-rails-tuning.md).

Measured with a throw-away headless probe: WindSurfer, GameHUD and AudioDirector, 3600 ticks × 7 runs, medians.
- Build, publish and listeners, per packet: 68.6 µs on `main` → 59.9 µs.
- Physics tick in one process, publishing every tick → at 30 Hz: 411.8 → 373.1 µs (about −39 µs per tick).
- Packets per 3600 ticks: 3600 → 1800. integration_smoke went from 62 → 33 packets.

Runs in separate processes varied by ±60 µs per tick because other agents were using the machine, so the A/B in one process is the number to trust.

Verification: these tests pass: test_wind_surfer (now asserts TELEMETRY_HZ packets per simulated second), telemetry_observation (now asserts one shared read-only observation), trick_system, integration_smoke, presentation, playtest_director, recovery_feedback, planing_feedback, weather_sailing_integration and multiplayer_session. The rig input replay subset (sea 2) reports `invariant_errors: []`.

Caveat: AudioDirector now sets wind and water loop volume and pitch 30 times a second instead of 60. No stepping should be audible, but nobody has listened for it.
