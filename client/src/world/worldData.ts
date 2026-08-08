import type { MinigameKind, PickupKind, Vec3, WeaponId } from '../../../shared/src';
import { TUNING } from '../core/tuning';

export type WorldPoint = readonly [x: number, y: number, z: number];

export interface SanctuaryDefinition {
  id: 'stillwater-sanctuary';
  name: string;
  center: WorldPoint;
  radius: number;
  combatDisabled: true;
}

export interface WindZoneDefinition {
  id: string;
  name: string;
  center: WorldPoint;
  radius: number;
  direction: WorldPoint;
  strength: number;
  color: string;
}

export interface WindTunnelDefinition {
  id: string;
  name: string;
  points: readonly WorldPoint[];
  radius: number;
  boost: number;
}

export interface RailDefinition {
  id: string;
  name: string;
  start: WorldPoint;
  end: WorldPoint;
  magical: boolean;
}

export interface RampDefinition {
  id: string;
  position: WorldPoint;
  rotationY: number;
  scale: WorldPoint;
}

export interface RouteDefinition {
  id: string;
  name: string;
  difficulty: 1 | 2 | 3;
  color: string;
  points: readonly WorldPoint[];
}

export interface MinigameEntranceDefinition {
  id: string;
  mode: Exclude<MinigameKind, 'open-world'>;
  name: string;
  prompt: string;
  position: WorldPoint;
  radius: number;
}

export interface PickupSpawnDefinition {
  id: string;
  kind: PickupKind;
  position: WorldPoint;
  weapon?: WeaponId;
}

export interface LandmarkDefinition {
  id: string;
  name: string;
  kind: 'arch' | 'cliff' | 'ruin' | 'cave' | 'waterfall' | 'launch' | 'grove';
  position: WorldPoint;
  radius: number;
}

export const SANCTUARY: SanctuaryDefinition = {
  id: 'stillwater-sanctuary',
  name: 'Stillwater Sanctuary',
  center: [0, 0, 0],
  radius: TUNING.world.sanctuaryRadius,
  combatDisabled: true,
};

export const PLAYER_SPAWNS: readonly WorldPoint[] = [
  [0, 2, 18],
  [13, 2, 13],
  [18, 2, 0],
  [13, 2, -13],
  [0, 2, -18],
  [-13, 2, -13],
  [-18, 2, 0],
  [-13, 2, 13],
];

export const WIND_ZONES: readonly WindZoneDefinition[] = [
  { id: 'sanctuary-breath', name: 'Sanctuary Breath', center: [0, 0, 0], radius: 78, direction: [0.76, 0, 0.65], strength: 0.55, color: '#f4dfad' },
  { id: 'sunward-reach', name: 'Sunward Reach', center: [165, 0, 40], radius: 145, direction: [-0.38, 0, 0.92], strength: 1.15, color: '#79d6d1' },
  { id: 'violet-squall', name: 'Violet Squall', center: [-185, 0, -35], radius: 145, direction: [0.93, 0, 0.36], strength: 1.45, color: '#b49bdb' },
  { id: 'bellwater-draft', name: 'Bellwater Draft', center: [-15, 0, -205], radius: 120, direction: [0.22, 0, 0.98], strength: 1.05, color: '#7fc8ed' },
  { id: 'coral-crosswind', name: 'Coral Crosswind', center: [40, 0, 210], radius: 130, direction: [-0.96, 0, -0.28], strength: 1.3, color: '#e7796f' },
];

export const WIND_TUNNELS: readonly WindTunnelDefinition[] = [
  { id: 'arch-thread', name: 'Arch Thread', radius: 15, boost: 1.3, points: [[45, 4, 45], [85, 7, 65], [130, 12, 75], [177, 9, 58]] },
  { id: 'falls-rise', name: 'Falls Rise', radius: 14, boost: 1.42, points: [[-5, 3, -65], [-15, 9, -105], [-28, 17, -151], [-40, 28, -202]] },
  { id: 'storm-needle', name: 'Storm Needle', radius: 13, boost: 1.5, points: [[-65, 3, -34], [-112, 9, -54], [-167, 18, -47], [-221, 13, -18]] },
];

export const GRIND_RAILS: readonly RailDefinition[] = [
  { id: 'golden-reed', name: 'Golden Reed', start: [72, 4, -26], end: [126, 8, -42], magical: true },
  { id: 'ruin-ribbon', name: 'Ruin Ribbon', start: [-69, 7, 55], end: [-128, 14, 91], magical: true },
  { id: 'coral-spine', name: 'Coral Spine', start: [32, 3, 129], end: [91, 6, 176], magical: false },
  { id: 'falls-thread', name: 'Falls Thread', start: [-21, 12, -127], end: [26, 18, -168], magical: true },
];

export const RAMPS: readonly RampDefinition[] = [
  { id: 'east-shell', position: [113, 1, 36], rotationY: -0.2, scale: [18, 4, 11] },
  { id: 'storm-fin', position: [-151, 1, -51], rotationY: 1.1, scale: [17, 5, 10] },
  { id: 'coral-lip', position: [45, 1, 150], rotationY: -0.7, scale: [20, 4, 12] },
  { id: 'bellwater-step', position: [-23, 1, -107], rotationY: 2.8, scale: [15, 4, 9] },
];

