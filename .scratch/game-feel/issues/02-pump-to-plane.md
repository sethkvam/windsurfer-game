# 02: Pump the sail to get onto the plane

State: open
Status: needs-triage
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
  existing sail control.
- Model: impulse per stroke with diminishing returns, rider stamina, or a
  rhythm window. Prefer the smallest model that rewards timing.
- Limits: pumping should matter near the threshold and do little once planing
  or in strong wind.

## Acceptance criteria

- [ ] Add pump intent to `RiderIntent` and apply it in the shared sim.
- [ ] Well-timed pumping gets the board onto the plane in marginal wind that
      would not otherwise plane; mistimed or spammed pumping does not.
- [ ] Show the pumping stroke in rider presentation.
- [ ] Carry the new intent through the network contract.
- [ ] Teach it with an optional tutorial hint in light wind.

## Comments
