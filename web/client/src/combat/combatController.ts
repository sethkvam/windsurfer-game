import { weaponIds, type FireRequest, type PlayerState, type Vec3, type WeaponId } from '../../../shared/src/index';
import { aimDirection, type WindfallNetworkClient } from './networkClient';

export class CombatController {
  private fireSequence = 0;

  constructor(private readonly network: WindfallNetworkClient) {}

  fire(player: PlayerState, yaw: number, pitch: number, origin?: Vec3): FireRequest | null {
    if (player.health.eliminated) return null;
    const request: FireRequest = {
      sequence: this.fireSequence++,
      weapon: player.inventory.selected,
      origin: origin ?? player.transform.position,
      direction: aimDirection(yaw, pitch),
      clientTime: Date.now(),
    };
    this.network.fire(request);
    return request;
  }

  reload(): void {
    this.network.reload();
  }

  select(weapon: WeaponId): void {
    this.network.selectWeapon(weapon);
  }

  selectByNumber(key: string): WeaponId | null {
    const index = Number.parseInt(key, 10) - 1;
    const weapon = weaponIds[index];
    if (!weapon) return null;
    this.select(weapon);
    return weapon;
  }

  cycle(current: WeaponId, direction: 1 | -1): WeaponId {
    const currentIndex = weaponIds.indexOf(current);
    const nextIndex = (currentIndex + direction + weaponIds.length) % weaponIds.length;
    const weapon = weaponIds[nextIndex];
    this.select(weapon);
    return weapon;
  }
}
