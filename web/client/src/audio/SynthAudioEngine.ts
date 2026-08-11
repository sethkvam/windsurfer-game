import type { ServerEvent, WeaponId } from '../../../shared/src/index';

export type AudioCue =
  | 'wind'
  | 'water'
  | 'board'
  | 'jump'
  | 'land'
  | 'trick'
  | 'boost'
  | 'weapon-rifle'
  | 'weapon-scatter'
  | 'weapon-gust'
  | 'hit'
  | 'pickup'
  | 'wipeout'
  | 'ui'
  | 'storm'
  | 'result';

export interface PlayCueOptions {
  intensity?: number;
  detune?: number;
}

export interface SynthAudioEngineOptions {
  contextFactory?: (() => AudioContext) | null;
  masterVolume?: number;
  reducedMotion?: boolean;
}

export type AudioEngineState = 'locked' | 'running' | 'suspended' | 'unsupported' | 'closed';

interface CueShape {
  frequency: number;
  endFrequency: number;
  duration: number;
  gain: number;
  waveform: OscillatorType;
  noise?: boolean;
}

const CUES: Record<AudioCue, CueShape> = {
  wind: { frequency: 720, endFrequency: 390, duration: 0.45, gain: 0.11, waveform: 'sine', noise: true },
  water: { frequency: 310, endFrequency: 170, duration: 0.32, gain: 0.1, waveform: 'sine', noise: true },
  board: { frequency: 165, endFrequency: 115, duration: 0.13, gain: 0.08, waveform: 'triangle', noise: true },
  jump: { frequency: 210, endFrequency: 630, duration: 0.22, gain: 0.18, waveform: 'triangle' },
  land: { frequency: 115, endFrequency: 48, duration: 0.3, gain: 0.23, waveform: 'sine', noise: true },
  trick: { frequency: 540, endFrequency: 1_080, duration: 0.38, gain: 0.17, waveform: 'sine' },
  boost: { frequency: 180, endFrequency: 780, duration: 0.55, gain: 0.2, waveform: 'sawtooth', noise: true },
  'weapon-rifle': { frequency: 980, endFrequency: 160, duration: 0.18, gain: 0.19, waveform: 'square' },
  'weapon-scatter': { frequency: 210, endFrequency: 68, duration: 0.3, gain: 0.25, waveform: 'sawtooth', noise: true },
  'weapon-gust': { frequency: 280, endFrequency: 90, duration: 0.65, gain: 0.2, waveform: 'sine', noise: true },
  hit: { frequency: 730, endFrequency: 210, duration: 0.16, gain: 0.2, waveform: 'square' },
  pickup: { frequency: 470, endFrequency: 940, duration: 0.28, gain: 0.17, waveform: 'sine' },
  wipeout: { frequency: 230, endFrequency: 52, duration: 0.75, gain: 0.24, waveform: 'triangle', noise: true },
  ui: { frequency: 420, endFrequency: 570, duration: 0.09, gain: 0.1, waveform: 'sine' },
  storm: { frequency: 96, endFrequency: 42, duration: 1.2, gain: 0.25, waveform: 'sine', noise: true },
  result: { frequency: 330, endFrequency: 990, duration: 0.9, gain: 0.19, waveform: 'sine' },
};

export class SynthAudioEngine {
  private readonly contextFactory: (() => AudioContext) | null;
  private context: AudioContext | null = null;
  private master: GainNode | null = null;
  private ambienceBus: GainNode | null = null;
  private ambientNodes: AudioScheduledSourceNode[] = [];
  private windGain: GainNode | null = null;
  private waterGain: GainNode | null = null;
  private masterVolume: number;
  private reducedMotion: boolean;

  constructor(options: SynthAudioEngineOptions = {}) {
    this.contextFactory = options.contextFactory === undefined ? browserAudioContextFactory() : options.contextFactory;
    this.masterVolume = clamp(options.masterVolume ?? 0.65, 0, 1);
    this.reducedMotion = options.reducedMotion ?? false;
  }

  get state(): AudioEngineState {
    if (!this.contextFactory) return 'unsupported';
    if (!this.context) return 'locked';
    if (this.context.state === 'closed') return 'closed';
    return this.context.state === 'running' ? 'running' : 'suspended';
  }

  get ambienceRunning(): boolean {
    return this.ambientNodes.length > 0;
  }

