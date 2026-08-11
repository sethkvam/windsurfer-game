import type { FireRequest, PlayerState, Vec3, WeaponId } from '../../../shared/src/index';
import { SERVER_TUNING, WEAPON_TUNING } from './constants';
import { distanceSquared, horizontalDistanceSquared, normalize } from './math';

export interface FireAuthorityState {
  lastFireAt: number;
  lastFireSequence: number;
}

export type FireValidation =
  | { ok: true; direction: Vec3 }
  | { ok: false; code: string; message: string };

export function isInSanctuary(position: Vec3): boolean {
  return horizontalDistanceSquared(position, { x: 0, y: position.y, z: 0 }) <= SERVER_TUNING.sanctuaryRadius ** 2;
}

export function validateFireRequest(
  player: PlayerState,
  request: FireRequest,
  authority: FireAuthorityState,
  now: number,
): FireValidation {
  if (player.health.eliminated) return denied('eliminated', 'Eliminated riders cannot fire.');
  if (isInSanctuary(player.transform.position)) return denied('sanctuary', 'Combat is quiet inside the sanctuary.');
  if (request.sequence <= authority.lastFireSequence) return denied('stale-fire', 'The firing sequence was already processed.');
  if (request.weapon !== player.inventory.selected) return denied('weapon-mismatch', 'The requested weapon is not selected.');
  if (Math.abs(now - request.clientTime) > SERVER_TUNING.maxClientClockSkewMs) return denied('stale-clock', 'The firing timestamp is outside the accepted window.');
  const weapon = player.inventory.weapons[request.weapon];
  if (weapon.reloadEndsAt !== null) return denied('reloading', 'The weapon is still reloading.');
  if (weapon.ammo <= 0) return denied('empty', 'The weapon is out of ammunition.');
  if (now - authority.lastFireAt < WEAPON_TUNING[request.weapon].cooldownMs) return denied('cooldown', 'The weapon is cooling down.');
  if (distanceSquared(request.origin, player.transform.position) > SERVER_TUNING.fireOriginTolerance ** 2) {
    return denied('invalid-origin', 'The shot origin is too far from the authoritative player position.');
  }
  const direction = normalize(request.direction);
  if (!direction) return denied('invalid-direction', 'The shot direction must be non-zero.');
  return { ok: true, direction };
}

function denied(code: string, message: string): FireValidation {
  return { ok: false, code, message };
}

export function canDamage(source: PlayerState, target: PlayerState): boolean {
  return source.identity.id !== target.identity.id
    && !source.health.eliminated
    && !target.health.eliminated
    && !isInSanctuary(source.transform.position)
    && !isInSanctuary(target.transform.position);
}

export function damageForWeapon(weapon: WeaponId, distance: number): number {
  const tuning = WEAPON_TUNING[weapon];
  if (weapon !== 'coral-scatter') return tuning.damage;
  const falloff = Math.max(0.35, 1 - distance / tuning.range);
  return Math.round(tuning.damage * falloff);
}
