# Windfall Web

Windfall is an original browser-based 3D multiplayer action game about reading the wind, carving across a surreal island, linking expressive board tricks, scavenging unusual weapons, and entering compact competitive games.

The vertical slice is designed for one to eight local-network players. Solo sessions add bots. No account, database, paid asset, API key, or external service is required.

All web commands are run from this `web/` directory. From the repository root:

```bash
cd web
```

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

The suite covers untrusted-message validation, deterministic movement parity, adverse-network reconciliation, wind acceleration, landings, combos, camera behavior, the 60/30/20 Hz simulation contract, combat/pickups/respawning, bots, synthesized audio, lazy-loading contracts, route reachability, activity scoring, and authoritative Warboard movement/duels/Crown victory. It also completes all three modes through the integrated authoritative room.

## Architecture

- `shared/src/` — versioned wire contracts, untrusted-message validation, and the browser-independent fixed-step movement solver/environment data.
- `server/src/` — authoritative room simulation: shared movement adapter, player lifecycle, combat, pickups, scoring, modes, Warboard, and bots.
- `client/src/core/` — global store and session state.
- `client/src/movement/` — input, client adapter, prediction/replay reconciliation, and camera; movement rules delegate to the shared solver.
- `client/src/combat/` — connection/interpolation and combat presentation/input.
- `client/src/world/` and `rendering/` — procedural island, water, toon materials, particles, trails, and avatars.
- `client/src/loading/` — state-preserving Suspense/error boundaries for Rapier and each independently loaded mode.
- `client/src/modes/` — separately loaded Gale Run, Storm Crown, and Warboard clients/rules presentation.
- `client/src/ui/`, `audio/`, and `bots/` — menus/HUD/accessibility, Web Audio synthesis, and solo behavior.

The client predicts local traversal at 60 Hz, sends sequenced input at no more than 30 Hz, replays unacknowledged inputs against 20 Hz server snapshots, and smooths remote avatars. The server remains authoritative for transforms, damage, ammunition, pickups, health, respawning, trick/flow score, minigame results, and Warboard outcomes. Duplicate, stale, and reordered inputs cannot advance authority twice. Messages that do not match the Zod protocol are rejected before game logic sees them.

The deterministic arcade board solver is intentionally more responsive than a sailing simulation. Client and server consume the same pure TypeScript solver, tuning, canonical wind zones, ramps, and rails; it has no browser, React, Three.js, Rapier, or Node dependency. Rapier is loaded only for open-world environmental collision and ambient props. Given identical state/input/environment, a ten-second adapter trace currently has zero measured divergence within a `1e-10` epsilon.

The deterministic network harness applies delay, jitter, loss, duplication, and reordering. At 75/150/250 ms simulated latency, maximum reconciliation corrections were 0.984/1.618/2.274 units and p95 corrections were 0.036/0.084/0.327 units, with local response on the first simulation frame.

## Game modes

- **Open world:** mount immediately in Stillwater Sanctuary, read visible wind, link jumps/grabs/spins/flips/grinds/near-misses, spend Flow, dismount, collect weapons and fight outside the sanctuary.
- **Gale Run:** synchronized countdown, ten ordered buoy gates, missed-gate penalties, corrected times, winner, results, and rematch.
- **Storm Crown:** 45-second moving hill with occupancy score, gust/wave warnings, server knockback, winner, results, and rematch.
- **Warboard:** 5×5 Sun-versus-Storm tactics, four piece types, 20-second turns, and fully rendered 15-second capture arenas. The server replicates both fighters, transforms/velocity, aim, health, weapon state, projectiles, hits, knockback, input acknowledgement, timing, and result; clients add smoothing and a short visual-only local lead. Bot takeover, disconnects, timeout, Crown victory, cleanup, and rematch stay authoritative.

The three entrances are visible in the island. For quick vertical-slice review, press Escape and use the **Activity journal** to fast-travel to any mode.

## Scenic traversal and loading budget

The recovered loading budget funds three connected traversal additions without reducing movement speed:

- **Farwake Grand Current:** 3,677.07 units, about 122.57 seconds at 30 units/second.
- **Coral Court Underpass:** 669.34 units, a cave/ruin shortcut with two ramps and two rail ribbons.
- **Moonspine Quill Line:** 237.30 units, a cliff launch joined by four authoritative rails.

