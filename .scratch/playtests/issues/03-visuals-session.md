# 03: Playtest the visuals pass

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Blocks: [Visuals 01–06](../../visuals/README.md)

## What to do

One hands-on session of about 25 minutes. It closes out the
[visuals workstream](../../visuals/README.md), whose code and headless checks
are done, and feeds the [A30](../../architecture-review/issues/30-reauthor-blender-rider.md)
re-author decision.

## Setup

- [ ] Run `./go.sh` from the repo root. Choose **Freeride**.

Controls: A/D steer, W/S push the sail away or pull it in, P pumps, Space
jumps, R resets, V switches camera, 1 cycles art style, 2 cycles graphics
quality.

## 1. Time of day

- [ ] Settings → **Time of day**: try Dawn, Golden hour and Dusk, each in all
      three art styles (key 1). Sail toward and away from the sun.
- [ ] Does each read as its time of day? Is anything too dark to sail by at
      dusk, or too washed out at dawn?
- [ ] The activity selector's Daily button names today's light. Start the
      Daily, then leave it: your own Time of day comes back.

Result: favourite light ___ · any style that breaks? ___

## 2. Foam wake trails

- [ ] Plane in a straight line, then carve a gybe. Look back in chase view:
      does the arc stay on the water and fade over a few seconds?
- [ ] Sail a Windward Circuit lap twice so a ghost appears. Does its pale
      foam help you follow its line without cluttering the view?
- [ ] Switch to Performance (key 2). Any frame-rate drop with bots out?

Result: foam reads? yes / no · too long, too short, about right? ___

## 3. Shallow shelves

- [ ] Sail toward Home Island at midday on Rolling Swell, then on Big Wave
      Sets. Do the sandy turquoise water and caustics read as a shallow shelf?
      (Also answers playtest 02 §4.)
- [ ] At dusk or in rain, the caustics should fade.

Result: shallow water reads? yes / no

## 4. Rain, spray and glitter

- [ ] At golden hour, look along the sun's path: does the glitter twinkle
      without strobing? With Reduced motion on, it should calm down.
- [ ] Switch to Performance and wait for a squall (or a Gale Run, which
      sails into one). Do the rain streaks and board spray read as well as on
      Balanced?

Result: Performance rain/spray acceptable? yes / no

## 5. Rider secondary motion (input to A30)

- [ ] Carve hard both ways on both tacks. Does the rider lean in and swing
      past upright as the carve ends, without looking floaty?
- [ ] Land several jumps. Is the dip and rebound visible, and not rubbery?
- [ ] Pump (P) for a while, then stop. Does the breathing quicken and settle?
- [ ] Watch hands on the boom through tacks and gybes: no pops or drift.
- [ ] With the motion in, does the rider still look unnatural enough to
      re-author in Blender (A30)? Note what still bothers you.

Result: natural? yes / no · re-author still needed? yes / no · notes ___

## 6. Rider silhouette

- [ ] On Big Wave Sets, sail down into a trough with the chase camera behind
      a crest. Does the rider's outline show through the wave?
- [ ] Sheet in so the sail sits between the camera and the rider: does the
      outline show through the canopy without flicker?

Result: outline helps? yes / no · flicker? yes / no

## Comments
