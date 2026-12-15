# 05: Freeride conditions picker

State: open
Status: ready-for-agent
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

- [ ] Freeride offers Light, Steady, Strong and Changing weather. The choice
      persists with the profile's settings.
- [ ] Each fixed choice pins wind speed and gust through the existing
      fixed-conditions path. Changing it mid-session eases to the new wind.
- [ ] The three strengths are spaced so that each sail size is the fastest in
      one of them.
- [ ] The picker is on the Freeride card in the activity selector and in the
      pause settings, and a controller can reach it.
- [ ] The picker shows each choice's wind in knots and names the sail size
      that suits it, read from the thresholds the physics uses.
- [ ] Online Freeride sails the host's choice, as it does the host's sea.
- [ ] Time trials, the Daily Circuit, Skill trials and the match modes keep
      their own conditions.
- [ ] A test selects each strength and reads its wind at the rider once the
      ease completes.

## Comments
