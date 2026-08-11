# Windfall Blender-to-Godot graphics wave

Copy-paste this prompt when repeating or extending the graphics pass.

> Act as dev lead for Windfall's Godot graphics wave. Deliver a runnable, integrated vertical slice; do not stop at concepts, mockups, or generated files that are never loaded by the game. Work like a high-performing three-developer team: the lead owns contracts, composition roots, asset import behavior, final integration, and validation; delegate at most three independent work packets to GPT-5.6 Sol High agents with non-overlapping file ownership. Agents must preserve existing changes and may not edit lead-owned entry points.
>
> Goal: improve the visual read and sense of speed without changing sailing physics, course geometry, settings semantics, or browser multiplayer. Blender is an asset authoring tool, not a runtime dependency. Every checked-in GLB must be reproducible from a checked-in Blender Python script, use meters, apply transforms, keep polygon counts appropriate for a 350 m arena, and retain semantic node names that Godot's `StyleDirector` can reskin. No marketplace, generated-service, or unlicensed third-party assets.
>
> Asset contract: exported models live under `godot/assets/models/`; generator scripts and optional `.blend` authoring snapshots live under `tools/blender/` and `tools/blender/source/`. Never place `.blend` files inside the Godot resource tree because Godot will redundantly invoke Blender during every asset import. Imported roots use Godot +Y up and face -Z after import. The windsurfer origin is the board center at the waterline. Environment props have ground-contact origins. Mesh names include semantic words (`Board`, `Rider`, `Sail`, `Mast`, `Boom`, `Beacon`, `Gate`, `Buoy`, `Rock`) so style roles survive glTF import. Materials are simple PBR placeholders because Godot owns runtime style overrides. Collisions remain deterministic Godot primitives; imported art must never become the authoritative physics shape.
>
> Execute in gated waves. Wave 0: record clean tests and inspect the current native scene. Wave 1, parallel: (A) author/export a readable hero windsurfer; (B) author/export a reusable landmark/course kit; (C) implement speed-reactive wake/spray and a richer water material behind stable factory interfaces. Wave 2, lead only: import assets with procedural fallbacks, attach effects, preserve style/quality/reduced-motion controls, and update structural tests. Wave 3: run Blender generation twice to prove deterministic outputs or manifests, force a Godot import, run the complete Godot and browser suites, launch the native game, capture visual evidence in at least two styles, and fix regressions before handoff.
>
> This wave's four required outcomes are: (1) a Blender-authored hero board/sail/rider silhouette; (2) a Blender-authored windward beacon plus course props that replace box/sphere visuals while retaining existing collisions; (3) wake ribbons and spray whose intensity follows horizontal speed, planing, boost, and airborne state and whose particle count obeys graphics/reduced-motion settings; and (4) multi-scale ocean displacement, fresnel/glint, and crest foam whose animation amplitude obeys reduced motion and whose palette remains controlled by all three art profiles.
>
> Acceptance: the game remains playable from `godot/main.tscn`; all four improvements are visible in a native run; every imported model has a procedural fallback and semantic style hooks; the physics tests retain their numerical results; `./godot/scripts/validate.sh` passes; browser tests, typecheck, and production build remain green; no unsafe Blender MCP code/file/network tool is required; and the handoff states asset counts, render/performance tradeoffs, commands run, and honest remaining limitations.

## Current lead-owned seams

- `godot/main.gd`, `godot/player/wind_surfer.gd`, and `godot/world/world_builder.gd` are integration entry points.
- `godot/styles/style_director.gd` owns semantic restyling and graphics budgets.
- Imported art is optional at runtime; collisions, physics, spawn, and course order stay code-authored.
- The project-scoped Blender MCP is intentionally limited to scene/object/material inspection and primitive authoring. GLB export and renders use checked-in Blender scripts with explicit repository paths.
