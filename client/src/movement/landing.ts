import type { Vec3 } from '../../../shared/src';
import { clamp, dot, normalizeHorizontal, TAU } from './math';
import { MOVEMENT_TUNING } from './movementTuning';

export interface LandingMetrics {
  forward: Vec3;
  velocity: Vec3;
  pitch: number;
  roll: number;
  verticalImpactSpeed: number;
}

export interface LandingResult {
  quality: number;
  score: number;
  label: 'Perfect landing' | 'Clean landing' | 'Sketchy landing' | 'Wipeout';
  wipeout: boolean;
}

function fullRotationAlignment(radians: number): number {
  const nearest = Math.round(radians / TAU) * TAU;
  return 1 - clamp(Math.abs(radians - nearest) / (Math.PI * 0.72), 0, 1);
}

export function scoreLanding(metrics: LandingMetrics): LandingResult {
  const directionAlignment = clamp(dot(normalizeHorizontal(metrics.forward), normalizeHorizontal(metrics.velocity)), -1, 1);
  const travelAlignment = clamp((directionAlignment + 0.2) / 1.2, 0, 1);
  const upright = fullRotationAlignment(metrics.pitch) * fullRotationAlignment(metrics.roll);
  const impactPenalty = clamp((metrics.verticalImpactSpeed - 8) / 16, 0, 1);
  const quality = clamp(travelAlignment * 0.5 + upright * 0.5 - impactPenalty * 0.42, 0, 1);
  const wipeout = quality < MOVEMENT_TUNING.badLandingThreshold || metrics.verticalImpactSpeed > 25;
  if (wipeout) return { quality, score: 0, label: 'Wipeout', wipeout: true };
  if (quality >= 0.9) return { quality, score: 180, label: 'Perfect landing', wipeout: false };
  if (quality >= 0.72) return { quality, score: 110, label: 'Clean landing', wipeout: false };
  return { quality, score: 45, label: 'Sketchy landing', wipeout: false };
}
