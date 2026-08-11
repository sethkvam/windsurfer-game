import { describe, expect, it } from 'vitest';
import type { PlayerState, Vec3 } from '../../../../shared/src';
import { GaleRunController } from './galeRun';
import { stormZoneAt } from './rules';
import { StormCrownController } from './stormCrown';

function rider(id: string, position: Vec3): PlayerState {
  return {
    identity: { id, name: id, color: 'coral', isBot: false },
    transform: {
      position: { ...position },
      rotation: { x: 0, y: 0, z: 0, w: 1 },
      velocity: { x: 0, y: 0, z: 0 },
      angularVelocity: { x: 0, y: 0, z: 0 },
    },
    movementMode: 'mounted',
    board: { sailAngle: 0, speed: 0, grounded: true, grinding: false, grindRailId: null, boostRemaining: 0, wipeoutRemaining: 0 },
    health: { current: 100, max: 100, eliminated: false, respawnAt: null },
    inventory: {
      selected: 'zephyr-rifle',
      weapons: {
        'zephyr-rifle': { id: 'zephyr-rifle', ammo: 8, reserve: 0, reloadEndsAt: null },
        'coral-scatter': { id: 'coral-scatter', ammo: 0, reserve: 0, reloadEndsAt: null },
        'gale-orb': { id: 'gale-orb', ammo: 0, reserve: 0, reloadEndsAt: null },
      },
      tailwindUntil: null,
    },
    combo: { score: 0, multiplier: 1, flow: 0, active: false, lastTrickAt: 0 },
    score: 0,
    lastProcessedInput: -1,
  };
}

const shortRoute = [
  { id: 'first', label: 'First', position: { x: 0, y: 0, z: 0 }, radius: 3 },
  { id: 'finish', label: 'Finish', position: { x: 20, y: 0, z: 0 }, radius: 3 },
] as const;

describe('authoritative Gale Run', () => {
  it('enforces checkpoint order, records a missed-gate penalty, and owns finish score', () => {
    const controller = new GaleRunController({
      route: shortRoute,
      countdownMs: 0,
      maximumDurationMs: 10_000,
      missedCheckpointPenaltyMs: 1_000,
    });
    const player = rider('mira', { x: 20, y: 0, z: 0 });
    controller.start([player], 0);
    controller.step([player], 0);
    expect(controller.getProgress('mira')).toMatchObject({ nextCheckpoint: 0, penaltyMs: 1_000, finishMs: null });

    player.transform.position = { x: 10, y: 0, z: 10 };
    controller.step([player], 100);
    player.transform.position = { x: 0, y: 0, z: 0 };
    controller.step([player], 200);
    expect(controller.getProgress('mira')?.nextCheckpoint).toBe(1);
    player.transform.position = { x: 20, y: 0, z: 0 };
    const finish = controller.step([player], 300);

    expect(finish.match.phase).toBe('results');
    expect(finish.match.scores.mira).toBe(1_300);
    expect(finish.match.winnerId).toBe('mira');
    expect(controller.getLeaderboard()).toEqual([{ playerId: 'mira', score: 1_300, rank: 1 }]);
  });

  it('starts all riders together and preserves session best through a clean rematch', () => {
    const controller = new GaleRunController({ route: shortRoute, countdownMs: 100, maximumDurationMs: 1_000 });
    const mira = rider('mira', { x: 0, y: 0, z: 0 });
    const ivo = rider('ivo', { x: 0, y: 0, z: 0 });
    const start = controller.start([mira, ivo], 1_000);
    expect(start.match.startedAt).toBe(1_100);
    expect(start.match.scores).toEqual({ mira: 0, ivo: 0 });
    controller.step([mira, ivo], 1_100);
    mira.transform.position = { x: 20, y: 0, z: 0 };
    ivo.transform.position = { x: 20, y: 0, z: 0 };
    controller.step([mira, ivo], 1_300);
    expect(controller.getMatch().winnerId).toBeNull();

    const rematch = controller.rematch([mira, ivo], 2_000);
    expect(rematch.match.phase).toBe('countdown');
    expect(rematch.match.scores).toEqual({ mira: 0, ivo: 0 });
  });
});

describe('authoritative Storm Crown', () => {
  it('scores only server-observed hill occupancy and declares the winner', () => {
    const controller = new StormCrownController({ countdownMs: 0, durationMs: 1_000, pointsPerSecond: 10, zoneRadius: 10 });
    const center = stormZoneAt(0, 0);
    const mira = rider('mira', center);
    const ivo = rider('ivo', { x: center.x + 40, y: center.y, z: center.z });
    controller.start([mira, ivo], 0);
    for (const now of [250, 500, 750, 1_000]) {
      mira.transform.position = stormZoneAt(0, now);
      controller.step([mira, ivo], now);
    }
    const result = controller.getMatch();
    expect(result.scores.mira).toBe(10);
    expect(result.scores.ivo).toBe(0);
    expect(result.phase).toBe('results');
    expect(result.winnerId).toBe('mira');
  });

  it('reports ties without inventing a winner and resets cleanly on rematch', () => {
    const controller = new StormCrownController({ countdownMs: 0, durationMs: 500, zoneRadius: 20 });
    const center = stormZoneAt(0, 0);
    const mira = rider('mira', center);
    const ivo = rider('ivo', center);
    controller.start([mira, ivo], 0);
    for (const now of [250, 500]) {
      const currentCenter = stormZoneAt(0, now);
      mira.transform.position = currentCenter;
      ivo.transform.position = currentCenter;
      controller.step([mira, ivo], now);
    }
    expect(controller.getMatch().winnerId).toBeNull();
    const rematch = controller.rematch([mira, ivo], 1_000);
    expect(rematch.match).toMatchObject({ phase: 'countdown', winnerId: null, scores: { mira: 0, ivo: 0 } });
  });

  it('emits server-owned knockback when a gust crosses its impact time', () => {
    const controller = new StormCrownController({ countdownMs: 0, durationMs: 8_000 });
    const player = rider('mira', stormZoneAt(0, 0));
    controller.start([player], 0);
    controller.step([player], 4_900);
    const impact = controller.step([player], 5_050);
    expect(impact.knockbacks).toHaveLength(1);
    expect(impact.knockbacks[0]).toMatchObject({ playerId: 'mira', source: 'storm-gust' });
  });
});
