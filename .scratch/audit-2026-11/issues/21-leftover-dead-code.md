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
