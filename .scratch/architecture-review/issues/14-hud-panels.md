# 14: Split GameHUD into per-concern panels (A14)

Legacy ID: A14
State: closed
Status: ready-for-agent
Category: enhancement
Finding: F3
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f3-gamehud-is-too-large)

## What to build

Split `GameHUD` into per-concern panels fed by one telemetry snapshot

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Acceptance criteria

- [x] Split GameHUD into per-concern panels fed by one telemetry snapshot.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: now worth doing. Photo mode, sail size and skill challenges (A19, game-feel 03) all add HUD, and `game_hud.gd` is 1209 lines. Split first so those features land in their own panels.

2026-10-05 — Built. `godot/ui/game_hud.gd` is now a ~200-line shell; each concern is a PanelContainer script in `godot/ui/hud/`: `sailing_telemetry_panel.gd` (gauges + Instrumented rows), `wind_control_panel.gd` (compass, control map, key highlights), `course_panel.gd`, `trick_panel.gd`, `event_toast.gd` (event callouts + light-wind pump hint), `tutorial_card.gd` (owns the TutorialController), `settings_panel.gd`, `rider_lab_panel.gd`. They extend `hud_panel.gd`, which has four no-op hooks (`show_telemetry`, `apply_settings`, `refresh_prompts`, `set_activity_context`) and the shared HUD styles. The shell subscribes to telemetry once and passes the same observation to every panel. Panels subscribe to their own one-shot GameEvents signals. To add a panel (sail size, skill objectives), write one script and add one `_add_panel()` line. To hide the whole HUD for photo mode, set `GameHUD.visible = false`; it is a single CanvasLayer. Node names, layout and the public API are unchanged. The pump hint now times the stall in frame time, so it no longer depends on the telemetry rate.

Verification: windowed captures of Settings and Rider Lab are byte-identical to `main` (`cmp`). The in-play instrumented capture (`capture_visual.gd … instrumented`) looks the same as on `main`; only the live gauge values differ by simulation drift. These tests pass: presentation, integration_smoke, input_director, activity_director, planing_feedback, activity_hud, profile_hud, multiplayer_hud, input_remap_hud and tutorial_controller. Each took 5–40 s. The main-scene `--quit-after 30` smoke run shows no errors. Tests that used to read moved private members now find the named nodes or the panel's `rows`/`values` instead.
