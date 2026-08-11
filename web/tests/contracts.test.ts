import { describe, expect, it } from 'vitest';
import { parseClientMessage } from '../shared/src';

describe('network contracts', () => {
  it('accepts bounded player input', () => {
    expect(parseClientMessage({ type: 'input', input: { sequence: 1, dt: 1 / 60, moveX: 0, moveY: 1, aimYaw: 0, aimPitch: 0, jump: false, boost: false, carve: false, grab: false, interact: false } })?.type).toBe('input');
  });

  it('rejects impossible and untrusted input', () => {
    expect(parseClientMessage({ type: 'input', input: { sequence: 1, dt: 99, moveX: 12 } })).toBeNull();
    expect(parseClientMessage({ type: 'damage', amount: 9999 })).toBeNull();
  });
});
