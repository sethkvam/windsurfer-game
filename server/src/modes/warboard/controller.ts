import type {
  ClientMessage,
  ServerEvent,
  WarboardDuelResult,
  WarboardMove,
  WarboardPiece,
  WarboardPieceKind,
  WarboardState,
  WarboardTeam,
  WeaponId,
} from '../../../../shared/src/index';
import {
  allLegalMoves,
  createInitialState,
  manhattan,
  opposingTeam,
  validateMove,
} from './rules';

export const WARBOARD_TUNING = {
  turnDurationMs: 20_000,
  duelDurationMs: 15_000,
  botThinkMs: 450,
  arenaRadius: 7,
} as const;

interface PieceDuelProfile {
  health: number;
  speed: number;
  weapon: WeaponId;
  damage: number;
  range: number;
  cooldownMs: number;
  aimCone: number;
  knockback: number;
}

export const DUEL_PROFILES: Record<WarboardPieceKind, PieceDuelProfile> = {
  crown: { health: 110, speed: 4.8, weapon: 'zephyr-rifle', damage: 24, range: 20, cooldownMs: 650, aimCone: 0.16, knockback: 0.25 },
  rider: { health: 90, speed: 7.2, weapon: 'coral-scatter', damage: 34, range: 6.2, cooldownMs: 760, aimCone: 0.52, knockback: 0.7 },
  gust: { health: 78, speed: 6.2, weapon: 'gale-orb', damage: 21, range: 16, cooldownMs: 920, aimCone: 0.24, knockback: 1.5 },
  reef: { health: 145, speed: 3.8, weapon: 'zephyr-rifle', damage: 18, range: 18, cooldownMs: 720, aimCone: 0.19, knockback: 0.2 },
};

export interface WarboardParticipant {
  playerId: string;
  team: WarboardTeam;
  isBot: boolean;
}

export interface WarboardControllerOptions {
  sun: Omit<WarboardParticipant, 'team'>;
  storm?: Omit<WarboardParticipant, 'team'>;
  now?: number;
  turnDurationMs?: number;
  duelDurationMs?: number;
  botThinkMs?: number;
  /** Trusted server seam for restoring a non-dueling match or constructing focused scenarios. */
  initialState?: WarboardState;
}

export interface WarboardUpdate {
  state: WarboardState;
  events: ServerEvent[];
  changed: boolean;
  error?: { code: string; message: string };
}

interface DuelInput {
  moveX: number;
  moveY: number;
  fire: boolean;
  aimYaw: number;
}

interface DuelFighter {
  pieceId: string;
  team: WarboardTeam;
  x: number;
  z: number;
  health: number;
  nextFireAt: number;
  lastInputAt: number;
  input: DuelInput;
}

interface DuelRuntime {
  attacker: DuelFighter;
  defender: DuelFighter;
  contestedSquare: { x: number; y: number };
  lastStepAt: number;
}

export class WarboardController {
  private readonly participants: Record<WarboardTeam, WarboardParticipant>;
  private readonly turnDurationMs: number;
  private readonly duelDurationMs: number;
  private readonly botThinkMs: number;
  private state: WarboardState;
  private duelRuntime: DuelRuntime | null = null;
  private botActionAt: number;

  constructor(options: WarboardControllerOptions) {
    const now = options.now ?? Date.now();
    this.turnDurationMs = options.turnDurationMs ?? WARBOARD_TUNING.turnDurationMs;
    this.duelDurationMs = options.duelDurationMs ?? WARBOARD_TUNING.duelDurationMs;
    this.botThinkMs = options.botThinkMs ?? WARBOARD_TUNING.botThinkMs;
    this.participants = {
      sun: { ...options.sun, team: 'sun' },
      storm: options.storm
        ? { ...options.storm, team: 'storm' }
        : { playerId: 'warboard-bot-storm', team: 'storm', isBot: true },
    };
    this.state = options.initialState ? structuredClone(options.initialState) : createInitialState(now, this.turnDurationMs);
    if (this.state.duel) throw new Error('Restored Warboard state cannot contain an in-progress duel.');
    this.botActionAt = now + this.botThinkMs;
  }

  getState(): WarboardState {
    return structuredClone(this.state);
  }

  getParticipants(): WarboardParticipant[] {
    return structuredClone(Object.values(this.participants));
  }

  /** Lobby/disconnection seam. Seating never changes pieces, health, or the active turn. */
  seat(team: WarboardTeam, playerId: string, isBot = false): void {
    this.participants[team] = { team, playerId, isBot };
  }

  replaceDisconnectedPlayer(playerId: string): WarboardTeam | null {
    const participant = this.participantFor(playerId);
    if (!participant) return null;
    this.seat(participant.team, `warboard-bot-${participant.team}`, true);
    return participant.team;
  }

