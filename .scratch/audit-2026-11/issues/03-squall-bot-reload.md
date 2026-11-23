# 03: Let the Squall bot reload

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`NativeGameServer._maybe_bot_fire` only sends `fire`. Nothing sends `reload` for a bot, so after its first magazine every attempt returns `empty`.

## Acceptance criteria

- [ ] A test runs a bot past its first magazine and it fires again after reloading; it failed before the fix.
- [ ] `validate.sh` passes.

## Comments
