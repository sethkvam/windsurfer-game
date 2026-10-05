# 19: Scope later sailing and presentation features (A19)

Legacy ID: A19
State: open
Status: ready-for-agent
Category: enhancement
Finding: Ideas
Original status: Backlog
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#feature-ideas)

## What to build

Visible gusts, sail size, daily seeds, courses as data, rumble, photo mode

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Context

This remains the original grouped backlog item. Scope individual ideas during triage: visible gusts, sail size choice, daily seeded conditions, courses as data, controller rumble, and photo mode. The review's Feature ideas section provides the original descriptions.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-03: Visible gusts are built on `t3code/visible-gusts`. `WindField.apply_gusts_to` publishes the gust band's phase, direction, wavelength and strength to the ocean shader every physics tick. The shader darkens the water, roughens ripples and cuts sky reflection with the same envelope riders feel. Noise wobbles the band edges and breaks the band into cat's-paw patches; it never shades water outside the band. `weather_wind_field_test` checks that the shaded envelope matches `sample_at`; `capture_visual.gd … gusts` renders a downwind chase-height view for visual comparison. Sail size, daily seeds, courses as data, rumble and photo mode remain open.

2026-10-05 — Decision (owner): build all four remaining ideas: courses as data, daily seeded conditions, sail size choice and photo mode. Rumble shipped with game-feel 01 and visible gusts shipped earlier, so both are done. Order: courses as data, then daily seeds, then sail size, then photo mode.
