# 03: Overpowered sails cost speed (A32) and a board quiver

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner feature list, "Board quiver · M"; [A32](../../architecture-review/issues/32-overpowered-sail-model.md)

## What to build

Freeride, slalom, wave and freestyle boards that differ in planing, turning,
jump pop and top speed. Decide A32 first: until it lands, the biggest sail is
fastest in steady wind, so gear choice barely matters.

## Acceptance criteria

- [x] A32 decided and built: an overpowered sail has to be eased, so at a
      steady 16 m/s the 4.7 or 6.2 is at least as fast as the 7.8.
- [x] Four boards in the shared rider sim, chosen in Settings, persisted in
      the profile, carried in network input and snapshots.
- [x] Each board's trade-offs are measurable and locked in by a test.
- [x] Each board looks different (hull length and width, fin size), locally
      and on remote riders.
- [ ] Feel check (see the playtest section in the comments).

## Comments

### 2026-10-13 — A32 decision (Claude)

The owner handed A32's decision to this work, so it did not wait for playtest
01 §9. Decision: build the holdable-power limit. With no cost to an overpowered
sail, a quiver means nothing, because the biggest sail is fastest in every
steady wind.

### 2026-10-13 — built (Claude)

**Overpowering (`SailingDynamics`, `RiderSim`).** A rider can hold the
sail's pull up to `RIDER_HOLDABLE_MOMENT_NM` (1500 N·m, measured as the whole
sail force times the centre-of-effort height). Past it they ease the sail
(`RiderSim.sail_spill`): out over 0.35 s, back in over 0.8 s, up to 85 %. A
spilled share of lift is lost, and 30 % of it returns as drag (twisted-off
leech, flogging cloth). Spilling costs half its share of the rider's
corrective strength, so a big sail spilling hard in a squall throws them more.
The spill is judged from the fully powered force, so it never feeds back on
itself; the lag is why a sudden gust can still catapult. A pumping pull sheets
in hard and spills nothing, and a pull on a sail past 1.15× what the rider can
hold catapults them. A bigger sail's higher centre of effort reaches the limit
sooner. The canopy's leech loosens as it spills, and the control panel says
"OVERPOWERED → EASING SAIL • −N% DRIVE • TRY A SMALLER SAIL".

Steady beam reach, held heading, Balanced realism, mean of the last 20 s:

| Wind | 4.7 m² | 6.2 m² | 7.8 m² |
| --- | --- | --- | --- |
| 7 m/s | 4.6 | 5.3 | **10.3** |
| 11 m/s | 12.2 | 14.1 | **14.3** (spill 0.09) |
| 14 m/s | 15.3 | **16.3** (0.08) | 14.7 (0.27) |
| 16 m/s | **17.3** | 16.5 (0.19) | 14.8 (0.36) |
| 20 m/s | **19.0** (0.12) | 16.7 (0.36) | 14.8 (0.50) |

Before, the 7.8 was fastest at every wind (25.9 m/s at 20 m/s). Broad reaches
do not overpower: running with the wind keeps the apparent wind and the pull
low, so off the wind the big sail stays fastest and pays in catapults
(squall wipeouts 2/4/6 for 4.7/6.2/7.8, from 2/2/4 before).

**Boards (`physics/board_types.gd`).** One table of hull, fin and pop numbers
that `SailingDynamics` reads instead of fixed `GameConfig` constants: planing
speed, planing drag, displacement wetted share, turning, fin grip, jump pop and
air spin. The freeride's numbers are the old constants, so it sails exactly as
before.

11 m/s beam reach, 6.2 m² (`rider_sim_test`):

| | Slalom | Freeride | Wave | Freestyle |
| --- | --- | --- | --- | --- |
| Top speed | **15.9 m/s** | 14.0 | 13.1 | 12.4 |
| Upwind VMG at 60° (probe) | **5.32 m/s** | 4.87 | 4.59 | 4.21 |
| Planes in a steady 7 m/s | **yes, by 32 s** | no | no | no |
| Peak yaw rate, full lock | 0.77 rad/s | 0.96 | **1.29** | 1.17 |
| Jump apex | 1.9 m | 2.5 | 3.1 | **3.4** |
| Air spin | 0.8× | 1× | 1.1× | **1.32×** |

So the slalom wins straight-line racing but turns wide (the Downwind Slalom
gybes after every gate) and barely jumps; the wave board carves and pops;
the freestyle board spins fastest and pops highest for Freeride scores.

**Choosing.** Settings → Board cycles the four, with a one-line summary;
the profile stores `board_type`; network input and snapshot players carry
`board` (protocol 10), so the host sails the rider's board and clients draw
it. Bots ride the freeride. Ghosts show the default board shape.

**Look.** `RiderPresentation.set_board_type` stretches the authored
`BoardRig` to the board's length and width (deck height, and so the feet,
unchanged) and grows the fin from its root: slalom 0.96 × 1.06 with a 1.35×
fin, wave 0.88 × 0.86 with a 0.72× fin, freestyle 0.84 × 1.0 with a 0.55×
fin. Collision stays the same for every board. Captures:
`capture_visual.gd … board-<index>`.

**Verification** (Godot 4.7.2):
- `rider_sim_test`: the steady 16 m/s check (4.7/6.2/7.8 = 17.2/16.5/14.8
  m/s, the 7.8 holdable), the squall ordering, overpowered pumping still
  catapults, and the board table above.
- `rider_presentation_test`: a wave hull is shorter by its length factor, a
  slalom fin is deeper, the freeride restores both.
- `network_contract_test`, `player_profile_test`, `native_game_server_test`:
  unknown boards are rejected, the board persists, the host sails a slalom
  rider identically to a local sim (0.0000 m) and snapshots carry its board.
- `rider_stance_test`'s hiked-out tack (A36) now starts from a 31–34° hang:
  holding the pull, the rider no longer hangs past 35°. Its precondition is
  30°; harness lines (04) raise what a hooked-in rider can hold.
- `native_game_server_test`'s bot check now measures water sailed (201 m in
  20 s) rather than distance from the start, since the bot roams back and
  forth.

**For the playtest:**
- In the overcast or rain phase, does the 7.8 feel overpowered rather than
  just slow? Is "TRY A SMALLER SAIL" helpful?
- Is the slalom too good for racing? Try the Downwind Slalom on slalom and
  wave boards.
- Do the freestyle and wave boards feel worth choosing for Freeride tricks?
- Are the hull shapes different enough to tell apart at chase distance?
