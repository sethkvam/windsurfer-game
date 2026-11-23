# 05: Reject wrong-typed values at the network and save boundaries

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The host sanitizers (`network/network_contract.gd`, `physics/kit.gd`) and the profile loader (`core/player_profile.gd`) call `int()`, `float()` and `bool()` on untyped values. A wrong type should be a clean denial or a recovered default, not a script error.

## Acceptance criteria

- [ ] A test sends commands whose fields have the wrong type (array, dictionary, string, null) and each is denied with no script error; it failed before the fix.
- [ ] A test loads a profile whose values have the wrong type; it falls back to defaults and keeps a `.rejected` copy, with no script error.
- [ ] `validate.sh` passes.

## Comments
