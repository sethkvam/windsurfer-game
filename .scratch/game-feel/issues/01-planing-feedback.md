# 01: Make getting onto the plane feel like a payoff

State: open
Status: ready-for-human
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

- [x] Detect plane entry and exit from `planing_factor` with hysteresis so a
      rider hovering at the threshold does not flicker the cue.
- [x] Play a planing audio layer whose level follows `planing_factor`, plus a
      short one-shot on entry.
- [x] Pull the chase camera back slightly and widen the field of view while
      planing, eased so it never snaps.
- [x] Pulse controller rumble on plane entry and hold a faint rumble while
      planing; respect a setting to turn rumble off.
- [x] Leave the rider sim and network contract unchanged; this is presentation.

## Comments

### 2026-10-03 — implementation (Claude)

- `WindSurfer._update_planing` emits `GameEvents.planing_changed` with
  hysteresis: entry at `planing_factor >= 0.6` (~6.9 m/s), exit at `<= 0.35`
  (~6.3 m/s). Jumps hold the state; a wipeout clears it.
- Audio: a `PlaningBed` hiss loop follows `planing_factor`; a `plane_entry`
  swoosh and a quieter `plane_exit` one-shot mark the transitions.
- Spray: `BoardVFX.set_planing` starts a 0.7 s burst with more, faster spray.
- Camera: the chase camera eases back 1.2 m and widens 3.5° while planing
  (reduced motion: 0.48 m, FOV still capped), with a small entry impulse.
- Rumble: the new `HapticsDirector` pulses only the controller last used, with
  an entry pulse, a faint hold while planing, and gust, water-impact and wipeout
  pulses. The new `Controller rumble` setting persists in the profile.

Verified headless: the new `planing_feedback_test` and the extended
`camera_polish_test` pass, as do player_profile, presentation,
test_wind_surfer, integration_smoke, recovery_feedback, graphics_fx,
profile_director, first_person and the main-scene smoke. Still to verify by
hand: how the audio sounds and how the rumble feels on a real controller. Keep
this open until that session.

### 2026-10-03 — playtest scheduled (Claude)

The hands-on checks are section 2 of
[playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md).

2026-10-05 — Triage: every build criterion is done; only the hands-on check in playtest 01 section 2 remains.
