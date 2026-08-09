import type { Vec3 } from '../contracts';
import { createDeterministicEnvironmentLookup } from './wind';
import type {
  DeterministicWindZone,
  MovementEnvironmentLookup,
  MovementRail,
  MovementWindSample,
} from './types';

export interface OpenWorldMovementRamp {
  id: string;
  center: Vec3;
  radius: number;
  launchImpulse: number;
}

export const OPEN_WORLD_MOVEMENT_WIND_ZONES: readonly DeterministicWindZone[] = [
  { id: 'sanctuary-breath', center: { x: 0, y: 0, z: 0 }, radius: 78, direction: { x: 0.76, y: 0, z: 0.65 }, strength: 0.55 },
  { id: 'sunward-reach', center: { x: 165, y: 0, z: 40 }, radius: 145, direction: { x: -0.38, y: 0, z: 0.92 }, strength: 1.15 },
  { id: 'violet-squall', center: { x: -185, y: 0, z: -35 }, radius: 145, direction: { x: 0.93, y: 0, z: 0.36 }, strength: 1.45 },
  { id: 'bellwater-draft', center: { x: -15, y: 0, z: -205 }, radius: 120, direction: { x: 0.22, y: 0, z: 0.98 }, strength: 1.05 },
  { id: 'coral-crosswind', center: { x: 40, y: 0, z: 210 }, radius: 130, direction: { x: -0.96, y: 0, z: -0.28 }, strength: 1.3 },
];

export const OPEN_WORLD_MOVEMENT_RAILS: readonly MovementRail[] = [
  { id: 'golden-reed', start: { x: 72, y: 4, z: -26 }, end: { x: 126, y: 8, z: -42 }, magical: true },
  { id: 'ruin-ribbon', start: { x: -69, y: 7, z: 55 }, end: { x: -128, y: 14, z: 91 }, magical: true },
  { id: 'coral-spine', start: { x: 32, y: 3, z: 129 }, end: { x: 91, y: 6, z: 176 }, magical: false },
  { id: 'falls-thread', start: { x: -21, y: 12, z: -127 }, end: { x: 26, y: 18, z: -168 }, magical: true },
  { id: 'coral-court-ribbon', start: { x: 132, y: 7, z: 35 }, end: { x: 82, y: 10, z: 72 }, magical: true },
  { id: 'ink-court-ribbon', start: { x: 12, y: 5, z: 104 }, end: { x: -92, y: 6, z: 119 }, magical: true },
  { id: 'moonspine-rise', start: { x: -264, y: 5, z: 55 }, end: { x: -238, y: 11, z: 43 }, magical: false },
  { id: 'moonspine-crown', start: { x: -238, y: 11, z: 43 }, end: { x: -207, y: 23, z: 34 }, magical: true },
  { id: 'moonspine-fall', start: { x: -207, y: 23, z: 34 }, end: { x: -181, y: 18, z: 23 }, magical: true },
  { id: 'moonspine-home', start: { x: -181, y: 18, z: 23 }, end: { x: -235, y: 10, z: -2 }, magical: false },
];

export const OPEN_WORLD_MOVEMENT_RAMPS: readonly OpenWorldMovementRamp[] = [
  { id: 'east-shell', center: { x: 113, y: 1, z: 36 }, radius: 8.1, launchImpulse: 13.5 },
  { id: 'storm-fin', center: { x: -151, y: 1, z: -51 }, radius: 7.65, launchImpulse: 13.5 },
  { id: 'coral-lip', center: { x: 45, y: 1, z: 150 }, radius: 9, launchImpulse: 13.5 },
  { id: 'bellwater-step', center: { x: -23, y: 1, z: -107 }, radius: 6.75, launchImpulse: 13.5 },
  { id: 'coral-court-entry', center: { x: 238, y: 1, z: 7 }, radius: 8.55, launchImpulse: 13.5 },
  { id: 'ink-court-return', center: { x: -171, y: 1, z: 91 }, radius: 8.1, launchImpulse: 13.5 },
  { id: 'moonspine-launch', center: { x: -272, y: 1, z: 58 }, radius: 9, launchImpulse: 13.5 },
];

export function findOpenWorldMovementRamp(position: Vec3): OpenWorldMovementRamp | null {
  return OPEN_WORLD_MOVEMENT_RAMPS.find((ramp) => Math.hypot(
    position.x - ramp.center.x,
    position.z - ramp.center.z,
  ) < ramp.radius) ?? null;
}

export function createOpenWorldMovementEnvironmentLookup(
  fallbackWind: MovementWindSample,
  nearMiss: boolean | ((position: Vec3) => boolean) = false,
  strengthMultiplier = 1,
): MovementEnvironmentLookup {
  const multiplier = Math.max(0, strengthMultiplier);
  return createDeterministicEnvironmentLookup({
    fallbackWind: { ...fallbackWind, strength: fallbackWind.strength * multiplier },
    zones: OPEN_WORLD_MOVEMENT_WIND_ZONES.map((zone) => ({ ...zone, strength: zone.strength * multiplier })),
    rails: OPEN_WORLD_MOVEMENT_RAILS,
    nearMiss,
    surface: (position) => {
      const ramp = findOpenWorldMovementRamp(position);
      return {
        height: 0,
        normal: { x: 0, y: 1, z: 0 },
        rideable: true,
        launchImpulse: ramp?.launchImpulse,
      };
    },
  });
}
