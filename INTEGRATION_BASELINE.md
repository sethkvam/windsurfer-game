# Movement, Warboard, and loading integration baseline

Recorded on 2026-08-08 from clean `main` at `0ee4eea` before delegated implementation.

## Baseline

- Git: clean worktree, no additional worktrees, no repository-local agent instructions.
- Install: `npm install` completed with the lockfile unchanged.
- Tests: 14 files and 63 tests passed in 1.55 seconds.
- Typecheck: passed.
- Production build: one JavaScript chunk, 3,541.44 kB minified / 1,202.19 kB gzip; CSS 27.09 kB / 6.90 kB gzip.
- Runtime rates: client prediction 60 Hz, client input transmission 30 Hz, authoritative server tick 30 Hz, snapshots 20 Hz.
- Prediction baseline, two headed clients moving for four seconds: mean error 2.71/2.85 units, p95 7.45/8.01, maximum 7.89/8.15.
- Live two-client smoke: both riders joined and rendered one another, local ping was 0–6 ms, and both browser consoles had no errors. The only warning was a third-party initialization deprecation.
- Representative high-quality idle runtime: about 100–108 FPS and approximately 265 WebGL draw calls per frame in the instrumented headed-browser session.
- Existing route lengths: Sun-Ink Loop 241.97 units, Violet Needle Run 293.14, Coral Calligraphy 283.10; each is about 8–10 seconds at 30 units/second, well below the requested scenic-circuit duration.
- Warboard exposes pieces, turn, duel piece IDs, health, timing, and winner. Fighter transforms, aim, weapon state, projectiles, knockback, input acknowledgement, and resolved-duel state are absent.
- `npm run dev:all` currently fails in this environment because Node watch mode exhausts file descriptors (`EMFILE`); separate non-watch server and Vite processes are playable.

## Contracts and module boundaries

- `shared/src/simulation/types.ts` owns the browser-independent fixed-step input/output contract and 60/30/20 Hz invariants.
- Shared movement output includes transform/velocity, movement mode, board state, wind response, jump/landing state, flow, trick events, and explicit transitions.
- The shared simulator may import only shared pure TypeScript modules. Client and server adapters own environment sampling and state projection; React, Three.js, Rapier, DOM, and Node socket APIs stay outside it.
- `WarboardState.duelSnapshot` is the authoritative arena payload: participant identity/piece/team, transform/velocity, aim, health, weapon state, input acknowledgement, projectiles, timing, and result.
- Warboard duel inputs are sequenced, fixed-duration, and validated. Only the server creates damage, eliminations, final transforms, square ownership, and match outcomes.
- `client/src/world/WorldPhysics.tsx` is the open-world Rapier boundary. Each `client/src/modes/<mode>/index.ts` remains an independent lazy chunk boundary. `App.tsx` owns central loading/error fallbacks and state-preserving transitions.

## Execution plan and gates

1. Movement: implement the pure shared solver, adapt both runtimes, replay unacknowledged client inputs, validate deterministic traces and 75/150/250 ms adverse networks, then run a two-client transition/respawn smoke.
2. Warboard: populate the authoritative duel snapshot, render/interpolate both fighters and projectiles, retain result feedback, validate human/bot/disconnect/rematch/Crown paths, and verify mode cleanup.
3. Loading and traversal: split the title shell, open-world physics, and three modes; add two scalable traversal segments; integrate resilient fallbacks centrally; compare build and runtime budgets.
4. Final: run install/test/typecheck/build/dev, complete the requested browser matrix, update README, and report exact deltas and remaining limitations.

Gate 1 requires deterministic movement parity and bounded latency correction. Gate 2 requires identical authoritative duel outcomes on both clients without leaked state. Gate 3 requires lazy chunk evidence, a materially smaller initial payload, reachable routes, and no representative performance regression.
