# 21: Remove the remaining dead code

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Left from the audit: `Pause.changed`, `is_paused` and `reasons`; `InputBindings.changed` and its `publish` parameter; `StyleDirector.register_presentation_root`; Animation Lab's `dirty`; the redundant weather sanitising; and groups in `world/` that nothing queries.

## Acceptance criteria

- [ ] Each symbol is removed after a repo-wide grep shows no reader.
- [ ] `validate.sh` passes.

## Comments

2026-11-23 — `StyleDirector.register_presentation_root` removed, with `_additional_roots`, its three loops (restyle, graphics budget, condition step) and its only caller in `GameHUD.configure`. A repo-wide grep found no other reader. The game registered only the player, which is a descendant of the styled root, so the method always returned early. `GameHUD.configure` keeps its signature for `main.gd`, but its `style_director` argument is now unused, and `_player` and `_world` are stored and never read. The method could go too, together with its call in `main.gd`. presentation, integration_smoke, recovery_feedback, hud_layout and activity_director tests pass.
