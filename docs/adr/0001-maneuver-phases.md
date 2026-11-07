# 0001: Tacks, gybes and walks round the mast run one declared sequence

Status: accepted, 2026-10-13. Owner playtest pending ([playtest 01 §3](../../.scratch/playtests/issues/01-game-feel-and-recovery-session.md)).

## Context

Seven fixes in a row, A24 → A28 → A34 → A35 → A36 → A37 → A38, each exposed
the next way a change of sides could fail. The cause was the same each time:
the decision to change sides and the forces during the change were spread
over three places that fed back into each other.

- `RigBodyContact.prepare` started, reversed and cancelled walks round the mast
  from the sail's yaw every tick, with its own deadbands (A28).
- To keep a clear path, the route holds the rig at 0.45 rad on its old side
  in stages 1–2. That held angle became `RiderSim.sail_rotation_angle`, so the
  force model sailed it. Held backed, it pushed the board and the rider
  backward (A34, A36).
- `RiderSim` patched the force schedule from stance state: sheeting dropped
  when the sail crossed the rider's side (A35), boom load followed whichever
  hand the stance had on the boom (A36), and a backed-sail flag applied only
  outside a turn (A34).

Each patch read something another patch had changed, so fixing one failure
moved the load to the next.

## Decision

`ManeuverSequence` (`godot/physics/maneuver_sequence.gd`) owns every change
of sides. `RiderSim` owns one per rider and hands it to the stance.

**One sequence for every kind.** A tack, a gybe and a walk round outside a
turn (the sail taken aback) all run the same phases:

| Phase | Route stages | What happens |
| --- | --- | --- |
| Depower | 1–2 | The rider lets go of the boom and steps forward. The route holds the rig on its old side. |
| Carry | 3–4 | In front of the mast, the rig swings across. |
| Sheet in | 5–6, then until sheeted | Back aft on the new side, the rider takes the new boom eased and sheets in. |

**The sequence decides; the route walks.** `ManeuverSequence.command`
decides each tick whether to start, keep or turn back a walk, and to which
side. It uses the wind's target angle for the sail, never the rig angle the
route holds. `RigBodyContact` keeps only the walk: `begin_walk`, `walk_to`
and `advance_route`. A standalone stance (presentation tests, the Animation
Lab) has its own sequence, so posed frames walk by the same rule.

**A declared force schedule per kind and phase.** `SCHEDULES` says what the
sail and the rider's hands carry in each phase:

| | Depower | Carry | Sheet in |
| --- | --- | --- | --- |
| Tack, gybe | Flag if backed, boom load through the hands | Flag, no boom load (held by the mast) | Sheet in to what the rider can hold |
| Walk round | Flag if backed, boom load through the hands | Draw, no boom load (held by the mast) | Sheet in to what the rider can hold |

- *Flag if backed:* the held rig never powers a backed sail, in any kind of
  turn. It used to apply only outside a turn.