  teamForPlayer(playerId: string): WarboardTeam | null {
    return Object.values(this.participants).find((participant) => participant.playerId === playerId)?.team ?? null;
  }

  winnerPlayerId(): string | null {
    return this.state.winner ? this.participants[this.state.winner].playerId : null;
  }

  handleMove(playerId: string, move: WarboardMove, now = Date.now()): WarboardUpdate {
    const participant = this.participantFor(playerId);
    if (!participant) return this.failure('not-a-player', 'This rider is not seated at the Warboard.');
    if (participant.isBot) return this.failure('bot-controlled', 'Bot turns are controlled by the server.');
    if (!this.state.duel && !this.state.winner && now >= this.state.turnEndsAt) {
      return this.failure('turn-expired', 'The turn timer has expired; the server is choosing the move.');
    }
    return this.applyMove(participant.team, move, now);
  }

  handleDuelInput(
    playerId: string,
    input: Extract<ClientMessage, { type: 'warboard-duel-input' }>,
    now = Date.now(),
  ): WarboardUpdate {
    if (!this.duelRuntime || !this.state.duel) return this.failure('no-duel', 'There is no active Warboard duel.');
    if (now >= this.state.duel.endsAt) return this.failure('duel-expired', 'The duel timer has elapsed.');
    const participant = this.participantFor(playerId);
    if (!participant) return this.failure('not-a-player', 'This rider is not seated at the Warboard.');
    if (participant.isBot) return this.failure('bot-controlled', 'Bot duel input is controlled by the server.');
    const fighter = this.duelRuntime.attacker.team === participant.team
      ? this.duelRuntime.attacker
      : this.duelRuntime.defender.team === participant.team
        ? this.duelRuntime.defender
        : null;
    if (!fighter) return this.failure('not-in-duel', 'Your team is not part of this duel.');
    fighter.input = {
      moveX: clamp(input.moveX, -1, 1),
      moveY: clamp(input.moveY, -1, 1),
      fire: input.fire,
      aimYaw: input.aimYaw,
    };
    fighter.lastInputAt = now;
    return this.success(false);
  }

  tick(now = Date.now()): WarboardUpdate {
    if (this.state.winner) return this.success(false);
    if (this.duelRuntime && this.state.duel) return this.stepDuel(now);

    const participant = this.participants[this.state.turn];
    if (participant.isBot && now >= this.botActionAt) {
      const move = chooseBotMove(this.state, participant.team);
      if (!move) return this.passTurn(participant.team, now);
      return this.applyMove(participant.team, move, now);
    }
    if (now >= this.state.turnEndsAt) {
      const move = chooseBotMove(this.state, this.state.turn);
      if (!move) return this.passTurn(this.state.turn, now);
      return this.applyMove(this.state.turn, move, now);
    }
    return this.success(false);
  }

  rematch(playerId: string, now = Date.now()): WarboardUpdate {
    if (!this.participantFor(playerId)) return this.failure('not-a-player', 'Only seated players can request a rematch.');
    if (!this.state.winner) return this.failure('match-active', 'Finish the current Warboard match before rematching.');
    this.state = createInitialState(now, this.turnDurationMs);
    this.duelRuntime = null;
    this.botActionAt = now + this.botThinkMs;
    return this.success(true);
  }

  /** Deterministic server/testing seam for resolving disconnects and mode cutovers. */
  resolveActiveDuel(winnerPieceId: string, now = Date.now()): WarboardUpdate {
    if (!this.duelRuntime || !this.state.duel) return this.failure('no-duel', 'There is no active duel to resolve.');
    const { attackerPieceId, defenderPieceId } = this.state.duel;
    if (winnerPieceId !== attackerPieceId && winnerPieceId !== defenderPieceId) {
      return this.failure('invalid-winner', 'The supplied piece is not fighting in this duel.');
    }
    return this.finishDuel(winnerPieceId, now);
  }

  private applyMove(team: WarboardTeam, move: WarboardMove, now: number): WarboardUpdate {
    const validation = validateMove(this.state, team, move);
    if (!validation.ok || !validation.piece) return this.failure(validation.code ?? 'illegal-move', moveError(validation.code));
    if (validation.occupant) {
      this.startDuel(validation.piece, validation.occupant, move, now);
      return this.success(true);
    }
    validation.piece.square = { ...move.to };
    this.advanceTurn(team, now);
    return this.success(true);
  }

