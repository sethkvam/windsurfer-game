import type { MatchState, PlayerState, ServerEvent } from '../../../../shared/src';
import { GALE_RUN_ROUTE, GALE_RUN_RULES, type GaleCheckpoint } from './rules';
import type { ActivityPlayers, ActivityUpdate, SessionLeaderboardEntry } from './types';

interface RiderProgress {
  nextCheckpoint: number;
  penaltyMs: number;
  finishMs: number | null;
  inside: Set<number>;
  penalizedEntries: Set<string>;
}

export interface GaleRunOptions {
  route?: readonly GaleCheckpoint[];
  countdownMs?: number;
  maximumDurationMs?: number;
  missedCheckpointPenaltyMs?: number;
}

const emptyUpdate = (match: MatchState): ActivityUpdate => ({ match: structuredClone(match), events: [], knockbacks: [] });

export class GaleRunController {
  readonly route: readonly GaleCheckpoint[];
  private readonly countdownMs: number;
  private readonly maximumDurationMs: number;
  private readonly missedCheckpointPenaltyMs: number;
  private readonly progress = new Map<string, RiderProgress>();
  private readonly sessionBestMs = new Map<string, number>();
  private match: MatchState = idleMatch();

  constructor(options: GaleRunOptions = {}) {
    this.route = options.route ?? GALE_RUN_ROUTE;
    if (this.route.length < 2) throw new Error('Gale Run requires at least two checkpoints.');
    this.countdownMs = options.countdownMs ?? GALE_RUN_RULES.countdownMs;
    this.maximumDurationMs = options.maximumDurationMs ?? GALE_RUN_RULES.maximumDurationMs;
    this.missedCheckpointPenaltyMs = options.missedCheckpointPenaltyMs ?? GALE_RUN_RULES.missedCheckpointPenaltyMs;
  }

  start(players: ActivityPlayers, now: number): ActivityUpdate {
    const riders = [...players].filter((player) => !player.health.eliminated);
    const startedAt = now + this.countdownMs;
    this.progress.clear();
    for (const rider of riders) this.progress.set(rider.identity.id, freshProgress());
    this.match = {
      mode: 'gale-run',
      phase: 'countdown',
      startedAt,
      endsAt: startedAt + this.maximumDurationMs,
      scores: Object.fromEntries(riders.map((rider) => [rider.identity.id, 0])),
      winnerId: null,
    };
    return this.changedUpdate();
  }

  rematch(players: ActivityPlayers, now: number): ActivityUpdate {
    if (this.match.phase !== 'results') return emptyUpdate(this.match);
    return this.start(players, now);
  }

  step(players: ActivityPlayers, now: number): ActivityUpdate {
    if (this.match.phase === 'idle' || this.match.phase === 'results') return emptyUpdate(this.match);
    const startedAt = this.match.startedAt;
    if (startedAt === null) return emptyUpdate(this.match);
    let changed = false;
    if (this.match.phase === 'countdown') {
      if (now < startedAt) return emptyUpdate(this.match);
      this.match.phase = 'active';
      changed = true;
    }

    const playerById = new Map([...players].map((player) => [player.identity.id, player]));
    for (const [playerId, rider] of this.progress) {
      if (rider.finishMs !== null) continue;
      const player = playerById.get(playerId);
      if (!player || player.health.eliminated) continue;
      const currentlyInside = new Set<number>();
      for (let index = 0; index < this.route.length; index += 1) {
        if (insideCheckpoint(player, this.route[index])) currentlyInside.add(index);
      }
      const expected = rider.nextCheckpoint;
      if (currentlyInside.has(expected) && !rider.inside.has(expected)) {
        rider.nextCheckpoint += 1;
        this.match.scores[playerId] = rider.nextCheckpoint;
        changed = true;
        if (rider.nextCheckpoint === this.route.length) {
          rider.finishMs = Math.max(0, now - startedAt) + rider.penaltyMs;
          const previousBest = this.sessionBestMs.get(playerId);
          if (previousBest === undefined || rider.finishMs < previousBest) this.sessionBestMs.set(playerId, rider.finishMs);
        }
      } else {
        for (const index of currentlyInside) {
          if (index <= expected || rider.inside.has(index)) continue;
          const penaltyKey = `${expected}:${index}`;
          if (rider.penalizedEntries.has(penaltyKey)) continue;
          rider.penalizedEntries.add(penaltyKey);
          rider.penaltyMs += (index - expected) * this.missedCheckpointPenaltyMs;
          changed = true;
        }
      }
      rider.inside = currentlyInside;
    }

    const deadline = startedAt + this.maximumDurationMs;
    const allFinished = this.progress.size > 0 && [...this.progress.values()].every((rider) => rider.finishMs !== null);
    if (allFinished || now >= deadline) {
      this.finish(now);
      return this.changedUpdate();
    }
    return changed ? this.changedUpdate() : emptyUpdate(this.match);
  }

