# 02: Wind shadow

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner feature list, "Wind shadow · M"

## What to build

Each sail casts disturbed air downwind, so finding clean air and blocking
rivals matter in races against bots and online.

## Acceptance criteria

- [x] Every simulated sail (the local rider, the host's remote riders and
      bots) slows the air downwind of it along its apparent wind; a rider never
      feels their own wake.
- [x] A rider sailing in another's wake goes measurably slower than in clean
      air, and the rider casting it is unaffected.
- [x] Online clients feel the wakes of the riders the host simulates.
- [x] The wake is visible on the water and the HUD says when the rider is in
      dirty air.
- [x] Bots that play the wind tack or head up out of dirty air.
- [ ] Feel check (see the playtest section in the comments).

## Comments

### 2026-10-13 — built (Claude)

**Model** (`WindField.cast_shadow` / `shadow_deficit_at`). Each rider casts
its sail every tick it is up: position, apparent wind and sail area. The wake
runs downwind along that apparent wind. For a 6.2 m² sail:

| Distance behind | Air slower by |
| --- | --- |
| 3 m | ~29 % |
| 10 m (two board lengths) | ~19 % |
| 20 m | ~8 % |
| 34 m | 0 |

The core is 2.5 m wide either side and widens 0.22 m per metre; length and
width scale with the sail's linear size (a 7.8 m² wake reaches 38 m). Wakes
compound up to 50 %. Part of the lost speed returns as sideways flutter, so
dirty air also wobbles in direction. A sail in less than ~2 m/s of apparent
wind sheds almost nothing; a sail in the water (wipeout) casts none; a wake not
refreshed for 0.5 s (rider left, frozen) fades. `sample_at(position, time,
exclude_caster)` leaves out the sampling rider's own wake, and because
everything reads wind through `sample_at`, the sail force, windsock, streaks
and bots all see it.

**Online.** The host's `RiderSim`s cast into the host's field. Snapshot players
now carry `sail_up` (protocol 9). A client's `NetworkGameplayBridge` casts each
`RemoteRider`'s wake from its snapshot position, velocity and sail size, so the
client's own predicted rider feels what the host will apply.

**Look.** The ocean shader (`shadow_presence`) draws up to eight wakes as
pale, smoother slicks with lanes drifting along the flow. Ripples die down,
roughness drops and more sky shows, which is how calm air behind a sail looks.
Gusts darken the water; shadows lighten it. The wind line above the compass
turns amber: "DIRTY AIR −16% • 17.9 kn • FROM N".

**Bots.** A bot that plays the wind tacks out of a shadow over 12 % on a beat
and heads up 12° out of one off the wind.

**Verification** (Godot 4.7.2):
- `wind_shadow_test`: the wake profile above; upwind and 12 m to the side stay
  clean; a rider's own wake is excluded; two wakes compound under the cap; a
  7.8 m² wake reaches further; a stale wake fades. Two `RiderSim`s on a beam
  reach in 11 m/s: a rider starting 7 m down the leader's apparent wind covers
  52.3 m in 6 s, against 58.4 m sailing alone; the leader is unaffected.
- `native_game_server_test` and `rider_stance_test` compare two copies of one
  rider; each now keeps its copy out of the other's wake, and the host's own
  rider is externally driven as in the game. Both still match to 0.0000 m.
- Windowed capture (`capture_visual.gd … wind-shadow`): three wakes read as
  pale streaky lanes trailing each sail.

**For the playtest:**
- Gale Run solo against Squall: can you see Squall's slick and sail out of it?
  Can you blanket Squall from upwind, and does it react?
- Is ~19 % two board lengths back too punishing for close racing, or about
  right?
- Is the slick readable in all three art directions without looking like a
  rendering bug?
