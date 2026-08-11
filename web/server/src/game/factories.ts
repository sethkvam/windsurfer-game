import type {
  CosmeticColor,
  InventoryState,
  PickupState,
  PlayerState,
  WeaponId,
} from '../../../shared/src/index';
import { SERVER_TUNING, SPAWN_POINTS, WEAPON_TUNING } from './constants';

export function createInventory(): InventoryState {
  return {
    selected: 'zephyr-rifle',
    tailwindUntil: null,
    weapons: {
      'zephyr-rifle': createWeapon('zephyr-rifle'),
      'coral-scatter': createWeapon('coral-scatter'),
      'gale-orb': createWeapon('gale-orb'),
    },
  };
}

function createWeapon(id: WeaponId) {
  const tuning = WEAPON_TUNING[id];
  return { id, ammo: tuning.startingAmmo, reserve: tuning.startingReserve, reloadEndsAt: null };
}

export function createPlayer(
  id: string,
  name: string,
  color: CosmeticColor,
  isBot: boolean,
  spawnIndex: number,
): PlayerState {
  const spawn = SPAWN_POINTS[spawnIndex % SPAWN_POINTS.length];
  return {
    identity: { id, name, color, isBot },
    transform: {
      position: { ...spawn },
      rotation: { x: 0, y: 0, z: 0, w: 1 },
      velocity: { x: 0, y: 0, z: 0 },
      angularVelocity: { x: 0, y: 0, z: 0 },
    },
    movementMode: 'mounted',
    board: {
      sailAngle: 0,
      speed: 0,
      grounded: true,
      grinding: false,
      grindRailId: null,
      boostRemaining: 0,
      wipeoutRemaining: 0,
    },
    health: { current: SERVER_TUNING.maxHealth, max: SERVER_TUNING.maxHealth, eliminated: false, respawnAt: null },
    inventory: createInventory(),
    combo: { score: 0, multiplier: 1, flow: 0, active: false, lastTrickAt: 0 },
    score: 0,
    lastProcessedInput: -1,
  };
}

export function createPickups(now: number): PickupState[] {
  void now;
  return [
    { id: 'weapon-scatter-east', kind: 'weapon', weapon: 'coral-scatter', position: { x: 65, y: 1, z: 28 }, active: true, respawnAt: null },
    { id: 'weapon-orb-west', kind: 'weapon', weapon: 'gale-orb', position: { x: -72, y: 1, z: -18 }, active: true, respawnAt: null },
    { id: 'ammo-ruins', kind: 'ammo', position: { x: 112, y: 3, z: 52 }, active: true, respawnAt: null },
    { id: 'ammo-cove', kind: 'ammo', position: { x: -98, y: 1, z: 74 }, active: true, respawnAt: null },
    { id: 'health-cliff', kind: 'health', position: { x: 44, y: 18, z: -121 }, active: true, respawnAt: null },
    { id: 'tailwind-cave', kind: 'tailwind', position: { x: -134, y: 6, z: -86 }, active: true, respawnAt: null },
  ];
}
