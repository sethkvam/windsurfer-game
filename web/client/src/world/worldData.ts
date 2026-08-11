import type { MinigameKind, PickupKind, Vec3, WeaponId } from '../../../shared/src/contracts';
import {
  OPEN_WORLD_MOVEMENT_RAMPS,
  OPEN_WORLD_MOVEMENT_RAILS,
  OPEN_WORLD_MOVEMENT_WIND_ZONES,
} from '../../../shared/src/simulation/openWorld';
import { TUNING } from '../core/tuning';
import { createPerimeterRoutePoints, polylineLength } from './routeGeometry';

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

export interface ScenicRouteDefinition extends RouteDefinition {
  kind: 'wind-current' | 'shortcut' | 'launch-rail';
  assumedSpeed: number;
  railIds: readonly string[];
  rampIds: readonly string[];
}

export interface RouteBeaconDefinition {
  id: string;
  name: string;
  position: WorldPoint;
  color: string;
  height: number;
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

const WIND_ZONE_PRESENTATION: Record<string, { name: string; color: string }> = {
  'sanctuary-breath': { name: 'Sanctuary Breath', color: '#f4dfad' },
  'sunward-reach': { name: 'Sunward Reach', color: '#79d6d1' },
  'violet-squall': { name: 'Violet Squall', color: '#b49bdb' },
  'bellwater-draft': { name: 'Bellwater Draft', color: '#7fc8ed' },
  'coral-crosswind': { name: 'Coral Crosswind', color: '#e7796f' },
};

export const WIND_ZONES: readonly WindZoneDefinition[] = OPEN_WORLD_MOVEMENT_WIND_ZONES.map((zone) => ({
  id: zone.id,
  name: WIND_ZONE_PRESENTATION[zone.id]?.name ?? zone.id,
  center: toWorldPoint(zone.center),
  radius: zone.radius,
  direction: toWorldPoint(zone.direction),
  strength: zone.strength,
  color: WIND_ZONE_PRESENTATION[zone.id]?.color ?? '#f4dfad',
}));

const CORE_WIND_TUNNELS: readonly WindTunnelDefinition[] = [
  { id: 'arch-thread', name: 'Arch Thread', radius: 15, boost: 1.3, points: [[45, 4, 45], [85, 7, 65], [130, 12, 75], [177, 9, 58]] },
  { id: 'falls-rise', name: 'Falls Rise', radius: 14, boost: 1.42, points: [[-5, 3, -65], [-15, 9, -105], [-28, 17, -151], [-40, 28, -202]] },
  { id: 'storm-needle', name: 'Storm Needle', radius: 13, boost: 1.5, points: [[-65, 3, -34], [-112, 9, -54], [-167, 18, -47], [-221, 13, -18]] },
];

export const FARWAKE_PERIMETER_POINTS = createPerimeterRoutePoints({
  baseRadius: 292,
  radialDrift: 27,
  radialRipple: 8,
  subdivisions: 96,
  turns: 2,
});

const FARWAKE_EAST_GATE = FARWAKE_PERIMETER_POINTS[0];
const FARWAKE_WEST_GATE = FARWAKE_PERIMETER_POINTS[24];
const FARWAKE_MOONSPINE_ENTRY = FARWAKE_PERIMETER_POINTS[23];
const FARWAKE_MOONSPINE_EXIT = FARWAKE_PERIMETER_POINTS[25];

export const CORAL_COURT_SHORTCUT_POINTS: readonly WorldPoint[] = [
  FARWAKE_EAST_GATE,
  [246, 3, 6],
  [174, 4, 11],
  [132, 7, 35],
  [82, 10, 72],
  [12, 5, 104],
  [-42, 6, 112],
  [-92, 6, 119],
  [-177, 5, 93],
  [-220, 4, 50],
  FARWAKE_WEST_GATE,
];

export const MOONSPINE_QUILL_POINTS: readonly WorldPoint[] = [
  FARWAKE_MOONSPINE_ENTRY,
  [-264, 5, 55],
  [-238, 11, 43],
  [-207, 23, 34],
  [-181, 18, 23],
  [-235, 10, -2],
  FARWAKE_MOONSPINE_EXIT,
];

export const WIND_TUNNELS: readonly WindTunnelDefinition[] = [
  ...CORE_WIND_TUNNELS,
  {
    id: 'farwake-current-flow',
    name: 'Farwake Grand Current',
    radius: 22,
    boost: 1.24,
    points: FARWAKE_PERIMETER_POINTS,
  },
  {
    id: 'coral-court-draft',
    name: 'Coral Court Draft',
    radius: 15,
    boost: 1.34,
    points: CORAL_COURT_SHORTCUT_POINTS,
  },
];

const RAIL_NAMES: Record<string, string> = {
  'golden-reed': 'Golden Reed',
  'ruin-ribbon': 'Ruin Ribbon',
  'coral-spine': 'Coral Spine',
  'falls-thread': 'Falls Thread',
  'coral-court-ribbon': 'Coral Court Ribbon',
  'ink-court-ribbon': 'Ink Court Ribbon',
  'moonspine-rise': 'Moonspine Rise',
  'moonspine-crown': 'Moonspine Crown',
  'moonspine-fall': 'Moonspine Fall',
  'moonspine-home': 'Moonspine Home Line',
};

export const GRIND_RAILS: readonly RailDefinition[] = OPEN_WORLD_MOVEMENT_RAILS.map((rail) => ({
  id: rail.id,
  name: RAIL_NAMES[rail.id] ?? rail.id,
  start: toWorldPoint(rail.start),
  end: toWorldPoint(rail.end),
  magical: rail.magical ?? false,
}));

const RAMP_PRESENTATION: Record<string, { rotationY: number; scale: WorldPoint }> = {
  'east-shell': { rotationY: -0.2, scale: [18, 4, 11] },
  'storm-fin': { rotationY: 1.1, scale: [17, 5, 10] },
  'coral-lip': { rotationY: -0.7, scale: [20, 4, 12] },
  'bellwater-step': { rotationY: 2.8, scale: [15, 4, 9] },
  'coral-court-entry': { rotationY: -1.48, scale: [19, 4, 11] },
  'ink-court-return': { rotationY: -1.22, scale: [18, 4, 10] },
  'moonspine-launch': { rotationY: -1.94, scale: [20, 5, 11] },
};

export const RAMPS: readonly RampDefinition[] = OPEN_WORLD_MOVEMENT_RAMPS.map((ramp) => ({
  id: ramp.id,
  position: toWorldPoint(ramp.center),
  rotationY: RAMP_PRESENTATION[ramp.id]?.rotationY ?? 0,
  scale: RAMP_PRESENTATION[ramp.id]?.scale ?? [ramp.radius * 2, 4, ramp.radius * 1.2],
}));

export const CORE_TRICK_ROUTES: readonly RouteDefinition[] = [
  { id: 'sun-ink-loop', name: 'Sun-Ink Loop', difficulty: 1, color: '#e4bb67', points: [[52, 1, -10], [90, 2, -26], [130, 5, -42], [169, 2, -4], [128, 1, 28], [78, 1, 18]] },
  { id: 'violet-needle-run', name: 'Violet Needle Run', difficulty: 3, color: '#9a78c0', points: [[-62, 1, -18], [-106, 4, -44], [-161, 10, -52], [-211, 6, -18], [-174, 2, 35], [-114, 1, 26]] },
  { id: 'coral-calligraphy', name: 'Coral Calligraphy', difficulty: 2, color: '#d9645d', points: [[18, 1, 76], [38, 2, 121], [75, 5, 164], [117, 2, 209], [67, 1, 229], [25, 1, 184]] },
];

export const SCENIC_ROUTES: readonly ScenicRouteDefinition[] = [
  {
    id: 'farwake-grand-current',
    name: 'Farwake Grand Current',
    difficulty: 2,
    color: '#5bc4c4',
    points: FARWAKE_PERIMETER_POINTS,
    kind: 'wind-current',
    assumedSpeed: 30,
    railIds: [],
    rampIds: [],
  },
  {
    id: 'coral-court-underpass',
    name: 'Coral Court Underpass',
    difficulty: 2,
    color: '#ed806d',
    points: CORAL_COURT_SHORTCUT_POINTS,
    kind: 'shortcut',
    assumedSpeed: 30,
    railIds: ['coral-court-ribbon', 'ink-court-ribbon'],
    rampIds: ['coral-court-entry', 'ink-court-return'],
  },
  {
    id: 'moonspine-quill-line',
    name: 'Moonspine Quill Line',
    difficulty: 3,
    color: '#d8b95c',
    points: MOONSPINE_QUILL_POINTS,
    kind: 'launch-rail',
    assumedSpeed: 30,
    railIds: ['moonspine-rise', 'moonspine-crown', 'moonspine-fall', 'moonspine-home'],
    rampIds: ['moonspine-launch'],
  },
];

export const TRICK_ROUTES: readonly RouteDefinition[] = [...CORE_TRICK_ROUTES, ...SCENIC_ROUTES];

export const ROUTE_BEACONS: readonly RouteBeaconDefinition[] = [
  { id: 'east-farwake-spire', name: 'East Farwake Spire', position: [326, 0, 0], color: '#66d2d0', height: 28 },
  { id: 'north-farwake-spire', name: 'North Farwake Spire', position: [0, 0, 326], color: '#efe0ae', height: 35 },
  { id: 'west-farwake-spire', name: 'West Farwake Spire', position: [-326, 0, 0], color: '#a989d1', height: 31 },
  { id: 'south-farwake-spire', name: 'South Farwake Spire', position: [0, 0, -326], color: '#ed806d', height: 33 },
  { id: 'coral-court-beacon', name: 'Coral Court Beacon', position: [111, 0, 52], color: '#ed806d', height: 21 },
  { id: 'moonspine-quill', name: 'Moonspine Quill', position: [-207, 0, 34], color: '#d8b95c', height: 40 },
];

export const SCENIC_CIRCUIT = {
  id: 'farwake-scenic-circuit',
  segmentIds: ['farwake-grand-current', 'coral-court-underpass', 'moonspine-quill-line'],
  primaryDistance: polylineLength(FARWAKE_PERIMETER_POINTS),
  totalDistance: SCENIC_ROUTES.reduce((total, route) => total + polylineLength(route.points), 0),
  assumedSpeed: 30,
  expectedSeconds: SCENIC_ROUTES.reduce((total, route) => total + polylineLength(route.points), 0) / 30,
} as const;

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
  scenicRoutes: SCENIC_ROUTES,
  scenicCircuit: SCENIC_CIRCUIT,
  routeBeacons: ROUTE_BEACONS,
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

function toWorldPoint(value: Vec3): WorldPoint {
  return [value.x, value.y, value.z];
}
