# 01: Playtest planing feedback, pumping and mid-tack recovery

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-03
Blocks: [game-feel 01](../../game-feel/issues/01-planing-feedback.md), [game-feel 02](../../game-feel/issues/02-pump-to-plane.md), [game-feel 04](../../game-feel/issues/04-rig-driven-pumping.md), [A24](../../architecture-review/issues/24-recovery-rig-deadlock.md), [Animation Lab 01](../../animation-lab/issues/01-trick-tack-mirroring.md), [A17](../../architecture-review/issues/17-ghost-replays.md)

## What to do

One hands-on session of about 60 minutes (split it if you like). It closes out five issues whose code
and headless tests are done:
[game-feel 01](../../game-feel/issues/01-planing-feedback.md),
[game-feel 02](../../game-feel/issues/02-pump-to-plane.md),
[A24](../../architecture-review/issues/24-recovery-rig-deadlock.md),
[Animation Lab 01](../../animation-lab/issues/01-trick-tack-mirroring.md) and
[A17](../../architecture-review/issues/17-ghost-replays.md). It also
answers the question in
[A28](../../architecture-review/issues/28-luffing-route-loop.md), and section 3
checks the walk round the mast from
[A34](../../architecture-review/issues/34-riding-rider-stalls-off-the-wind.md)
and the sheet-in after a turn from
[A35](../../architecture-review/issues/35-turn-catapults-mid-route.md) and the
hiked-out tack entry from
[A36](../../architecture-review/issues/36-tack-entry-falls-backward.md). Sections 7–9
add the checks for the Daily Circuit, Skill trials, sail size and photo mode
from [A19](../../architecture-review/issues/19-later-feature-ideas.md) and
[game-feel 03](../../game-feel/issues/03-skill-challenges.md); section 10 checks
the bots from [A18](../../architecture-review/issues/18-real-physics-bots.md).

## Setup

- [ ] Run `./go.sh` from the repo root. Choose **Freeride**.
- [ ] Use headphones, and have a controller connected for the rumble checks.
- [ ] Settings → Sea condition → **Flat Water** for parts 1–3, so waves don't
      mask what you're judging.
- [ ] Start straight away. Wind is lightest in the first 3 minutes of a
      session (the "clear" phase: 10.5 m/s, with lulls down to about 6 m/s).
      Then come overcast (12 m/s), rain (14) and a squall (20). Part 1 needs
      the clear phase, so do it first.

Controls: A/D steer, W/S push the sail away or pull it in, **P** pumps (LS
click on a controller), R resets, V switches camera.

## 1. Pump to plane (game-feel 02): do this first, in light wind

P is held ([game-feel 04](../../game-feel/issues/04-rig-driven-pumping.md)):
hold it to reach the rig out, release to pull it in.

- [ ] Sail a beam reach in a lull without planing. Does the hint "LIGHT WIND •
      HOLD P TO REACH THE RIG OUT, RELEASE TO PUMP" appear after about 8 s
      stalled? Is it shown at a useful moment, or too late or too naggy?
- [ ] Pump fully: hold P until the rig is out (about half a second), release,
      repeat. Do you get onto the plane within about 10–15 s? Does hold to
      reach, release to pull feel natural, or would two holds per pump be
      better?
- [ ] Is the stroke speed right now: the slow reach, the quick pull, the
      settle back to trim?
- [ ] Each pull luffs the board up a little: is steering against it natural
      or annoying?
- [ ] Pump on a broad reach and close-hauled too. Both should help; heading
      up should help less.
- [ ] Tap P quickly. It should do almost nothing; does that read as your
      mistake rather than a broken button?
- [ ] Watch the rider: does the stroke (rig reached out with straight arms,
      then pulled over and sheeted in, hips drop, sail snaps taut) look like
      pumping on **both tacks**?
- [ ] Listen: is the "whoomp" (louder for a deeper reach) satisfying rather
      than annoying after 20 strokes?
- [ ] Keep pumping while planing: it adds about 4 % speed, and a loaded
      sail is slower to pull in. Is that fair?
- [ ] In strong wind on a beam reach, pump the 7.8 m² (12 m/s and up) or the
      6.2 m² (16 m/s and up): it should catapult you. Does that read as your
      mistake, and is it fun rather than unfair?

Score 1–5: hold/release control ___ · stroke look ___ · stroke sound ___ · hint ___

## 2. Planing feedback (game-feel 01)

- [ ] Get onto the plane (pumping or a gust). On entry, do you notice the
      swoosh, the spray burst, the camera easing back, and a rumble pulse?
- [ ] While planing: is the hiss pleasant at length? Is the faint rumble
      while planing noticeable but not tiring?
- [ ] Drop off the plane (sheet out or head up). Does the exit cue read
      clearly, and does the camera ease back in without a snap?
- [ ] Ride right at the threshold for 30 s. The cue should not flicker on and
      off.
- [ ] Switch to keyboard for a moment, then back. Rumble should only come from
      the controller you used last.
