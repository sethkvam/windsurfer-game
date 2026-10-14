# 01: Time of day (Visuals 22)

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner's visuals list, item 22

## What to build

Dawn, golden-hour and dusk sessions, with the Daily seed picking one. The sky
shader already takes its sun from the scene light.

## Acceptance criteria

- [x] Dawn, golden hour and dusk place the sun and light the sky, sea, fog and
      ambient light, keeping each art style recognisable.
- [x] The Daily Circuit's date seed picks one of the three, without changing
      any earlier day's wind or sea.
- [x] Free sessions can choose their light; the choice persists.
- [ ] Owner playtest: each time of day reads well in all three art styles
      (playtest 03 §1).

## Later

Dreams of Sheep's ocean notes; TERRA's weather presets.

## Comments

### 2026-10-13 — implementation (Claude)

- `world/time_of_day.gd` holds the presets (sun elevation and azimuth, sky
  zenith/horizon, sun, fog, ambient, sea tint, horizon glow, beacon lamp
  energy, sky fill). `TimeOfDay.tint_profile` pulls the art style's profile
  68 % toward a preset, so `StyleDirector` lights everything from one profile.
- The sky gains a warm horizon band under a low sun; clouds pick up the sun's
  colour. The ocean mirrors the preset's horizon and zenith and gains a
  `sky_fill` reflection, because a sun 3–7° up barely lights flat water.
- Settings → **Time of day** (Midday, Dawn, Golden hour, Dusk) persists in the
  profile. `DailyCircuit.conditions` draws `time_of_day` last from the date
  seed (never Midday); the activity director sets it as a `StyleDirector`
  override for the countdown and clears it on exit. The selector's Daily
  button names the light, e.g. "Daily · Windward Circuit · dusk".
- Verified: `daily_circuit_test` (a month of dates uses all three; the Daily
  lights the sun and leaving restores the player's setting), profile and
  settings tests, rendered captures of all four presets.
