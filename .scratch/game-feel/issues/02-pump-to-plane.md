# 02: Pump the sail to get onto the plane

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-03
Source: [Claude's build prioritization thoughts](../../build-prioritization/claude-build-prioritization-thoughts.md#new-ideas)
Blocked by: 01

## What to build

A timed sail-pumping input that adds short bursts of drive, so a skilled rider
can get onto the plane in marginal wind that would otherwise leave them in
displacement mode.

## Context

Real windsurfers pump the rig rhythmically to break through the drag hump into
planing. In Windfall, light wind currently leaves the rider waiting. Pumping
belongs in the shared rider sim (driven by `RiderIntent`) so the host, bots and
replays simulate it identically. Planing feedback (01) makes the payoff of a
successful pump visible.

## Scope to resolve

- Input: a dedicated pump button, or rhythmic sheet-in/sheet-out on the
  existing sail control. **Decided 2026-10-03 (owner): dedicated button, P.**
- Model: impulse per stroke with diminishing returns, rider stamina, or a
  rhythm window. Prefer the smallest model that rewards timing.
  **Chosen: rhythm window.**
- Limits: pumping should matter near the threshold and do little once planing
  or in strong wind.

## Acceptance criteria

- [x] Add pump intent to `RiderIntent` and apply it in the shared sim.
- [x] Well-timed pumping gets the board onto the plane in marginal wind that
      would not otherwise plane; mistimed or spammed pumping does not.
- [x] Show the pumping stroke in rider presentation.
- [x] Carry the new intent through the network contract.
- [x] Teach it with an optional tutorial hint in light wind.

## Comments

### 2026-10-03 — implementation (Claude)

- **Input:** the `pump` action is bound to P and to left-stick click (`LS`). It
  appears in the remap screen as "Pump Sail". Each press is one stroke.
- **Model (`RiderSim`):** a stroke lasts 0.45 s, with thrust shaped as a sine.
  The first stroke starts at 0.4 rhythm. Each stroke 0.5–1.2 s after the
  previous one adds 0.2 rhythm, up to 1.0. A press within 0.5 s of the last
  stroke is fumbled: it resets rhythm to 0 and cancels the current stroke. A
  pause longer than 1.2 s also resets rhythm. A wipeout or respawn clears the
  pumping state.
- **Thrust (`SailingDynamics`):** `PUMP_FORCE_NEWTONS` (420 N) × stroke ×
  rhythm × (1 − planing_factor), applied only on the water, outside a tack and
  outside the no-go zone. That makes pumping fade out once the board planes.
- **Physics evidence** (reach at heading −30°, flat water, steady wind):

  | Wind | No pumping | Strokes every 0.6–1.0 s | 0.1 s spam | 1.5 s strokes |
  | --- | --- | --- | --- | --- |
  | 6 m/s | 4.1 m/s | peak planing 0.7–0.9, drops back after stopping | none | none |
  | 7 m/s | 4.3 m/s | planes and **stays planing** (9 m/s) | none | 0.21 peak |
  | 8 m/s | creeps onto the plane by itself over ~50 s | planes immediately | — | — |

  7 m/s is the marginal case: the drag hump holds the board back, but once
  over it the board keeps planing. `rider_sim_test._test_pumping` locks this
  in.
- **Presentation:** during a stroke the rider drops 0.09 m and leans 0.16 rad
  away from the sail (mirrored by `stance_side`), and the canopy snaps taut.
  Each stroke plays a whoomp whose pitch rises with rhythm (the `sail_pumped`
  event). The Animation Lab has a new **Pumping** clip under SAILING. Renders
  on both tacks show the stroke reading correctly.
- **Network:** protocol 4 adds the one-shot `pump` edge, held until the host
  simulates it, like jump.
- **Hint:** after 8 s stalled below planing (factor < 0.35, speed > 2 m/s,
  wind ≤ 9 m/s), the HUD shows "LIGHT WIND • TAP P IN A STEADY RHYTHM TO PUMP
  ONTO THE PLANE" once per session, using the active device's binding.

Status is `ready-for-human`: needs a hands-on session to judge the feel of the
rhythm window, the stroke sound and the hint timing.

### 2026-10-03 — playtest scheduled (Claude)

The hands-on checks are section 1 of
[playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md).
It also asks whether marginal wind comes up often enough in play for pumping
to matter.

### 2026-10-06 — pumping model replaced (Claude)

[04](04-rig-driven-pumping.md) replaces the fixed pump force described above.
Each stroke now pulls the rig toward the rider and sheets it in, and the sail
meets that motion as wind. P is now held (reach out) and released (pull in),
which replaces the rhythm window and the one-shot network edge (protocol 8).
The marginal case and the trial moved to a 7.5 m/s beam reach, the trial
limit is 20 s, and the hint reads "HOLD P TO REACH THE RIG OUT, RELEASE TO
PUMP".
