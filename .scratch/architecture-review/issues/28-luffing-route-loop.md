# 28: Stop the mast route looping while the board luffs head to wind

State: open
Status: ready-for-agent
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
- [ ] If it does, add hysteresis or a commit threshold so a flapping sail does
      not start a route, and add a headless regression test for a cancelled tack
      left luffing.

## Comments

2026-10-05 — Triage: the stage-6 stall is a plain bug (route mode never ends, so no counterbalance), and hysteresis on route starts is cheap and testable headlessly. Fix both now; section 3 of playtest 01 still checks the result in play.
