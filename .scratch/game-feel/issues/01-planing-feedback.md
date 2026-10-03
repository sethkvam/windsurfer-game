# 01: Make getting onto the plane feel like a payoff

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-10-03
Source: [Claude's build prioritization thoughts](../../build-prioritization/claude-build-prioritization-thoughts.md#new-ideas)

## What to build

When the board crosses onto the plane, give the player a distinct, layered
cue: a sound change, a spray change, a slight camera pull-back, and controller
rumble. Dropping off the plane should read just as clearly in reverse.

## Context

`SailingDynamics` already computes `planing_factor` (a smoothstep around
`GameConfig.PLANING_THRESHOLD_MPS`) and the HUD shows "planing  N %". Board VFX
already scale wake width with planing. What is missing is a moment: the
transition itself has no audio, camera or haptic signature. Rumble is listed
in the architecture review's polish ideas (A19).

## Acceptance criteria

- [ ] Detect plane entry and exit from `planing_factor` with hysteresis so a
      rider hovering at the threshold does not flicker the cue.
- [ ] Play a planing audio layer whose level follows `planing_factor`, plus a
      short one-shot on entry.
- [ ] Pull the chase camera back slightly and widen the field of view while
      planing, eased so it never snaps.
- [ ] Pulse controller rumble on plane entry and hold a faint rumble while
      planing; respect a setting to turn rumble off.
- [ ] Leave the rider sim and network contract unchanged; this is presentation.

## Comments
