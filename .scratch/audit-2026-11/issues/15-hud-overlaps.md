# 15: Stop HUD panels overlapping

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

From geometry: the combat HUD (top right, layer 24) sits on the wind compass panel (top right, layer 20), and the playtest recording strip covers the tutorial card's Skip button.

## Acceptance criteria

- [ ] A layout check builds the HUD headless, opens each combination that can show at once, and asserts no two visible panels intersect; it failed before the fix.
- [ ] A rendered capture confirms the result.
- [ ] `validate.sh` passes.

## Comments
