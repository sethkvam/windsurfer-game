import type {
  BoardPhysicsState,
  ComboState,
  InputSnapshot,
  MovementMode,
  PlayerTransform,
  TrickEvent,
  Vec3,
  WindState,
} from '../../../shared/src';

export interface RailPath {
  id: string;
  start: Vec3;
  end: Vec3;
  magical?: boolean;
}

export interface RideSurface {
  height: number;
  normal: Vec3;
  rideable: boolean;
  /** Optional authored ramp or wave kick, in vertical velocity units. */
  launchImpulse?: number;
}

export interface MovementEnvironment {
  wind: Pick<WindState, 'direction' | 'strength' | 'zone'>;
  surfaceAt(position: Vec3): RideSurface;
  rails: readonly RailPath[];
  nearMiss?: boolean;
}

export interface AirState {
  pitch: number;
  roll: number;
  spinRadians: number;
  flipRadians: number;
  grabSeconds: number;
  fromMounted: boolean;
  peakHeight: number;
}

export interface GrindState {
  railId: string;
  progress: number;
  enteredAt: number;
}

export interface ArcadeMovementState {
  playerId: string;
  transform: PlayerTransform;
  movementMode: MovementMode;
  board: BoardPhysicsState;
  combo: ComboState;
  heading: number;
  air: AirState;
  grind: GrindState | null;
  simulationTime: number;
  totalTrickScore: number;
  previousInput: Pick<InputSnapshot, 'jump' | 'boost' | 'interact' | 'grab'>;
  nearMissCooldown: number;
  recoverTo: 'mounted' | 'on-foot';
}

export interface MovementStepResult {
  state: ArcadeMovementState;
  /** The exact fixed-step input consumed, suitable for forwarding to the authoritative server. */
  input: InputSnapshot;
  trickEvents: TrickEvent[];
}

export interface MovementInputSource {
  sample(dt: number): InputSnapshot;
}

export interface CameraPose {
  position: Vec3;
  target: Vec3;
  fov: number;
  distance: number;
}
