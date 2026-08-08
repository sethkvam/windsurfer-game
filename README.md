# Windfall

Windfall is an original browser-based 3D multiplayer action game about reading the wind, carving across a surreal island, linking expressive board tricks, scavenging unusual weapons, and entering compact competitive games.

The vertical slice is designed for one to eight local-network players. Solo sessions add bots. No account, database, paid asset, API key, or external service is required.

## Requirements and startup

- Node.js 20 or newer (validated with Node 24)
- npm 10 or newer
- A current desktop browser with WebGL 2

```bash
npm install
npm run dev:all
```

Open <http://localhost:5173> in one or two browser windows. Both default to room `windfall`; use the title screen to choose a name/color and start solo or join the local room.

The processes can also be run separately:

```bash
npm run server  # authoritative WebSocket server on localhost:2567
npm run dev     # Vite client on localhost:5173
```

## Controls

| Input | Action |
| --- | --- |
| WASD | Board/foot movement; board steering and sail trim |
| Mouse | Camera and aim |
| Left click | Fire |
| Right click | Aim / carve modifier |
| Space | Jump |
| Shift | Spend flow to boost |
| Q | Grab / contextual trick |
| E | Interact, mount, or dismount |
| R | Reload |
| 1–3 / wheel | Select weapon |
| Escape | Pause |
| F3 | Debug panel |

## Validation

```bash
npm run test
npm run typecheck
npm run build
```

The focused suite covers network-message validation, board acceleration and trick scoring, authoritative damage/respawn, activity scoring, and Warboard movement/duel/victory rules. The final smoke-test procedure and known limitations are documented below after the integration gates are complete.

## Architecture

- `shared/src/` — versioned wire contracts and untrusted-message validation.
- `server/src/` — authoritative room simulation: player lifecycle, combat, pickups, scoring, modes, Warboard, and bots.
- `client/src/core/` — global store and centralized tuning.
- `client/src/movement/` — deterministic arcade board simulation, input, tricks, and camera.
- `client/src/combat/` — connection/interpolation and combat presentation/input.
- `client/src/world/` and `rendering/` — procedural island, water, toon materials, particles, trails, and avatars.
- `client/src/modes/` — Gale Run, Storm Crown, and Warboard clients/rules presentation.
- `client/src/ui/`, `audio/`, and `bots/` — menus/HUD/accessibility, Web Audio synthesis, and solo behavior.

The client predicts local traversal and renders interpolated remote snapshots. The server remains authoritative for damage, ammunition, pickups, health, respawning, score, minigame results, and Warboard outcomes. Messages that do not match the Zod protocol are rejected before game logic sees them.

## Visual and audio provenance

All geometry, gradients, brush textures, particles, trails, and sound effects are produced in code. The palette and calligraphic coastal-fantasy composition are original; the repository contains no copied game assets, characters, maps, music, or interface artwork.

## Manual smoke test

_To be finalized after the core and modes integration gates._

## Limitations

_To be finalized against the playable integrated build._
