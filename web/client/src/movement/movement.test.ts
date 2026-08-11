import { describe, expect, it } from 'vitest';
import type { InputSnapshot } from '../../../shared/src';
import { TUNING } from '../core/tuning';
import { computeSpeedCamera } from './camera';
import { awardTrick, createComboState } from './combo';
import { scoreLanding } from './landing';
import { headingVector } from './math';
import { MOVEMENT_TUNING } from './movementTuning';
import { createArcadeMovementState, stepArcadeMovement, triggerWipeout } from './simulation';
import type { MovementEnvironment } from './types';
import { calculateWindDrive } from './wind';

const environment: MovementEnvironment = {
  wind: { direction: { x: 0, y: 0, z: 1 }, strength: 1, zone: 'test' },
  surfaceAt: () => ({ height: 0, normal: { x: 0, y: 1, z: 0 }, rideable: true }),
  rails: [],
};

function input(overrides: Partial<InputSnapshot> = {}): InputSnapshot {
  return {
    sequence: 0,
    dt: 1 / 60,
    moveX: 0,
    moveY: 0,
    aimYaw: 0,
    aimPitch: 0,
    jump: false,
    boost: false,
    carve: false,
    grab: false,
    interact: false,
    ...overrides,
  };
}

describe('wind acceleration', () => {
  it('rewards a trimmed downwind or broad-reach sail and stalls into the wind', () => {
    const downwind = calculateWindDrive(headingVector(0), { x: 0, y: 0, z: 1 }, 0, 1);
    const upwind = calculateWindDrive(headingVector(Math.PI), { x: 0, y: 0, z: 1 }, 0, 1);
    const badlyTrimmed = calculateWindDrive(headingVector(0), { x: 0, y: 0, z: 1 }, 1.5, 1);
    expect(downwind.acceleration).toBeGreaterThan(upwind.acceleration * 6);
    expect(downwind.acceleration).toBeGreaterThan(badlyTrimmed.acceleration);
  });
});

describe('trick combos', () => {
  it('links tricks with rising multipliers, flow, and score', () => {
    const first = awardTrick(createComboState(), 'rider', 'spin', 100, 'Spin', 1);
    const second = awardTrick(first.combo, 'rider', 'grab', 100, 'Grab', 2);
    expect(first.earnedScore).toBe(100);
    expect(second.earnedScore).toBe(135);
    expect(second.combo.score).toBe(235);
    expect(second.combo.multiplier).toBeCloseTo(1.7);
    expect(second.combo.flow).toBeGreaterThan(first.combo.flow);
  });
});

describe('landing quality', () => {
  it('scores aligned full rotations and rejects a sideways, incomplete landing', () => {
    const clean = scoreLanding({
      forward: { x: 0, y: 0, z: 1 },
      velocity: { x: 0, y: -7, z: 20 },
      pitch: Math.PI * 2,
      roll: 0,
      verticalImpactSpeed: 7,
    });
    const bad = scoreLanding({
      forward: { x: 1, y: 0, z: 0 },
      velocity: { x: 0, y: -18, z: 20 },
      pitch: Math.PI,
      roll: Math.PI * 0.5,
      verticalImpactSpeed: 18,
    });
    expect(clean.score).toBeGreaterThan(0);
    expect(clean.wipeout).toBe(false);
    expect(bad.wipeout).toBe(true);
  });
});

describe('flow boost', () => {
  it('consumes flow once and raises the active speed ceiling', () => {
    let state = createArcadeMovementState('rider');
    state.combo.flow = TUNING.combo.boostCost + 10;
    state.transform.velocity.z = TUNING.board.maxSpeed;
    const started = stepArcadeMovement(state, input({ moveY: 1, boost: true }), environment).state;
    expect(started.combo.flow).toBe(10);
    expect(started.board.boostRemaining).toBeGreaterThan(0);
    expect(started.board.speed).toBeGreaterThan(TUNING.board.maxSpeed);
    const held = stepArcadeMovement(started, input({ sequence: 1, moveY: 1, boost: true }), environment).state;
    expect(held.combo.flow).toBe(10);
  });
});

describe('wipeout recovery', () => {
  it('locks control briefly, then remounts on the ride surface', () => {
    let state = triggerWipeout(createArcadeMovementState('rider'));
    expect(state.movementMode).toBe('wiped-out');
    for (let elapsed = 0; elapsed < MOVEMENT_TUNING.wipeoutSeconds + 0.2; elapsed += 0.1) {
      state = stepArcadeMovement(state, input({ dt: 0.1, moveY: 1 }), environment, 0.1).state;
    }
    expect(state.movementMode).toBe('mounted');
    expect(state.board.wipeoutRemaining).toBe(0);
    expect(state.board.grounded).toBe(true);
  });
});

describe('speed-responsive camera', () => {
  it('does not pull inward or narrow its FOV when boost activates at the same speed', () => {
    const cruising = createArcadeMovementState('rider');
    cruising.board.speed = TUNING.board.maxSpeed;
    cruising.transform.velocity.z = TUNING.board.maxSpeed;
    const beforeBoost = computeSpeedCamera(cruising);
    cruising.board.boostRemaining = 1;
    const afterBoost = computeSpeedCamera(cruising);
    expect(afterBoost.distance).toBe(beforeBoost.distance);
    expect(afterBoost.fov).toBe(beforeBoost.fov);

    cruising.board.speed = TUNING.board.boostSpeed;
    const atBoostSpeed = computeSpeedCamera(cruising);
    expect(atBoostSpeed.distance).toBe(TUNING.camera.farDistance);
    expect(atBoostSpeed.fov).toBe(TUNING.camera.speedFov);
  });

  it('keeps framing and FOV stable when reduced motion is enabled', () => {
    const rider = createArcadeMovementState('rider');
    const resting = computeSpeedCamera(rider, { reducedMotion: true, cameraShake: true });
    rider.board.speed = TUNING.board.boostSpeed;
    rider.simulationTime = 2;
    const fast = computeSpeedCamera(rider, { reducedMotion: true, cameraShake: true });
    expect(fast.distance).toBe(resting.distance);
    expect(fast.fov).toBe(TUNING.camera.baseFov);
    expect(fast.position).toEqual(resting.position);
  });
});
