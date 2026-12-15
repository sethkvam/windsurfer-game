# 05: Freeride conditions picker

State: closed
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), Windline's "Light breeze / Trade winds / Strong wind" switch

## What to build

Let the player choose Freeride's wind in one step: **Light**, **Steady**,
**Strong**, or **Changing weather**, which is today's behaviour and stays the
default.

## Context

Windline keeps a three-way wind switch in the main view beside the live wind
speed and wave height.

Solo Freeride sails the player's saved sea condition and the simulated
weather cycle of clear, overcast, rain and squall, which repeats every 720
seconds (`godot/world/simulated_weather_provider.gd`). The wind strength
therefore changes on its own, and the player cannot ask for a light-wind
pumping session or a strong-wind small-sail session.

The Daily Circuit and Skill trials already pin their conditions through
`WeatherDirector.start_fixed_weather` and `WindField.start_fixed_conditions`
(`ActivityDirector._start_attempt`). `WindField.set_weather` eases toward a
new regime, so a change cannot cause a force impulse.

A fixed wind gives the sail choice a clear answer. On a beam reach the 7.8 is
fastest below about 11 m/s, the 6.2 around 14 m/s and the 4.7 from 16 m/s
(`godot/README.md`, Gear).

## Acceptance criteria

- [x] Freeride offers Light, Steady, Strong and Changing weather. The choice
      persists with the profile's settings.
- [x] Each fixed choice pins wind speed and gust through the existing
      fixed-conditions path. Changing it mid-session eases to the new wind.
- [x] The three strengths are spaced so that each sail size is the fastest in
      one of them.
- [x] The picker is on the Freeride card in the activity selector and in the
      pause settings, and a controller can reach it.
- [x] The picker shows each choice's wind in knots and names the sail size
      that suits it, read from the thresholds the physics uses.
- [x] Online Freeride sails the host's choice, as it does the host's sea.
- [x] Time trials, the Daily Circuit, Skill trials and the match modes keep
      their own conditions.
- [x] A test selects each strength and reads its wind at the rider once the
      ease completes.

## Comments

2026-12-14: Closed by 1084e1d, "Let the player pick Freeride's wind
(inspiration-2026-12/05)".

- `GameSettings.freeride_wind` (saved in the profile, default Changing weather)
  picks a `FreerideWind` choice (`godot/gameplay/freeride_wind.gd`). The
  Freeride card has four toggles (Light 17–20 kn · 7.8 m², Steady 24–27 kn ·
  6.2 m², Strong 34–40 kn · 4.7 m², Changing weather 20–39 kn), and Settings
  has a Freeride wind row.
- `ActivityDirector._sync_freeride_wind` pins the strength through
  `WeatherDirector.start_fixed_weather`. From the countdown it puts the wind
  fully in place with `WindField.start_fixed_conditions`, where a negative sea
  now keeps the player's own sea. A change during play eases in through
  `set_weather`. A room client drops its own choice and sails the host's wind,
  which `host_state` already carries.
- The sail crossovers measured with RiderSim on a held beam reach are
  11.4 m/s (7.8 to 6.2) and 15.3 m/s (6.2 to 4.7). They are stored as
  `Kit.SAIL_FASTEST_FROM_MPS`. The strengths average 9.5, 13.3 and 19 m/s with
  gusts.
- Checks: the new `freeride_wind_test` sails all three sails in each
  strength, with Light 7.2/11.2/13.0, Steady 13.9/15.9/14.4 and Strong
  18.7/16.4/13.8 m/s for the 4.7/6.2/7.8. It also covers controller focus,
  persistence, countdown and mid-session wind at the rider, a Skill trial, a
  time trial and a room client. The neighbouring suites all pass, including
  activity_*, daily_circuit, skill_trial, hud_layout, input_director,
  integration_smoke, native_game_server, network_contract, pause,
  player_profile, profile_*, rider_sim, wave_runtime and weather_*. The full
  `validate.sh` was not run here.
- Not checked by eye: how the four two-line toggles fit on the Freeride card
  at small window sizes.
