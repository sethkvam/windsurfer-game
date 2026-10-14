# 40: Have activities declare their session conditions

State: open
Status: needs-triage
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

## Acceptance criteria

- [ ] One activity definition supplies its title, supported modes and relevant
      course/freestyle capabilities to the director, network bridge and UI.
- [ ] Conditions cover weather, sea, light, wind shifts, borrowed board, spawn
      and record identity where applicable; use the existing Kit from
      [A39](39-unify-rider-kit.md).
- [ ] Start, exit and rematch apply and restore every override consistently,
      including returning the player's own weather and kit.
- [ ] Daily records and ghosts remain separated by UTC date; Skill trials keep
      their own records and fixed conditions.
- [ ] Focused lifecycle tests exercise public activity operations for a course,
      Daily Circuit, Skill trial and Freeride, preserving mode/authority rules.

## Comments

2026-10-13 — Captured as a proposal for triage. Choose the smallest declaration
that serves these consumers; a general activity framework is outside scope.
