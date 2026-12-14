# 04: Drive pumping through the rig and the wind

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-06
Source: owner feedback on [02](02-pump-to-plane.md) — "only the rider's body pumps, the sail stays static"
Blocked by: 02

## What to build

Make each pumping stroke a real motion of the rig in the shared sim: the rider
pulls the boom in hard and lets it out again, and the sail's motion through the
air is what produces the drive. How well a pump works then depends on the wind
and on how the sail meets it, instead of being a fixed shove.

## Context

02 shipped pumping as a flat `PUMP_FORCE_NEWTONS` (420 N) along the board,
scaled by stroke × rhythm × (1 − planing_factor). The sail angle never moves
during a stroke; only the rider's body drops and leans, and the canopy shader
snaps taut. So pumping works identically in any wind direction or strength and
can never hurt the rider.

Real pumping is a fast pull and a slower release. The sail fans air; the force
reaches the rider through the boom. Riders pump close-hauled as well as on
reaches and downwind, so what matters is how the sail meets the apparent wind,
not the heading as such:

- a drawing sail in marginal wind gains drive from each pull;
- a backwinded or luffing sail pushes the rider backward when pulled;
- an already loaded sail in strong wind spikes the boom load and can catapult
  the rider;
- once planing, the stroke is small next to the apparent wind and adds little.

## Design

- Input (`RiderIntent.pump`, network protocol 8): P is **held**. Holding it
  reaches the rig out: tilted up to 18° away from the rider over 0.45 s.
  Letting go pulls it back in through trim to the same depth on the rider's
  side (18° over, sheeted up to 10° in) over 0.18 s in light air, and it then
  settles back to trim over 0.4 s. A pull always takes the full pull time, so
  a short reach makes a slow, small stroke. 02's rhythm counter and fumble rule
  are gone; timing comes from how far the rig travels. No pumping in tacks,
  gybes, the air or while walking round the mast.
- Arms (`RiderSim`): the pull slows as the boom load rises (speed
  `1 − load / 650 N`, never below 20 %). A pull that loads the boom past
  650 N catapults the rider: the sail pulls harder than their arms can.
- `RiderStance`: carries the tilt on the shared rig (its roll) and the sheet-in
  on the rig angle, following the arms at 30/s while pumping. Presentation
  shows the same rig, so the mast rocks away and over the rider and the hands
  follow the boom.
- `SailingDynamics`: the sail meets its own motion as wind. The tilt heaves
  the centre of effort to windward (tilt rate × 2.05 m); the sheet-in swings
  it about the mast (rate × 0.8 m). That flow goes into the existing
  lift/drag/stall model, and the boom pull reaches the rider's balance as
  before. `PUMP_FORCE_NEWTONS` and the `(1 − planing_factor)` fade are gone.

A sheet-in alone barely drives: rotating the chord raises the angle of attack
and the swing's own flow raises it further, so the sail stalls. The heave is
what makes pumping work, as in a flapping wing: it adds flow without turning
the chord, which tilts the lift forward.

## Acceptance criteria

- [x] The sail visibly swings in and out with each stroke, from the sim's own
      rig; the rider's hands follow the boom.
- [x] Pump drive comes only from the aerodynamic model (no fixed pump force).
- [x] Full pumps get onto the plane in a 7.5 m/s marginal case; quick taps
      do not.
- [x] Pumping a backwinded sail does not add drive and can throw the rider
      backward.
- [x] Pumping in strong wind with a loaded sail raises the boom load and the
      catapult risk. On beam and close reaches; not on broad reaches (see
      comment).
- [x] Pumping adds little once planing: about +4 % speed at 12–14 m/s,
      against +40–75 % across the hump.
- [x] P is held: hold to reach the rig out, release to pull it in, and a
      loaded sail is slower to pull in.
- [x] The rig input replay in `validate.sh` and the full suite still pass.

## Comments

### 2026-10-06 — implementation (Claude)

**Marginal case moved to a beam reach.** 02's case was a broad reach (true
wind 120°). In this model a broad reach at 7 m/s has too little drive to plane
even when pumped, so `rider_sim_test._test_pumping` and `trial-pump-to-plane`
now use a beam reach. Each stroke also adds side force that luffs the board up,
so both hold the heading the way a player steers. The trial limit is now 20 s
(rhythmic pumping from rest planes in about 13.5 s).

**Evidence** (6.2 m², heading held, pumping every 0.7 s from 10 s; speed and
planing averaged over the last 10 s of a 30 s run, or 40 s at 12 m/s and up):

| Case | No pumping | Pumping |
| --- | --- | --- |
| 7.0 m/s beam reach | 5.3 m/s, planing 0.01 | 9.3 m/s, planing 1.00 |
| 7.0 m/s broad reach (true wind 105°) | 4.9 m/s, planing 0.00 | 8.9 m/s, planing 0.99 |
| 7.0 m/s broad reach (true wind 120°) | 4.2 m/s, planing 0.00 | 5.6 m/s, planing 0.09 |
| 7.5 m/s beam reach | 5.9 m/s, planing 0.14 | 10.4 m/s, planing 1.00 |
| 12 m/s deep reach (true wind 160°) | 6.0 m/s, planing 0.21 | 8.4 m/s, planing 1.00 |
| 12 m/s beam reach, planing | 15.2 m/s, peak boom pull 326 N | 16.6 m/s, peak boom pull 707 N |
| 12 m/s close reach, planing | 13.8 m/s, peak boom pull 506 N | 14.4 m/s, peak boom pull 900 N |
| 20 m/s squall, 7.8 m², 40 s | 4 catapults | 3 catapults |

