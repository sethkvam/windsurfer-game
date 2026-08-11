import { z } from 'zod';

export const MAX_PLAYERS = 8;
export const PROTOCOL_VERSION = 1;

export const vec3Schema = z.object({ x: z.number().finite(), y: z.number().finite(), z: z.number().finite() });
export const quatSchema = z.object({ x: z.number().finite(), y: z.number().finite(), z: z.number().finite(), w: z.number().finite() });
export type Vec3 = z.infer<typeof vec3Schema>;
export type Quat = z.infer<typeof quatSchema>;

export const cosmeticColors = ['coral', 'ocean', 'violet', 'gold', 'ink', 'ivory'] as const;
export const cosmeticColorSchema = z.enum(cosmeticColors);
export type CosmeticColor = z.infer<typeof cosmeticColorSchema>;

export interface PlayerIdentity {
  id: string;
  name: string;
  color: CosmeticColor;
  isBot: boolean;
}

export const movementModes = ['mounted', 'on-foot', 'wiped-out', 'dueling'] as const;
export type MovementMode = (typeof movementModes)[number];

export interface PlayerTransform {
  position: Vec3;
  rotation: Quat;
  velocity: Vec3;
  angularVelocity: Vec3;
}

export interface BoardPhysicsState {
  sailAngle: number;
  speed: number;
  grounded: boolean;
  grinding: boolean;
  grindRailId: string | null;
  boostRemaining: number;
  wipeoutRemaining: number;
}

export const inputSnapshotSchema = z.object({
  sequence: z.number().int().nonnegative(),
  dt: z.number().finite().min(0).max(0.1),
  moveX: z.number().finite().min(-1).max(1),
  moveY: z.number().finite().min(-1).max(1),
  aimYaw: z.number().finite(),
  aimPitch: z.number().finite().min(-1.5).max(1.5),
  jump: z.boolean(),
  boost: z.boolean(),
  carve: z.boolean(),
  grab: z.boolean(),
  interact: z.boolean(),
});
export type InputSnapshot = z.infer<typeof inputSnapshotSchema>;

export const weaponIds = ['zephyr-rifle', 'coral-scatter', 'gale-orb'] as const;
export const weaponIdSchema = z.enum(weaponIds);
export type WeaponId = z.infer<typeof weaponIdSchema>;

export interface WeaponState {
  id: WeaponId;
  ammo: number;
  reserve: number;
  reloadEndsAt: number | null;
}

export const fireRequestSchema = z.object({
  sequence: z.number().int().nonnegative(),
  weapon: weaponIdSchema,
  origin: vec3Schema,
  direction: vec3Schema,
  clientTime: z.number().finite(),
});
export type FireRequest = z.infer<typeof fireRequestSchema>;

export interface HealthState { current: number; max: number; eliminated: boolean; respawnAt: number | null }
export interface DamageEvent { targetId: string; sourceId: string; weapon: WeaponId; amount: number; knockback: Vec3; eliminated: boolean }

export const pickupKinds = ['ammo', 'health', 'tailwind', 'weapon'] as const;
export type PickupKind = (typeof pickupKinds)[number];
export interface PickupState { id: string; kind: PickupKind; weapon?: WeaponId; position: Vec3; active: boolean; respawnAt: number | null }
export interface InventoryState { selected: WeaponId; weapons: Record<WeaponId, WeaponState>; tailwindUntil: number | null }

export type TrickKind = 'spin' | 'flip' | 'grab' | 'grind' | 'near-miss' | 'clean-landing';
export interface TrickEvent { playerId: string; kind: TrickKind; value: number; combo: number; label: string; serverTime: number }
export interface ComboState { score: number; multiplier: number; flow: number; active: boolean; lastTrickAt: number }

export type MinigameKind = 'open-world' | 'gale-run' | 'storm-crown' | 'warboard';
export type MatchPhase = 'idle' | 'lobby' | 'countdown' | 'active' | 'results';
export interface MatchState { mode: MinigameKind; phase: MatchPhase; startedAt: number | null; endsAt: number | null; scores: Record<string, number>; winnerId: string | null }

