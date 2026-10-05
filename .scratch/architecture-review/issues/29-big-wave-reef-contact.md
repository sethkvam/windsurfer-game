# 29: Keep big-wave contact usable around islands and reef shelves (A29)

Legacy ID: A29
State: closed
Status: needs-triage
Category: bug
Finding: A21 native/physics replay

## Observed behavior

Big Wave Sets moves the water above and below the authored boundary reef, whose
collision boxes stay at their fixed coastal height. A rider can sail underneath
a shelf in a trough and become pinned against its underside as the next face
rises. Clear-water riding and automatic recovery pass; this limits near-reef
play in the open-ocean prototype.

## Reproduction evidence

2026-10-04, Godot 4.7.2. Use the setup in
`godot/tests/big_wave_runtime_test.gd`: Big Wave Sets, Balanced realism, wave
direction +X, steady 11 m/s crosswind, yaw PI/2, initial forward speed 6 m/s.
Override the spawn to `(0, 0, -55)` and run the same 20-second steering policy.
The rider contacts `ReefShelf16` for 59 ticks. At tick 1199 the board is at
`(-154.9725, -1.749925, -74.46584)` while sampled water height is `3.484568`:
5.234 m immersion, with upward support blocked by the shelf. `R` resets out.

The A21 clear-water regression starts the head-on line at X=100 to keep that
water-contact trial separate from obstacle contact, and asserts zero collisions.

## What to resolve

Choose a bounded coastal treatment (water-depth interaction, reef geometry, or
another explicit collision policy) that keeps contact and rendering consistent.
Preserve the existing island / reef collision coverage and ordinary sea states.
Add a focused replay at the failing shelf that proves the rider can leave the
collision and return to sailing without an immediate-reset workaround.

## Comments

Filed from A21 implementation; breaking-wave simulation is not required to
resolve this interaction. The original open-ocean prototype is documented in
[Big Wave Sets](../../../docs/big-wave-sets.md).

2026-10-04: Fixed by shoaling, the water-depth option above. The long swells
fade to calm water over the last 40 m before each island (from 3 m beyond its
waterline) and inside the boundary reef (calm from 160 m radius), while Rolling
Swell continues. Water therefore stays inside every fixed island and shelf
collision height. Islands had the same defect: their cylinders span about
−3.9 to +1.9 m against big-wave water of −5.7 to +8.2 m. `WaveSurface.swell_shelter`
supplies the strength and its exact gradient to contact, wake and the ocean
shader. Island layout now lives once in `GameConfig.ISLANDS`.

Evidence (Godot 4.7.2, headless replay, same policy as the original repro):

| Replay | Without shoaling | With shoaling |
| --- | --- | --- |
| `reef-shelf`, spawn (0, 0, −55) | ReefShelf16, 5.23 m under, held 33 ticks | Touches ReefShelf16, sails on 239 m; worst 0.91 m on a landing, 16 ticks |
| `home-island`, spawn (0, 0, −20) | Home Island, 2.74 m under, held 42 ticks | Slides along Home Island, sails on 219 m; worst 1.00 m on a landing, 16 ticks |

`big_wave_test` checks that water at every island shore and the reef matches
Rolling Swell exactly, that derivatives match finite differences inside each
shoaling band, and that arena-wide slope stays at 0.58 (open water 0.54). The
GPU readback now runs inside Home Island's band at half strength: 0.057 m
maximum error. How the calming reads is section 4 of
[playtest 02](../../playtests/issues/02-big-wave-sets-session.md).
