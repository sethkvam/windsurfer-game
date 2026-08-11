# Windfall implementation plan

## Architecture

- The browser owns input, local prediction, rendering, audio, and interface state.
- The Node WebSocket room owns identity, health, inventory, pickups, projectiles, scores, match results, Warboard turns, eliminations, and respawns.
- `shared/src/contracts.ts` is the only wire contract. Every client message is parsed before use.
- Pure movement, combat, scoring, and Warboard rules are kept separate from React and sockets so Vitest can exercise them directly.
- A single authored procedural island hosts the open world and three compact activity entrances.

## Integration gates

1. **Core gate:** enjoyable local board motion, island/HUD, two synchronized riders, authoritative combat, tests/typecheck/build, and a two-client smoke test.
2. **Modes gate:** Gale Run, Storm Crown, and Warboard each start, resolve authoritatively, show results, rematch, and return safely; solo bots complete the loop.
3. **Release gate:** settings/accessibility/audio polish, performance review, complete automated validation, two-client smoke, README, and honest limitations.

Scope is reduced from secondary environmental variety before compromising board feel, multiplayer stability, or a complete Warboard match.