export const TRICK_ROUTES: readonly RouteDefinition[] = [
  { id: 'sun-ink-loop', name: 'Sun-Ink Loop', difficulty: 1, color: '#e4bb67', points: [[52, 1, -10], [90, 2, -26], [130, 5, -42], [169, 2, -4], [128, 1, 28], [78, 1, 18]] },
  { id: 'violet-needle-run', name: 'Violet Needle Run', difficulty: 3, color: '#9a78c0', points: [[-62, 1, -18], [-106, 4, -44], [-161, 10, -52], [-211, 6, -18], [-174, 2, 35], [-114, 1, 26]] },
  { id: 'coral-calligraphy', name: 'Coral Calligraphy', difficulty: 2, color: '#d9645d', points: [[18, 1, 76], [38, 2, 121], [75, 5, 164], [117, 2, 209], [67, 1, 229], [25, 1, 184]] },
];

export const MINIGAME_ENTRANCES: readonly MinigameEntranceDefinition[] = [
  { id: 'gale-run-gate', mode: 'gale-run', name: 'Gale Run', prompt: 'Thread the buoy script', position: [126, 3, 103], radius: 13 },
  { id: 'storm-crown-gate', mode: 'storm-crown', name: 'Storm Crown', prompt: 'Hold the wandering eye', position: [-155, 3, -116], radius: 13 },
  { id: 'warboard-gate', mode: 'warboard', name: 'Warboard', prompt: 'Challenge the ink court', position: [-91, 5, 119], radius: 13 },
];

export const PICKUP_SPAWNS: readonly PickupSpawnDefinition[] = [
  { id: 'rifle-ruin', kind: 'weapon', weapon: 'zephyr-rifle', position: [-76, 5, 101] },
  { id: 'scatter-cave', kind: 'weapon', weapon: 'coral-scatter', position: [174, 3, 11] },
  { id: 'orb-falls', kind: 'weapon', weapon: 'gale-orb', position: [-29, 8, -172] },
  { id: 'ammo-arch', kind: 'ammo', position: [112, 3, 74] },
  { id: 'ammo-coral', kind: 'ammo', position: [67, 3, 191] },
  { id: 'health-storm', kind: 'health', position: [-196, 4, -23] },
  { id: 'health-grove', kind: 'health', position: [2, 3, 98] },
  { id: 'tailwind-launch', kind: 'tailwind', position: [25, 10, -146] },
];

export const LANDMARKS: readonly LandmarkDefinition[] = [
  { id: 'hush-arch', name: 'The Hush Arch', kind: 'arch', position: [169, 0, 60], radius: 33 },
  { id: 'moonspine', name: 'Moonspine Cliffs', kind: 'cliff', position: [-203, 0, 33], radius: 51 },
  { id: 'ink-court', name: 'The Ink Court', kind: 'ruin', position: [-92, 0, 119], radius: 39 },
  { id: 'coral-mouth', name: 'Coral-Mouth Cave', kind: 'cave', position: [174, 0, 11], radius: 28 },
  { id: 'bellwater-fall', name: 'Bellwater Fall', kind: 'waterfall', position: [-35, 0, -205], radius: 35 },
  { id: 'sky-quill', name: 'Sky-Quill Launch', kind: 'launch', position: [26, 0, -151], radius: 22 },
  { id: 'lantern-grove', name: 'Lantern Grove', kind: 'grove', position: [0, 0, 105], radius: 34 },
];

export const WORLD_METADATA = {
  radius: TUNING.world.islandRadius,
  waterLevel: TUNING.world.waterLevel,
  sanctuary: SANCTUARY,
  spawns: PLAYER_SPAWNS,
  windZones: WIND_ZONES,
  windTunnels: WIND_TUNNELS,
  rails: GRIND_RAILS,
  ramps: RAMPS,
  routes: TRICK_ROUTES,
  minigameEntrances: MINIGAME_ENTRANCES,
  pickupSpawns: PICKUP_SPAWNS,
  landmarks: LANDMARKS,
} as const;

export function isInsideSanctuary(position: Pick<Vec3, 'x' | 'z'>): boolean {
  const dx = position.x - SANCTUARY.center[0];
  const dz = position.z - SANCTUARY.center[2];
  return dx * dx + dz * dz <= SANCTUARY.radius * SANCTUARY.radius;
}

export function windZoneAt(position: Pick<Vec3, 'x' | 'z'>): WindZoneDefinition {
  let nearest = WIND_ZONES[0];
  let nearestDistance = Number.POSITIVE_INFINITY;

  for (const zone of WIND_ZONES) {
    const dx = position.x - zone.center[0];
    const dz = position.z - zone.center[2];
    const distance = Math.hypot(dx, dz);
    if (distance <= zone.radius && distance < nearestDistance) {
      nearest = zone;
      nearestDistance = distance;
    }
  }

  return nearest;
}

export function nearestEntrance(position: Pick<Vec3, 'x' | 'z'>): MinigameEntranceDefinition | null {
  for (const entrance of MINIGAME_ENTRANCES) {
    if (Math.hypot(position.x - entrance.position[0], position.z - entrance.position[2]) <= entrance.radius) {
      return entrance;
    }
  }
  return null;
}
