# 24: Fix recovery into a rig-contact deadlock (A24)

Legacy ID: A24
State: open
Status: ready-for-human
Category: bug
Finding: F1
Original status: Open (handling change; needs playtest evidence)
Migrated: 2026-10-02
Source commit: 0a34a5c8e9aa7cd92a86347b826d868462b3976f
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f1-multiplayer-runs-a-different-physics-model)

## What to build

After a wipeout that starts mid-tack, recovery can leave the stance in a rig-contact deadlock (rider on the wrong side of the mast, sail stuck near 0°, until reset); fix the route restart in `RiderStance`/`RigBodyContact`

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Context

F1 records the observed bot probe: a wipeout beginning mid-tack restarted the route at stage 1 with the rider on the wrong side of the mast. The sail stayed near 0° and the board drifted backward until reset; the shared RiderStance means players can encounter it too.

A11 → A24 was the source review's suggested priority order. A11 is not recorded as a technical blocker for this fix.

## Acceptance criteria

- [x] Fix the route restart so a mid-tack wipeout recovers without trapping the rider and rig on opposite sides of the mast.
- [ ] Collect fresh playtest evidence for the resulting handling change.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

### 2026-10-03 — fix (Claude)

- **Cause.** Recovery set `RigBodyContact.stage` to 0 but left `exit_side`
  and `last_maneuver` from the interrupted tack. Once riding resumed,
  `prepare()` compared the sail's side with that stale `exit_side`, started
  a new route with `entry_side` on the wrong side, and sent the rider toward
  a target across the mast. The body could not pass the rig and the rig could
  not swing past the body.
- **Fix.** While recovering, `RiderStance.advance` sets `rig_contact.exit_side`
  from the side of the mast the rider's body is on (`-sign(body.x)`, the same
  convention `prepare()` uses for `entry_side`; `stance_side` when the rider
  is on the centreline) and clears `last_maneuver`. The route then restarts
  from where the rider actually climbs on, and walks them around the mast if
  the sail is on the other side.
- **First attempt, caught by CI.** Using `stance_side` (the sail's side)
  instead of the body's side assumed the rider always climbs on beside the
  sail. They climb on from the side they fell, so a push toward the board's
  right recreated the deadlock. `rider_input_trials` (the interruption case)
  failed in CI on this.
- **Regression.** `rider_stance_test._test_mid_tack_wipeout_recovers` wipes a
  headless rider out at each route stage 1–5 of a 13 m/s tack, pushed to each
  side (10 cases), then sails 10 s with no input. It fails if the route stays
  pinned at stage 1 or 2, where the rider has to get past the rig. On `main`,
  7 of 10 cases fail (stage 1 pinned for the whole run; the stage 2 case shows
  the reported signature mirrored: body x −0.27, sail 2.3°). With the
  first attempt, the 3 cases pushed right at stages 3–5 fail. With the fix,
  all 10 pass.
- **Not covered here:** with the board left near head to wind, the last route
  step (stage 6) can stay unfinished because the sail sits so close to the
  centreline that the body cannot reach the settle target. The rider is on the
  sail's side with both feet down. `main` behaves the same; it belongs with
  [28](28-luffing-route-loop.md).
- **Still green:** rider_stance, rider_sim, rider_contact,
  rig_body_contact_repro, rig_body_physics, rider_transfer_clearance,
  test_wind_surfer, rider_presentation, recovery_feedback,
  native_game_server (bots) and the CI rig input replay.
- **Found nearby, filed separately:** with no steering, a board left near head
  to wind keeps starting routes around the mast as the sail flaps across the
  centreline. This happens without a wipeout too, so it is not A24. See
  [28](28-luffing-route-loop.md).

`ready-for-human`: needs a hands-on session that wipes out mid-tack on both
tacks. Tracked in
[playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md).