In light wind, sail drive during the first 4 s of pumping rises 37 % on a beam
reach and 50–58 % on broad reaches. In the backwinded case (12 m/s,
`sailing_dynamics_test`), pumping throws the rider backward and holding still
does not. Drive stays negative either way.

**Open for the owner:**

1. **Pumping while planing pays.** A rider who keeps pumping while planing
   gains 7–11 % speed. On the 6.2 m² that carries no catapult risk below
   about 16 m/s, so in most race winds constant pumping is free. Options:
   accept it, or add a cost (for example stamina).
2. **Sheeting with W/S also feels the wind** now. Any fast sheet-in moves the
   sail through the air. The suite and replays are unchanged by it.

### 2026-10-06 — overpowered pumping catapults (Claude)

The owner asked for strong-wind catapults. Pumping doubled to tripled the
peak boom pull but never catapulted anyone: the rider's balance is an inverted
pendulum, and a 0.15 s spike moves the lean a few degrees, not the ~85° from
full hang to over the boom. Two rules now act during a pull (see Design):
lost bracing strength, and a hold limit the stroke cannot exceed.

Catapults while pumping every 0.7 s, heading held, 10 s of pumping after 10 s
planing (none without pumping in any of these cases):

| Sail | Beam reach | Broad reach (true wind 130°) |
| --- | --- | --- |
| 6.2 m² | from 18 m/s | none up to 18 m/s |
| 7.8 m² | from 12 m/s | none up to 18 m/s |

The lost strength alone catapulted the 7.8 m² at 12–16 m/s but not at 18 m/s,
and never the 6.2 m². The hold limit makes the result rise steadily with wind
and sail size. `rider_sim_test._test_overpowered_pumping` checks the
7.8 m² at 14 m/s: holding still is safe, and pumping catapults the rider.

**Broad reaches never catapult.** The rider's balance only feels the sideways
part of the boom load, and on a broad reach the sail pulls mostly forward
(peak boom pull stays under 500 N even at 18 m/s). Real catapults are common
off the wind; modelling the forward pull is a change to the balance model, so
it is left as a follow-up.

The rest needs a hands-on session: the look of the rig rocking (Animation
Lab, Pumping), the strength of the luff-up while pumping, and the 20 s trial.

### 2026-10-06 — P is held; slower, player-driven strokes (Claude)

Owner feedback: the canned stroke was jarringly fast, and the player should
do the pump. P is now held to reach the rig out and released to pull it in
(see Design). The owner offered a second scheme (hold to fan out, let go,
hold again to pull in); hold-and-release was chosen because it is one gesture
per pump, like drawing and loosing a bow, and the release is the power
stroke.

Tuning found:

- **Thrust needs a quick pull.** Thrust from a moving sail grows with the
  square of its speed, and a trimmed sail has little angle of attack to gain,
  so a slow 0.3 s pull with a symmetric reach drove almost nothing. The pull is
  0.18 s in light air (still slower than the old 0.15 s yank over a smaller
  swing) and the reach is the slow, visible part. Reaching out no longer eases
  the sheet; that unloaded the sail and cost more than the pull gained.
- **Marginal case is 7.5 m/s.** Full pumps (hold 0.45 s, release, every
  0.9 s) plane a 7.5 m/s beam reach (0.93), close reach (0.98) and 105° broad
  reach (0.78); 7.0 m/s now only partly planes. The trial wind is 7.5 m/s.
- **Taps do little.** A pull always takes the full pull time, so a 2-tick tap
  makes a slow 1–2° stroke. Taps reach 0.23 planing against 0.19 with no
  pumping.
- **Catapults now come from the arms.** The bracing-loss rule from the
  previous comment gave erratic results with longer pulls (the 6.2 m² went
  over at 10 m/s and the 7.8 m² at 7.5 m/s), so it and the hold limit were
  removed from `SailingDynamics`. The pull now slows against the boom load,
  and a load past 650 N mid-pull catapults the rider:

  | Sail | Beam reach | Broad reach (true wind 130°) |
  | --- | --- | --- |
  | 6.2 m² | from 16 m/s | none up to 18 m/s |
  | 7.8 m² | from 12 m/s | none up to 18 m/s |

- **Pumping while planing pays less**: about +4 % speed at 12–14 m/s, since a
  loaded sail is slower to pull in. This mostly answers the earlier open
  question.

### 2026-10-15 — Broad-reach catapults: resolved by later work (Claude)

The "broad reaches never catapult" follow-up above no longer applies. Since
then A32 judges overpowering from the sail's whole horizontal pull, and
pumping catapults past `PUMP_OVERPOWER_CATAPULT` of that steady power as well
as past the arm force. Re-measured on `main` (`b487f8c`) with a disposable
probe: heading held for 60 s from rest on Gentle Chop, freeride board, all
wipeouts "Catapulted".

Pumping (hold 0.45 s, release, every 0.9 s, from 10 s), steady wind:

| Sail | Beam reach, 12/14/16/18 m/s | Broad reach (130°), 12/14/16/18 m/s |
| --- | --- | --- |
| 6.2 m² | 0 / 0 / 0 / 1 | 0 / 0 / 1 / 1 |
| 7.8 m² | 0 / 0 / 1 / 5 | 0 / 1 / 1 / 2 |

Not pumping, gusts of ±60 % every 4.5 s, 12/16/20 m/s: the 7.8 m² is
catapulted 1/3/5 times at 140°, 0/2/6 at 160° and 0/1/4 on a dead run; the
6.2 m² 1/2/3, 0/3/5 and 0/1/4. Steady 20 m/s catapults both sails once or
twice from 140° to 160°.

So off the wind the rider now goes over the nose in gusts and when pumping an
overpowered sail, which was the behaviour the follow-up asked for. No code
change; whether it feels fair is part of playtest 01 §1 (pumping catapults) and §9 (sail size).
