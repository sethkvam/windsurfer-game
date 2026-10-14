# 02: Foam wake trails (Visuals 23)

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner's visuals list, item 23

## What to build

Wakes and gybe arcs leave foam on the water that fades over a few seconds,
for ghosts too. The ocean had wave and shore foam but nothing that persists.

## Acceptance criteria

- [x] Board foam stays where it was laid and fades over a few seconds.
- [x] A carve gybe leaves a wider, longer-lasting arc.
- [x] The personal-best ghost lays its own, fainter foam.
- [x] Bots get foam through the same board effects.
- [ ] Owner playtest: the arc reads behind you in chase view and stays cheap
      on Performance (playtest 03 §2).

## Later

Mirza Beig's receding-wave foam.

## Comments

### 2026-10-13 — implementation (Claude)

- `player/foam_trail.gd` (`FoamTrail`) replaces the CPU-rebuilt
  `ImmediateMesh` ribbon. A shared static mesh of 512 strips reads a ring of
  samples (position, birth time, life, right axis, strength, width) from a
  512×2 float texture; a frame writes at most two texels. The vertex shader
  spreads (0.6 m per √s), conforms to the waves and collapses any quad whose
  samples are not consecutive in time, so strips never bridge a jump or the
  ring seam. The fragment shader breaks the foam into lace with ragged edges
  and lets broad patches linger.
- `BoardVFX` lays foam for 2.5–6 s with intensity; a carve (smoothed yaw rate)
  widens it up to 2.3×, throws it 0.3 m to the outside and adds 1.5 s.
  Reduced motion keeps 60 % of the life.
- `GhostDirector` gives the ghost a pale foam trail from its replayed board,
  laid while it moves on the water and lifted in the air or when the lap ends.
- Verified: `graphics_fx_test` (including a new check that foam after a lift
  starts a separate strip), `ghost_replay_test`, `planing_feedback_test`, and a
  rendered 6 s carve-gybe arc.
