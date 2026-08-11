import { describe, expect, it } from 'vitest';
import { AuthoritativeRoom } from '../server/src/game/room';
import { GALE_RUN_ROUTE, STORM_CROWN_RULES, stormZoneAt } from '../server/src/modes/activities';

function roomWithRider(roomId: string) {
  let nextId = 0;
  const room = new AuthoritativeRoom({ roomId, now: 0, idFactory: () => `${roomId}-${nextId++}` });
  const player = room.joinPlayer({ id: 'human', name: 'Mira', color: 'coral' });
  if (!player) throw new Error('expected rider');
  return room;
}

describe('integrated authoritative modes', () => {
  it('runs Gale Run from countdown through a server-observed finish', () => {
    const room = roomWithRider('gale');
    const start = room.handleMessage('human', { type: 'join-mode', mode: 'gale-run' }, 0);
    expect(start.error).toBeUndefined();
    expect(room.getSnapshot(0).match).toMatchObject({ mode: 'gale-run', phase: 'countdown' });

    let now = 3_000;
    room.step(now);
    for (const checkpoint of GALE_RUN_ROUTE) {
      now += 100;
      room.relocatePlayer('human', { ...checkpoint.position, y: 1 });
      room.step(now);
    }
    expect(room.getSnapshot(now).match).toMatchObject({ mode: 'gale-run', phase: 'results', winnerId: 'human' });
  });

  it('scores Storm Crown occupancy and produces a server-owned winner', () => {
    const room = roomWithRider('storm');
    room.handleMessage('human', { type: 'join-mode', mode: 'storm-crown' }, 0);
    const activeAt = STORM_CROWN_RULES.countdownMs;
    room.step(activeAt);
    const center = stormZoneAt(activeAt, activeAt + 250);
    room.relocatePlayer('human', center);
    room.step(activeAt + 250);
    room.step(activeAt + STORM_CROWN_RULES.durationMs);
    expect(room.getSnapshot(activeAt + STORM_CROWN_RULES.durationMs).match).toMatchObject({ mode: 'storm-crown', phase: 'results', winnerId: 'human' });
  });

  it('completes Warboard against its tactical bot and clears state on exit', () => {
    const room = roomWithRider('warboard');
    room.handleMessage('human', { type: 'join-mode', mode: 'warboard' }, 0);
    expect(room.getSnapshot(0).warboard).not.toBeNull();

    let now = 0;
    while (!room.getSnapshot(now).warboard?.winner && now <= 240_000) {
      now += 100;
      room.step(now);
    }
    expect(room.getSnapshot(now).warboard?.winner).toMatch(/sun|storm/);
    expect(room.getSnapshot(now).match.phase).toBe('results');

    room.handleMessage('human', { type: 'join-mode', mode: 'open-world' }, now + 1);
    expect(room.getSnapshot(now + 1)).toMatchObject({ match: { mode: 'open-world', phase: 'idle' }, warboard: null });
  });

  it('replicates one authoritative Warboard arena state to two human clients and hands disconnects to a bot', () => {
    const room = roomWithRider('warboard-two-client');
    expect(room.joinPlayer({ id: 'rival', name: 'Kai', color: 'violet' })).not.toBeNull();
    room.handleMessage('human', { type: 'join-mode', mode: 'warboard' }, 0);
    room.handleMessage('human', { type: 'warboard-move', move: { pieceId: 'sun-gust-west', to: { x: 2, y: 2 } } }, 10);
    room.handleMessage('rival', { type: 'warboard-move', move: { pieceId: 'storm-gust-west', to: { x: 2, y: 2 } } }, 20);

    const sunClientSnapshot = room.getSnapshot(20).warboard?.duelSnapshot;
    const stormClientSnapshot = room.getSnapshot(20).warboard?.duelSnapshot;
    expect(sunClientSnapshot).toEqual(stormClientSnapshot);
    expect(sunClientSnapshot).toMatchObject({
      phase: 'active',
      participants: {
        sun: { identity: { id: 'human', isBot: false }, pieceId: 'sun-gust-west' },
        storm: { identity: { id: 'rival', isBot: false }, pieceId: 'storm-gust-west' },
      },
    });

    room.handleMessage('human', { type: 'warboard-duel-input', sequence: 0, dt: 0.05, moveX: 0, moveY: 0, fire: true, aimYaw: -Math.PI / 2 }, 30);
    room.handleMessage('rival', { type: 'warboard-duel-input', sequence: 0, dt: 0.05, moveX: 0, moveY: 0, fire: true, aimYaw: Math.PI / 2 }, 30);
    room.step(100);
    expect(room.getSnapshot(100).warboard?.duelSnapshot?.projectiles).toHaveLength(2);

    room.disconnectPlayer('rival');
    expect(room.getSnapshot(101).warboard?.duelSnapshot?.participants.storm.identity).toMatchObject({ id: 'warboard-bot-storm', isBot: true });
    room.handleMessage('human', { type: 'join-mode', mode: 'open-world' }, 102);
    expect(room.getSnapshot(102).warboard).toBeNull();
  });
});