  async unlock(): Promise<boolean> {
    if (!this.contextFactory) return false;
    try {
      if (!this.context || this.context.state === 'closed') {
        this.context = this.contextFactory();
        this.master = this.context.createGain();
        this.ambienceBus = this.context.createGain();
        this.master.gain.value = this.masterVolume;
        this.ambienceBus.gain.value = 0.62;
        this.ambienceBus.connect(this.master);
        this.master.connect(this.context.destination);
      }
      if (this.context.state === 'suspended') await this.context.resume();
      return this.context.state === 'running';
    } catch {
      this.context = null;
      this.master = null;
      this.ambienceBus = null;
      return false;
    }
  }

  setMasterVolume(volume: number): void {
    this.masterVolume = clamp(volume, 0, 1);
    if (this.context && this.master) this.master.gain.setTargetAtTime(this.masterVolume, this.context.currentTime, 0.025);
  }

  setReducedMotion(reducedMotion: boolean): void {
    this.reducedMotion = reducedMotion;
    if (this.context && this.ambienceBus) {
      this.ambienceBus.gain.setTargetAtTime(reducedMotion ? 0.42 : 0.62, this.context.currentTime, 0.08);
    }
  }

  play(cue: AudioCue, options: PlayCueOptions = {}): boolean {
    if (!this.context || !this.master || this.context.state !== 'running') return false;
    try {
      const shape = CUES[cue];
      const intensity = clamp(options.intensity ?? 1, 0, 1.5) * (this.reducedMotion && (cue === 'boost' || cue === 'storm' || cue === 'wipeout') ? 0.68 : 1);
      if (shape.noise) this.playNoise(shape, intensity);
      this.playTone(shape, intensity, options.detune ?? 0);
      return true;
    } catch {
      return false;
    }
  }

  startAmbience(): boolean {
    if (!this.context || !this.ambienceBus || this.context.state !== 'running') return false;
    if (this.ambientNodes.length > 0) return true;
    try {
      const buffer = createNoiseBuffer(this.context, 2.4);
      const wind = this.context.createBufferSource();
      const windFilter = this.context.createBiquadFilter();
      this.windGain = this.context.createGain();
      wind.buffer = buffer;
      wind.loop = true;
      windFilter.type = 'bandpass';
      windFilter.frequency.value = 820;
      windFilter.Q.value = 0.7;
      this.windGain.gain.value = 0.13;
      wind.connect(windFilter);
      windFilter.connect(this.windGain);
      this.windGain.connect(this.ambienceBus);
      wind.start();
      this.ambientNodes.push(wind);

      const water = this.context.createBufferSource();
      const waterFilter = this.context.createBiquadFilter();
      this.waterGain = this.context.createGain();
      water.buffer = buffer;
      water.loop = true;
      water.playbackRate.value = 0.62;
      waterFilter.type = 'lowpass';
      waterFilter.frequency.value = 410;
      this.waterGain.gain.value = 0.08;
      water.connect(waterFilter);
      waterFilter.connect(this.waterGain);
      this.waterGain.connect(this.ambienceBus);
      water.start();
      this.ambientNodes.push(water);

      [110, 164.81, 220].forEach((frequency, index) => {
        const oscillator = this.context?.createOscillator();
        const gain = this.context?.createGain();
        if (!oscillator || !gain || !this.ambienceBus) return;
        oscillator.type = index === 1 ? 'triangle' : 'sine';
        oscillator.frequency.value = frequency;
        oscillator.detune.value = index * 3 - 2;
        gain.gain.value = this.reducedMotion ? 0.009 : 0.014 - index * 0.002;
        oscillator.connect(gain);
        gain.connect(this.ambienceBus);
        oscillator.start();
        this.ambientNodes.push(oscillator);
      });
      return true;
    } catch {
      this.stopAmbience();
      return false;
    }
  }

  updateAmbience(boardSpeed: number, windStrength: number): void {
    if (!this.context) return;
    const speed = clamp(boardSpeed / 58, 0, 1);
    const wind = clamp(windStrength / 1.5, 0, 1);
    this.windGain?.gain.setTargetAtTime(0.07 + wind * 0.12 + speed * 0.08, this.context.currentTime, 0.09);
    this.waterGain?.gain.setTargetAtTime(0.045 + speed * 0.1, this.context.currentTime, 0.12);
  }

  stopAmbience(): void {
    for (const node of this.ambientNodes) {
      try { node.stop(); } catch { /* Already stopped by the audio context. */ }
      node.disconnect();
    }
    this.ambientNodes = [];
    this.windGain?.disconnect();
    this.waterGain?.disconnect();
    this.windGain = null;
    this.waterGain = null;
  }

