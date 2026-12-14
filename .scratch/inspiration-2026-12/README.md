# Inspiration 2026-12

Ideas filed on 2026-12-14 from a study of Windline, a browser windsurfing
simulator at `windsurfing.top/game`. The evidence was one screenshot, the
page's static markup and a 16-second recording of steady planing on one
heading. The study saw no turn, jump, fall, race or lesson, so nothing here
rests on how that game handles those.

Each issue takes a principle and builds it from Windfall's own simulation, art
directions and names. Every issue is `needs-triage` until the owner has
evaluated it; the last column is the role Claude suggests.

| Issue | Outcome | Suggested role |
| --- | --- | --- |
| [01: Trim bar with a sweet zone](issues/01-trim-bar.md) | Sail trim reads at a glance as a marker inside or outside a target band | `ready-for-agent` |
| [02: Telltales on the sail](issues/02-sail-telltales.md) | Streamers on the canopy show attached, luffing and stalled flow | `ready-for-agent` |
| [03: Quarter chase view with orbit](issues/03-quarter-chase-view.md) | A low, close view from the windward quarter that the player can swing round the rider | `ready-for-agent` |
| [04: Wind field on the map](issues/04-wind-field-map.md) | Gust bands, shifts and wind shadows show as arrows before they arrive | `ready-for-agent` |
| [05: Freeride conditions picker](issues/05-freeride-conditions-picker.md) | Light, Steady, Strong or Changing weather, chosen in one step | `ready-for-agent` |
| [06: Tall backdrop and a named arena](issues/06-backdrop-and-named-arena.md) | High relief on the horizon and a place name give scale and identity | `ready-for-human` |
| [07: Ambient riders in solo Freeride](issues/07-ambient-freeride-riders.md) | Other sails reach across the arena and cast wind shadow | `needs-info` |
| [08: Freeride session summary](issues/08-freeride-session-summary.md) | Distance, top speed and longest plane, with bests kept in the profile | `ready-for-agent` |
| [09: Prompts for named moves](issues/09-named-move-prompts.md) | A short prompt names a move when its entry conditions are met | `ready-for-agent` |
| [10: Activity control strip](issues/10-activity-control-strip.md) | The HUD lists the controls live in the current activity | `ready-for-agent` |
| [11: Web build of solo Freeride](issues/11-web-build-research.md) | A measured answer on what a browser build needs | `ready-for-agent` |

Suggested order: 01 and 02 together, then 03, then 04.

## Seen and left unfiled

- **Clear sail window.** Their lower sail panel is see-through. Ours already
  is: `player/sail_surface_material.gd` drops the canopy to 0.16 alpha across
  its window.
- **Wind as a live number.** Their wind read 19 to 22 kn over 15 seconds. Our
  wind line already shows live knots and the source direction.
- **An unbroken reach.** Their session averaged about 20 knots across 5:43,
  so the rider was almost never off the plane. Whether Accessible Freeride
  should aim for that feel is a tuning question for a playtest.
- **Their mechanics.** The markup suggests one trim percentage and a shared
  pump and carve key. Windfall's tacks, harness, foil and wind tactics are
  deeper and stay as they are.

See [all tracked work](../README.md) for the other workstreams.
