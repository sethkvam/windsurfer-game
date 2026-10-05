# 28: Stop the mast route looping while the board luffs head to wind

State: open
Status: ready-for-human
Category: bug
Created: 2026-10-03
Source: found while fixing [A24](24-recovery-rig-deadlock.md)

## What to build

When a board sits close to head to wind with no steering, the rider should
stay on one side of the mast until the sail clearly fills on the other side.
They should not keep walking around the mast.

## Context

`RigBodyContact.prepare` starts a route whenever the requested sail yaw passes
±0.14 rad on the side opposite `exit_side`. When the board is luffing, the
sail's requested angle flaps across the centreline. Each crossing starts a new
route, a reversal sets `exit_side` back to the entry side, and the rider walks
around the front of the mast and back to the same side. During stages 1–2 the
route also holds the rig at 0.45 rad on the entry side, and that angle feeds
back into `RiderSim.sail_rotation_angle`.

Evidence from a headless probe (13 m/s, tack released at route stage 3, then
no input for about 26 s): 1567 of 1567 ticks spent routing, with 32 stage
changes, and the board still near heading 96° at 2.3 m/s. A wipeout at stage
3 followed by no input loops the same way, and steering either way after
recovery did not end the loop within the probe window either. No single stage
pins, so A24's regression test does not cover this.

A related case: when a route reaches its last step (stage 6) with the sail
only about 9° off the centreline, the body cannot get within 0.10 m of the
settle target, so the route never finishes. The rider is on the sail's side
with both feet down, but `stage != 0` keeps the stance in route mode
(no counterbalance or boom fitting). It is reproducible headlessly: a 13 m/s
tack wiped out at route stage 5, then no input.

It's unclear how much a player notices this, since a steering player usually
leaves irons. Check it in the playtest before scheduling a fix.

## Acceptance criteria

- [ ] Confirm in play whether the loop is visible or affects handling.
- [x] If it does, add hysteresis or a commit threshold so a flapping sail does
      not start a route, and add a headless regression test for a cancelled tack
      left luffing.

## Comments

2026-10-05 — Triage: the stage-6 stall is a plain bug (route mode never ends, so no counterbalance), and hysteresis on route starts is cheap and testable headlessly. Fix both now; section 3 of playtest 01 still checks the result in play.

### 2026-10-05 — fix (Claude)

A trace of the released tack showed two loops feeding each other:

1. The board luffs, the sail drifts onto the rider's side, and a route starts
   round the mast.
2. In stages 1–2 the route holds the rig at 0.45 rad on the entry side
   (`resolve`). `RiderSim` reads that held angle back as its sail angle, so
   `prepare` sees a request for the entry side and turns the rider back. The
   held sail also drove the board back toward the original tack, from heading
   140° to 108°.

Changes in `RigBodyContact.prepare`:

- **Commit threshold.** Outside a tack or gybe, the sail must pass 0.30 rad
  (`ROUTE_COMMIT_RAD`), not 0.14, before it starts or redirects a route.
  During a manoeuvre the 0.14 rad deadband is unchanged.
- **No reversal from its own hold.** A route started by the sail
  (`route_from_maneuver` false) does not reverse during stages 1–2 with no
  manoeuvre, because the requested angle there is the route's own hold.
  Tack- and gybe-started routes keep the existing cancel-and-return behaviour.
- **Settle step finishes.** Stage 6 completes once the body is on the exit side
  of the centreline (x · exit_side < −0.05 m), even if a sail near the
  centreline blocks the last few centimetres. The sailing stance fits the body
  from there.

Probe (13 m/s, 26 s with no input after the event):

| Case | main: routing ticks / stage changes | fix |
| --- | --- | --- |
| Tack released at stage 3 | 1560/1560, 31 | 373/1560, 9, ends at stage 0 |
| Wipeout at stage 3 (push right) | 1560/1560, 6, stage 6 held 1226 ticks | 350/1560, 7, ends at stage 0 |
| Wipeout at stage 5 (push left) | 1549/1560, 6, stage 6 held 1145 ticks | 412/1560, 7, ends at stage 0 |

The rider now walks round once when the sail fills on the other side and then
stays put. The new regression `rider_stance_test._test_luffing_board_settles`
covers the released tack and the stage-5 wipeout; both fail on `main`.

Still green (each bare, run in parallel, all under 15 s): rider_stance,
rider_sim, rider_contact, rig_body_contact_repro, rig_body_physics,
rider_transfer_clearance, test_wind_surfer, rider_presentation,
recovery_feedback, native_game_server, trick_trial (6/6), and the CI rig input
replay (6 cases, no invariant errors, 2.7 s).

Kept open as `ready-for-human`: section 3 of
[playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md)
still checks whether a rider left in irons looks settled.
