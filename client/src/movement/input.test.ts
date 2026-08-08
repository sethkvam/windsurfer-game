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
});
