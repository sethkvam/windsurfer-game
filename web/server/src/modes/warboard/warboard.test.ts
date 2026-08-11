import { describe, expect, it } from 'vitest';
import type { WarboardPiece, WarboardPieceKind, WarboardState, WarboardTeam } from '../../../../shared/src/index';
import { DUEL_PROFILES, WARBOARD_TUNING, WarboardController } from './controller';
import { legalMovesForPiece, validateMove } from './rules';

const piece = (id: string, team: WarboardTeam, kind: WarboardPieceKind, x: number, y: number): WarboardPiece => ({
  id,
  team,
  kind,
  square: { x, y },
  alive: true,
});

function scenario(pieces: WarboardPiece[], turn: WarboardTeam = 'sun', now = 0): WarboardState {
  return {
    pieces,
    turn,
    turnEndsAt: now + WARBOARD_TUNING.turnDurationMs,
    duel: null,
    duelSnapshot: null,
    lastDuelResult: null,
    winner: null,
  };
}

function destinations(pieceToMove: WarboardPiece, pieces = [pieceToMove]): string[] {
  return legalMovesForPiece(pieceToMove, pieces).map(({ x, y }) => `${x},${y}`).sort();
}

describe('Warboard movement rules', () => {
  it('gives the Crown one square in every direction', () => {
    const crown = piece('sun-crown', 'sun', 'crown', 2, 2);
    expect(destinations(crown)).toEqual(['1,1', '1,2', '1,3', '2,1', '2,3', '3,1', '3,2', '3,3']);
  });

  it('gives the Rider one or two unobstructed orthogonal squares', () => {
    const rider = piece('sun-rider', 'sun', 'rider', 2, 2);
    expect(destinations(rider)).toEqual(['0,2', '1,2', '2,0', '2,1', '2,3', '2,4', '3,2', '4,2']);
    const blocker = piece('sun-blocker', 'sun', 'reef', 3, 2);
    expect(destinations(rider, [rider, blocker])).not.toContain('4,2');
    expect(destinations(rider, [rider, blocker])).not.toContain('3,2');
  });

  it('gives the Gust one or two unobstructed diagonal squares', () => {
    const gust = piece('sun-gust', 'sun', 'gust', 2, 2);
    expect(destinations(gust)).toEqual(['0,0', '0,4', '1,1', '1,3', '3,1', '3,3', '4,0', '4,4']);
    const enemy = piece('storm-blocker', 'storm', 'reef', 3, 3);
    expect(destinations(gust, [gust, enemy])).toContain('3,3');
    expect(destinations(gust, [gust, enemy])).not.toContain('4,4');
  });

  it('gives the Reef exactly one orthogonal square', () => {
    const reef = piece('sun-reef', 'sun', 'reef', 2, 2);
    expect(destinations(reef)).toEqual(['1,2', '2,1', '2,3', '3,2']);
    expect(DUEL_PROFILES.reef.health).toBeGreaterThan(DUEL_PROFILES.crown.health);
  });

  it('rejects illegal and stale-team moves without changing the board', () => {
    const state = scenario([
      piece('sun-reef', 'sun', 'reef', 0, 4),
      piece('sun-crown', 'sun', 'crown', 2, 4),
      piece('storm-crown', 'storm', 'crown', 2, 0),
    ]);
    expect(validateMove(state, 'sun', { pieceId: 'sun-reef', to: { x: 1, y: 3 } }).code).toBe('illegal-move');
    expect(validateMove(state, 'storm', { pieceId: 'storm-crown', to: { x: 2, y: 1 } }).code).toBe('not-your-turn');
  });
});

