# 01: Wind shifts

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner feature list, "Wind shifts · M"

## What to build

Slow back-and-forth shifts in the wind's direction on courses, with lifts and
headers shown on the compass, so choosing when to tack becomes tactics. Each
day's Daily seed picks a shift pattern.

## Acceptance criteria

- [x] `WindField` swings the wind's direction by a named pattern, slowly and
      without jumps, from a start time; every rider on the field sails it.
- [x] Clients sail the host's shifts (the pattern and its start travel in
      `host_state`).
- [x] The compass marks the mean wind and the arc the wind has swung from it,
      green for a lift and orange for a header on the rider's heading, and the
      panel names the tactic (tack on a header upwind, gybe on a lift
      downwind).
- [x] Course time trials and Gale Run sail the oscillating pattern from each
      countdown; the Daily sails its day's pattern; Freeride and the Skill
      trials keep a steady direction.
- [x] Bots that play the wind tack onto the lifted tack when headed.
- [ ] Feel check (see the playtest section in the comments).

## Comments

### 2026-10-13 — built (Claude)

**Patterns** (`WindField.SHIFT_PATTERNS`, compass degrees, positive veers):

| Pattern | Trend | Swings |
| --- | --- | --- |
| Steady | — | — |
| Oscillating | — | ±11° / 80 s, ±3° / 23 s |
| Slow swings | — | ±15° / 140 s, ±4° / 37 s |
| Shifty | — | ±8° / 55 s, ±6° / 29 s, ±3° / 13 s |
| Veering | +18° over 240 s | ±7° / 70 s, ±3° / 26 s |
| Backing | −18° over 240 s | ±7° / 70 s, ±3° / 26 s |

Swings grow in over the first 12 s, so starting a pattern never jumps the
wind. The trend moves the mean line; lifts and headers are measured from it,
so a persistent veer moves the diamond and the swings about it still read as
lifts and headers. The fastest the wind turns is about 1.7°/s. A beat leg
(20–40 s) sees about half an 80 s swing, so a well-timed tack gains.

The shift turns `parameters.direction` in `_parameters_at`, so the gust band,
the ocean's gust shading, the wind streaks and the windsock all follow.
Swell direction does not.

**Where it runs.** `ActivityDirector._start_wind_shifts` starts the pattern
at each countdown: the Daily's own, Oscillating for the Windward Circuit and
Downwind Slalom time trials and for Gale Run, Steady elsewhere. The Daily
button names it ("Daily · Windward Circuit · Shifty wind"). `DailyCircuit`
draws the pattern after the weather start and sea, so earlier days keep their
conditions; a month of dates uses all five shifting patterns.

**Compass.** A white diamond on the rim marks the mean wind; an arc from it to
the wind's source shows the swing, green when it lifts the rider's heading and
orange when it heads it. Under the compass: "HEADED 9° • TACK", "LIFTED 6° •
HOLD", downwind "LIFTED 7° • GYBE", or "MEAN WIND • OSCILLATING". The advice
reads the latest telemetry; the drawing eases. Lift is how far the wind's
angle off the bow grew, so a veer lifts starboard tack and heads port.

**Bots.** `BotPilot` tacks onto the lifted tack when headed more than 5° on a
beat (after its minimum leg time); one bot in three ignores shifts.

**Network.** Protocol 9: `host_state` carries `shift_pattern` and
`shift_start`. A client cannot set its own pattern while following the host.

**Verification** (Godot 4.7.2, headless suite runner):
- `wind_shift_test`: a pattern starts on the steady wind, swings ±11–14°, never
  turns faster than ~2°/s, reports its swing; a positive shift veers; Backing
  moves the mean 18°; a client adopts and samples the host's shifted wind;
  the compass reads a 10° veer as a header on port (TACK), a lift on
  starboard (HOLD) and a lift running on starboard (GYBE); every Daily has a
  shifting pattern.
- `daily_circuit_test`: the Daily starts today's pattern with its countdown,
  its button names it, and leaving returns a steady wind.
- Windowed capture (`capture_visual.gd … shift-hud`): the compass shows the
  mean-wind diamond and orange header arc, with "HEADED 9° • TACK".

**For the playtest:**
- On the Windward Circuit time trial, does the compass make a header obvious
  in time to tack on it? Is "TACK" helpful, or too much hand-holding?
- Are ±11° swings over 80 s noticeable but fair? Too slow to matter on one
  lap, or too fast to plan around?
- Does the diamond near the N/E/S/W letters clutter the compass?
