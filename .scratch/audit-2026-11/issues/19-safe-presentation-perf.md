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

2026-11-23 — Ocean mesh (lead): the 607 x 607 grid is now built once per scene tree and kept on the root (a static var outlived the scripts at exit and leaked `kit.gd`/`board_types.gd`, so the cache lives on the root instead). Probe `godot/.godot/probes/world_build_cost.gd`, three WorldBuilder builds in one process: before 155, 139, 134 ms (ocean mesh alone 117, 111, 114 ms); after 144, 24, 24 ms. Water, world and smoke tests pass.
