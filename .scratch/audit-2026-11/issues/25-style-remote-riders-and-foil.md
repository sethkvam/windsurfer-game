# 25: Style remote riders and the foil as they appear

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: found during audit-2026-11/19 (agent report) and the lead's review

## What to build

Styling a rider happens only when `StyleDirector` restyles the whole scene, which since 19 happens only when a visual setting changes. Three gaps follow:

- A remote rider's hero model gets no art-direction styling (palette, Coastal Ink outline) when it joins; it keeps its authored materials until the player next changes a visual setting.
- `RiderCustomization.apply_to_root(_world_root)` styles every rider mesh under the world root, so a restyle probably dresses remote riders in the local player's Rider Lab outfit, helmet and skin tone (unverified: reproduce first).
- The hydrofoil assembly (`KitVisuals._make_foil_assembly`) is built with authored carbon and edge materials, but a restyle repaints its parts as generic sail hardware (FoilMast becomes the grey fallback). A board change does not restyle, so a new foil also lacks the art style's outline.

## Acceptance criteria

- [ ] A remote rider that joins is styled for the current art direction at once, and keeps its own colour and kit rather than the local player's Rider Lab choices, through later restyles; tests fail before the fix.
- [ ] The foil keeps its authored carbon and leading-edge materials through restyles and is outlined like the rest of the rig in Coastal Ink; a test fails before the fix.
- [ ] `validate.sh` passes.

## Comments
