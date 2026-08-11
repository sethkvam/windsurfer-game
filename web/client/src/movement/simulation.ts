import {
  MOVEMENT_FIXED_STEP,
  cloneDeterministicMovementState,
  createDeterministicMovementState,
  stepFixedMovement,
  triggerMovementWipeout,
  wrapAngle,
  yawFromQuaternion,
  type InputSnapshot,
  type Vec3,
} from '../../../shared/src';
import { clamp } from './math';
import type { ArcadeMovementState, MovementEnvironment, MovementStepResult } from './types';

/** Compatibility constructor for the App-facing movement API. */
export const createArcadeMovementState = createDeterministicMovementState;

export function triggerWipeout(
  state: ArcadeMovementState,
  recoverTo: 'mounted' | 'on-foot' = 'mounted',
): ArcadeMovementState {
  return triggerMovementWipeout(state, recoverTo);
}

function sampleEnvironment(state: ArcadeMovementState, environment: MovementEnvironment) {
  return {
    wind: {
      direction: { ...environment.wind.direction },
      strength: environment.wind.strength,
      zone: environment.wind.zone,
    },
    surface: environment.surfaceAt(state.transform.position),
    rails: environment.rails,
    nearMiss: environment.nearMiss ?? false,
  };
}

/**
 * Browser adapter around the shared 60 Hz solver. Variable legacy durations are
 * quantized into fixed substeps; the normal frame-loop path always supplies one.
 */
export function stepArcadeMovement(
  previous: ArcadeMovementState,
  input: InputSnapshot,
  environment: MovementEnvironment,
  requestedDt = input.dt,
): MovementStepResult {
  const duration = clamp(requestedDt, 0, 0.1);
  if (duration <= 0) {
    return { state: cloneDeterministicMovementState(previous), input, trickEvents: [] };
  }
  const subSteps = Math.max(1, Math.round(duration / MOVEMENT_FIXED_STEP));
  let state = previous;
  if (previous.board.grounded) {
    const projectedHeading = yawFromQuaternion(previous.transform.rotation);
    if (Math.abs(wrapAngle(projectedHeading - previous.heading)) > 1e-6) {
      state = cloneDeterministicMovementState(previous);
      state.heading = projectedHeading;
    }
  }
  const trickEvents: MovementStepResult['trickEvents'] = [];
  for (let index = 0; index < subSteps; index += 1) {
    const result = stepFixedMovement({
      state,
      input: { ...input, dt: MOVEMENT_FIXED_STEP },
      environment: sampleEnvironment(state, environment),
      dt: MOVEMENT_FIXED_STEP,
    });
    state = result.state;
    trickEvents.push(...result.trickEvents);
  }
  return { state, input, trickEvents };
}

export function movementDistance(a: Vec3, b: Vec3): number {
  return Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}
