# 03: Play freely with a draft animation profile

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-10-03
Source: [Animation Lab later recommendations](../../../docs/animation-lab-handoff.md#later-recommendations)

## What to build

Launch the normal interactive game with the Animation Lab's working profile so the author can freely try its motions with gameplay input.

## Context

The existing Play in game button exports the working copy and launches one of eight scripted air-trick trials. The handoff explicitly records normal free play with a draft profile as a remaining feature.

## Acceptance criteria

- [ ] Launch normal interactive gameplay using the selected working profile and make the profile in use identifiable.
- [ ] Keep the draft preview scoped to that launch; ordinary launches continue to use the accepted runtime defaults.
- [ ] Preserve the working draft and committed runtime profile while trying the draft.
- [ ] Verify real input through entry, hold, release, landing, and return to sailing for the selected motion.

## Blocked by

No hard prerequisite recorded in the source. Confirm dependencies during triage.

## Comments

2026-10-03: Captured at the owner's request. The existing scripted Play in game trial remains useful for repeatable checks.

2026-10-05 — Triage: small. Add a Play freely button that launches normal Freeride with the exported working profile passed as a launch argument.
