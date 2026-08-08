import { describe, expect, it } from 'vitest';
import type { MatchState, PickupState, PlayerState, ServerSnapshot } from '../../../shared/src/index';
import { AuthoritativeRoom } from '../game/room';
import { BotDirector } from './BotDirector';
import { createBotMemory, decideBotAction } from './botBrain';

describe('bot decisions', () => {
  it('pursues needed health before combat', () => {
    const bot = player('bot', true, { x: 70, y: 1, z: 0 });
    bot.health.current = 28;
    const rival = player('human', false, { x: 82, y: 1, z: 0 });
    const pickup: PickupState = { id: 'health', kind: 'health', position: { x: 76, y: 1, z: 2 }, active: true, respawnAt: null };
    const decision = decideBotAction(snapshot([bot, rival], [pickup]), bot.identity.id, createBotMemory(), 5_000);

    expect(decision?.targetKind).toBe('pickup');
    expect(decision?.interactTargetId).toBe('health');
    expect(decision?.fire).not.toBeNull();
  });

  it('aims and fires a valid authoritative request outside sanctuary', () => {
    const bot = player('bot', true, { x: 70, y: 1, z: 0 });
    const rival = player('human', false, { x: 95, y: 1, z: 5 });
    const decision = decideBotAction(snapshot([bot, rival]), bot.identity.id, createBotMemory(), 10_000);

    expect(decision?.targetKind).toBe('opponent');
    expect(decision?.fire).toMatchObject({ sequence: 0, weapon: 'zephyr-rifle', clientTime: 10_000 });
    expect(Math.hypot(decision?.fire?.direction.x ?? 0, decision?.fire?.direction.y ?? 0, decision?.fire?.direction.z ?? 0)).toBeCloseTo(1);
    expect(decision?.nextMemory.fireSequence).toBe(1);
  });

  it('never attempts combat inside the sanctuary', () => {
    const bot = player('bot', true, { x: 0, y: 1, z: 0 });
    const rival = player('human', false, { x: 12, y: 1, z: 0 });
    const decision = decideBotAction(snapshot([bot, rival]), bot.identity.id, createBotMemory(), 10_000);

    expect(decision?.targetKind).toBe('roam');
    expect(decision?.fire).toBeNull();
    expect(Math.hypot(decision?.targetPosition.x ?? 0, decision?.targetPosition.z ?? 0)).toBeGreaterThan(52);
  });

  it('is deterministic for the same snapshot, memory, and time', () => {
    const bot = player('bot', true, { x: -70, y: 1, z: 0 });
    const state = snapshot([bot]);
    const memory = createBotMemory(4);
    expect(decideBotAction(state, 'bot', memory, 24_000)).toEqual(decideBotAction(state, 'bot', memory, 24_000));
  });
});

describe('BotDirector', () => {
  it('adds one deterministic companion to a solo room and drives it through room messages', () => {
    const room = new AuthoritativeRoom({ roomId: 'solo', now: 1_000, idFactory: () => 'projectile' });
    room.joinPlayer({ id: 'human', name: 'Human', color: 'coral' });
    const director = new BotDirector(room, { idFactory: () => 'bot-companion', minimumPopulation: 2, thinkIntervalMs: 33 });

    expect(director.reconcilePopulation(1_000)).toEqual(['bot-companion']);
    expect(room.getSnapshot(1_000).players['bot-companion'].identity.isBot).toBe(true);
    director.update(1_100);
    expect(room.getSnapshot(1_100).players['bot-companion'].lastProcessedInput).toBe(0);
  });
});

function player(id: string, isBot: boolean, position: { x: number; y: number; z: number }): PlayerState {
  return {
    identity: { id, name: id, color: isBot ? 'violet' : 'coral', isBot },
    transform: {
      position,
      rotation: { x: 0, y: 0, z: 0, w: 1 },
      velocity: { x: 0, y: 0, z: 0 },
      angularVelocity: { x: 0, y: 0, z: 0 },
    },
    movementMode: 'mounted',
    board: { sailAngle: 0, speed: 0, grounded: true, grinding: false, grindRailId: null, boostRemaining: 0, wipeoutRemaining: 0 },
    health: { current: 100, max: 100, eliminated: false, respawnAt: null },
    inventory: {
      selected: 'zephyr-rifle',
      tailwindUntil: null,
      weapons: {
        'zephyr-rifle': { id: 'zephyr-rifle', ammo: 8, reserve: 16, reloadEndsAt: null },
        'coral-scatter': { id: 'coral-scatter', ammo: 0, reserve: 0, reloadEndsAt: null },
        'gale-orb': { id: 'gale-orb', ammo: 0, reserve: 0, reloadEndsAt: null },
      },
    },
    combo: { score: 0, multiplier: 1, flow: 0, active: false, lastTrickAt: 0 },
    score: 0,
    lastProcessedInput: -1,
  };
}

function snapshot(players: PlayerState[], pickups: PickupState[] = []): ServerSnapshot {
  const match: MatchState = { mode: 'open-world', phase: 'idle', startedAt: null, endsAt: null, scores: {}, winnerId: null };
  return {
    tick: 1,
    serverTime: 1_000,
    roomId: 'test',
    players: Object.fromEntries(players.map((entry) => [entry.identity.id, entry])),
    projectiles: [],
    pickups,
    wind: { direction: { x: 1, y: 0, z: 0 }, strength: 1, zone: 'test', nextShiftAt: 9_000 },
    match,
    warboard: null,
  };
}