- *Carry:* in a tack or gybe the board carries its speed through, so the rig
  flags until the rider takes the new boom. On a walk round outside a turn,
  often from a standstill, the rig fills on its new side as soon as it swings
  across, so the board gets going (A34's 5 s headway limit).
- *Sheet in to hold:* with a hand on the new boom the rider sheets in at
  most at the A35 rate. They ease again while the boom pull takes more than
  85 % of their strength, using SailingDynamics' new `rider_pull_load`.

SailingDynamics keeps its inputs and physics. It gains one diagnostic
output, `rider_pull_load`.

**The board's turn, and how sheet-in ends (added 2026-11-06).** RiderSim's
tack or gybe has two phases:
- APPROACH: still on the starting side.
- CROSSED: the wind is on the new side now. This is live, not latched.

How each phase ends:

| Phase | Ends when | Outcome |
| --- | --- | --- |
| CROSSED | past the exit angle (44° for a tack, 150° for a gybe), at least 0.2 s into the turn | completes |
| CROSSED | `CROSSED_TURN_SECONDS` (4 s) on the new side, making headway | completes: pinching high after a tack, or running deep after a gybe, is still the new tack |
| CROSSED | `CROSSED_TURN_SECONDS` on the new side, with no headway (in irons) | cancelled |
| APPROACH | bears away past the exit angle after having crossed | cancelled: the turn fell back |
| APPROACH | `APPROACH_TURN_SECONDS` (3.5 s) without crossing | cancelled |

A cancelled turn emits `maneuver_cancelled`. If its walk round the mast has
begun, the walk finishes as a plain walk round, on WALK's schedule.

Sheet-in ends at a full sheet, or once the rider holds steady: a hand on the
boom, and the sheet gaining less than 5% over 0.5 s. Without that second rule,
in strong wind the hold limit can keep the sheet hunting short of full
indefinitely.

The owner chose a cancel for a turn that falls back, and a load bound rather
than a time bound for sheet-in.

## Consequences

Measured with `tools/maneuver_probe.gd`. The turn matrix is 240 cases:
tacks and gybes at 8–20 m/s, all three realism levels, both sides, two
steering limits. Cases where the rider is catapulted on the entry reach,
before turning, are left out on both builds (8 on Gentle Chop, 18 on Rolling
Swell): that is A32's overpowered reach, not the turn. The bot race is 4 bots
× 4 wind offsets × 180 s round the Windward Circuit on the main scene's sea.

| | main (0a4c6c9) | this decision |
| --- | --- | --- |
| Gentle Chop: turns that sail away | 225 / 232 | 231 / 232 |
| Gentle Chop: stalls / catapults | 4 / 3 | 1 / 0 |
| Rolling Swell: turns that sail away | 192 / 222 | 203 / 222 |
| Rolling Swell: stalls / catapults / walk unfinished | 15 / 11 / 2 | 13 / 3 / 1 |
| Bot tacks completed | 160 / 235 (68 %) | 131 / 183 (72 %) |
| Bot gates scored | 91 | 96 |
| Bot no-headway restarts | 2 | 1 |
| Bot wipeouts | 2 | 1 |

Rolling Swell still has 2 "bailed landing" wipeouts on both builds, where the
board leaves a swell mid-turn. This decision does not address them.

**Probe correction, 2026-11-06.** The turn matrix above ran every case on one
wind field whose clock never moved. The sea stood still, and each rider's wind
shadow stayed fresh for every later case, so later riders sailed into up to 11
earlier wakes. Most of the stalls, and the unfinished walk, came from that. With
each case starting the clock afresh, advancing it every tick and clearing its
own shadow, the same build (6083510) measures:

| | leaky probe | fixed probe |
| --- | --- | --- |
| Gentle Chop: turns that sail away | 218 / 224 | 224 / 224 |
| Gentle Chop: stalls / catapults | 5 / 1 | 0 / 0 |
| Rolling Swell: turns that sail away | 204 / 224 | 216 / 222 |
| Rolling Swell: stalls / catapults / walk unfinished / bailed landing | 17 / 2 / 1 / 0 | 0 / 0 / 0 / 6 |

All 6 remaining Rolling Swell failures are bailed landings off a swell mid-tack,
which a moving sea now exposes. Compare branches only with the fixed probe.

- **Handling changes in strong wind.** A tack loses more speed through the
  carry, then builds it back as the rider sheets in. In the traced 20 m/s
  Balanced tack the board coasts at about 4 m/s through the carry instead of
  accelerating to 12 m/s with nobody on the boom. It then reaches 16 m/s within
  5 s of the rider taking the boom, without the catapult main had. This
  needs hands on the controls (playtest 01 §3).
- **Overpowering on a plain reach is unchanged.** The sheet-in limit applies
  only until the rider is sheeted in after a change of sides. Holding power on
  a reach remains [A32](../../.scratch/architecture-review/issues/32-overpowered-sail-model.md)'s
  decision.
- **A20 holds.** The stance is still headless and identical for presented and
  headless riders; only who decides moved.
- **New failure modes go in one place.** A change to how a turn loads the
  rider is a row in `SCHEDULES`. `maneuver_sequence_test` locks the phase
  order and the strong-wind tack exit. The probe compares a branch with main
  on the same cases.
- **Telemetry** carries `maneuver_phase` (for example "tack · carry"), shown
  on the Instrumented HUD as ROUND THE MAST.