  private startDuel(attacker: WarboardPiece, defender: WarboardPiece, move: WarboardMove, now: number): void {
    const attackerProfile = DUEL_PROFILES[attacker.kind];
    const defenderProfile = DUEL_PROFILES[defender.kind];
    this.state.duel = {
      attackerPieceId: attacker.id,
      defenderPieceId: defender.id,
      startedAt: now,
      endsAt: now + this.duelDurationMs,
      attackerHealth: attackerProfile.health,
      defenderHealth: defenderProfile.health,
    };
    this.duelRuntime = {
      attacker: createFighter(attacker, -4.5, attackerProfile.health, now),
      defender: createFighter(defender, 4.5, defenderProfile.health, now),
      contestedSquare: { ...move.to },
      lastStepAt: now,
    };
  }

  private stepDuel(now: number): WarboardUpdate {
    const runtime = this.duelRuntime;
    const duel = this.state.duel;
    if (!runtime || !duel) return this.success(false);
    const dt = clamp((now - runtime.lastStepAt) / 1_000, 0, 0.1);
    runtime.lastStepAt = now;
    this.prepareBotInput(runtime.attacker, runtime.defender, now);
    this.prepareBotInput(runtime.defender, runtime.attacker, now);
    this.moveFighter(runtime.attacker, dt, now);
    this.moveFighter(runtime.defender, dt, now);
    this.tryFire(runtime.attacker, runtime.defender, now);
    if (runtime.defender.health > 0) this.tryFire(runtime.defender, runtime.attacker, now);
    duel.attackerHealth = Math.max(0, Math.round(runtime.attacker.health));
    duel.defenderHealth = Math.max(0, Math.round(runtime.defender.health));
    if (runtime.attacker.health <= 0 || runtime.defender.health <= 0) {
      return this.finishDuel(runtime.attacker.health > 0 ? runtime.attacker.pieceId : runtime.defender.pieceId, now);
    }
    if (now >= duel.endsAt) {
      const winner = runtime.attacker.health >= runtime.defender.health ? runtime.attacker.pieceId : runtime.defender.pieceId;
      return this.finishDuel(winner, now);
    }
    return this.success(true);
  }

  private moveFighter(fighter: DuelFighter, dt: number, now: number): void {
    const piece = this.piece(fighter.pieceId);
    if (!piece) return;
    if (now - fighter.lastInputAt > 280) fighter.input = { ...fighter.input, moveX: 0, moveY: 0, fire: false };
    const magnitude = Math.max(1, Math.hypot(fighter.input.moveX, fighter.input.moveY));
    const profile = DUEL_PROFILES[piece.kind];
    fighter.x = clamp(fighter.x + (fighter.input.moveX / magnitude) * profile.speed * dt, -WARBOARD_TUNING.arenaRadius, WARBOARD_TUNING.arenaRadius);
    fighter.z = clamp(fighter.z + (fighter.input.moveY / magnitude) * profile.speed * dt, -WARBOARD_TUNING.arenaRadius, WARBOARD_TUNING.arenaRadius);
  }

  private tryFire(source: DuelFighter, target: DuelFighter, now: number): void {
    if (!source.input.fire || now < source.nextFireAt) return;
    const piece = this.piece(source.pieceId);
    if (!piece) return;
    const profile = DUEL_PROFILES[piece.kind];
    source.nextFireAt = now + profile.cooldownMs;
    source.input.fire = false;
    const dx = target.x - source.x;
    const dz = target.z - source.z;
    const distance = Math.hypot(dx, dz);
    if (distance > profile.range || distance < 0.001) return;
    const desiredYaw = Math.atan2(dx, dz);
    if (angularDistance(source.input.aimYaw, desiredYaw) > profile.aimCone) return;
    target.health -= profile.damage;
    const inverseDistance = 1 / distance;
    target.x = clamp(target.x + dx * inverseDistance * profile.knockback, -WARBOARD_TUNING.arenaRadius, WARBOARD_TUNING.arenaRadius);
    target.z = clamp(target.z + dz * inverseDistance * profile.knockback, -WARBOARD_TUNING.arenaRadius, WARBOARD_TUNING.arenaRadius);
  }

  private prepareBotInput(fighter: DuelFighter, target: DuelFighter, now: number): void {
    const participant = this.participants[fighter.team];
    if (!participant.isBot) return;
    const dx = target.x - fighter.x;
    const dz = target.z - fighter.z;
    const distance = Math.hypot(dx, dz) || 1;
    const piece = this.piece(fighter.pieceId);
    if (!piece) return;
    const profile = DUEL_PROFILES[piece.kind];
    const approach = distance > profile.range * 0.72 ? 1 : distance < Math.min(3.2, profile.range * 0.35) ? -0.45 : 0;
    fighter.input = {
      moveX: (dx / distance) * approach + (dz / distance) * 0.18,
      moveY: (dz / distance) * approach - (dx / distance) * 0.18,
      fire: true,
      aimYaw: Math.atan2(dx, dz),
    };
    fighter.lastInputAt = now;
  }

