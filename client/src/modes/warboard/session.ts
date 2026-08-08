import type { PlayerState, WarboardTeam } from '../../../../shared/src/index';

/** Matches the server integration contract: first human is Sun, second human is Storm. */
export function inferWarboardTeam(players: PlayerState[], localPlayerId: string): WarboardTeam | null {
  const humans = players.filter((player) => !player.identity.isBot);
  const index = humans.findIndex((player) => player.identity.id === localPlayerId);
  if (index === 0) return 'sun';
  if (index === 1) return 'storm';
  return null;
}
