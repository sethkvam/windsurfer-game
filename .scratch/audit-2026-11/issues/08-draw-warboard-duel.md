# 08: Draw the Warboard duel on clients

State: open
Status: needs-triage
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Clients receive `duel_snapshot` (participants, projectiles, health) but only read its `phase`, so a human cannot see the duel they fight. This is feature work filed from the audit; it needs a design for where and how the duel is shown.

## Acceptance criteria

- [ ] The duel's arena, both duellists, projectiles and health are visible to both players while a duel runs.
- [ ] Feel check by the owner.

## Comments