  private finishDuel(winnerPieceId: string, now: number): WarboardUpdate {
    const runtime = this.duelRuntime;
    const duel = this.state.duel;
    if (!runtime || !duel) return this.failure('no-duel', 'There is no active duel to resolve.');
    const loserPieceId = winnerPieceId === duel.attackerPieceId ? duel.defenderPieceId : duel.attackerPieceId;
    const winnerPiece = this.piece(winnerPieceId);
    const loserPiece = this.piece(loserPieceId);
    if (!winnerPiece || !loserPiece) return this.failure('missing-piece', 'A duel piece no longer exists.');
    loserPiece.alive = false;
    if (winnerPieceId === duel.attackerPieceId) winnerPiece.square = { ...runtime.contestedSquare };
    const crownEliminated = loserPiece.kind === 'crown';
    const result: WarboardDuelResult = {
      winnerPieceId,
      loserPieceId,
      square: { ...runtime.contestedSquare },
      crownEliminated,
    };
    this.state.duel = null;
    this.duelRuntime = null;
    if (crownEliminated) {
      this.state.winner = winnerPiece.team;
      this.state.turnEndsAt = now;
    } else {
      this.advanceTurn(this.state.turn, now);
    }
    return { ...this.success(true), events: [{ type: 'duel-result', result }] };
  }

  private advanceTurn(completedTeam: WarboardTeam, now: number): void {
    this.state.turn = opposingTeam(completedTeam);
    this.state.turnEndsAt = now + this.turnDurationMs;
    this.botActionAt = now + this.botThinkMs;
  }

  private passTurn(team: WarboardTeam, now: number): WarboardUpdate {
    this.advanceTurn(team, now);
    return this.success(true);
  }

  private participantFor(playerId: string): WarboardParticipant | null {
    return Object.values(this.participants).find((participant) => participant.playerId === playerId) ?? null;
  }

  private piece(pieceId: string): WarboardPiece | undefined {
    return this.state.pieces.find((candidate) => candidate.id === pieceId && candidate.alive);
  }

  private success(changed: boolean): WarboardUpdate {
    return { state: this.getState(), events: [], changed };
  }

  private failure(code: string, message: string): WarboardUpdate {
    return { ...this.success(false), error: { code, message } };
  }
}

export function chooseBotMove(state: WarboardState, team: WarboardTeam): WarboardMove | null {
  const enemyCrown = state.pieces.find((piece) => piece.alive && piece.team !== team && piece.kind === 'crown');
  const moves = allLegalMoves(state, team);
  if (!enemyCrown || moves.length === 0) return moves[0] ?? null;
  const values: Record<WarboardPieceKind, number> = { crown: 10_000, rider: 180, gust: 130, reef: 160 };
  return moves
    .map((move) => {
      const piece = state.pieces.find((candidate) => candidate.id === move.pieceId);
      const occupant = state.pieces.find((candidate) => candidate.alive && candidate.square.x === move.to.x && candidate.square.y === move.to.y);
      if (!piece) return { move, score: Number.NEGATIVE_INFINITY };
      const approach = manhattan(piece.square, enemyCrown.square) - manhattan(move.to, enemyCrown.square);
      const center = 4 - Math.abs(move.to.x - 2) - Math.abs(move.to.y - 2);
      return { move, score: (occupant && occupant.team !== team ? values[occupant.kind] : 0) + approach * 12 + center * 0.15 };
    })
    .sort((left, right) => right.score - left.score || left.move.pieceId.localeCompare(right.move.pieceId))[0]?.move ?? null;
}

function createFighter(piece: WarboardPiece, x: number, health: number, now: number): DuelFighter {
  return {
    pieceId: piece.id,
    team: piece.team,
    x,
    z: 0,
    health,
    nextFireAt: now,
    lastInputAt: now,
    input: { moveX: 0, moveY: 0, fire: false, aimYaw: 0 },
  };
}

function moveError(code?: string): string {
  if (code === 'not-your-turn') return 'The other tide has the turn.';
  if (code === 'duel-active') return 'Finish the current duel before moving another piece.';
  if (code === 'wrong-team') return 'That piece belongs to the other tide.';
  if (code === 'piece-unavailable') return 'That piece is no longer on the board.';
  if (code === 'match-complete') return 'The opposing Crown has already fallen.';
  if (code === 'turn-expired') return 'The turn timer has expired.';
  return 'That piece cannot travel to the selected square.';
}

function angularDistance(left: number, right: number): number {
  const difference = ((left - right + Math.PI) % (Math.PI * 2)) - Math.PI;
  return Math.abs(difference);
}

const clamp = (value: number, minimum: number, maximum: number): number => Math.max(minimum, Math.min(maximum, value));