  async dispose(): Promise<void> {
    this.stopAmbience();
    const context = this.context;
    this.context = null;
    this.master?.disconnect();
    this.ambienceBus?.disconnect();
    this.master = null;
    this.ambienceBus = null;
    if (context && context.state !== 'closed') {
      try { await context.close(); } catch { /* Browser may already be tearing down. */ }
    }
  }

  private playTone(shape: CueShape, intensity: number, detune: number): void {
    if (!this.context || !this.master) return;
    const now = this.context.currentTime;
    const duration = shape.duration * (this.reducedMotion ? 0.82 : 1);
    const oscillator = this.context.createOscillator();
    const gain = this.context.createGain();
    oscillator.type = shape.waveform;
    oscillator.detune.value = detune;
    oscillator.frequency.setValueAtTime(shape.frequency, now);
    oscillator.frequency.exponentialRampToValueAtTime(Math.max(20, shape.endFrequency), now + duration);
    gain.gain.setValueAtTime(0.0001, now);
    gain.gain.exponentialRampToValueAtTime(Math.max(0.0001, shape.gain * intensity), now + Math.min(0.025, duration * 0.2));
    gain.gain.exponentialRampToValueAtTime(0.0001, now + duration);
    oscillator.connect(gain);
    gain.connect(this.master);
    oscillator.onended = () => {
      oscillator.disconnect();
      gain.disconnect();
    };
    oscillator.start(now);
    oscillator.stop(now + duration + 0.02);
  }

  private playNoise(shape: CueShape, intensity: number): void {
    if (!this.context || !this.master) return;
    const now = this.context.currentTime;
    const duration = shape.duration * (this.reducedMotion ? 0.76 : 1);
    const source = this.context.createBufferSource();
    const filter = this.context.createBiquadFilter();
    const gain = this.context.createGain();
    source.buffer = createNoiseBuffer(this.context, duration + 0.04);
    filter.type = shape.frequency < 200 ? 'lowpass' : 'bandpass';
    filter.frequency.value = shape.frequency;
    filter.Q.value = 0.85;
    gain.gain.setValueAtTime(Math.max(0.0001, shape.gain * intensity * 0.7), now);
    gain.gain.exponentialRampToValueAtTime(0.0001, now + duration);
    source.connect(filter);
    filter.connect(gain);
    gain.connect(this.master);
    source.onended = () => {
      source.disconnect();
      filter.disconnect();
      gain.disconnect();
    };
    source.start(now);
    source.stop(now + duration + 0.02);
  }
}

export function cueForWeapon(weapon: WeaponId): AudioCue {
  if (weapon === 'zephyr-rifle') return 'weapon-rifle';
  if (weapon === 'coral-scatter') return 'weapon-scatter';
  return 'weapon-gust';
}

export function cueForServerEvent(event: ServerEvent, localPlayerId: string | null): AudioCue | null {
  if (event.type === 'shot') return cueForWeapon(event.weapon);
  if (event.type === 'damage') return event.event.targetId === localPlayerId ? 'hit' : null;
  if (event.type === 'pickup') return event.playerId === localPlayerId ? 'pickup' : null;
  if (event.type === 'trick') return event.event.playerId === localPlayerId ? 'trick' : null;
  if (event.type === 'elimination') return event.playerId === localPlayerId ? 'wipeout' : null;
  if (event.type === 'mode') return event.match.phase === 'results' ? 'result' : 'ui';
  if (event.type === 'duel-result') return 'result';
  return null;
}

export const windfallAudio = new SynthAudioEngine();

function createNoiseBuffer(context: AudioContext, seconds: number): AudioBuffer {
  const length = Math.max(1, Math.floor(context.sampleRate * seconds));
  const buffer = context.createBuffer(1, length, context.sampleRate);
  const channel = buffer.getChannelData(0);
  let seed = 0x52f7a39;
  let smooth = 0;
  for (let index = 0; index < channel.length; index += 1) {
    seed = (seed * 1_664_525 + 1_013_904_223) >>> 0;
    const white = (seed / 0xffff_ffff) * 2 - 1;
    smooth = smooth * 0.78 + white * 0.22;
    channel[index] = smooth;
  }
  return buffer;
}

function browserAudioContextFactory(): (() => AudioContext) | null {
  if (typeof window === 'undefined') return null;
  const AudioContextClass = window.AudioContext ?? (window as typeof window & { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
  return AudioContextClass ? () => new AudioContextClass() : null;
}

function clamp(value: number, minimum: number, maximum: number): number {
  return Math.max(minimum, Math.min(maximum, value));
}
