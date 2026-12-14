# 11: Web build of solo Freeride

State: open
Status: needs-triage
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), Windline runs from a link on a windsurfing club directory

## What to build

Find out what a browser build of solo Freeride needs. The outcome is a
measured report and a recommendation; shipping a web build is a later
decision.

## Context

Windline is playable from a link, with no install, on a site windsurfers
already visit. A Freeride-only web build could reach the same audience.

Two things favour it. The project already renders with GL Compatibility
(`godot/project.godot`, `rendering_method="gl_compatibility"`), and every
script is GDScript. The project file also has a `[dotnet]` section and the
README launches a Mono editor build, so confirm that the standard export
templates apply. There is no `export_presets.cfg` yet.

Points to measure or decide:

- The ocean, shoreline foam and sail shaders under WebGL 2, since shoreline
  foam reads scene depth.
- The `AudioStreamInteractive` score and positional ambience in a browser.
- Profile, bindings and equipment saves in `user://` on browser storage.
- Multiplayer: a browser cannot host a listener, so a web build is solo or
  join-only.
- Photo-mode saves, mouse capture and keyboard focus inside a page.
- Download size and load time for the texture packs and GLBs.

`godot/README.md` lists mobile and touch controls as outside the current
boundary, so the target is a desktop browser.

## Acceptance criteria

- [ ] A Web export preset builds, and solo Freeride runs in desktop Chrome
      and Safari.
- [ ] The report gives the frame rate on Balanced, the download size and the
      load time on the owner's Mac.
- [ ] The report lists each feature that fails or must be hidden on the web,
      with a rough cost to fix.
- [ ] The report recommends whether to ship a web build and at what scope.

## Comments
