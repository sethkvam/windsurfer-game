# 24: Give clients feedback from host combat events

State: open
Status: needs-triage
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The host broadcasts `shot`, `damage`, `elimination`, `pickup`, `mode` and `duel-result` events reliably, and clients discard them. Agreed: keep broadcasting and build client feedback later.

## Acceptance criteria

- [ ] Clients show hit, damage and elimination feedback driven by the host's events.
- [ ] Feel check by the owner.

## Comments
