# 40: Have activities declare their session conditions

State: closed
Category: enhancement
Created: 2026-10-13
Source: Architecture review, 2026-10-13, candidate 2 (Strong)

## Problem and proposal

Activity identity, titles and behavior are repeated in the director, controller,
network bridge and HUD panels. Daily Circuit and Skill trial conditions also
branch inside `ActivityDirector`. Let each activity declare its capabilities
and conditions, and let the director apply and restore that value.

Start with `godot/gameplay/activity_director.gd`, `daily_circuit.gd`,
`skill_trial_director.gd`, `courses/course_catalog.gd`,
`godot/ui/activity_controller.gd`, and `godot/network/network_gameplay_bridge.gd`.
Inventory their HUD consumers before replacing the duplicated activity lists.

## Context and artifacts

[Detailed source map and lifecycle notes](../review-2026-10-13.md#candidate-2--activity-declarations) ·
[Original before/after diagram](../artifacts/2026-10-13/architecture-review.html#conditions)

`ActivityController` keeps local/circuit/authority lists and a `trial-` prefix
rule; `ActivityDirector` keeps its own course list and branches in
`_apply_conditions`, `_start_wind_shifts` and `_restore_conditions`.
`DailyCircuit.conditions` intentionally preserves RNG draw order across added
fields. Its `record_id` keys both the day's best time and ghost.

Inventory actual consumers before choosing the smallest shared declaration.
Reuse `lend_board` / `return_board` from completed Kit work. Capture a lifecycle
matrix covering countdown, start, exit and rematch for Freeride, course, Daily
and trial, including mode authority and the weather-provider fallback.

## Acceptance criteria

- [x] One activity definition supplies its title, supported modes and relevant
      course/freestyle capabilities to the director, network bridge and UI.
- [x] Conditions cover weather, sea, light, wind shifts, borrowed board, spawn
      and record identity where applicable; use the existing Kit from
      [A39](39-unify-rider-kit.md).
- [x] Start, exit and rematch apply and restore every override consistently,
      including returning the player's own weather and kit.
- [x] Daily records and ghosts remain separated by UTC date; Skill trials keep
      their own records and fixed conditions.
- [x] Focused lifecycle tests exercise public activity operations for a course,
      Daily Circuit, Skill trial and Freeride, preserving mode/authority rules.

## Comments

2026-10-13 — Captured as a proposal for triage. Choose the smallest declaration
that serves these consumers; a general activity framework is outside scope.

2026-10-13 — Expanded the handoff with current source entry points, existing
test starting points and durable copies of the original review artifacts.

2026-10-15 — Triaged ready-for-agent and implemented (Claude), on the owner's
request to start it. `gameplay/activity_catalog.gd` declares every activity
once: its selector fields, supported modes, `authority_backed`, the host
`match_mode` it follows, and capabilities (`times_course`, `lap_records`,
`freestyle`, `skill_trial`, `records_per_day`). Courses come from
`CourseCatalog` and Skill trials from `SkillTrialDirector.TRIALS`, so adding
either needs no other list. `ActivityCatalog.session(id, date)` resolves what a
session sails: course, record id, fixed conditions (weather, sea, light), lent
board, spawn and wind-shift pattern; the Daily's comes from
`DailyCircuit` unchanged, so RNG draw order and per-UTC-day records and ghosts
stay as they were.

Consumers moved onto it: `ActivityController` (the local/circuit/authority
lists and the `trial-` prefix are gone), `ActivityDirector` (fixes the session
at each countdown, applies every override in one place and restores them all on
exit), `NetworkGameplayBridge` (supported modes and titles),
`ActivityHUD` (End session for freestyle activities), `CoursePanel`,
`TrickPanel` and `MultiplayerHUD` titles. Two small behaviour changes: leaving a
session with overrides returns the course's own start rather than the home
spawn (identical today, as only the Windward Circuit is shown in the menu), and
the Daily also returns any lent board (a no-op today).

Verification (Godot 4.7.2, bare commands): new `activity_session_test` sails a
course time trial, the Daily Circuit, the foil Skill trial (lent board, own
start) and Freeride through the HUD's start, finish, rematch and exit signals,
and checks course, record, sea, light, shifts, board and spawn at each
countdown and after a rematch, and that exit returns every one of them plus the
paused weather. It also checks the catalog declares every course and trial
once. `activity_hud_test`'s Freeride fixture now carries `freestyle`. Full
suite: 77 tests passed in 100.2 s.
