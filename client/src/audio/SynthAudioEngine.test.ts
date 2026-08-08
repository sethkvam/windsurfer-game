import { describe, expect, it } from 'vitest';
import type { ServerEvent } from '../../../shared/src/index';
import { SynthAudioEngine, cueForServerEvent, cueForWeapon } from './SynthAudioEngine';

describe('SynthAudioEngine', () => {
  it('fails safely when Web Audio is unavailable', async () => {
    const engine = new SynthAudioEngine({ contextFactory: null });
    expect(engine.state).toBe('unsupported');
    expect(await engine.unlock()).toBe(false);
    expect(engine.play('jump')).toBe(false);
    expect(engine.startAmbience()).toBe(false);
  });

  it('owns unlock, ambience, cue, settings, and disposal lifecycle', async () => {
    const context = new FakeAudioContext();
    const engine = new SynthAudioEngine({ contextFactory: () => context as unknown as AudioContext, masterVolume: 0.5 });

    expect(engine.state).toBe('locked');
    expect(await engine.unlock()).toBe(true);
    expect(engine.state).toBe('running');
    expect(engine.startAmbience()).toBe(true);
    expect(engine.startAmbience()).toBe(true);
    expect(engine.ambienceRunning).toBe(true);
    expect(engine.play('boost', { intensity: 0.8 })).toBe(true);
    engine.setMasterVolume(0.2);
    engine.setReducedMotion(true);
    engine.updateAmbience(44, 1.2);
    expect(context.oscillators.length).toBeGreaterThanOrEqual(4);
    expect(context.sources.length).toBeGreaterThanOrEqual(3);

    engine.stopAmbience();
    expect(engine.ambienceRunning).toBe(false);
    await engine.dispose();
    expect(engine.state).toBe('locked');
    expect(context.state).toBe('closed');
  });
});

describe('audio event mapping', () => {
  it('maps all weapons and only local events that need feedback', () => {
    expect(cueForWeapon('zephyr-rifle')).toBe('weapon-rifle');
    expect(cueForWeapon('coral-scatter')).toBe('weapon-scatter');
    expect(cueForWeapon('gale-orb')).toBe('weapon-gust');
    const localPickup: ServerEvent = { type: 'pickup', playerId: 'local', pickupId: 'ammo' };
    const remoteDamage: ServerEvent = {
      type: 'damage',
      event: { targetId: 'remote', sourceId: 'other', weapon: 'zephyr-rifle', amount: 34, knockback: { x: 0, y: 0, z: 1 }, eliminated: false },
    };
    expect(cueForServerEvent(localPickup, 'local')).toBe('pickup');
    expect(cueForServerEvent(remoteDamage, 'local')).toBeNull();
  });
});

class FakeParam {
  value = 0;
  setTargetAtTime(value: number): void { this.value = value; }
  setValueAtTime(value: number): void { this.value = value; }
  exponentialRampToValueAtTime(value: number): void { this.value = value; }
}

class FakeNode {
  connect(): this { return this; }
  disconnect(): void {}
}

class FakeScheduledNode extends FakeNode {
  started = false;
  stopped = false;
  start(): void { this.started = true; }
  stop(): void { this.stopped = true; }
}

class FakeOscillator extends FakeScheduledNode {
  type: OscillatorType = 'sine';
  frequency = new FakeParam();
  detune = new FakeParam();
}

class FakeBufferSource extends FakeScheduledNode {
  buffer: AudioBuffer | null = null;
  loop = false;
  playbackRate = new FakeParam();
}

class FakeGain extends FakeNode { gain = new FakeParam(); }
class FakeFilter extends FakeNode { type: BiquadFilterType = 'lowpass'; frequency = new FakeParam(); Q = new FakeParam(); }

class FakeAudioContext {
  state: AudioContextState = 'suspended';
  currentTime = 0;
  sampleRate = 100;
  destination = new FakeNode();
  oscillators: FakeOscillator[] = [];
  sources: FakeBufferSource[] = [];
  createGain(): FakeGain { return new FakeGain(); }
  createOscillator(): FakeOscillator { const node = new FakeOscillator(); this.oscillators.push(node); return node; }
  createBufferSource(): FakeBufferSource { const node = new FakeBufferSource(); this.sources.push(node); return node; }
  createBiquadFilter(): FakeFilter { return new FakeFilter(); }
  createBuffer(_channels: number, length: number): AudioBuffer {
    const data = new Float32Array(length);
    return { getChannelData: () => data } as unknown as AudioBuffer;
  }
  async resume(): Promise<void> { this.state = 'running'; }
  async close(): Promise<void> { this.state = 'closed'; }
}

