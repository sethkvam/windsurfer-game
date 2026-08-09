import { describe, expect, it, vi } from 'vitest';
import { KeyboardMouseInput } from './input';

describe('keyboard and mouse input cleanup', () => {
  it('releases movement, carve, and fire when capture stops for pause or unmount', () => {
    const onFireChange = vi.fn();
    const input = new KeyboardMouseInput({ onFireChange });
    input.start(window, document.body);
    window.dispatchEvent(new KeyboardEvent('keydown', { code: 'KeyW' }));
    window.dispatchEvent(new MouseEvent('mousedown', { button: 0 }));
    window.dispatchEvent(new MouseEvent('mousedown', { button: 2 }));
    expect(input.sample(1 / 60)).toMatchObject({ moveY: 1, carve: true });
    expect(onFireChange).toHaveBeenLastCalledWith(true);

    input.stop();
    expect(input.sample(1 / 60)).toMatchObject({ moveY: 0, carve: false });
    expect(onFireChange).toHaveBeenLastCalledWith(false);
  });

  it('peeks current aim and controls without consuming an input sequence', () => {
    const input = new KeyboardMouseInput();
    input.setAim(0.75, -0.2);
    expect(input.peek()).toMatchObject({ sequence: 0, aimYaw: 0.75, aimPitch: -0.2 });
    expect(input.peek()).toMatchObject({ sequence: 0, aimYaw: 0.75, aimPitch: -0.2 });
    expect(input.sample(1 / 60).sequence).toBe(0);
    expect(input.peek().sequence).toBe(1);
    expect(input.sample(1 / 60).sequence).toBe(1);
  });
});
