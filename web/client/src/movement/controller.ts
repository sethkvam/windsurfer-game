import { useFrame } from '@react-three/fiber';
import { useRef } from 'react';
import { MOVEMENT_TUNING } from './movementTuning';
import { stepArcadeMovement } from './simulation';
import type { ArcadeMovementState, MovementEnvironment, MovementInputSource, MovementStepResult } from './types';

export interface WindsurfControllerOptions {
  initialState: ArcadeMovementState;
  input: MovementInputSource;
  getEnvironment(state: ArcadeMovementState): MovementEnvironment;
  onStep?(result: MovementStepResult): void;
  enabled?: boolean;
}

/** R3F adapter around the deterministic simulator. The returned ref is safe to read from scene components. */
export function useWindsurfController(options: WindsurfControllerOptions): React.RefObject<ArcadeMovementState> {
  const state = useRef(options.initialState);
  const accumulator = useRef(0);
  const latestOptions = useRef(options);
  latestOptions.current = options;

  useFrame((_, frameDt) => {
    const currentOptions = latestOptions.current;
    if (currentOptions.enabled === false) return;
    accumulator.current = Math.min(
      accumulator.current + frameDt,
      MOVEMENT_TUNING.fixedStep * MOVEMENT_TUNING.maxSubSteps,
    );
    let subSteps = 0;
    while (accumulator.current >= MOVEMENT_TUNING.fixedStep && subSteps < MOVEMENT_TUNING.maxSubSteps) {
      const input = currentOptions.input.sample(MOVEMENT_TUNING.fixedStep);
      const result = stepArcadeMovement(
        state.current,
        input,
        currentOptions.getEnvironment(state.current),
        MOVEMENT_TUNING.fixedStep,
      );
      state.current = result.state;
      currentOptions.onStep?.(result);
      accumulator.current -= MOVEMENT_TUNING.fixedStep;
      subSteps += 1;
    }
  });

  return state;
}
