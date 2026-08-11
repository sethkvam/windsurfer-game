import type { Vec3 } from '../../../shared/src';
import { calculateMovementWindResponse } from '../../../shared/src';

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
  const response = calculateMovementWindResponse(
    forward,
    { direction: windDirection, strength, zone: 'client-sample' },
    sailAngle,
    throttle,
  );
  return {
    acceleration: response.acceleration,
    efficiency: response.drive,
    idealSailAngle: response.idealSailAngle,
    relativeWindAngle: response.relativeAngle,
  };
}
