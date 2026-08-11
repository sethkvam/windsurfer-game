import type { Vec3 } from '../contracts';
import { clamp, dot, normalizeHorizontal, wrapAngle, yawFromVector } from './math';
import { MOVEMENT_TUNING } from './tuning';
import type {
  DeterministicWindZone,
  MovementEnvironmentLookup,
  MovementEnvironmentSample,
  MovementSurface,
  MovementWindResponse,
  MovementWindSample,
} from './types';

export function calculateMovementWindResponse(
  forward: Vec3,
  wind: MovementWindSample,
  sailAngle: number,
  throttle = 1,
): MovementWindResponse {
  const travel = normalizeHorizontal(forward);
  const windDirection = normalizeHorizontal(wind.direction);
  const relativeAngle = wrapAngle(yawFromVector(windDirection) - yawFromVector(travel));
  const alignment = dot(windDirection, travel);
  const crosswind = Math.sqrt(Math.max(0, 1 - alignment * alignment));
  const pointOfSail = clamp((alignment + 0.28) / 1.28, 0, 1);
  const idealSailAngle = clamp(relativeAngle * 0.55, -1.35, 1.35);
  const trimEfficiency = Math.max(0, Math.cos(sailAngle - idealSailAngle));
  const directionalEfficiency = clamp(0.08 + pointOfSail * 0.74 + crosswind * 0.34, 0.06, 1);
  const drive = directionalEfficiency * trimEfficiency * clamp(throttle, 0, 1);
  return {
    zone: wind.zone,
    relativeAngle,
    idealSailAngle,
    drive,
    acceleration: MOVEMENT_TUNING.mountedAcceleration * Math.max(0, wind.strength) * drive,
  };
}

export function lookupDeterministicWindZone(
  position: Vec3,
  zones: readonly DeterministicWindZone[],
  fallback: MovementWindSample,
): MovementWindSample {
  let selected: DeterministicWindZone | null = null;
  let selectedDistanceSquared = Number.POSITIVE_INFINITY;
  for (const zone of zones) {
    const dx = position.x - zone.center.x;
    const dy = position.y - zone.center.y;
    const dz = position.z - zone.center.z;
    const distanceSquared = dx * dx + dy * dy + dz * dz;
    if (distanceSquared <= zone.radius * zone.radius && distanceSquared < selectedDistanceSquared) {
      selected = zone;
      selectedDistanceSquared = distanceSquared;
    }
  }
  return selected
    ? { direction: { ...selected.direction }, strength: selected.strength, zone: selected.id }
    : { direction: { ...fallback.direction }, strength: fallback.strength, zone: fallback.zone };
}

export interface DeterministicEnvironmentOptions {
  zones?: readonly DeterministicWindZone[];
  fallbackWind: MovementWindSample;
  surface?: MovementSurface | ((position: Vec3) => MovementSurface);
  rails?: MovementEnvironmentSample['rails'];
  nearMiss?: boolean | ((position: Vec3) => boolean);
}

/** A data-only lookup suitable for browser prediction, Node authority, and deterministic tests. */
export function createDeterministicEnvironmentLookup(options: DeterministicEnvironmentOptions): MovementEnvironmentLookup {
  const defaultSurface: MovementSurface = { height: 0, normal: { x: 0, y: 1, z: 0 }, rideable: true };
  return {
    sample(position) {
      const surface = typeof options.surface === 'function' ? options.surface(position) : options.surface ?? defaultSurface;
      const nearMiss = typeof options.nearMiss === 'function' ? options.nearMiss(position) : options.nearMiss ?? false;
      return {
        wind: lookupDeterministicWindZone(position, options.zones ?? [], options.fallbackWind),
        surface: { ...surface, normal: { ...surface.normal } },
        rails: options.rails ?? [],
        nearMiss,
      };
    },
  };
}