  getMatch(): MatchState {
    return structuredClone(this.match);
  }

  removePlayer(playerId: string): void {
    this.progress.delete(playerId);
    this.sessionBestMs.delete(playerId);
    delete this.match.scores[playerId];
    if (this.match.winnerId === playerId) this.match.winnerId = null;
  }

  getLeaderboard(): SessionLeaderboardEntry[] {
    return [...this.sessionBestMs]
      .sort((left, right) => left[1] - right[1] || left[0].localeCompare(right[0]))
      .map(([playerId, score], index) => ({ playerId, score, rank: index + 1 }));
  }

  getProgress(playerId: string): Readonly<Omit<RiderProgress, 'inside' | 'penalizedEntries'>> | null {
    const rider = this.progress.get(playerId);
    return rider ? { nextCheckpoint: rider.nextCheckpoint, penaltyMs: rider.penaltyMs, finishMs: rider.finishMs } : null;
  }

  private finish(now: number): void {
    const startedAt = this.match.startedAt ?? now;
    for (const [playerId, rider] of this.progress) {
      if (rider.finishMs === null) {
        const missed = this.route.length - rider.nextCheckpoint;
        rider.finishMs = this.maximumDurationMs + rider.penaltyMs + missed * this.missedCheckpointPenaltyMs;
      }
    }
    const roundScores = Object.fromEntries([...this.progress].map(([id, rider]) => [id, rider.finishMs ?? this.maximumDurationMs]));
    const lowest = Math.min(...Object.values(roundScores));
    const winners = Object.entries(roundScores).filter(([, score]) => score === lowest);
    this.match = {
      mode: 'gale-run',
      phase: 'results',
      startedAt,
      endsAt: Math.min(now, startedAt + this.maximumDurationMs),
      scores: Object.fromEntries([...this.progress.keys()].map((id) => [id, this.sessionBestMs.get(id) ?? roundScores[id]])),
      winnerId: winners.length === 1 ? winners[0][0] : null,
    };
  }

  private changedUpdate(): ActivityUpdate {
    const match = structuredClone(this.match);
    const event: ServerEvent = { type: 'mode', match: structuredClone(match) };
    return { match, events: [event], knockbacks: [] };
  }
}

function freshProgress(): RiderProgress {
  return { nextCheckpoint: 0, penaltyMs: 0, finishMs: null, inside: new Set(), penalizedEntries: new Set() };
}

function idleMatch(): MatchState {
  return { mode: 'gale-run', phase: 'idle', startedAt: null, endsAt: null, scores: {}, winnerId: null };
}

function insideCheckpoint(player: PlayerState, checkpoint: GaleCheckpoint): boolean {
  const { position } = player.transform;
  const dx = position.x - checkpoint.position.x;
  const dz = position.z - checkpoint.position.z;
  const vertical = Math.abs(position.y - checkpoint.position.y);
  return dx * dx + dz * dz <= checkpoint.radius * checkpoint.radius && vertical <= checkpoint.radius * 1.5;
}
