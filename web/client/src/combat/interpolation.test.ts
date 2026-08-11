import { describe, expect, it } from 'vitest';
import { AuthoritativeRoom } from '../../../server/src/game/room';
import { SnapshotInterpolator } from './interpolation';

describe('SnapshotInterpolator', () => {
  it('interpolates remote riders while preserving the latest local authoritative state', () => {
    const room = new AuthoritativeRoom({ roomId: 'test', now: 1_000, idFactory: () => 'projectile' });
    room.joinPlayer({ id: 'local', name: 'Local', color: 'coral' });
    room.joinPlayer({ id: 'remote', name: 'Remote', color: 'ocean' });
    room.relocatePlayer('local', { x: 0, y: 1, z: 0 });
    room.relocatePlayer('remote', { x: 0, y: 1, z: 0 });
    const first = room.getSnapshot(1_000);
    room.relocatePlayer('local', { x: 10, y: 1, z: 0 });
    room.relocatePlayer('remote', { x: 20, y: 1, z: 0 });
    const second = room.getSnapshot(1_100);

    const interpolator = new SnapshotInterpolator({ delayMs: 100 });
    interpolator.push(first);
    interpolator.push(second);
    const sample = interpolator.sample(1_150, 'local');

    expect(sample?.players.remote.transform.position.x).toBeCloseTo(10);
    expect(sample?.players.local.transform.position.x).toBe(10);
  });

  it('ignores snapshots arriving out of order', () => {
    const room = new AuthoritativeRoom({ roomId: 'test', now: 1_000, idFactory: () => 'projectile' });
    room.joinPlayer({ id: 'remote', name: 'Remote', color: 'ocean' });
    const early = room.getSnapshot(1_000);
    room.relocatePlayer('remote', { x: 12, y: 1, z: 0 });
    const latest = room.getSnapshot(1_100);
    const interpolator = new SnapshotInterpolator({ delayMs: 0 });
    interpolator.push(latest);
    interpolator.push(early);
    expect(interpolator.sample(1_100)?.players.remote.transform.position.x).toBe(12);
  });
});
