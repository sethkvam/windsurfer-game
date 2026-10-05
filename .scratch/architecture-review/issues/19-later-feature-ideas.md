# 19: Scope later sailing and presentation features (A19)

Legacy ID: A19
State: open
Status: ready-for-agent
Category: enhancement
Finding: Ideas
Original status: Backlog
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#feature-ideas)

## What to build

Visible gusts, sail size, daily seeds, courses as data, rumble, photo mode

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Context

This remains the original grouped backlog item. Scope individual ideas during triage: visible gusts, sail size choice, daily seeded conditions, courses as data, controller rumble, and photo mode. The review's Feature ideas section provides the original descriptions.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-03: Visible gusts are built on `t3code/visible-gusts`. `WindField.apply_gusts_to` publishes the gust band's phase, direction, wavelength and strength to the ocean shader every physics tick. The shader darkens the water, roughens ripples and cuts sky reflection with the same envelope riders feel. Noise wobbles the band edges and breaks the band into cat's-paw patches; it never shades water outside the band. `weather_wind_field_test` checks that the shaded envelope matches `sample_at`; `capture_visual.gd … gusts` renders a downwind chase-height view for visual comparison. Sail size, daily seeds, courses as data, rumble and photo mode remain open.

2026-10-05 — Decision (owner): build all four remaining ideas: courses as data, daily seeded conditions, sail size choice and photo mode. Rumble shipped with game-feel 01 and visible gusts shipped earlier, so both are done. Order: courses as data, then daily seeds, then sail size, then photo mode.

2026-10-05 — Sail size and photo mode built (two commits on the worker branch). Courses as data is being built separately; daily seeded conditions remains open.

**Sail size.** Settings → Sail size cycles 4.7 / 6.2 / 7.8 m² (`RiderSim.SAIL_SIZES_M2`), a common three-sail freeride quiver for the 82 kg rider. The choice persists in the profile, and the Instrumented HUD shows SAIL SIZE from telemetry. `RiderSim.sail_area_m2` feeds `SailingDynamics`, so the local rider, bots and the host's copy of a remote rider all simulate the same sail. Each `input` carries `sail_size`, and `PROTOCOL_VERSION` is now 6. Physics changes:
- Sail force scales with area.
- The centre of effort rises with the sail's linear size, so a bigger sail makes more heel moment.
- Pumping thrust scales with area, because a stroke fans air with the whole sail.

With the default 6.2 m² sail the physics is numerically unchanged. The canopy, battens, luff sleeve and mast scale about the mast foot. The booms and grips stay where they are, so the hands and stance do not move. Bots keep 6.2 m². Remote riders always show the 6.2 m² canopy, because snapshots do not carry the size; only how they look is affected.

Evidence: Balanced realism, 60 s from rest with heading held. Speed is the mean over the last 30 s. A squall means gusts of ±60 % every 4.5 s on a broad reach.

| | 4.7 m² | 6.2 m² | 7.8 m² |
| --- | --- | --- | --- |
| Steady beam reach, 7 m/s: speed / planing onset | 4.6 m/s / never | 5.3 / never | 9.9 / 24 s |
| Steady beam reach, 11 m/s | 12.1 / 8.5 s | 14.1 / 5.0 s | 15.7 / 3.3 s |
| Steady beam reach, 16 m/s | 17.3 / 1.8 s | 19.7 / 1.3 s | 21.7 / 1.1 s |
| Squall wipeouts at 11 / 16 / 20 m/s | 0 / 2 / 3 | 0 / 3 / 5 | 1 / 3 / 6 |
| 20 m/s squall: mean progress | 15.6 m/s | 14.1 | 14.0 |

`rider_sim_test` locks in two results: only the 7.8 planes in a steady 7 m/s, and the 4.7 is catapulted less and covers more water in a 20 m/s squall. `native_game_server_test` rides the 7.8 through the room and still matches a local RiderSim to 0.0000 m. The contract, profile and presentation tests cover rejecting unknown sizes, persistence and the canopy scaling.

Caveat for the playtest: on a held reach in steady wind, the bigger sail is still the fastest even at 16 m/s. Being overpowered costs you catapults in gusts, not top speed in steady wind. That is because the model has no "rider must sheet out when overpowered" limit. Whether that is enough is the feel question in playtest 01 §7.

**Photo mode.** `ui/photo_mode.gd`, composed in `main.gd`.
- **Controls.** `photo_mode` is bound to H and D-pad right, and appears in the remap screen. Inside photo mode the existing controls are reused, so remaps carry over:
  - jump (Space / A) saves a photo;
  - steering and sail controls or a mouse drag orbit the camera;
  - the grab controls or the mouse wheel zoom;
  - H or Esc / Start leaves.
- **Entering** pauses the tree, hides every visible CanvasLayer (GameHUD, ActivityHUD, MultiplayerHUD and the rest) and makes a free orbit camera current. The camera stays above the water.
- **Leaving** restores exactly the layers that were visible and the previous camera, then resumes.
- **Saving.** Photos save to `user://screenshots/windfall-<local timestamp>.png`, with a numeric suffix when two land in the same second. The hint line and the "Saved …" note are hidden for the captured frame.
- **Online.** Photo mode does nothing while an online session is active (the room cannot pause) and shows a short note instead. It also never takes over a pause owned by Settings, the activity menu or a countdown.

Verification:
- `photo_mode_test` checks the pause, the hidden HUD, the camera swap and orbit, the timestamped PNG (no overwrite), restoring on exit, and the online and shared-pause guards.
- Windowed capture via `res://.godot/capture_photo_mode.gd`: the saved photos have no HUD, hint or note. The on-screen frame shows the note, and the HUD returns after exit. The 7.8 and 4.7 canopies are visibly different sizes.

Test runs:
- Full suite: 63 tests in 38.2 s.
- Rig replay subset (sea 2): 6 cases, no invariant errors, 1.6 s.
- Main-scene smoke run: clean.

What is left: daily seeded conditions, and courses as data (in progress elsewhere). Feel checks for both features are in [playtest 01 §7](../../playtests/issues/01-game-feel-and-recovery-session.md).
