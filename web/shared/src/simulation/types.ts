import type {
  BoardPhysicsState,
  ComboState,
  InputSnapshot,
  MovementMode,
  PlayerTransform,
  TrickEvent,
  Vec3,
} from '../contracts';

export const MOVEMENT_FIXED_STEP = 1 / 60;
export const MOVEMENT_INPUT_HZ = 30;
export const MOVEMENT_SNAPSHOT_HZ = 20;

export interface DeterministicWindZone {
  id: string;
  center: Vec3;
  radius: number;
  direction: Vec3;
  strength: number;
}

export interface MovementWindSample {
  direction: Vec3;
  strength: number;
  zone: string;
}

export interface MovementWindResponse {
  zone: string;
  relativeAngle: number;
  idealSailAngle: number;
  drive: number;
  acceleration: number;
}

export interface MovementRail {
  id: string;
  start: Vec3;
  end: Vec3;
  magical?: boolean;
}

export interface MovementSurface {
  height: number;
  normal: Vec3;
  rideable: boolean;
  launchImpulse?: number;
}

export interface MovementEnvironmentSample {
  wind: MovementWindSample;
  surface: MovementSurface;
  rails: readonly MovementRail[];
  nearMiss: boolean;
}

export interface MovementAirState {
  pitch: number;
  roll: number;
  spinRadians: number;
  flipRadians: number;
  grabSeconds: number;
  fromMounted: boolean;
  peakHeight: number;
}

export interface MovementGrindState {
  railId: string;
  progress: number;
  enteredAt: number;
}

export interface DeterministicMovementState {
  playerId: string;
  transform: PlayerTransform;
  movementMode: MovementMode;
  board: BoardPhysicsState;
  combo: ComboState;
  heading: number;
  air: MovementAirState;
  grind: MovementGrindState | null;
  simulationTime: number;
  totalTrickScore: number;
  previousInput: Pick<InputSnapshot, 'jump' | 'boost' | 'interact' | 'grab'>;
  nearMissCooldown: number;
  recoverTo: 'mounted' | 'on-foot';
}

export type MovementJumpPhase = 'grounded' | 'rising' | 'falling' | 'landed' | 'wiped-out';

export interface MovementJumpState {
  phase: MovementJumpPhase;
  verticalVelocity: number;
  peakHeight: number;
  landingImpact: number | null;
}

export type MovementTransitionKind =
  | 'mounted'
  | 'dismounted'
  | 'jumped'
  | 'landed'
  | 'wiped-out'
  | 'recovered'
  | 'boost-started'
  | 'boost-ended'
  | 'grind-started'
  | 'grind-ended'
  | 'near-miss';

export interface MovementTransition {
  kind: MovementTransitionKind;
  at: number;
  railId?: string;
  impactSpeed?: number;
}

export interface FixedMovementStepInput {
  state: DeterministicMovementState;
  input: InputSnapshot;
  environment: MovementEnvironmentSample;
  dt: typeof MOVEMENT_FIXED_STEP;
}

export interface FixedMovementStepOutput {
  state: DeterministicMovementState;
  input: InputSnapshot;
  windResponse: MovementWindResponse;
  jump: MovementJumpState;
  flow: number;
  transitions: MovementTransition[];
  trickEvents: TrickEvent[];
}

export interface MovementEnvironmentLookup {
  sample(position: Vec3): MovementEnvironmentSample;
}
