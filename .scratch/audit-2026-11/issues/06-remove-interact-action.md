# 06: Remove the unread `interact` action

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`interact` is bound (G, pad B), remappable and sent to the host in every input command, but nothing reads it. Removing it frees pad B and bumps the protocol.

## Acceptance criteria

- [ ] `interact` is gone from `project.godot`, `InputBindings`, the Controls screen, `LocalInputSource`, `NetworkContract` and the README.
- [ ] `PROTOCOL_VERSION` is bumped with a history line, and a saved `input_bindings.json` that still names `interact` loads cleanly.
- [ ] `validate.sh` passes.

## Comments
