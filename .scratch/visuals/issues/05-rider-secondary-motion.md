# 05: Rider secondary motion (Visuals 26)

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner's visuals list, item 26
Related: [A30](../../architecture-review/issues/30-reauthor-blender-rider.md)

## What to build

Springs on the hands, harness and shorts, a breathing layer, and lean driven
by velocity and acceleration, which gives overshoot on landings and lean in
carves. Try this before deciding A30.

## Acceptance criteria

- [x] The body leans into carves from the board's acceleration and swings
      past upright as a carve ends.
- [x] Landings dip the body and rebound past rest, including trick landings.
- [x] The torso lags surges and stops; the head stays steadier than the chest.
- [x] Breathing quickens with pumping and recovery, then settles.
- [x] Free hands follow through on springs; gripping hands and planted feet
      stay exactly on their contacts.
- [x] Presentation only: the sim, stance and network are unchanged.
- [ ] Springs on the harness and shorts: not possible with the current asset
      (see the comment); input to A30.
- [ ] Owner playtest: the motion reads as natural, not floaty or jittery, on
      both tacks and in big swell (playtest 03 §5).

## Later

Lincoln Margison's locomotion tips; gsimone's springs.

## Comments

### 2026-10-13 — implementation (Claude)

- `player/rider_secondary_motion.gd` holds the springs, fed by the board's
  board-local acceleration and per-tick velocity change (teleports reset it):
  carve lean toward atan(a/g)·0.55, capped at 11° with a 15° hard limit
  (ω 6.5, ζ 0.42); landing heave from the vertical speed lost (ω 10, ζ 0.34,
  −12 to +5 cm); torso pitch and roll lag (ω 9, ζ 0.36, ±10°); breathing at
  0.26–0.62 Hz with exertion from pumping, recovery and hard planing.
- `RiderPresentation` rolls the rider rig about the midpoint of the planted
  feet and counter-transforms the stance's foot and hand targets, so contacts
  keep their world position while knees and elbows re-bend. It leans only as
  far as gripping hands can still reach the boom (full, two thirds, a third or
  none). The torso spring and breath turn `spine_02`/`spine_03`; the
  collarbones and arm roots follow the moved chest, and `neck_01` keeps only
  40 % of the turn. Free hands spring (ω 14, ζ 0.55) and let go as they near
  their next grip, so there is no pop. Lean and torso fade out in tricks and
  recovery; the landing dip fades out only in recovery. Reduced motion keeps
  40 % of every layer.
- **Harness and shorts:** `RiderBody` is one skinned mesh. The shorts and
  harness have no bones of their own (the skeleton is pelvis, spine 01–03,
  neck, head, arms, fingers and legs), so they cannot spring independently.
  The waist and chest springs move the harness line with the torso. True
  cloth springs need hem and harness-hook bones, which belongs in an A30
  re-author.
- Verified: new `rider_secondary_motion_test` (13.5° carve lean, 2.3° swing
  past upright, settling; a 5 m/s landing dips 3.8 cm and rebounds 1.2 cm;
  tricks and treading hand the body over), `rider_contact_test` (boom grip and
  limb gaps within 3 mm), `rider_stance_test`, `rider_transfer_clearance_test`,
  `test_wind_surfer`, `first_person_test`, the six-case rig input replay (no
  invariant errors) and `trick_trial`. A probe showed a 14° lean with a 8 cm
  dip moves the pelvis 13 cm while the foot bone stays within 1 µm.
