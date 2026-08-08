import { useFrame, useThree } from '@react-three/fiber';
import { useRef, type RefObject } from 'react';
import { PerspectiveCamera, Vector3 } from 'three';
import { TUNING } from '../core/tuning';
import { add, clamp, headingVector, lerp, scale } from './math';
import { MOVEMENT_TUNING } from './movementTuning';
import type { ArcadeMovementState, CameraPose } from './types';

export interface CameraBehaviorOptions {
  reducedMotion?: boolean;
  cameraShake?: boolean;
  aimYaw?: number;
  simulationTime?: number;
}

export function computeSpeedCamera(state: ArcadeMovementState, options: CameraBehaviorOptions = {}): CameraPose {
  const maxSpeed = state.board.boostRemaining > 0 ? TUNING.board.boostSpeed : TUNING.board.maxSpeed;
  const speedRatio = clamp(state.board.speed / maxSpeed, 0, 1);
  const distance = lerp(TUNING.camera.nearDistance, TUNING.camera.farDistance, speedRatio);
  const cameraHeading = options.aimYaw ?? state.heading;
  const behind = scale(headingVector(cameraHeading), -distance);
  const speedHeight = options.reducedMotion ? 0 : speedRatio * MOVEMENT_TUNING.cameraSpeedHeight;
  const shakeAmount = options.cameraShake && !options.reducedMotion ? Math.max(0, speedRatio - 0.55) * 0.08 : 0;
  const phase = options.simulationTime ?? state.simulationTime;
  const shake = { x: Math.sin(phase * 23) * shakeAmount, y: Math.sin(phase * 31) * shakeAmount, z: 0 };
  const position = add(add(add(state.transform.position, behind), { x: 0, y: MOVEMENT_TUNING.cameraHeight + speedHeight, z: 0 }), shake);
  return {
    position,
    target: add(state.transform.position, { x: 0, y: MOVEMENT_TUNING.cameraLookHeight, z: 0 }),
    fov: lerp(TUNING.camera.baseFov, TUNING.camera.speedFov, speedRatio),
    distance,
  };
}

export interface SpeedCameraHookOptions extends CameraBehaviorOptions {
  movement: RefObject<ArcadeMovementState>;
  enabled?: boolean;
  smoothing?: number;
}

export function useSpeedResponsiveCamera(options: SpeedCameraHookOptions): void {
  const camera = useThree((three) => three.camera);
  const target = useRef(new Vector3());
  const latestOptions = useRef(options);
  latestOptions.current = options;
  useFrame((_, dt) => {
    const currentOptions = latestOptions.current;
    const movement = currentOptions.movement.current;
    if (!movement || currentOptions.enabled === false) return;
    const pose = computeSpeedCamera(movement, currentOptions);
    const blend = 1 - Math.exp(-(currentOptions.smoothing ?? MOVEMENT_TUNING.cameraSmoothing) * dt);
    camera.position.lerp(new Vector3(pose.position.x, pose.position.y, pose.position.z), blend);
    target.current.set(pose.target.x, pose.target.y, pose.target.z);
    camera.lookAt(target.current);
    if (camera instanceof PerspectiveCamera) {
      camera.fov = lerp(camera.fov, pose.fov, blend);
      camera.updateProjectionMatrix();
    }
  });
}
