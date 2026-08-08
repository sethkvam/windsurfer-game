import type { MatchState, PlayerState, ServerEvent, Vec3 } from '../../../../shared/src';
import { STORM_CROWN_RULES, stormHazardsAt, stormZoneAt, type StormHazardKind, type StormHazardState } from './rules';
import type { ActivityKnockback, ActivityPlayers, ActivityUpdate } from './types';

export interface StormCrownOptions {
  countdownMs?: number;
  durationMs?: number;
  pointsPerSecond?: number;
  zoneRadius?: number;
}

export class StormCrownController {
  private readonly countdownMs: number;
  private readonly durationMs: number;
  private readonly pointsPerSecond: number;
  private readonly zoneRadius: number;
  private match: MatchState = idleMatch();
  private participants = new Set<string>();
  private lastStepAt = 0;
  private lastHazardAt = 0;
  private readonly appliedHazards = new Set<string>();

  constructor(options: StormCrownOptions = {}) {
    this.countdownMs = options.countdownMs ?? STORM_CROWN_RULES.countdownMs;
    this.durationMs = options.durationMs ?? STORM_CROWN_RULES.durationMs;
    this.pointsPerSecond = options.pointsPerSecond ?? STORM_CROWN_RULES.pointsPerSecond;
    this.zoneRadius = options.zoneRadius ?? STORM_CROWN_RULES.zoneRadius;
  }

  start(players: ActivityPlayers, now: number): ActivityUpdate {
    const riders = [...players].filter((player) => !player.health.eliminated);
    const startedAt = now + this.countdownMs;
    this.participants = new Set(riders.map((rider) => rider.identity.id));
    this.appliedHazards.clear();
    this.lastStepAt = startedAt;
    this.lastHazardAt = startedAt;
    this.match = {
      mode: 'storm-crown',
      phase: 'countdown',
      startedAt,
      endsAt: startedAt + this.durationMs,
      scores: Object.fromEntries(riders.map((rider) => [rider.identity.id, 0])),
      winnerId: null,
    };
    return this.changedUpdate([]);
  }

  rematch(players: ActivityPlayers, now: number): ActivityUpdate {
    if (this.match.phase !== 'results') return unchangedUpdate(this.match);
    return this.start(players, now);
  }

  step(players: ActivityPlayers, now: number): ActivityUpdate {
    if (this.match.phase === 'idle' || this.match.phase === 'results') return unchangedUpdate(this.match);
    const startedAt = this.match.startedAt;
    if (startedAt === null) return unchangedUpdate(this.match);
    let changed = false;
    let lifecycleChanged = false;
    if (this.match.phase === 'countdown') {
      if (now < startedAt) return unchangedUpdate(this.match);
      this.match.phase = 'active';
      this.lastStepAt = startedAt;
      changed = true;
      lifecycleChanged = true;
    }
    const endsAt = startedAt + this.durationMs;
    const scoreUntil = Math.min(now, endsAt);
    const dt = Math.max(0, Math.min(0.25, (scoreUntil - this.lastStepAt) / 1_000));
    this.lastStepAt = scoreUntil;
    const riders = [...players].filter((player) => this.participants.has(player.identity.id));
    const zone = stormZoneAt(startedAt, scoreUntil);
    if (dt > 0) {
      for (const rider of riders) {
        if (rider.health.eliminated || !insideHill(rider, zone, this.zoneRadius)) continue;
        this.match.scores[rider.identity.id] = roundScore((this.match.scores[rider.identity.id] ?? 0) + dt * this.pointsPerSecond);
        changed = true;
      }
    }
    const knockbacks = this.collectHazards(riders, startedAt, now);
    if (now >= endsAt) {
      this.finish(endsAt);
      return this.changedUpdate(knockbacks);
    }
    if (!changed && knockbacks.length === 0) return unchangedUpdate(this.match);
    return this.stateUpdate(knockbacks, lifecycleChanged);
  }

  getMatch(): MatchState {
    return structuredClone(this.match);
  }

  removePlayer(playerId: string): void {
    this.participants.delete(playerId);
    delete this.match.scores[playerId];
    if (this.match.winnerId === playerId) this.match.winnerId = null;
  }

  getHazards(now: number): readonly StormHazardState[] {
    return this.match.startedAt === null ? [] : stormHazardsAt(this.match.startedAt, now);
  }

  private collectHazards(players: readonly PlayerState[], startedAt: number, now: number): ActivityKnockback[] {
    const knockbacks: ActivityKnockback[] = [];
    for (const kind of ['gust', 'wave'] as const) {
      const period = kind === 'gust' ? STORM_CROWN_RULES.gustPeriodMs : STORM_CROWN_RULES.wavePeriodMs;
      const firstImpact = Math.max(1, Math.floor((this.lastHazardAt - startedAt) / period) + 1);
      const lastImpact = Math.floor((now - startedAt) / period);
      for (let impactNumber = firstImpact; impactNumber <= lastImpact; impactNumber += 1) {
        const sequence = impactNumber - 1;
        const key = `${kind}:${sequence}`;
        if (this.appliedHazards.has(key)) continue;
        this.appliedHazards.add(key);
        const hazard = stormHazardsAt(startedAt, startedAt + impactNumber * period).find((entry) => entry.kind === kind);
        if (!hazard) continue;
        for (const player of players) {
          if (player.health.eliminated) continue;
          knockbacks.push({
            playerId: player.identity.id,
            impulse: hazardImpulse(hazard.kind, hazard.direction),
            source: hazard.kind === 'gust' ? 'storm-gust' : 'storm-wave',
          });
        }
      }
    }
    this.lastHazardAt = Math.max(this.lastHazardAt, now);
    return knockbacks;
  }

  private finish(endsAt: number): void {
    const highScore = Math.max(0, ...Object.values(this.match.scores));
    const winners = Object.entries(this.match.scores).filter(([, score]) => score === highScore);
    this.match.phase = 'results';
    this.match.endsAt = endsAt;
    this.match.winnerId = winners.length === 1 ? winners[0][0] : null;
  }

  private changedUpdate(knockbacks: ActivityKnockback[]): ActivityUpdate {
    return this.stateUpdate(knockbacks, true);
  }

  private stateUpdate(knockbacks: ActivityKnockback[], emitEvent: boolean): ActivityUpdate {
    const match = structuredClone(this.match);
    const events: ServerEvent[] = emitEvent ? [{ type: 'mode', match: structuredClone(match) }] : [];
    return { match, events, knockbacks };
  }
}

function idleMatch(): MatchState {
  return { mode: 'storm-crown', phase: 'idle', startedAt: null, endsAt: null, scores: {}, winnerId: null };
}

function unchangedUpdate(match: MatchState): ActivityUpdate {
  return { match: structuredClone(match), events: [], knockbacks: [] };
}

function roundScore(score: number): number {
  return Math.round(score * 10) / 10;
}

function insideHill(player: PlayerState, center: Vec3, radius: number): boolean {
  const dx = player.transform.position.x - center.x;
  const dz = player.transform.position.z - center.z;
  return dx * dx + dz * dz <= radius * radius;
}

function hazardImpulse(kind: StormHazardKind, direction: Vec3): Vec3 {
  const magnitude = kind === 'gust' ? STORM_CROWN_RULES.gustImpulse : STORM_CROWN_RULES.waveImpulse;
  return { x: direction.x * magnitude, y: direction.y * magnitude, z: direction.z * magnitude };
}