The connected authored circuit is 4,583.71 units, or about 2:33 at the reference speed. Guidance uses scalable trails, instanced markers/banners, beacons, and silhouettes. Low graphics and Reduced motion lower route detail while keeping collision and route topology unchanged.

Production loading is guarded by `npm run check:bundle` rather than a raised warning threshold. The current build has seven JavaScript chunks:

| Boundary | Minified | Gzip |
| --- | ---: | ---: |
| Title entry | 208.36 kB | 65.79 kB |
| Game runtime | 1,040.32 kB | 287.86 kB |
| Open-world Rapier layer | 2,265.18 kB | 840.09 kB |
| Gale Run | 24.40 kB | 8.04 kB |
| Storm Crown | 4.51 kB | 2.05 kB |
| Warboard | 18.22 kB | 5.99 kB |
| Shared mode rules | 1.57 kB | 0.75 kB |

The title's initial JavaScript gzip fell from 1,202.19 kB to 65.79 kB (94.5%). Total JavaScript is 3,562.55 kB minified / 1,210.56 kB gzip, an 8.37 kB gzip increase for the new simulation, duel, and route features. The title does not request Rapier or any mode, and Warboard has no Rapier dependency.

## Visual and audio provenance

All geometry, gradients, brush textures, particles, trails, and sound effects are produced in code. The palette and calligraphic coastal-fantasy composition are original; the repository contains no copied game assets, characters, maps, music, or interface artwork.

## Manual smoke test

1. Run `npm run dev:all`; verify the server logs port `2567` and Vite logs port `5173`.
2. Open two browser windows at <http://localhost:5173>, choose different names/colors, keep room `windfall`, choose **Host local** in one and **Join room** in the other.
3. Confirm each window renders the other rider. Hold W/A/D, jump with Space, grab with Q, and verify the remote rider moves smoothly. Press F3 to inspect room, ping, state, and acknowledged input.
4. Leave one window. Confirm the remaining room gains a named bot; rejoin and confirm the bot yields its slot to the second human.
5. Outside the sanctuary, collect the Coral Scatter and Gale Orb by riding over their markers. Verify 1–3/wheel selection, firing, reload, damage, elimination, and the three-second respawn. Firing inside the sanctuary should be rejected without disconnecting.
6. Use Escape → Activity journal to start Gale Run and Storm Crown. Verify countdown → active → results, then rematch/return. Results and scores come from snapshots, not the overlay.
7. Start Warboard in solo play, dismiss the tutorial, select a Sun piece, choose a marked square, and trigger a capture duel. Verify both fighters and authoritative projectiles render, the bot moves, the duel resolves, Crown loss ends the match, and rematch resets all ten pieces.
8. Follow the Farwake current, use the Coral Court shortcut, and ride the Moonspine launch/rail line. Verify route markers scale across High/Medium/Low graphics.
9. Toggle Low graphics, Reduced motion, Camera shake, volume, and pause/return. Leave the room and confirm the title screen returns without a blocking console error.

The delivered browser smoke used two simultaneous clients, sustained synchronized traversal, exercised movement/wind/respawn transitions, completed authoritative activity rounds, completed Warboard captures against a human and a bot, observed Crown victory/rematch/exit cleanup, and rode all three new routes. Settled headed-browser samples were about 100 FPS High, 99 Medium, and 109 Low + Reduced motion; High remained within the 100–108 FPS baseline range. Repeated quality switching produced no WebGL errors.

## Limitations

- Networking is for a local/self-hosted Node server with typed room IDs. There is no global discovery, relay/NAT traversal, persistence, account system, or host migration.
- The adverse-network results come from a deterministic harness, not a public-internet WAN soak. Corrections remain bounded in the tested 75–250 ms range but the largest loss/jitter bursts can still be visible.
- Rapier is used for environmental collision and ambient props, while player/board movement uses the shared deterministic solver. Authoritative terrain is intentionally simplified to canonical surfaces, wind zones, ramps, and rails rather than the complete rendered mesh.
- No gamepad/mobile controls, WAN soak test, or eight-physical-browser load test is included. The server cap and eight-player lifecycle are covered by deterministic tests; the required live target was two browsers.
- The lazy GameRuntime and Rapier chunks still exceed Vite's 500 kB advisory threshold. The threshold was not raised; both are deferred behind the 65.79 kB title entry and enforced by explicit 250 kB initial / 1.30 MB total gzip budgets.
- Synthesized audio requires a browser gesture to unlock and safely falls back to silent play when Web Audio is unavailable.