- [ ] Settings → **Controller rumble** off: rumble stops completely. Restart
      the game; the setting should still be off.
- [ ] Check gust, water-impact and wipeout rumble pulses too: right strength,
      not too frequent?

Score 1–5: entry moment ___ · audio bed ___ · camera ___ · rumble ___

## 3. Mid-tack wipeout recovery (A24): both tacks

The bug: wiping out partway around the mast during a tack left the rider on
the wrong side, the sail stuck near 0° and the board drifting backward until R.

- [ ] Start a tack (A or D into the wind, W as the bow crosses), then crash on
      purpose partway through: release early, or yank the sail with S while
      the bow is still head to wind. Do this **5 times starting on port and 5
      starting on starboard**, at different moments of the step around the
      mast.
- [ ] After each automatic recovery, the rider is on the sail's side and you
      can sail away within a few seconds **without pressing R**.
- [ ] The rider never stands with the sail pinned against their body.
- [ ] (A28) After recovering pointing into the wind, take your hands off the
      controls for 10 s. Does the rider keep walking around the mast and back?
      If so, is it noticeable, and does steering away end it quickly?

- [ ] (A34) Get catapulted on a reach (sheet in hard in a gust, or try the
      squall), so the rider climbs back on beside the sail. After the
      recovery the rider walks round the front of the mast while the sail
      flags, then sheets in and sails off within about 5 s. The board must
      not be shoved backward, and the rider must not stand still beside the
      mast with empty hands. Do this 3 times on each tack. Does the flagging
      sail look natural, and is the walk round too slow?

- [ ] (A35) In the rain or squall phase (14–20 m/s), tack and gybe at full
      speed: steer hard through the turn and let go of the keys once you are
      on the new heading. Do this 3 times on each tack. As the sail swings
      onto your new side it should ease, fill over about half a second and
      then pull you away. You should not be thrown over the boom while
      walking back from the mast. Does that half-second ease read as the
      rider sheeting in, or does the turn feel sluggish or the sail flicker?

- [ ] (A36) In the overcast or rain phase (12–14 m/s), sail close-hauled
      fast enough that the rider hangs well out from the boom, then tack
      hard. Do this 3 times on each tack. The rider should let go, step back
      over the board and walk round the mast. They should not fall in
      backward as the sail luffs. Once round, they take the new boom and the
      pull builds over about half a second. Does the rider read as upright
      during the walk, and does taking the new boom feel natural?

- [ ] ([ADR 0001](../../../docs/adr/0001-maneuver-phases.md)) Turn on
      Settings → Instrumented HUD; ROUND THE MAST shows the phase. In
      16–20 m/s, tack and gybe at full speed 3 times on each tack. Through
      "carry" the sail flags and the board coasts instead of speeding up.
      In "sheet in" the pull builds only as fast as the rider can lean back
      into it, so a fast exit eases rather than throwing them over the boom.
      Does the board slow too much in the carry? Does the sheet-in feel like
      the rider choosing how much to take, or like lost power?

Result: stuck recoveries ___ / 10 · A28 loop visible? yes / no · A34 walk
round: slow / fine, sail look ___ · A35 catapults after the sail came across
___ / 12, sheet-in feel: natural / sluggish · A36 backward falls at tack
entry ___ / 6 · ADR 0001 carry speed loss: fine / too much, sheet-in: rider
choice / lost power

## 4. Trick poses on both tacks (Animation Lab 01)

Trick poses now mirror by tack, so leans and reaches should stay relative to
the sail. Space jumps; in the air, hold Q for a Sail Grab, E for a Fin Reach,
or both for a Rig Transfer, and let go before landing.

- [ ] Jump and hold a **Sail Grab** 3 times on each tack. The hand nearer the
      mast reaches up to it, and the body leans into the rig on both tacks.
- [ ] Try **Fin Reach** and **Rig Transfer** on each tack. Does either pose
      look wrong on one tack only?
- [ ] Landings and the return to sailing look the same on both tacks.

Result: looks right on both tacks? yes / no (which trick, which tack)

## 5. Ghost lap (A17)

Choose **Windward Circuit** from the activity menu.

- [ ] Finish one lap. Start the next: a translucent ghost of that lap should
      sail the course on the same clock from gate 1.
- [ ] Is the ghost easy to spot on the water without distracting you? Does it
      fade out cleanly when you pass close by?
- [ ] Beat the ghost's time. On the next lap the ghost should be the faster lap.
- [ ] Quit and relaunch, then start a lap. The ghost should still be there.

Score 1–5: visibility ___ · usefulness as a pacer ___

## 6. Optional: rough water

- [ ] Sea condition → Rolling Swell. Repeat two mid-tack wipeouts and one
      plane entry. Anything feel different or broken?

## 7. Daily Circuit (A19) and the Downwind Slalom

On the activity menu, the Windward Circuit card has a **Daily · <course>**
button. The Daily alternates between the Windward Circuit and the Downwind
Slalom by UTC date.

- [ ] Start **Downwind Slalom**. You start at the north-west corner, heading
      for gate 1. Only the slalom's seven gates and its buoys show; the
      Windward gates are gone until you leave.
