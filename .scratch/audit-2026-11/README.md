# Audit 2026-11

Fixes from the whole-project audit of 2026-11-10 and the decisions the owner made on 2026-11-11.
Open work: `tools/tracker.sh open audit-2026-11`.

Decided with no work: keep the unread telemetry fields and their legacy aliases for a future instrumented HUD;
keep `.claude/settings.local.json` tracked; keep the user-specific MCP paths; leave the hero generator's unused lofted
rider until the hero is next rebuilt.

| Ticket | Summary |
| --- | --- |
| [01: Let remote riders fire whatever their process uptime](issues/01-remote-fire-clock.md) | bug |
| [02: Seat a human who joins a Warboard room](issues/02-warboard-seat-joining-human.md) | bug |
| [03: Let the Squall bot reload](issues/03-squall-bot-reload.md) | bug |
| [04: Report the host rider's sail state to clients](issues/04-host-rider-sail-up.md) | bug |
| [05: Reject wrong-typed values at the network and save boundaries](issues/05-typed-boundary-values.md) | bug |
| [06: Remove the unread `interact` action](issues/06-remove-interact-action.md) | enhancement |
| [07: Aim Warboard duel shots at the opponent](issues/07-warboard-duel-auto-aim.md) | bug |
| [08: Draw the Warboard duel on clients](issues/08-draw-warboard-duel.md) | enhancement |
| [09: Keep the Storm Crown zone in open water](issues/09-storm-crown-zone-in-water.md) | bug |
| [10: Warn riders of Storm Crown gusts and waves](issues/10-storm-crown-hazard-warnings.md) | enhancement |
| [11: Treat a rail fall as a fall, not a new air](issues/11-rail-fall-opens-no-air.md) | bug |
| [12: Gate shared gamepad buttons by activity](issues/12-gate-combat-buttons.md) | bug |
| [13: Enter photo mode only during play](issues/13-photo-mode-only-in-play.md) | bug |
| [14: Draw the recovery water ring as a ring](issues/14-recovery-ring-shape.md) | bug |
| [15: Stop HUD panels overlapping](issues/15-hud-overlaps.md) | bug |
| [16: Keep recovery splash budgets and reduced motion](issues/16-recovery-splash-budgets.md) | bug |
| [17: Clear stale HUD state between activities](issues/17-hud-state-resets.md) | bug |
| [18: Load only the texture maps the shaders draw](issues/18-load-only-drawn-maps.md) | enhancement |
| [19: Skip presentation work that changes nothing](issues/19-safe-presentation-perf.md) | enhancement |
| [20: Measure wind sampling and host copies before optimizing](issues/20-measure-sim-hot-paths.md) | enhancement |
| [21: Remove the remaining dead code](issues/21-leftover-dead-code.md) | enhancement |
| [22: Retire finished one-off docs](issues/22-retire-finished-docs.md) | enhancement |
| [23: Tidy the tracker](issues/23-tracker-hygiene.md) | enhancement |
| [24: Give clients feedback from host combat events](issues/24-client-combat-feedback.md) | enhancement |
| [25: Style remote riders and the foil as they appear](issues/25-style-remote-riders-and-foil.md) | bug |
