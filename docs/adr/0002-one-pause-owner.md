# 0002: One owner for the paused game and the open menus

Status: accepted, 2026-11-06.

## Context

`get_tree().paused` was one bool with five writers that knew nothing of each
other:
- `ActivityDirector` paused outside play, and re-paused every frame because
  menus kept clearing it.
- `GameHUD` (Settings, Rider Lab), photo mode and the Playtest Studio note
  each set it, and unset it on close.

Menus were separate `visible` flags on CanvasLayers, each grabbing focus. The
[implicit state machine audit](../../.scratch/implicit-state-machines/audit.md)
(Part 1, #1) traced what that allowed:
- Esc in a countdown left Settings open over a live game, and Space both
  jumped and cycled the art style.
- Closing Settings in a countdown let physics ticks through.
- Esc from Controls closed Settings beneath it and left Controls up while the
  rider sailed.
- Settings opened hidden under the activity selector and progress screens.

## Decision

The `Pause` autoload (`core/pause.gd`) owns the paused tree and the stack of
open overlays.

**Named reasons.** Each system holds a reason: `activity`, `settings`,
`rider_lab`, `photo` or `playtest_note`. The tree is paused while any reason is
held. No system writes `get_tree().paused` directly.

**The player's pause holds the clocks.** The last four reasons are the
player's. While one is held:
- a local countdown waits, and resumes with the time it had left;
- a solo room's clock (the bot, the match timer, respawns) stops, because the
  bridge takes the held time off the wall clock.

**Online, Settings is an overlay.** The host owns the clock, so Settings and
the Rider Lab open over the live game without pausing (`can_pause_room`).
Photo mode still refuses to open online.

**One overlay stack.** These overlays push themselves when opened:
- Settings
- the Rider Lab
- Controls
- Progress

The stack decides:
- **Esc** closes only the top overlay.
- **Focus** returns to whatever had it when the overlay opened.
- **Input:** while any overlay is open, the rider and the online input stream
  get neutral input, so menu keys never steer, sheet or pop the rider.

**Layering.** Settings and the Rider Lab sit above the activity selector and
Progress, and below Controls.

## Consequences

- A new menu that pauses or takes the keys must use `Pause`: hold a reason,
  open a modal, and close it on every exit path.
- Per-test isolation includes `Pause.reset()`; the runner calls it.
- `pause_test` locks in the cases the audit traced.
- The activity phase is still a set of strings in `ActivityController`. Making
  that lifecycle explicit is audit #4, not part of this decision.
