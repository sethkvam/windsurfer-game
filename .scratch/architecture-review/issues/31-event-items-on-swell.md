# 31: Keep event pickups and markers on the moving sea (A31)

Legacy ID: A31
State: closed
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

- [x] A rider on a Big Wave Sets crest or trough collects a pickup it sails over.
- [x] Pickups and the Storm Crown ring stay at the water surface on every sea.

## Comments

**2026-10-05 (agent):** Built and closed.

- Host: `NativeGameServer._collect_nearby_pickup` measures the 7 m reach
  horizontally, so a rider collects a pickup at any wave height. Storm Crown
  scoring was already horizontal (`StormCrownAuthority._inside_hill`).
- Clients: `NetworkGameplayBridge._process` places each visible pickup on the
  sampled water every frame, at the host's height above calm water
  (`WaveSurface.sample_at` on the player's `WindField`, which follows the
  host's sea since A11). The Storm Crown ring now uses a shader built from
  `WaveSurface.shader_code()`, like the board's wake, so every part of the
  68 m ring rides the swell under it rather than sitting at one height. Its cull
  margin covers `WaveSurface.MAX_DISPLACEMENT`.
- Projectiles are left as they are. They fly in 3D from the shooter's real
  position, and hits are tested in 3D against riders who are already on
  the water.
- Verified by the new `event_items_on_swell_test` (0.2 s): on Big Wave Sets
  the water over the east ammo pickup peaks at 5.6 m and falls to -4.6 m. At
  both heights a rider 6 m to the side, outside the old 3D reach, collects
  the pickup, and a rider 10 m away does not. Through the real bridge in a solo
  Storm Crown, the pickup rises with the 5.6 m crest and the ring's shader gets
  the Big Wave Sets gain and clock. A windowed probe rendered the ring
  shader with no compile errors. Full suite: 66 tests passed in 44.4 s.
- The visual check is one line in
  [playtest 02 section 5](../../playtests/issues/02-big-wave-sets-session.md).
