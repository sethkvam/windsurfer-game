# 05: Hydrofoil board

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner feature list, "Hydrofoil board · L"; [playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md) asks whether light wind comes up often enough for pumping to matter

## What to build

A board that flies in 7–10 m/s, with ride height as a new skill. Foiling
would make light wind a mode of its own.

## Acceptance criteria

- [x] A fifth board, the Hydrofoil, in the quiver: chosen in Settings,
      simulated by the host, drawn on remote riders.
- [x] It takes off in light wind and outpaces every hull board there; the
      slalom keeps the edge in strong wind.
- [x] Ride height is the rider's to hold (Q lifts the nose, E presses it
      down); climbing too high breaches the wing and crashes the board.
- [x] Realism assists hold the height: fully in Accessible, partly in
      Balanced, barely in Simulation.
- [x] The foil is visible, the HUD shows ride height and coaches it, and a
      Skill trial teaches it.
- [ ] Feel check (see the playtest section in the comments).

## Comments

### 2026-10-13 — built (Claude)

**Model (`physics/hydrofoil.gd`).** Lift is a share of the rider's weight:
(speed / 4.6 m/s)² × (1 + trim). The tail wing trims the foil toward level
flight (lift = weight at the current speed) over 0.7 s, so a gust that
speeds the board up makes it climb and a lull makes it sink. The rider's feet
change the lift at 1.4× their weight per second at any speed: Q (back foot)
up, E (front foot) down. Grabs only act in the air, so on the water those keys
are free, and they travel in network input already. Height (board bottom
above the water) integrates with damping; the mast bottoms out on the hull at
zero. The wing's angle is limited, so the board cannot fly below about 3.6 m/s.

**Breaching.** Past 0.72 m the wing breaks the surface and ventilates: it
keeps 15 % of its lift until the board is back down to 0.08 m, so the hull
lands hard. Landing faster than 1 m/s down at more than 6 m/s forward is a
wipeout, "Breached the foil". So breaching at speed crashes: a clear, hard
limit, which the HUD warns about from 80 % of it.

**Assists.** Accessible holds a 0.42 m cruise, and trims gusts out in 0.25 s
instead of 0.7 s. Balanced does about half of that, and Simulation almost
none.

**In the sailing model.** `RiderSim` steps the foil each riding tick and adds
its height to the board's ride height. `BoardContact` keeps a flying board in
contact through chop (its touch margin grows with the height). While flying,
`SailingDynamics` drops the hull's drag and counts the board as planing, so
the planing cues, the harness and the HUD all respond. Foil drag is 12 N plus
0.9 N per (m/s)², and it climbs steeply past 15 m/s as the wing cavitates.
The hull itself is short and wide and reluctant to plane.

Beam reach, 6.2 m², ±20 % gusts, mean of the last 30 s (probe; the foil
columns are hands-off):

| Wind | Freeride | Slalom | Foil, Accessible | Foil, Balanced | Foil, Simulation |
| --- | --- | --- | --- | --- | --- |
| 6 m/s | 5.0 | 6.0 | **11.3** | **10.5** | 2.7 (crashes) |
| 8 m/s | 11.5 | 13.1 | **15.1** | **14.3** | 2.2 (crashes) |
| 10 m/s | 14.2 | 15.7 | **16.2** | **15.8** (2 crashes) | crashes |
| 13 m/s | 16.1 | **17.3** | 16.7 | crashes | crashes |

So the foil turns light wind into a mode of its own, and the stronger it
blows the more the rider's feet matter. Hands-off Simulation riders crash in
every wind; a rider who presses in proportion to the height error (probe)
flies 100 % in Simulation at 6–8 m/s.

**Look.** `RiderPresentation.make_foil_assembly()`: a carbon mast from the
hull's foil box, fuselage, an 86 cm front wing with a cyan leading edge and
turned-down tips, and a tail wing. It replaces the fin; the hull is 0.8 long
and 1.1 wide. Remote riders build it too. While flying the board noses up or
down a little with the wing's trim, the wake thins to the mast's, the planing
hiss gives way to a hum whose pitch rises with speed, and a breach plays the
foil_breached event. Capture: `capture_visual.gd … foil` (flying at 0.45 m in
8 m/s, wing visible through the water).

**HUD.** The telemetry panel's RIDE HEIGHT row shows a bar from the water to
the breach line, turning amber past 80 %. The control panel coaches with the
remapped keys: "FOIL • HOLD Q TO LIFT THE NOSE AND FLY", "TOO HIGH • E
PRESSES THE NOSE DOWN", "SINKING • Q LIFTS THE NOSE", "FLYING 0.42 m".

**Skill trial: Fly the foil** (`trial-foil-flight`). Rides the hydrofoil
whatever the player's board (`WindSurfer.board_override`). The wind is 8 m/s
with 2 m/s gusts on Gentle Chop, from a slow beam reach. Stay flying for 15 s
straight within 60 s; a crash fails. Leaving restores the player's own board.

**Network.** Protocol 10 already carries the board; `BOARDS` is now 5.

**Verification** (Godot 4.7.2):
- `foil_test`: in 6 m/s the foil flies 100 % at 0.44 m and makes 9.3 m/s
  against 5.4 (slalom) and 5.0 (freeride); a hull board never flies. In
  9 m/s Accessible flies 100 % with no breaches, and Simulation hands-off
  15 %. Holding the nose up breaches and crashes. The foil replaces the fin
  in the presentation.
- `skill_trial_test`: feet that hold the height pass the foil trial,
  stamping Q crashes it, and leaving restores the player's board.
- Windowed capture `foil`, described above.

**For the playtest:**
- Pick the Hydrofoil in the first (clear, lighter) minutes. Is taking off
  satisfying, and does flying feel different from planing (sound, wake, view)?
- In Balanced, is holding the height with Q/E fun, or fiddly? Is the breach
  line fair, and does the amber bar warn you in time?
- Try the "Fly the foil" trial on a first attempt.
- Does light wind now feel like a mode worth choosing, not a wait?
