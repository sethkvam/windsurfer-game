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

The focused suite covers network-message validation, wind acceleration, landings, combos, camera behavior, 20 Hz snapshot cadence, 30 Hz input handling, combat/pickups/respawning, bot decisions, synthesized audio lifecycle, activity scoring, and Warboard movement/duels/Crown victory. It also completes all three modes through the integrated authoritative room.

## Architecture

- `shared/src/` — versioned wire contracts and untrusted-message validation.
- `server/src/` — authoritative room simulation: player lifecycle, combat, pickups, scoring, modes, Warboard, and bots.
- `client/src/core/` — global store and centralized tuning.
- `client/src/movement/` — deterministic arcade board simulation, input, tricks, and camera.
- `client/src/combat/` — connection/interpolation and combat presentation/input.
- `client/src/world/` and `rendering/` — procedural island, water, toon materials, particles, trails, and avatars.
- `client/src/modes/` — Gale Run, Storm Crown, and Warboard clients/rules presentation.
- `client/src/ui/`, `audio/`, and `bots/` — menus/HUD/accessibility, Web Audio synthesis, and solo behavior.

The client predicts local traversal at 60 Hz, sends the latest input at 30 Hz, corrects meaningful drift against 20 Hz server snapshots, and smooths remote avatars. The server remains authoritative for player transforms, damage, ammunition, pickups, health, respawning, trick/flow score, minigame results, and Warboard outcomes. Messages that do not match the Zod protocol are rejected before game logic sees them.

The deterministic arcade board solver is intentionally more responsive than a sailing simulation. Rapier supplies the environmental collision/ambient-physics layer; authoritative player movement stays in pure TypeScript so the server and tests can run without a browser or native physics runtime.

## Game modes

- **Open world:** mount immediately in Stillwater Sanctuary, read visible wind, link jumps/grabs/spins/flips/grinds/near-misses, spend Flow, dismount, collect weapons and fight outside the sanctuary.
- **Gale Run:** synchronized countdown, ten ordered buoy gates, missed-gate penalties, corrected times, winner, results, and rematch.
- **Storm Crown:** 45-second moving hill with occupancy score, gust/wave warnings, server knockback, winner, results, and rematch.
- **Warboard:** 5×5 Sun-versus-Storm tactics, four piece types, 20-second turns, 15-second capture duels, bot opponent/takeover, Crown victory, tutorial, and rematch.

The three entrances are visible in the island. For quick vertical-slice review, press Escape and use the **Activity journal** to fast-travel to any mode.

## Visual and audio provenance

All geometry, gradients, brush textures, particles, trails, and sound effects are produced in code. The palette and calligraphic coastal-fantasy composition are original; the repository contains no copied game assets, characters, maps, music, or interface artwork.

## Manual smoke test

1. Run `npm run dev:all`; verify the server logs port `2567` and Vite logs port `5173`.
2. Open two browser windows at <http://localhost:5173>, choose different names/colors, keep room `windfall`, choose **Host local** in one and **Join room** in the other.
3. Confirm each window renders the other rider. Hold W/A/D, jump with Space, grab with Q, and verify the remote rider moves smoothly. Press F3 to inspect room, ping, state, and acknowledged input.
4. Leave one window. Confirm the remaining room gains a named bot; rejoin and confirm the bot yields its slot to the second human.
5. Outside the sanctuary, collect the Coral Scatter and Gale Orb by riding over their markers. Verify 1–3/wheel selection, firing, reload, damage, elimination, and the three-second respawn. Firing inside the sanctuary should be rejected without disconnecting.
6. Use Escape → Activity journal to start Gale Run and Storm Crown. Verify countdown → active → results, then rematch/return. Results and scores come from snapshots, not the overlay.
7. Start Warboard in solo play, dismiss the tutorial, select a Sun piece, choose a marked square, and trigger a capture duel. Verify the bot moves, the duel resolves, Crown loss ends the match, and rematch resets the board.
8. Toggle Low graphics, Reduced motion, Camera shake, volume, and pause/return. Leave the room and confirm the title screen returns without a console error.

The delivered browser smoke used two simultaneous tabs, observed synchronized movement and remote names, verified solo bot population, started all three modes, entered a Warboard capture duel, and checked a fresh browser console. Automated integration tests drive each mode all the way to a result.

## Limitations

- Networking is for a local/self-hosted Node server with typed room IDs. There is no global discovery, relay/NAT traversal, persistence, account system, or host migration.
- Local board prediction and the compact authoritative movement model are not bit-identical. They use the same server wind and bounded correction, but severe latency can still produce visible reconciliation.
- Warboard duel positions remain server-private under the compact shared contract. The client sends real-time movement/aim/fire and displays authoritative health/results, but does not reconstruct exact fighter coordinates.
- The island is a dense vertical-slice zone and crosses faster than the original two-to-three-minute ambition; route mastery, caves, cliffs, activities, and scavenging provide the longer traversal loop.
- Rapier is used for environmental collision and ambient props, while player/board movement uses the deterministic arcade solver. Terrain collision is intentionally simplified around authored routes.
- No gamepad/mobile controls, WAN soak test, or eight-physical-browser load test is included. The server cap and eight-player lifecycle are covered by deterministic tests; the required live target was two browsers.
- The production JavaScript bundle is about 3.54 MB minified (roughly 1.20 MB gzip, including Rapier) and Vite reports a chunk-size warning. It is playable as-is; route-level code splitting and lazy physics loading are the clearest next loading improvements.
- Synthesized audio requires a browser gesture to unlock and safely falls back to silent play when Web Audio is unavailable.
