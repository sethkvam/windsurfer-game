# 19: Skip presentation work that changes nothing

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The selector rebuilds about 130 nodes on every countdown frame; every settings change (each volume step, the V key) restyles the whole scene; equipment wetness rebuilds materials about four times a second; and each world build regenerates a 607 x 607 ocean mesh in GDScript.

## Acceptance criteria

- [ ] The selector rebuilds its rows only when the catalog changes.
- [ ] A settings change restyles only when a visual setting changed; condition changes update existing materials in place.
- [ ] The ocean mesh is built once per process.
- [ ] Each change has a before/after number from a repeatable probe.
- [ ] `validate.sh` passes.

## Comments
