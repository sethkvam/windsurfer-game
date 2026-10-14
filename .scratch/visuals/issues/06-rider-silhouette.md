# 06: Rider silhouette (Visuals 27)

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner's visuals list, item 27

## What to build

Show the rider's outline when a wave face or the sail hides them.

## Acceptance criteria

- [x] The rider's outline shows where a wave lies between the camera and the
      rider.
- [x] The outline shows where the sail canopy lies between them.
- [x] The rider's own body and the water lapping at the board never trigger
      it.
- [x] Only the rider the camera follows carries it; bots and ghosts do not.
- [ ] Owner playtest: the outline helps on Big Wave Sets and behind the sail
      without flicker (playtest 03 §6).

## Later

The Super Mario Galaxy fan game.

## Comments

### 2026-10-13 — implementation (Claude)

- `player/rider_silhouette.gd` overlays every rider mesh with a shader drawn
  last (render priority 100) without depth testing. Each pixel checks the line
  to the camera: 14 samples against the shared wave function (skipping the
  first half metre so water at the board never counts), and an intersection
  with the canopy's plane inside its tack–head–clew triangle. Other pixels are
  discarded, so neither the sea nor the sail had to start writing depth, and
  no other transparent effect changed. The outline is bright at the rim and
  faint across the body.
- `WindSurfer.present_rider` enables it for the rider reading local input and
  feeds it the sea each tick.
- Verified: `rider_presentation_test` (overlay on every rider mesh, removed
  when disabled), captures behind the sail from both sides and with
  submerged legs on Big Wave Sets.
