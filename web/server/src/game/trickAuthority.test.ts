import { describe, expect, it } from 'vitest';
import type { InputSnapshot, ServerEvent } from '../../../shared/src';
import { AuthoritativeRoom } from './room';

const input = (sequence: number, jump: boolean): InputSnapshot => ({
  sequence,
  dt: 1 / 30,
  moveX: 1,
  moveY: 0,
  aimYaw: 0,
  aimPitch: 0,
  jump,
  boost: false,
  carve: false,
  grab: sequence > 4 && sequence < 14,
  interact: false,
});

describe('server-owned trick scoring', () => {
  it('derives a landing trick from authoritative motion and synchronizes score/flow', () => {
    const room = new AuthoritativeRoom({ roomId: 'tricks', now: 0 });
    room.joinPlayer({ id: 'rider', name: 'Mira', color: 'coral' });
    const events: ServerEvent[] = [];
    let now = 0;
    for (let sequence = 0; sequence < 48; sequence += 1) {
      now += 1_000 / 30;
      room.handleMessage('rider', { type: 'input', input: input(sequence, sequence === 0) }, now);
      events.push(...room.step(now));
    }

    const snapshot = room.getSnapshot(now);
    const player = snapshot.players.rider;
    const trick = events.find((event) => event.type === 'trick');
    expect(trick).toMatchObject({ type: 'trick', event: { playerId: 'rider' } });
    expect(player.score).toBeGreaterThan(0);
    expect(player.combo.flow).toBeGreaterThan(0);
    expect(snapshot.match.scores.rider).toBe(player.score);
  });
});
