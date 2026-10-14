# 46: Share settings choice bounds between profile and runtime

State: open
Status: needs-triage
Category: bug
Created: 2026-10-13
Source: Architecture review, 2026-10-13, settings validation finding

## Problem and intended behavior

`godot/core/player_profile.gd::_sanitize_settings` clamps time of day to `0..3`,
while `godot/core/game_settings.gd::apply_persisted` derives the upper bound
from `godot/world/time_of_day.gd::NAMES`. Saved and runtime settings should derive
their bounds from the same choice definitions.

The current names list has four entries, so these paths agree today. This is a
latent validation defect when that list changes, rather than proof of a current
lost time-of-day choice. The completed Kit refactor ([A39](39-unify-rider-kit.md))
centralizes kit bounds but leaves this non-kit duplication.

## Context and artifacts

[Detailed source notes and validation scope](../review-2026-10-13.md#settings-defect--shared-choice-bounds) ·
[Original review summary with all three defects](../artifacts/2026-10-13/review-summary.md)

`TimeOfDay.clamp_preset(index)` already derives its limit from `NAMES` and is a
candidate for reuse at both saved-setting boundaries. Keep UI cycling's wrap
behavior distinct from profile/runtime normalization's clamp behavior. Compare
all authoritative supported choices plus invalid low/high values through both
boundaries, retaining existing save and default semantics.

No broader architecture candidate is a prerequisite. This issue retains the
settings finding independently of completed Kit validation; no supported
time-of-day choice is currently shown to be lost.

## Acceptance criteria

- [ ] Profile and runtime time-of-day validation share the authoritative bounds
      or a small existing normalization helper.
- [ ] Review neighboring duplicated choice bounds and consolidate proven
      inconsistencies without introducing a general settings framework.
- [ ] Focused coverage checks every supported time-of-day choice and invalid
      low/high saved values through profile load and runtime application.
- [ ] Existing save compatibility, defaults and UI cycling behavior remain intact.

## Comments

2026-10-13 — Filed separately so the completed Kit candidate does not hide the
remaining settings validation finding. Current source and four-choice list were
verified while filing; no runtime tests were executed.

2026-10-13 — Added the existing bounded helper, explicit latent-defect
qualification and source/validation pointers; preserved the original finding
in the review artifacts.
