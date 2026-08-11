import { describe, expect, it } from 'vitest';
import type { WarboardDuelParticipantSnapshot, WarboardTeam } from '../../../../shared/src/index';
import { interpolateDuelPose, predictLocalDuelPose } from './duelView';

function participant(team: WarboardTeam, x: number, z: number, yaw = 0): WarboardDuelParticipantSnapshot {
  return {
    identity: { id: `${team}-player`, name: team, color: team === 'sun' ? 'gold' : 'violet', isBot: false },
    pieceId: `${team}-rider`,
    team,
    pieceKind: 'rider',
    transform: {
      position: { x, y: 0.9, z },
      rotation: { x: 0, y: 0, z: 0, w: 1 },
      velocity: { x: 0, y: 0, z: 0 },
      angularVelocity: { x: 0, y: 0, z: 0 },
    },
    aim: { yaw, pitch: 0 },
    health: { current: 90, max: 90, eliminated: false, respawnAt: null },
    weapon: { id: 'coral-scatter', cooldownEndsAt: 0, firing: false },
    lastProcessedInput: 0,
    lastHitAt: null,
  };
}

describe('Warboard duel visual smoothing', () => {
  it('interpolates remote authoritative poses and takes the short angle path', () => {
    const pose = interpolateDuelPose(participant('sun', -4, 0, 3.1), participant('sun', 4, 2, -3.1), 0.5);
    expect(pose.position).toEqual({ x: 0, y: 0.9, z: 1 });
    expect(Math.abs(pose.aimYaw)).toBeGreaterThan(3);
  });

  it('keeps local visual prediction short and inside the authoritative arena', () => {
    const pose = predictLocalDuelPose(participant('sun', 6.9, 0), { moveX: 1, moveY: 1, aimYaw: Math.PI * 3 });
    expect(pose.position.x).toBeLessThanOrEqual(7);
    expect(pose.position.z).toBeGreaterThan(0);
    expect(pose.aimYaw).toBeCloseTo(-Math.PI);
  });
});
