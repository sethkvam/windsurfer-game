import type { WeaponId } from '../../../shared/src/index';

export interface WeaponTuning {
  magazine: number;
  startingAmmo: number;
  startingReserve: number;
  pickupAmmo: number;
  damage: number;
  cooldownMs: number;
  reloadMs: number;
  range: number;
  knockback: number;
  projectileSpeed: number | null;
}

export const SERVER_TUNING = {
  tickHz: 30,
  snapshotHz: 20,
  sanctuaryRadius: 52,
  pickupRadius: 7,
  pickupRespawnMs: 15_000,
  respawnMs: 3_000,
  maxHealth: 100,
  mounted: {
    maxSpeed: 44,
    acceleration: 19,
    turnRate: 1.9,
    jumpSpeed: 12,
    gravity: 24,
  },
  onFoot: {
    maxSpeed: 8,
    acceleration: 32,
    jumpSpeed: 8,
    gravity: 24,
  },
  fireOriginTolerance: 8,
  maxClientClockSkewMs: 30_000,
} as const;

export const WEAPON_TUNING: Record<WeaponId, WeaponTuning> = {
  'zephyr-rifle': {
    magazine: 8,
    startingAmmo: 8,
    startingReserve: 16,
    pickupAmmo: 12,
    damage: 34,
    cooldownMs: 360,
    reloadMs: 1_250,
    range: 170,
    knockback: 5,
    projectileSpeed: null,
  },
  'coral-scatter': {
    magazine: 4,
    startingAmmo: 0,
    startingReserve: 0,
    pickupAmmo: 8,
    damage: 58,
    cooldownMs: 760,
    reloadMs: 1_600,
    range: 34,
    knockback: 11,
    projectileSpeed: null,
  },
  'gale-orb': {
    magazine: 3,
    startingAmmo: 0,
    startingReserve: 0,
    pickupAmmo: 6,
    damage: 20,
    cooldownMs: 900,
    reloadMs: 1_850,
    range: 120,
    knockback: 25,
    projectileSpeed: 28,
  },
};

export const SPAWN_POINTS = [
  { x: -8, y: 1, z: -6 },
  { x: 8, y: 1, z: -6 },
  { x: -12, y: 1, z: 8 },
  { x: 12, y: 1, z: 8 },
  { x: 0, y: 1, z: -16 },
  { x: 0, y: 1, z: 16 },
  { x: -18, y: 1, z: 0 },
  { x: 18, y: 1, z: 0 },
] as const;
