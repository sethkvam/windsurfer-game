# Gear and tactics

Captured on 2026-10-13 from the owner's feature list. The owner gave the build
order, artistic direction and implementation to Claude. Each issue file holds
its current state and evidence.

| Issue | Outcome |
| --- | --- |
| [01: Wind shifts](issues/01-wind-shifts.md) | Slow back-and-forth shifts on courses, lifts and headers on the compass, a pattern per Daily |
| [02: Wind shadow](issues/02-wind-shadow.md) | Every sail slows the air downwind of it; clean air and blanketing matter against bots and online |
| [03: Overpowered sails cost speed (A32) and a board quiver](issues/03-board-quiver.md) | Freeride, slalom, wave and freestyle boards that sail differently, with sail choice that matters |
| [04: Harness lines](issues/04-harness-lines.md) | The rider hooks in while planing; catapults are harder to escape hooked in |
| [05: Hydrofoil board](issues/05-hydrofoil-board.md) | A board that flies in 7–10 m/s, with ride height as a skill |
| [06: Named freestyle moves](issues/06-named-freestyle-moves.md) | Spins and flips named as real moves with entry rules |

Shifts and shadow both live in `WindField`, so they came first; the quiver
needed A32 decided; harness lines and the foil build on the quiver's board
model; named moves come last because Animation Lab 01 and 04 still wait on the
owner's look at trick poses.

See [all tracked work](../README.md) for the other workstreams.
