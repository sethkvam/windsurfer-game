# 25: Style remote riders and the foil as they appear

State: closed
Category: bug
Created: 2026-11-23
Source: found during audit-2026-11/19 (agent report) and the lead's review

## What to build

Styling a rider happens only when `StyleDirector` restyles the whole scene, which since 19 happens only when a visual setting changes. Three gaps follow:

- A remote rider's hero model gets no art-direction styling (palette, Coastal Ink outline) when it joins; it keeps its authored materials until the player next changes a visual setting.
- `RiderCustomization.apply_to_root(_world_root)` styles every rider mesh under the world root, so a restyle probably dresses remote riders in the local player's Rider Lab outfit, helmet and skin tone (unverified: reproduce first).
- The hydrofoil assembly (`KitVisuals._make_foil_assembly`) is built with authored carbon and edge materials, but a restyle repaints its parts as generic sail hardware (FoilMast becomes the grey fallback). A board change does not restyle, so a new foil also lacks the art style's outline.

## Acceptance criteria

- [x] A remote rider that joins is styled for the current art direction at once, and keeps its own colour and kit rather than the local player's Rider Lab choices, through later restyles; tests fail before the fix.
- [x] The foil keeps its authored carbon and leading-edge materials through restyles and is outlined like the rest of the rig in Coastal Ink; a test fails before the fix.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — Reproduced all three parts in the main scene (probe `godot/.godot/probes/remote_style_repro.gd`, Coastal Ink):
- A remote rider joining had 0 of 47 meshes styled and 0 outlined; the local rider had 55 styled and 41 outlined.
- After a Rider Lab change (Storm Tech, Aqua helmet, Light skin), the remote's RiderBody and RiderHelmet took the local colours (dcad85, 55cab9), and No helmet hid the remote's helmet too. The suspected leak is real. It also reached the board: the remote board took the local board livery, because the restyle profile carries it.
- A new foil had 0 of 7 parts outlined. A restyle repainted FoilMast from carbon 1b2027 to the grey fallback a3abad, and outlined FoilMast only.

Fix:
- `StyleDirector.style_subtree(root)` (static) styles a subtree added to a styled scene for the current settings. It runs when a remote rider builds its presentation and when `KitVisuals` builds a foil assembly.
- A remote rider's presentation is in group `RiderCustomization.REMOTE_RIDER_GROUP`, which replaces the unread `remote_rider` meta. The scene pass and `RiderCustomization`'s walk both leave these subtrees out.
- Each remote presentation is styled on its own, with a snapshot stripped of `RIDER_LAB_SETTINGS`. It gets the art direction with the default liveries and keeps its authored outfit, skin and helmet.
- Foil parts carry `style_role = "board"` and `authored_palette = "fixed"`. Restyles keep their carbon and edge materials and give them the board's outline.

Decision: a remote rider's "own colour" stays its authored hero look. Its identity colour (`cosmetic_color` meta) is still not rendered anywhere; showing it would be a feature, not part of this fix.

Evidence: `presentation_test` `_check_remote_rider`. All 5 new checks failed before the fix and pass after. The following also pass: `rider_customization_test`, `integration_smoke_test`, `multiplayer_session_test`, `foil_test`, `rider_presentation_test`, `board_surface_material_test`, `host_handback_test`, `recovery_feedback_test`, `native_game_server_test`, and the activity, daily and connection tests. Main-scene probe after the fix: the remote has 42 meshes styled and 42 outlined on join; its body and helmet stay authored (bc8665, ffce38) through Rider Lab changes; across board liveries 0, 3 and 1 the local board shows e5f0e5, 828ba1 and f0a795 while the remote stays e5f0e5. All 7 foil parts are outlined and keep 1b2027 / 3fe0ff through a restyle. A windowed Coastal Ink capture of a remote foil rider beside the local rider shows the remote inked in its own kit. Lifted clear of the water, the foil reads as dark carbon with a cyan edge; underwater, the water shader tints it mint. Styling a joining rider costs about 3.6 ms once (median of 7).

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at 4a9246e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.

2026-11-23 — Related fix (lead, pre-existing on main): the presentation review proved the tailwind pickup took the role "wind" from its name, so every restyle replaced its cyan emissive material with the translucent wind-streak one. Pickups now carry `presentation_effect = "pickup"`, as the other effects do; the reviewer's probe shows it keeping its material.
