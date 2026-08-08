import type { MatchState, PlayerState, ServerEvent, Vec3 } from '../../../../shared/src';

export type OpenWorldActivityMode = 'gale-run' | 'storm-crown';

export interface ActivityKnockback {
  playerId: string;
  impulse: Vec3;
  source: 'storm-gust' | 'storm-wave';
}

export interface ActivityUpdate {
  match: MatchState;
  events: ServerEvent[];
  knockbacks: ActivityKnockback[];
}

export interface SessionLeaderboardEntry {
  playerId: string;
  score: number;
  rank: number;
}

export type ActivityPlayers = Iterable<PlayerState>;
