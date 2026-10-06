# 34: Keep a riding rider from stalling or sailing backward off the wind (A34)

State: open
Status: ready-for-agent
Category: bug
Created: 2026-10-05
Source: found while improving bots ([A18](18-real-physics-bots.md))

## What to build

A rider who is upright, not wiped out and pointed 55–95° off the wind should
make headway. They should not sit still or sail backward for seconds with the
sail on the wrong side or the rider walking round the mast.

## Context

A18's bots now escape irons on their own (back the sail out, steer the bow
off), so the no-headway restart only fires when the board has stalled well off
the wind. In headless bot probes on the real main scene (Accessible realism,
Flat Water default wind, 4 bots), 2–4 restarts per 3 minutes remain. The rider
state 6 s into each stall falls into three groups:

- **Rig route never finishes.** `rig_contact.stage` 4–5, neither hand gripping,
  sail trimmed normally on the leeward side, 55–80° off the wind, board at
  0–3 m/s, often slightly backward. Related to
  [A28](28-luffing-route-loop.md), but it happens well off head to wind.
- **Backwinded after a turn.** `stable_wind_side` matches the wind side but the
  sail sits on the windward side (`sail_rotation_angle` about −12° to −19°
  with the wind from the left), sail drive negative (−116 to −289 N), board
  sailing backward at 4–9 m/s for the whole 6 s.
- **Becalmed on a reach.** Both hands gripping, sheet eased to 72–76°, sail
  drive 24–57 N at 60–90° off the wind, board under 0.6 m/s.

Reproduce with a `NativeGameServer` bot probe that loads `main.tscn` (see
`godot/tools/measure_host_rider_cost.gd`) and logs the rider when
`BotPilot._stalled_seconds` passes 4.5 s.

## Acceptance criteria

- [ ] Each group is either fixed or shown to be what a real rider would do.
- [ ] A headless regression puts a rider into the fixed state(s) and checks
      it makes headway within a few seconds with no reset.

## Comments

2026-10-05 — Triage (lead): ready for an agent. The backwinded group (board sailing backward at 4–9 m/s with the sail to windward) is something players can hit after any turn, so it comes first. Scheduled after Animation Lab 05–07, which touches the same stance and route code.