export const warboardPieceKinds = ['crown', 'rider', 'gust', 'reef'] as const;
export type WarboardPieceKind = (typeof warboardPieceKinds)[number];
export type WarboardTeam = 'sun' | 'storm';
export interface WarboardSquare { x: number; y: number }
export interface WarboardPiece { id: string; team: WarboardTeam; kind: WarboardPieceKind; square: WarboardSquare; alive: boolean }
export interface WarboardMove { pieceId: string; to: WarboardSquare }
export interface WarboardDuel { attackerPieceId: string; defenderPieceId: string; startedAt: number; endsAt: number; attackerHealth: number; defenderHealth: number }
export interface WarboardDuelResult { winnerPieceId: string; loserPieceId: string; square: WarboardSquare; crownEliminated: boolean }
export interface WarboardDuelWeaponState { id: WeaponId; cooldownEndsAt: number; firing: boolean }
export interface WarboardDuelParticipantSnapshot {
  identity: PlayerIdentity;
  pieceId: string;
  team: WarboardTeam;
  pieceKind: WarboardPieceKind;
  transform: PlayerTransform;
  aim: { yaw: number; pitch: number };
  health: HealthState;
  weapon: WarboardDuelWeaponState;
  lastProcessedInput: number;
  lastHitAt: number | null;
}
export interface WarboardDuelProjectileSnapshot {
  id: string;
  ownerPieceId: string;
  weapon: WeaponId;
  position: Vec3;
  velocity: Vec3;
  spawnedAt: number;
  expiresAt: number;
}
export interface WarboardDuelResultState extends WarboardDuelResult { resolvedAt: number }
export interface WarboardDuelSnapshot {
  id: string;
  phase: 'active' | 'resolved';
  startedAt: number;
  endsAt: number;
  participants: Record<WarboardTeam, WarboardDuelParticipantSnapshot>;
  projectiles: WarboardDuelProjectileSnapshot[];
  result: WarboardDuelResultState | null;
}
export interface WarboardState {
  pieces: WarboardPiece[];
  turn: WarboardTeam;
  turnEndsAt: number;
  duel: WarboardDuel | null;
  duelSnapshot: WarboardDuelSnapshot | null;
  lastDuelResult: WarboardDuelResultState | null;
  winner: WarboardTeam | null;
}

export interface PlayerState {
  identity: PlayerIdentity;
  transform: PlayerTransform;
  movementMode: MovementMode;
  board: BoardPhysicsState;
  health: HealthState;
  inventory: InventoryState;
  combo: ComboState;
  score: number;
  lastProcessedInput: number;
}

export interface ProjectileState { id: string; ownerId: string; weapon: WeaponId; position: Vec3; velocity: Vec3; expiresAt: number }
export interface WindState { direction: Vec3; strength: number; zone: string; nextShiftAt: number }
export interface ServerSnapshot {
  tick: number;
  serverTime: number;
  roomId: string;
  players: Record<string, PlayerState>;
  projectiles: ProjectileState[];
  pickups: PickupState[];
  wind: WindState;
  match: MatchState;
  warboard: WarboardState | null;
}

export interface RoomLifecycle { roomId: string; capacity: number; playerCount: number; status: 'open' | 'playing' | 'closed' }

const helloSchema = z.object({ type: z.literal('hello'), protocol: z.literal(PROTOCOL_VERSION), name: z.string().trim().min(1).max(18), color: cosmeticColorSchema, roomId: z.string().trim().min(1).max(24).default('windfall') });
const warboardMoveSchema = z.object({ type: z.literal('warboard-move'), move: z.object({ pieceId: z.string().min(1).max(32), to: z.object({ x: z.number().int().min(0).max(4), y: z.number().int().min(0).max(4) }) }) });

export const clientMessageSchema = z.discriminatedUnion('type', [
  helloSchema,
  z.object({ type: z.literal('input'), input: inputSnapshotSchema }),
  z.object({ type: z.literal('fire'), request: fireRequestSchema }),
  z.object({ type: z.literal('reload') }),
  z.object({ type: z.literal('select-weapon'), weapon: weaponIdSchema }),
  z.object({ type: z.literal('interact'), targetId: z.string().max(64).nullable() }),
  z.object({ type: z.literal('join-mode'), mode: z.enum(['open-world', 'gale-run', 'storm-crown', 'warboard']) }),
  warboardMoveSchema,
  z.object({
    type: z.literal('warboard-duel-input'),
    sequence: z.number().int().nonnegative(),
    dt: z.number().finite().min(0).max(0.1),
    moveX: z.number().finite().min(-1).max(1),
    moveY: z.number().finite().min(-1).max(1),
    fire: z.boolean(),
    aimYaw: z.number().finite(),
  }),
  z.object({ type: z.literal('rematch') }),
  z.object({ type: z.literal('ping'), sentAt: z.number().finite() }),
]);
export type ClientMessage = z.infer<typeof clientMessageSchema>;

export type ServerEvent =
  | { type: 'shot'; playerId: string; weapon: WeaponId }
  | { type: 'damage'; event: DamageEvent }
  | { type: 'trick'; event: TrickEvent }
  | { type: 'pickup'; playerId: string; pickupId: string }
  | { type: 'elimination'; playerId: string; byId: string }
  | { type: 'mode'; match: MatchState }
  | { type: 'duel-result'; result: WarboardDuelResult };

export type ServerMessage =
  | { type: 'welcome'; playerId: string; room: RoomLifecycle; snapshot: ServerSnapshot }
  | { type: 'snapshot'; snapshot: ServerSnapshot }
  | { type: 'event'; event: ServerEvent }
  | { type: 'room-state'; room: RoomLifecycle }
  | { type: 'pong'; sentAt: number; serverTime: number }
  | { type: 'error'; code: string; message: string };

export function parseClientMessage(data: unknown): ClientMessage | null {
  const result = clientMessageSchema.safeParse(data);
  return result.success ? result.data : null;
}
