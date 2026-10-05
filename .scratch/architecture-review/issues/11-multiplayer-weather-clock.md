# 11: Synchronize multiplayer weather and simulation time (A11)

Legacy ID: A11
State: closed
Status: ready-for-agent
Category: bug
Finding: F1
Original status: Open (after A10)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f1-multiplayer-runs-a-different-physics-model)

## What to build

Sync weather snapshot + simulation clock; drop the multiplayer flat-water lock

## Blocked by

- [A10: Run shared rider physics on the host](10-host-rider-physics.md) — closed at migration.

## Context

The F1 resolution records shared host-side rider physics as complete under A10. Wind clocks and multiplayer flat water remain the known gap addressed here.

## Acceptance criteria

- [x] Synchronize the weather snapshot and simulation clock between the host and clients.
- [x] Remove the multiplayer flat-water lock.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: multiplayer needs the same weather and sea as solo play, and Big Wave Sets online depend on it. Scheduled in the first build wave.

2026-10-05 — Done. Every host snapshot now carries a `world` entry,
`WindField.host_state()`: the simulation clock, the wind's weather transition,
the sea gain and direction transitions (`WaveSurface.export_state`), the sea
condition and the weather snapshot. The protocol is now version 5. On a client,
`NetworkGameplayBridge` passes it to `WindField.apply_host_state`, so the
client follows the host. Its own sea choice and weather wait until it goes
offline, and `WeatherDirector.follow_host_weather` shows the host's weather.
The client clock jumps to the host's on join, then slews at most 5 ms per
snapshot, so it never runs backward. The connection status shows "Host's sea:
<name>". `WaveSurface.locked_flat` is gone: online play uses the host's sea
condition, Big Wave Sets included, and solo bot events keep the player's own.
Host-side rider physics (A10) is unchanged.

Verification (Godot 4.7.2, headless, all run separately):
- `native_game_server_test` passed. A client given one host snapshot, sent
  through `var_to_bytes`/`bytes_to_var`, samples the host's wind and Big Wave
  Sets height at the same sim time with 0.0000000 difference over 10 s, at
  three points, mid weather transition. A new host forecast arrives in the next
  snapshot. A 0.2 s clock lag slews by 5 ms. Malformed world state is ignored.
  The A10 remote-rider gap is still 0.0000 m.
- `wave_runtime_test` passed in 6.95 s. In the main scene, a client set to Flat
  Water renders and rides the host's Big Wave Sets and shows the host's
  squall. Going offline restores its own sea and weather. A solo bot event
  keeps Rolling Swell.
- `big_wave_runtime_test` passed in 18.0 s headless; a bot event keeps Big
  Wave Sets. `big_wave_test` passed in 0.96 s; a client imports the host's sea
  mid-transition and renders the same `big_wave_gain`.
- Also passed: `network_contract_test`, `multiplayer_session_test`,
  `multiplayer_hud_test`, `local_input_source_test`, `mode_authority_test`,
  `activity_director_test`, `wave_contact_test`, `water_overhaul_test`,
  `weather_condition_test`, `weather_wind_field_test`,
  `weather_sailing_integration_test`, `presentation_test` and
  `integration_smoke_test`. The rig input replay (`--subset --sea=2`) ran
  6 cases in 2.1 s with no invariant errors. The main-scene smoke
  (`--quit-after 30`) exited 0 with no errors.

Caveats:
- Live two-machine play has not been tested. The human check is in
  [playtest 02](../../playtests/issues/02-big-wave-sets-session.md), section 5.
- The client clock lags the host by one-way latency; it has no RTT
  compensation. The client's 18 % snapshot correction is unchanged. It now
  corrects only latency, not different water, so it could probably be
  softened after a live playtest.
- The world state adds 1,224 bytes (`var_to_bytes`) to each 20 Hz snapshot.
  A two-rider snapshot is 4,584 bytes in total. Most of the extra size is the
  weather presentation dictionary. If bandwidth matters, it could be sent
  only when it changes.
- Pickups and the Storm Crown ring stay at a fixed height above swells. Filed
  as [31](31-event-items-on-swell.md).
