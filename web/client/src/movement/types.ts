import type {
  DeterministicMovementState,
  InputSnapshot,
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

export type AirState = DeterministicMovementState['air'];
export type GrindState = NonNullable<DeterministicMovementState['grind']>;
export type ArcadeMovementState = DeterministicMovementState;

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
