import type { PlayerIdentity, PlayerState } from '../../../shared/src/index';

export function botDisplayName(identity: PlayerIdentity): string {
  return identity.isBot ? `${identity.name} · wind echo` : identity.name;
}

export function botCount(players: Record<string, PlayerState>): number {
  return Object.values(players).filter((player) => player.identity.isBot).length;
}

export function isSoloWithCompanion(players: Record<string, PlayerState>): boolean {
  const roster = Object.values(players);
  return roster.filter((player) => !player.identity.isBot).length === 1 && roster.some((player) => player.identity.isBot);
}

