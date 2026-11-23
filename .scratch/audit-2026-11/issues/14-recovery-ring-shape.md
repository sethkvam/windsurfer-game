# 14: Draw the recovery water ring as a ring

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The ring shader's `smoothstep` edge pairs are reversed, so it draws a filled disc out to radius 0.72.

## Acceptance criteria

- [ ] The ring's alpha is zero at the centre and peaks in a band near the rim, checked by evaluating the shader's falloff at sample radii.
- [ ] `validate.sh` passes.

## Comments
