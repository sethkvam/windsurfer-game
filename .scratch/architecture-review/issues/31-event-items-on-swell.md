# 31: Keep event pickups and markers on the moving sea (A31)

Legacy ID: A31
State: open
Status: ready-for-agent
Category: bug
Finding: A11 follow-up
Created: 2026-10-05

## Observed behavior

Since A11, online and bot events run on the chosen sea condition instead of
Flat Water. The room's pickups (`NativeGameServer._create_pickups`) sit at a
fixed height of 0.8 m, and the bridge draws them, projectiles and the Storm
Crown ring at fixed heights too. On Big Wave Sets the water moves between
about -5 m and +6.6 m in open water, where the pickups are, so:

- a pickup can be drawn deep under a crest or floating far above a trough;
- collection uses a 3D 7 m radius (`PICKUP_RADIUS`), so a rider on a high
  crest or deep trough can pass straight over a pickup without collecting it.

On Rolling Swell (the default, about ±1.4 m) the effect is small. Gale Run
checkpoints already allow 1.5 × their radius vertically.

Found by reading the code during A11; not yet seen in a playtest.

## What to build

Make pickup collection horizontal (or sample the wave height at the pickup),
and draw pickups and the Storm Crown ring on the sampled water surface.

## Acceptance criteria

- [ ] A rider on a Big Wave Sets crest or trough collects a pickup it sails over.
- [ ] Pickups and the Storm Crown ring stay at the water surface on every sea.

## Comments
