# 29: Keep big-wave contact usable around fixed reef shelves (A29)

Legacy ID: A29
State: open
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
