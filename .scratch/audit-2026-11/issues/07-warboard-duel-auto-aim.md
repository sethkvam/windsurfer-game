# 07: Aim Warboard duel shots at the opponent

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

During a Warboard action duel the rider's physics are off, so `aim_yaw` is the rider's frozen facing and shots fly along it. Agreed design: duel shots aim at the opponent, and the skill is in dodging.

## Acceptance criteria

- [ ] A duel shot from either seat travels toward the opponent's current duel position, covered by a test that failed before the fix.
- [ ] Bots and humans aim the same way, decided on the host; the client sends no aim.
- [ ] `validate.sh` passes.
- [ ] Drawing the duel on clients is filed separately as [08](08-draw-warboard-duel.md).

## Comments
