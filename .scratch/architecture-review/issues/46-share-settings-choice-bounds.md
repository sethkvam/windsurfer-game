# 46: Share settings choice bounds between profile and runtime

State: closed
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

- [x] Profile and runtime time-of-day validation share the authoritative bounds
      or a small existing normalization helper.
- [x] Review neighboring duplicated choice bounds and consolidate proven
      inconsistencies without introducing a general settings framework.
- [x] Focused coverage checks every supported time-of-day choice and invalid
      low/high saved values through profile load and runtime application.
- [x] Existing save compatibility, defaults and UI cycling behavior remain intact.

## Comments

2026-10-13 — Filed separately so the completed Kit candidate does not hide the
remaining settings validation finding. Current source and four-choice list were
verified while filing; no runtime tests were executed.

2026-10-13 — Added the existing bounded helper, explicit latent-defect
qualification and source/validation pointers; preserved the original finding
in the review artifacts.

2026-10-14 — Both saved time-of-day boundaries now reuse
`TimeOfDay.clamp_preset`. Profile art style, graphics quality, camera view,
outfit, helmet, skin tone, board livery and sail livery bounds now derive from
the same GameSettings name lists as runtime application, removing the same
latent hardcoded-bound drift. Their current limits agree; defaults and schema
are unchanged. Sea bounds remain derived from the matching four simulation
gains/runtime names; Kit already shares normalization. Volume and booleans are
not choice-list bounds and remain unchanged.

Extended `player_profile_test.gd` with every supported choice plus -1 and
the choice count through raw version-1 JSON profile load and direct runtime
application, and checked time-of-day UI wrapping separately. Targeted command:
`/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --fixed-fps 60 --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-67499920/godot --script res://tests/run_tests.gd -- player_profile_test`.
The initial attempt hit missing global classes and stalled after autoload
failure; interrupted (elapsed time not captured). Ran
`/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-67499920/godot --import`
once (exit 0, 4.19s), then targeted passed in 0.24s.
Full suite: same targeted command without `-- player_profile_test`, passed
74 tests, exit 0, 81.90s wall time (runner: 81.6s). Sandbox log/editor-settings
writes and .NET socket initialization reported permission errors; the full run
also reported 200 leaked ObjectDB instances, 13 resources still in use and a
PagedAllocator cleanup error at exit. No suite test failures or script errors
were reported in the successful runs. `git diff --check` passed.

2026-10-15 — Closed: merged to main in PR #38 (`bdffb4a`, merge `f44d4b2`). Every acceptance criterion is covered by the 2026-10-14 implementation notes above.
