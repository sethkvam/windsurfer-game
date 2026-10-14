# 06: Named freestyle moves

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner feature list, "Named freestyle moves · M"

## What to build

Map spins and flips to real moves with entry rules, such as a forward loop off
a crest at speed, a backloop or a Vulcan. Do this after Animation Lab 01 and
04 settle the trick poses.

## Acceptance criteria

- [x] Spins and flips are named as real moves when their takeoff meets the
      move's entry rule, and score more than the plain rotation.
- [x] The same rotation from the wrong entry scores plainly, and the trick
      card says what the named move needed.
- [x] Trick poses are unchanged, so this does not pre-empt Animation Lab 01
      and 04.
- [ ] Feel check (see the playtest section in the comments).

## Comments

### 2026-10-13 — built (Claude)

**Sequencing.** Animation Lab 01 and 04 are still waiting on the owner's look
at the trick poses. This work names and scores airs; it does not touch a
pose, the presentation or the Animation Lab, so it is built now. If 01/04
change how a rotation looks, the names still apply.

**Takeoff facts (`RiderSim._takeoff_facts`).** Every air records how it
began:
- the source: `pop` (Space), `launch` (off a ramp or crest without it) or
  `rail`;
- speed and planing;
- the true wind's angle off the bow;
- which spin direction turns the bow downwind;
- whether it left a **kicker**: a launch, or a pop with the bow riding up a
  wave face (pitch > 3° or rising).

`TrickController.begin_airborne` takes them; an air without them (tests, old
callers) scores plain rotations as before.

**Moves (`TrickController.NAMED_MOVES`).** Flips are signed by the board's
pitch: S flips forward, W backward. Spins are signed by the yaw; downwind is
away from the wind.

| Move | Rotation | Entry | Base score |
| --- | --- | --- | --- |
| Double Forward Loop | 720° forward flip | off a kicker at ≥ 9 m/s | 2600 |
| Forward Loop | 360° forward flip | off a kicker at ≥ 9 m/s | 1100 |
| Backloop | 360° backward flip | ≥ 6 m/s | 900 |
| Spock | 360° downwind spin | a pop from the plane (≥ 0.6) on a reach (60–110° off) | 1300 |
| Vulcan | 180° downwind spin | as Spock | 800 |
| Air Jibe | 180° downwind spin | off the wind (≥ 110°) | 700 |
| Table Top | Fin Reach held ≥ 0.4 s, no rotation | ≥ 0.9 s air at ≥ 7 m/s | 600 |

Plain rotations score as before (220 per 180° of spin, 520 per 360° of flip),
so a Forward Loop is worth about twice its plain flip. Grabs still add on
top, and a Table Top's Fin Reach is not named twice. Variety, combo and Flow
work on the label as before, so a Forward Loop and a plain 360° Flip count as
different tricks.

**When the entry is missed**, the trick card shows a note under the label,
for example "FORWARD LOOP NEEDS A FORWARD ROTATION OFF A CREST OR RAMP AT
SPEED", so riders learn the rules by nearly doing them. A spin toward the
wind matches no move and gets no note.

**Verification** (Godot 4.7.2): `trick_system_test`:
- every move from its entry, including a Double Forward Loop;
- a flat-water forward flip is a plain "360° Flip" with the Forward Loop
  note, and scores less;
- a slow backward flip is plain;
- a half spin toward the wind is a plain 180° with no note;
- an air without takeoff facts scores as before;
- on a beam reach with the wind from the left, a real rider's pop records
  ~90° off the bow, a downwind spin to the right, and no kicker.

The rest of the suite, the trick trial and the rig replay are unchanged.

**For the playtest:**
- In Freeride, try a Vulcan (planing on a reach, Space, spin away from the
  wind) and a Backloop (W in the air). Do the names feel earned?
- With Rolling Swell or Big Wave Sets, try a Forward Loop off a crest
  (S in the air at speed). Is "off a crest" readable enough to aim for?
- Is the entry note on the trick card helpful or noisy?
- Which other moves are worth naming next (Push Loop, Shaka, Burner)?