describe('Warboard authoritative controller', () => {
  it('publishes the complete authoritative duel snapshot to every observer', () => {
    const controller = controllerAtContestedSquare();
    controller.handleMove('sun-player', { pieceId: 'sun-rider', to: { x: 2, y: 2 } }, 100);

    const firstObserver = controller.getState();
    const secondObserver = controller.getState();
    expect(firstObserver.duelSnapshot).toEqual(secondObserver.duelSnapshot);
    expect(firstObserver.duelSnapshot).toMatchObject({
      phase: 'active',
      startedAt: 100,
      participants: {
        sun: {
          identity: { id: 'sun-player', isBot: false },
          pieceId: 'sun-rider',
          team: 'sun',
          pieceKind: 'rider',
          transform: { position: { x: -4.5, y: 0.9, z: 0 }, velocity: { x: 0, y: 0, z: 0 } },
          health: { current: 90, max: 90, eliminated: false },
          weapon: { id: 'coral-scatter' },
          lastProcessedInput: -1,
        },
        storm: {
          identity: { id: 'storm-player', isBot: false },
          pieceId: 'storm-reef',
          team: 'storm',
          pieceKind: 'reef',
        },
      },
      projectiles: [],
      result: null,
    });
  });

  it('accepts each sequenced duel intent once and rejects duplicates and reordering', () => {
    const controller = controllerAtContestedSquare();
    controller.handleMove('sun-player', { pieceId: 'sun-rider', to: { x: 2, y: 2 } }, 100);
    const accepted = controller.handleDuelInput('sun-player', duelInput(7, { moveX: 1 }), 110);
    expect(accepted.error).toBeUndefined();
    expect(accepted.state.duelSnapshot?.participants.sun.lastProcessedInput).toBe(7);
    controller.tick(210);
    const positionAfterAcceptedInput = controller.getState().duelSnapshot?.participants.sun.transform.position.x;

    expect(controller.handleDuelInput('sun-player', duelInput(7, { moveX: -1 }), 220).error?.code).toBe('stale-duel-input');
    expect(controller.handleDuelInput('sun-player', duelInput(6, { moveX: -1 }), 230).error?.code).toBe('stale-duel-input');
    expect(controller.getState().duelSnapshot?.participants.sun.lastProcessedInput).toBe(7);
    expect(controller.getState().duelSnapshot?.participants.sun.transform.position.x).toBe(positionAfterAcceptedInput);
  });

  it('simulates projectiles, hits, and knockback on the server from intent only', () => {
    const controller = controllerAtContestedSquare();
    controller.handleMove('sun-player', { pieceId: 'sun-rider', to: { x: 2, y: 2 } }, 100);
    controller.handleDuelInput('sun-player', duelInput(0, { fire: true, aimYaw: Math.PI / 2 }), 110);
    const fired = controller.tick(200);
    expect(fired.state.duelSnapshot?.projectiles).toHaveLength(1);
    expect(fired.state.duelSnapshot?.participants.storm.health.current).toBe(145);

    let update = fired;
    for (let now = 300; now <= 800; now += 100) {
      update = controller.tick(now);
      if ((update.state.duelSnapshot?.participants.storm.health.current ?? 145) < 145) break;
    }
    expect(update.state.duelSnapshot?.participants.storm.health.current).toBe(111);
    expect(update.state.duelSnapshot?.participants.storm.lastHitAt).not.toBeNull();
    expect(update.state.duelSnapshot?.participants.storm.transform.velocity.x).toBeGreaterThan(0);
  });

  it('completes a human-versus-human controller trace with server-owned elimination', () => {
    const controller = controllerAtContestedSquare();
    controller.handleMove('sun-player', { pieceId: 'sun-rider', to: { x: 2, y: 2 } }, 100);
    let update = controller.tick(100);
    for (let sequence = 0, now = 150; sequence < 160 && update.state.duel; sequence += 1, now += 50) {
      controller.handleDuelInput('sun-player', duelInput(sequence, { fire: true, aimYaw: Math.PI / 2 }), now);
      controller.handleDuelInput('storm-player', duelInput(sequence, { fire: true, aimYaw: -Math.PI / 2 }), now);
      update = controller.tick(now);
    }
    expect(update.events).toContainEqual(expect.objectContaining({ type: 'duel-result' }));
    expect(update.state.duel).toBeNull();
    expect(update.state.duelSnapshot).toMatchObject({ phase: 'resolved', result: { winnerPieceId: expect.any(String), loserPieceId: expect.any(String) } });
    expect(update.state.pieces.filter((candidate) => !candidate.alive)).toHaveLength(1);
  });

  it('resolves an idle duel at the authoritative timeout using server health', () => {
    const controller = controllerAtContestedSquare();
    controller.handleMove('sun-player', { pieceId: 'sun-rider', to: { x: 2, y: 2 } }, 100);
    const timedOut = controller.tick(100 + WARBOARD_TUNING.duelDurationMs);
    expect(timedOut.events).toContainEqual(expect.objectContaining({
      type: 'duel-result',
      result: expect.objectContaining({ winnerPieceId: 'storm-reef', loserPieceId: 'sun-rider' }),
    }));
    expect(timedOut.state.duelSnapshot).toMatchObject({ phase: 'resolved', result: { winnerPieceId: 'storm-reef' } });
  });

  it('starts an occupied-square duel and gives the winner control of the square', () => {
    const initialState = scenario([
      piece('sun-crown', 'sun', 'crown', 0, 4),
      piece('sun-gust', 'sun', 'gust', 1, 1),
      piece('storm-crown', 'storm', 'crown', 4, 0),
      piece('storm-reef', 'storm', 'reef', 2, 2),
    ]);
    const controller = new WarboardController({
      sun: { playerId: 'sun-player', isBot: false },
      storm: { playerId: 'storm-player', isBot: false },
      initialState,
      now: 0,
    });
    const started = controller.handleMove('sun-player', { pieceId: 'sun-gust', to: { x: 2, y: 2 } }, 100);
    expect(started.state.duel).toMatchObject({ attackerPieceId: 'sun-gust', defenderPieceId: 'storm-reef' });
    const resolved = controller.resolveActiveDuel('sun-gust', 500);
    expect(resolved.events[0]).toMatchObject({ type: 'duel-result', result: { winnerPieceId: 'sun-gust', loserPieceId: 'storm-reef' } });
    expect(resolved.state.pieces.find((candidate) => candidate.id === 'sun-gust')?.square).toEqual({ x: 2, y: 2 });
    expect(resolved.state.pieces.find((candidate) => candidate.id === 'storm-reef')?.alive).toBe(false);
    expect(resolved.state.turn).toBe('storm');
  });

  it('ends the match when a Crown loses its duel', () => {
    const initialState = scenario([
      piece('sun-crown', 'sun', 'crown', 0, 4),
      piece('sun-rider', 'sun', 'rider', 2, 1),
      piece('storm-crown', 'storm', 'crown', 2, 0),
    ]);
    const controller = new WarboardController({ sun: { playerId: 'sun-player', isBot: false }, initialState, now: 0 });
    controller.handleMove('sun-player', { pieceId: 'sun-rider', to: { x: 2, y: 0 } }, 100);
    const victory = controller.resolveActiveDuel('sun-rider', 200);
    expect(victory.state.winner).toBe('sun');
    expect(victory.events[0]).toMatchObject({ type: 'duel-result', result: { crownEliminated: true } });
    expect(controller.handleMove('sun-player', { pieceId: 'sun-rider', to: { x: 3, y: 0 } }, 300).error?.code).toBe('match-complete');
  });

  it('rejects stale, wrong-player, and mid-duel moves', () => {
    const controller = new WarboardController({
      sun: { playerId: 'sun-player', isBot: false },
      storm: { playerId: 'storm-player', isBot: false },
      now: 0,
    });
    expect(controller.handleMove('spectator', { pieceId: 'sun-gust-west', to: { x: 2, y: 2 } }, 10).error?.code).toBe('not-a-player');
    expect(controller.handleMove('storm-player', { pieceId: 'storm-gust-west', to: { x: 2, y: 2 } }, 10).error?.code).toBe('not-your-turn');
    expect(controller.handleMove('sun-player', { pieceId: 'sun-gust-west', to: { x: 2, y: 2 } }, 20).error).toBeUndefined();
    expect(controller.handleMove('sun-player', { pieceId: 'sun-reef', to: { x: 0, y: 3 } }, 30).error?.code).toBe('not-your-turn');
  });

  it('rejects a move arriving after the authoritative turn deadline', () => {
    const controller = new WarboardController({ sun: { playerId: 'sun-player', isBot: false }, now: 0 });
    const expired = controller.handleMove(
      'sun-player',
      { pieceId: 'sun-gust-west', to: { x: 2, y: 2 } },
      WARBOARD_TUNING.turnDurationMs,
    );
    expect(expired.error?.code).toBe('turn-expired');
    expect(expired.state.pieces.find((candidate) => candidate.id === 'sun-gust-west')?.square).toEqual({ x: 1, y: 3 });
  });

  it('advances an expired human turn and executes a server bot turn', () => {
    const controller = new WarboardController({
      sun: { playerId: 'sun-player', isBot: false },
      initialState: scenario([
        piece('sun-reef', 'sun', 'reef', 0, 4),
        piece('sun-crown', 'sun', 'crown', 2, 4),
        piece('storm-crown', 'storm', 'crown', 2, 0),
        piece('storm-reef', 'storm', 'reef', 4, 0),
      ]),
      now: 0,
    });
    const expired = controller.tick(WARBOARD_TUNING.turnDurationMs);
    expect(expired.changed).toBe(true);
    expect(expired.state.turn).toBe('storm');
    const bot = controller.tick(WARBOARD_TUNING.turnDurationMs + WARBOARD_TUNING.botThinkMs);
    expect(bot.changed).toBe(true);
    expect(bot.state.turn === 'sun' || bot.state.duel !== null).toBe(true);
  });

  it('resolves a real-time bot duel from server-owned aim, fire, and health', () => {
    const initialState = scenario([
      piece('sun-crown', 'sun', 'crown', 0, 4),
      piece('sun-rider', 'sun', 'rider', 2, 1),
      piece('storm-crown', 'storm', 'crown', 2, 0),
    ]);
    const controller = new WarboardController({
      sun: { playerId: 'sun-bot', isBot: true },
      storm: { playerId: 'storm-bot', isBot: true },
      initialState,
      now: 0,
      botThinkMs: 1,
    });
    expect(controller.tick(1).state.duel).not.toBeNull();
    let result = controller.tick(1);
    for (let now = 101; now <= 15_101 && result.state.winner === null; now += 100) {
      result = controller.tick(now);
      if (result.events.some((event) => event.type === 'duel-result')) break;
    }
    expect(result.events.some((event) => event.type === 'duel-result')).toBe(true);
    expect(result.state.duel).toBeNull();
    expect(result.state.pieces.filter((candidate) => !candidate.alive)).toHaveLength(1);
  });

  it('can complete an entire deterministic bot-versus-bot match path', () => {
    const controller = new WarboardController({
      sun: { playerId: 'sun-bot', isBot: true },
      storm: { playerId: 'storm-bot', isBot: true },
      now: 0,
      botThinkMs: 1,
      turnDurationMs: 2_000,
      duelDurationMs: 4_000,
    });
    let update = controller.tick(0);
    for (let now = 100; now <= 180_000 && update.state.winner === null; now += 100) update = controller.tick(now);
    expect(update.state.winner).toMatch(/sun|storm/);
    const losingCrown = update.state.pieces.find((candidate) => candidate.kind === 'crown' && candidate.team !== update.state.winner);
    expect(losingCrown?.alive).toBe(false);
  });

  it('resets a completed match on a participant rematch request', () => {
    const completed = scenario([
      piece('sun-crown', 'sun', 'crown', 2, 4),
      { ...piece('storm-crown', 'storm', 'crown', 2, 0), alive: false },
    ]);
    completed.winner = 'sun';
    const controller = new WarboardController({ sun: { playerId: 'sun-player', isBot: false }, initialState: completed, now: 0 });
    const rematch = controller.rematch('sun-player', 10_000);
    expect(rematch.state.winner).toBeNull();
    expect(rematch.state.pieces.filter((candidate) => candidate.alive)).toHaveLength(10);
    expect(rematch.state.turn).toBe('sun');
    expect(rematch.state.duelSnapshot).toBeNull();
    expect(rematch.state.lastDuelResult).toBeNull();
  });

  it('replaces a disconnected human seat with a server bot', () => {
    const controller = new WarboardController({
      sun: { playerId: 'sun-player', isBot: false },
      storm: { playerId: 'storm-player', isBot: false },
      now: 0,
    });
    expect(controller.replaceDisconnectedPlayer('storm-player')).toBe('storm');
    expect(controller.getParticipants()).toContainEqual({ playerId: 'warboard-bot-storm', team: 'storm', isBot: true });
    expect(controller.teamForPlayer('storm-player')).toBeNull();
  });

  it('hands an active disconnected fighter to a bot and expires resolved feedback safely', () => {
    const controller = controllerAtContestedSquare();
    controller.handleMove('sun-player', { pieceId: 'sun-rider', to: { x: 2, y: 2 } }, 100);
    expect(controller.replaceDisconnectedPlayer('storm-player')).toBe('storm');
    expect(controller.getState().duelSnapshot?.participants.storm.identity).toMatchObject({ id: 'warboard-bot-storm', isBot: true });
    controller.tick(200);
    expect(controller.getState().duelSnapshot?.participants.storm.weapon.firing).toBe(true);

    const resolved = controller.resolveActiveDuel('sun-rider', 300);
    expect(resolved.state.lastDuelResult?.winnerPieceId).toBe('sun-rider');
    expect(controller.tick(300 + WARBOARD_TUNING.resolvedFeedbackMs).state).toMatchObject({ duelSnapshot: null, lastDuelResult: null });
  });
});

function controllerAtContestedSquare(): WarboardController {
  return new WarboardController({
    sun: { playerId: 'sun-player', isBot: false },
    storm: { playerId: 'storm-player', isBot: false },
    initialState: scenario([
      piece('sun-crown', 'sun', 'crown', 0, 4),
      piece('sun-rider', 'sun', 'rider', 2, 1),
      piece('storm-crown', 'storm', 'crown', 4, 0),
      piece('storm-reef', 'storm', 'reef', 2, 2),
    ]),
    now: 0,
  });
}

function duelInput(sequence: number, overrides: Partial<{ moveX: number; moveY: number; fire: boolean; aimYaw: number }> = {}) {
  return {
    type: 'warboard-duel-input' as const,
    sequence,
    dt: 0.05,
    moveX: 0,
    moveY: 0,
    fire: false,
    aimYaw: 0,
    ...overrides,
  };
}