- [ ] Sail a lap: every leg is a broad reach with a gybe after each gate. A
      host bot needs about 57 s for gates 1–7. Is it fast and readable, and is
      the next gate easy to find after each gybe?

- [ ] Start the Daily. Do the wind and sea feel deliberately different from
      your own session, while being the same on every retry? Retry twice and
      compare the gusts at gate 1.
- [ ] Finish a lap. Results say "Today's best", and the card shows
      "Today's best mm:ss.ss". Your normal Windward Circuit best is unchanged.
- [ ] Sail a second daily lap: the ghost is today's lap, not your Windward
      ghost.
- [ ] Go back to Activities. Your own weather resumes where it was, and your
      Settings sea condition never changed.

Score 1–5: conditions feel "of the day" ___ · reason to come back tomorrow ___

## 8. Skill trials (game-feel 03)

The **Skill trials** list is at the bottom of the activity menu. R restarts
an attempt; Retry on the results screen starts over.

- [ ] **Carve gybe on the plane**: you start planing on a port broad reach in
      10 m/s. Bear away (D) firmly and gybe. Does a committed carve pass and a
      slow, timid one drop you off the plane? Is "dropped off mid-gybe" fair?
- [ ] **Gust gates**: clear gates 1–3 in gusty 11 m/s (+7 gusts) inside 60 s.
      Is the limit tight but fair for a competent rider? Is gate 1 easy to find?
- [ ] **Pump onto the plane**: 7.5 m/s beam reach, start at rest, plane
      within 20 s by pumping (hold P, release) and holding the heading. Is
      20 s enough on a first try once you know the stroke?
- [ ] The trial card at the top (status, clock against the limit, best) is
      readable at a glance and doesn't hide anything important.
- [ ] Results show passed / not passed and the best. Bests survive a restart.

Score 1–5 per trial: carve gybe ___ · gust gates ___ · pump ___ · card ___

## 9. Sail size and photo mode (A19), about 10 minutes

Settings → **Sail size** cycles 4.7 / 6.2 / 7.8 m². Turn on **Instrumented
HUD** to see SAIL SIZE in the telemetry panel.

- [ ] In the clear phase (light wind), try 7.8 then 4.7 on a beam reach. The
      7.8 should get onto the plane on its own where the 4.7 cannot, and
      pumping the 7.8 should feel stronger.
- [ ] In the squall (20 m/s, about minute 6 onward), try 7.8 then 4.7 on a
      broad reach. The 7.8 should feel overpowered and catapult more often;
      the 4.7 should feel controllable. Is the difference big enough to make
      the choice matter?
- [ ] Does the canopy visibly change size, and does any size clip the rider
      during tacks and gybes?
- [ ] Press **H** (D-pad right on a controller) while sailing: the game
      freezes, every HUD panel disappears and a hint line appears at the
      bottom. Orbit with a mouse drag, A/D and W/S, or the sticks; zoom with
      the wheel, Q/E or LB/RB.
- [ ] Press **Space** (A) to save a photo. A "Saved windfall-….png" note
      appears; open the file from the Godot user folder (`screenshots/`) and
      check that neither the note nor the hint is in the picture.
- [ ] Press H or Esc: the chase camera, the HUD and the sailing come back
      exactly as they were.

Score 1–5: sail choice matters ___ · canopy look ___ · photo camera ___

## 10. Squall the bot (A18), about 8 minutes

Activities → **Gale Run**, then **Storm Crown**, each solo, so the Squall bot
joins. Sea condition Flat Water.

- [ ] Gale Run: Squall heads for the next gate in order, tacks to the upwind
      gates, bears away through a gybe for downwind ones, and goes round the
      home island rather than into it. In headless probes a bot needs about
      170–240 s for the circuit, so it should not finish inside the 105 s
      limit. Is it a rival worth watching, or too slow to matter?
- [ ] Storm Crown: Squall reaches across the crown zone and back instead of
      sailing off; does it look like it is trying to hold the zone?
- [ ] Watch Squall stop head to wind (it happens after a failed tack): it
      should push the sail out and swing the bow off within ~3 s, rather than
      sitting still and then snapping to a new heading.

Score 1–5: Squall looks like a sailor ___ · right difficulty ___

## Acceptance criteria

- [ ] Every section above has scores or a result recorded under `## Comments`.
- [ ] Each blocked issue gets a dated comment with its findings, and is either
      closed (`State: closed`) or set to `Status: ready-for-agent` with the
      specific tuning changes wanted.
- [ ] A28 is triaged from the section 3 result.
- [ ] Decide on the light-wind question below.

## Open question: is light wind common enough?

Marginal wind (about 6–8 m/s) only happens in lulls of the 3-minute clear
phase, so most players may rarely meet the conditions pumping is built for.
Decide whether that's fine, or whether a lighter weather phase or a selectable
light-wind condition is worth adding (file it under game-feel if so).

Screen recordings can go in `docs/playtests/<topic>/`.

## Comments
