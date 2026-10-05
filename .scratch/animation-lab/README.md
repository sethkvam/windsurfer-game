# Animation Lab follow-ups

Captured on 2026-10-03 from the [Animation Lab handoff](../../docs/animation-lab-handoff.md). Each issue starts open with `Status: needs-triage`; its file holds the current state.

| Issue | Outcome |
| --- | --- |
| [01: Mirror trick poses by tack](issues/01-trick-tack-mirroring.md) | Rider poses lean and reach correctly relative to the sail on both tacks |
| [02: Shape animation phases and transitions](issues/02-phase-transition-controls.md) | Explicit entry/hold/release shaping and common transition polish |
| [03: Play freely with a draft animation profile](issues/03-draft-free-play.md) | Try a working profile in normal interactive gameplay |
| [04: Complete animation and lab verification](issues/04-animation-lab-verification.md) | Human feedback and the remaining rendered/UI coverage |
| [05: Make the lab's grab release match gameplay](issues/05-lab-grab-release-timing.md) | Lab and gameplay release a grab at the same moment |
| [06: Keep the torso continuous through take-off and landing](issues/06-jump-takeoff-landing-torso.md) | No torso pop at touchdown; a shapeable take-off |
| [07: Ease hand transfers in tacks and gybes](issues/07-ease-tack-gybe-hand-transfers.md) | Mast hand transfers accelerate and settle instead of moving at a fixed cap |

The handoff recommends mirroring first, then evaluating phase shaping and common transitions. This is a priority suggestion; it establishes no hard blocking edges between these issues. Coordinate shared limb-blend work with [A25: rider limb presentation](../architecture-review/issues/25-rider-limb-presentation.md).

See [all tracked work](../README.md) for the architecture backlog and tracker conventions.
