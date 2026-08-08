import { GRIND_RAILS, RAMPS, SANCTUARY, type WorldPoint } from './worldData';

export interface CuboidColliderDescriptor {
  id: string;
  position: WorldPoint;
  halfExtents: WorldPoint;
  rotation: WorldPoint;
}

export interface DebrisSeed {
  id: string;
  position: WorldPoint;
  scale: number;
  color: string;
}

export const SANCTUARY_COLLIDER = {
  position: [SANCTUARY.center[0], -0.48, SANCTUARY.center[2]] as WorldPoint,
  halfHeight: 0.55,
  radius: SANCTUARY.radius,
} as const;

export const RAMP_COLLIDERS: readonly CuboidColliderDescriptor[] = RAMPS.map((ramp) => ({
  id: `physics-${ramp.id}`,
  position: [ramp.position[0], ramp.position[1], ramp.position[2]],
  halfExtents: [ramp.scale[0] * 0.5, ramp.scale[1] * 0.12, ramp.scale[2] * 0.5],
  rotation: [-0.22, ramp.rotationY, 0],
}));

export const RAIL_COLLIDERS: readonly CuboidColliderDescriptor[] = GRIND_RAILS.map((rail) => {
  const dx = rail.end[0] - rail.start[0];
  const dy = rail.end[1] - rail.start[1];
  const dz = rail.end[2] - rail.start[2];
  const horizontal = Math.hypot(dx, dz);
  return {
    id: `physics-${rail.id}`,
    position: [
      (rail.start[0] + rail.end[0]) * 0.5,
      (rail.start[1] + rail.end[1]) * 0.5,
      (rail.start[2] + rail.end[2]) * 0.5,
    ],
    halfExtents: [0.34, 0.34, Math.hypot(dx, dy, dz) * 0.5],
    rotation: [-Math.atan2(dy, horizontal), Math.atan2(dx, dz), 0],
  };
});

export const DEBRIS_SEEDS: readonly DebrisSeed[] = [
  { id: 'wind-scrap-1', position: [-28, 9, -12], scale: 0.72, color: '#d3ad55' },
  { id: 'wind-scrap-2', position: [21, 12, -25], scale: 0.55, color: '#eee4c7' },
  { id: 'wind-scrap-3', position: [33, 7, 18], scale: 0.64, color: '#d55f5d' },
  { id: 'wind-scrap-4', position: [-16, 14, 31], scale: 0.48, color: '#39a9b4' },
  { id: 'wind-scrap-5', position: [8, 16, 37], scale: 0.7, color: '#75528f' },
  { id: 'wind-scrap-6', position: [-37, 11, 9], scale: 0.52, color: '#d8c698' },
];

export function debrisCount(graphicsQuality: 'low' | 'medium' | 'high', reducedMotion: boolean): number {
  if (reducedMotion) return 1;
  if (graphicsQuality === 'low') return 2;
  if (graphicsQuality === 'medium') return 4;
  return 6;
}

