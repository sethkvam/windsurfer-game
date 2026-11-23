# 12: Gate shared gamepad buttons by activity

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Pad Y is both `reset_board` and `cycle_weapon`, and pad X is both `trick_signature` and `combat_reload`. Nothing gates reset, so cycling weapons in Gale Run or Storm Crown sends the rider back to spawn. Agreed design: in combat activities Y and X are combat-only.

## Acceptance criteria

- [ ] In a combat activity, pressing the shared buttons cycles or reloads and neither resets the board nor fires the signature, covered by a test that failed before the fix.
- [ ] Outside combat, Y still resets and X still fires the signature.
- [ ] The README's gamepad paragraph describes the gating.
- [ ] `validate.sh` passes.

## Comments
