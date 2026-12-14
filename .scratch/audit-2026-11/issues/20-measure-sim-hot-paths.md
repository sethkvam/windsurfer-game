# 20: Measure wind sampling and host copies before optimizing

State: closed
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`WindField.sample_at` rebuilds per-time values on every call (62-110 streaks plus every rider per tick), and the host deep-copies mode state each tick and each snapshot four times. Agreed: measure with `godot/tools/measure_host_rider_cost.gd` first, then act only on what the numbers show.

## Acceptance criteria

- [x] A baseline per-tick cost for a full room and for wind sampling is recorded here.
- [x] Any optimization lands only with a before/after number and bit-identical simulation traces.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — Measured (lead) with `godot/.godot/probes/hot_paths.gd`, best of 5 runs (other agents were loading the CPU, so these are upper bounds). Wind: 118 `WindField.sample_at` calls per tick (110 High-quality streaks plus 8 riders) cost 0.56 ms per tick, 4.7 us per sample, about 3% of a 60 Hz frame. Host, full 8-rider room: `NativeGameServer.step` 3.0 ms per tick; of that, mode copies plus the mode step take 0.079 ms in an active Gale Run and 0.036 ms in an active Warboard; one `snapshot()` takes 0.055 ms at 20 Hz. Decision: no optimization. The host's cost is the eight rider simulations, not the copies (removing the copies saves under 0.1 ms per tick). Caching per-time wind values would save at most about 0.3 ms per tick on High, and would need cache invalidation on six entry points that must stay bit-identical; it doesn't earn that risk now. Re-measure here if the streak count or room size grows.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
