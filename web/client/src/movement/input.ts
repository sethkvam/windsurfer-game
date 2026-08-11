import { useEffect, useRef } from 'react';
import type { InputSnapshot } from '../../../shared/src';
import { clamp } from './math';
import type { MovementInputSource } from './types';

export interface InputCaptureOptions {
  sensitivity?: number;
  onFireChange?: (firing: boolean) => void;
  onWeaponStep?: (direction: -1 | 1) => void;
}

export class KeyboardMouseInput implements MovementInputSource {
  private readonly keys = new Set<string>();
  private sequence = 0;
  private yaw = 0;
  private pitch = 0;
  private rightMouse = false;
  private target: Window | null = null;
  private pointerElement: HTMLElement | null = null;
  private options: InputCaptureOptions;

  constructor(options: InputCaptureOptions = {}) {
    this.options = options;
  }

  setOptions(options: InputCaptureOptions): void {
    this.options = options;
  }

  setAim(yaw: number, pitch: number): void {
    this.yaw = yaw;
    this.pitch = clamp(pitch, -1.5, 1.5);
  }

  start(target: Window = window, pointerElement: HTMLElement = document.body): void {
    if (this.target) return;
    this.target = target;
    this.pointerElement = pointerElement;
    target.addEventListener('keydown', this.onKeyDown);
    target.addEventListener('keyup', this.onKeyUp);
    target.addEventListener('mousemove', this.onMouseMove);
    target.addEventListener('mousedown', this.onMouseDown);
    target.addEventListener('mouseup', this.onMouseUp);
    target.addEventListener('wheel', this.onWheel, { passive: false });
    target.addEventListener('blur', this.onBlur);
    pointerElement.addEventListener('contextmenu', this.onContextMenu);
  }

  stop(): void {
    if (!this.target) return;
    this.target.removeEventListener('keydown', this.onKeyDown);
    this.target.removeEventListener('keyup', this.onKeyUp);
    this.target.removeEventListener('mousemove', this.onMouseMove);
    this.target.removeEventListener('mousedown', this.onMouseDown);
    this.target.removeEventListener('mouseup', this.onMouseUp);
    this.target.removeEventListener('wheel', this.onWheel);
    this.target.removeEventListener('blur', this.onBlur);
    this.pointerElement?.removeEventListener('contextmenu', this.onContextMenu);
    this.target = null;
    this.pointerElement = null;
    this.keys.clear();
    this.rightMouse = false;
    this.options.onFireChange?.(false);
  }

  requestPointerLock(): void {
    this.pointerElement?.requestPointerLock?.();
  }

  sample(dt: number): InputSnapshot {
    return this.snapshot(this.sequence++, dt);
  }

  /** Reads current controls and aim without consuming a network input sequence. */
  peek(dt = 0): InputSnapshot {
    return this.snapshot(this.sequence, dt);
  }

  private snapshot(sequence: number, dt: number): InputSnapshot {
    const horizontal = Number(this.keys.has('KeyD')) - Number(this.keys.has('KeyA'));
    const vertical = Number(this.keys.has('KeyW')) - Number(this.keys.has('KeyS'));
    return {
      sequence,
      dt: clamp(dt, 0, 0.1),
      moveX: horizontal,
      moveY: vertical,
      aimYaw: this.yaw,
      aimPitch: this.pitch,
      jump: this.keys.has('Space'),
      boost: this.keys.has('ShiftLeft') || this.keys.has('ShiftRight'),
      carve: this.rightMouse,
      grab: this.keys.has('KeyQ'),
      interact: this.keys.has('KeyE'),
    };
  }

  private readonly onKeyDown = (event: KeyboardEvent): void => {
    if (event.repeat && ['Space', 'KeyE'].includes(event.code)) return;
    this.keys.add(event.code);
  };

  private readonly onKeyUp = (event: KeyboardEvent): void => {
    this.keys.delete(event.code);
  };

  private readonly onMouseMove = (event: MouseEvent): void => {
    if (document.pointerLockElement && this.pointerElement && document.pointerLockElement !== this.pointerElement) return;
    const sensitivity = this.options.sensitivity ?? 0.65;
    const radiansPerPixel = 0.0012 + sensitivity * 0.0022;
    this.yaw -= event.movementX * radiansPerPixel;
    this.pitch = clamp(this.pitch - event.movementY * radiansPerPixel, -1.5, 1.5);
  };

  private readonly onMouseDown = (event: MouseEvent): void => {
    if (event.button === 0) this.options.onFireChange?.(true);
    if (event.button === 2) this.rightMouse = true;
  };

  private readonly onMouseUp = (event: MouseEvent): void => {
    if (event.button === 0) this.options.onFireChange?.(false);
    if (event.button === 2) this.rightMouse = false;
  };

  private readonly onWheel = (event: WheelEvent): void => {
    event.preventDefault();
    this.options.onWeaponStep?.(event.deltaY > 0 ? 1 : -1);
  };

  private readonly onBlur = (): void => {
    this.keys.clear();
    this.rightMouse = false;
    this.options.onFireChange?.(false);
  };

  private readonly onContextMenu = (event: MouseEvent): void => event.preventDefault();
}

export function useKeyboardMouseInput(enabled = true, options: InputCaptureOptions = {}): KeyboardMouseInput {
  const source = useRef<KeyboardMouseInput | null>(null);
  if (!source.current) source.current = new KeyboardMouseInput(options);
  source.current.setOptions(options);
  useEffect(() => {
    const input = source.current;
    if (!enabled || !input) return;
    input.start();
    return () => input.stop();
  }, [enabled]);
  return source.current;
}
