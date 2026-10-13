# 04: Harness lines

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner feature list, "Harness lines · M"; [A30](../../architecture-review/issues/30-reauthor-blender-rider.md)

## What to build

While planing, the rider hooks into the harness and the arm load moves to the
lines; a catapult is harder to escape while hooked in. Hanging from the lines
might also hide A30's arm problem: the arms are 0.15 m short and palms sit
5–13 cm off the boom. That could avoid a Blender re-author.

## Acceptance criteria

- [x] A planing rider hooks in automatically and unhooks for anything that
      needs their arms; the state lives in the shared rider sim.
- [x] Hooked in, the rider holds more power; a gust that overloads them is
      harder to escape, so an overpowered sail hooked in catapults more.
- [x] The lines are drawn: slack loops under the boom, taut to the harness
      hook when hooked in.
- [x] Hooked-in palms sit on the boom (A30's planing gap).
- [ ] Feel and look check (see the playtest section in the comments).

## Comments

### 2026-10-13 — built (Claude)

**When (`RiderSim._update_harness`).** On the water, both hands on the boom,
no tack, gybe, walk round the mast or pump in progress, planing (factor ≥ 0.6),
the sail drawing (boom pull ≥ 80 N) and not so big for the wind that even
hooked in they would ease more than 25 % of it (nobody hooks into a sail that
overpowers them): after 0.6 s of that, the
rider hooks in and the load moves onto the lines over 0.35 s. They unhook to
tack, gybe, pump or jump, when they drop off the plane (factor < 0.35), and
after 0.5 s of a lull (pull < 30 N). A wipeout or reset unhooks them.
`harness_hooked` is a `GameEvents` signal; the audio plays a short clack, and
the telemetry panel shows HARNESS: HOOKED IN.

**What it does (`SailingDynamics`).** A32's holdable moment is the hooked-in
capacity; on arms alone the rider holds 75 % of it, so an unhooked rider
spills earlier and sails slower. Hooked in, three things make a catapult
harder to escape:
- easing the sail takes 0.75 s instead of 0.35 s;
- the forward-fall threshold is −18° instead of −30°, because they cannot let
  go of the boom;
- if a gust leaves more than 1.12× what they can hold on them for 0.15 s,
  the lines carry them over the boom. An unhooked rider in the same spot lets
  go with the back hand and spills it at once.

Measured in a 16 m/s squall (±60 % gusts every 4.5 s, 90 s on a beam reach,
`harness_test`):

| | No harness | Harness |
| --- | --- | --- |
| 6.2 m²: progress | 12.1 m/s | **13.4 m/s** |
| 6.2 m²: wipeouts | 2 | 2 |
| 7.8 m²: catapults | 3 | **6** |

At 20 m/s the 7.8 goes from 3 to 6 catapults and from 9.1 to 7.9 m/s. On the
right sail the harness is a clear gain; on an overpowered one it gets riders
launched, which ties sail choice to it. Steady-wind A32 numbers are unchanged
(planing riders are hooked in).

**Pumping fix found on the way.** Pressing P unhooks the rider, which lowers
what they can hold, so a pump right after unhooking used to read as
overpowered and throw them. The pump catapult (A32) now judges the sail's
power against the hooked-in capacity averaged over the last 1.5 s of sailing,
not the stroke's own spike, and a pull no longer forces the spill to zero.
An overpowered 7.8 at 14 m/s still catapults when pumped.

**Stance (`RiderStance`).** Hooked in, the body hangs from the lines, so:
- the torso fits the grips with 80 % of the arm's reach, which bends the
  elbows and is about the skinned arm's real reach to the palm (0.6 of 0.75 m);
- the hips drop 6 cm into the harness;
- the shown lean is 60 % deeper than the physical lean, so the body runs out
  from the feet as one column and the lines reach the hips clear of the chest.

**A30: palms on the boom.** Mean skinned-palm-to-grip distance on a steady
beam reach, last 5 s of 15 s (`harness_test`, probe for the other winds):

| Wind | Unhooked | Hooked |
| --- | --- | --- |
| 10 m/s | 0.6 cm | 0.2 cm |
| 13 m/s | 0.1 cm | 0.5 cm |
| 16 m/s | **8.0 cm** (max 11.4) | **1.1 cm** (max 2.2) |

So the planing gap A30 listed is gone wherever riders hang hardest, because
they are hooked in there. The 13 cm mid-tack and mid-gybe gap remains: the
rider is unhooked then. That, the hip skin and the rigid wrists still argue
for re-authoring; A30 can now weigh only those.

**Look (`player/harness_lines.gd`).** A rope loop under each side of the
wishbone, tied at sail-rig z 0.50 and 0.80, drawn as crossed 2 cm ribbons in
off-white. Slack, it sags 30 cm; hooked in, the rider's side pulls into a V to
the hook at the front of the harness belt. Remote riders show no lines.
Captures: `capture_visual.gd … harness` / `harness-off` (astern view: taut V
to the belt vs slack loops).

**Verification** (Godot 4.7.2): `harness_test` (hook-in, unhook on pump and
tack, re-hook, the squall table, the palm gap); `rider_sim_test` (A32, the
overpowered pump still catapults, boards); `rider_stance_test` (presented ==
headless), `rider_presentation_test`, `test_wind_surfer`.

**For the playtest:**
- Do you notice hooking in (clack, the lines snapping taut, the deeper hang)?
- On the right sail, does the harness feel like a reward for settling onto
  the plane? On a 7.8 in the squall, do hooked-in catapults read as the gust
  winning rather than as random?
- Do the lines look right at chase distance, and do the palms stay on the
  boom while planing?
- Should players be able to unhook on demand (a button), or is automatic
  enough?
