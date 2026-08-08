import type { Vec3 } from '../../../shared/src';
import { TUNING } from '../core/tuning';
import { clamp, dot, normalizeHorizontal, wrapAngle, yawFromVector } from './math';

export interface WindDrive {
  acceleration: number;
  efficiency: number;
  idealSailAngle: number;
  relativeWindAngle: number;
}

/** Computes readable arcade drive: downwind and broad reaches are fast, while pointing into wind stalls. */
export function calculateWindDrive(
  forward: Vec3,
  windDirection: Vec3,
  sailAngle: number,
  strength: number,
  throttle = 1,
): WindDrive {
  const heading = yawFromVector(normalizeHorizontal(forward));
  const windHeading = yawFromVector(normalizeHorizontal(windDirection));
  const relativeWindAngle = wrapAngle(windHeading - heading);
  const wind = normalizeHorizontal(windDirection);
  const travel = normalizeHorizontal(forward);
  const alignment = dot(wind, travel);
  const crosswind = Math.sqrt(Math.max(0, 1 - alignment * alignment));
  const pointOfSail = clamp((alignment + 0.28) / 1.28, 0, 1);
  const idealSailAngle = clamp(relativeWindAngle * 0.55, -1.35, 1.35);
  const trimEfficiency = Math.max(0, Math.cos(sailAngle - idealSailAngle));
  const directionalEfficiency = clamp(0.08 + pointOfSail * 0.74 + crosswind * 0.34, 0.06, 1);
  const efficiency = directionalEfficiency * trimEfficiency * clamp(throttle, 0, 1);
  return {
    acceleration: TUNING.board.acceleration * Math.max(0, strength) * efficiency,
    efficiency,
    idealSailAngle,
    relativeWindAngle,
  };
}
