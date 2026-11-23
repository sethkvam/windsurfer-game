# 20: Measure wind sampling and host copies before optimizing

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`WindField.sample_at` rebuilds per-time values on every call (62-110 streaks plus every rider per tick), and the host deep-copies mode state each tick and each snapshot four times. Agreed: measure with `godot/tools/measure_host_rider_cost.gd` first, then act only on what the numbers show.

## Acceptance criteria

- [ ] A baseline per-tick cost for a full room and for wind sampling is recorded here.
- [ ] Any optimization lands only with a before/after number and bit-identical simulation traces.
- [ ] `validate.sh` passes.

## Comments
