# 03: Play freely with a draft animation profile

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-03
Source: [Animation Lab later recommendations](../../../docs/animation-lab-handoff.md#later-recommendations)

## What to build

Launch the normal interactive game with the Animation Lab's working profile so the author can freely try its motions with gameplay input.

## Context

The existing Play in game button exports the working copy and launches one of eight scripted air-trick trials. The handoff explicitly records normal free play with a draft profile as a remaining feature.

## Acceptance criteria

- [x] Launch normal interactive gameplay using the selected working profile and make the profile in use identifiable.
- [x] Keep the draft preview scoped to that launch; ordinary launches continue to use the accepted runtime defaults.
- [x] Preserve the working draft and committed runtime profile while trying the draft.
- [ ] Verify real input through entry, hold, release, landing, and return to sailing for the selected motion.

## Blocked by

No hard prerequisite recorded in the source. Confirm dependencies during triage.

## Comments

2026-10-03: Captured at the owner's request. The existing scripted Play in game trial remains useful for repeatable checks.

2026-10-05 — Triage: small. Add a Play freely button that launches normal Freeride with the exported working profile passed as a launch argument.

### 2026-10-05 — implementation (Claude)

- **Lab.** A **Play freely** button beside Play in game saves the working copy
  to the same `user://animation-lab-play-in-game/working-copy.tres` and starts
  the normal game with `-- --animation-profile=<path>`. Both buttons share
  `_save_play_profile()`.
- **Game.** `main.gd`'s `apply_draft_animation_profile` reads that argument,
  loads the draft uncached, and gives it to the local rider's stance only, for
  that launch. A missing or invalid file is ignored with a warning. The window
  title gets "· draft animation working-copy.tres", and a gold
  `DRAFT ANIMATION · working-copy.tres` label sits at the top centre of the
  screen. Without the argument nothing changes.
- **Preservation.** The runtime profile `player/rider_animation_defaults.tres`
  and saved drafts are never written; only the play copy is.
- **Docs.** `docs/animation-lab.md` describes Play freely and the
  `./go.sh -- --animation-profile=…` terminal form.

Verified:

- `integration_smoke_test` now checks that an ordinary launch uses the runtime
  profile, that a draft path drives the local rider and adds the label, and that
  the runtime resource is unchanged.
- `animation_lab_test` (46 replay cases, 9.1 s) and the main-scene smoke pass.
- A real windowed launch (`--write-movie`, 60 frames) shows the label above
  the activity menu.

Still for a person: the fourth criterion. Try a draft's motion with real input
through entry, hold, release, landing and the return to sailing. That fits
[Animation Lab 04](04-animation-lab-verification.md)'s human session.
