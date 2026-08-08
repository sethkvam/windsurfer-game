import type { InputSnapshot, TrickEvent, Vec3 } from '../../../shared/src';
import { TUNING } from '../core/tuning';
import { awardTrick, createComboState, expireCombo } from './combo';
import { scoreLanding } from './landing';
import {
  add,
  clamp,
  distancePointToSegment,
  headingVector,
  horizontalLength,
  lerp,
  normalize,
  normalizeHorizontal,
  quaternionFromEuler,
  scale,
  subtract,
  TAU,
  yawFromVector,
} from './math';
import { MOVEMENT_TUNING } from './movementTuning';
import type { ArcadeMovementState, GrindState, MovementEnvironment, MovementStepResult, RailPath } from './types';
import { calculateWindDrive } from './wind';

const EMPTY_EDGE_INPUT = { jump: false, boost: false, interact: false, grab: false };

export function createArcadeMovementState(
  playerId: string,
  position: Vec3 = { x: 0, y: MOVEMENT_TUNING.surfaceOffset, z: 0 },
  heading = 0,
): ArcadeMovementState {
  return {
    playerId,
    transform: {
      position: { ...position },
      rotation: quaternionFromEuler(0, heading, 0),
      velocity: { x: 0, y: 0, z: 0 },
      angularVelocity: { x: 0, y: 0, z: 0 },
    },
    movementMode: 'mounted',
    board: {
      sailAngle: 0,
      speed: 0,
      grounded: true,
      grinding: false,
      grindRailId: null,
      boostRemaining: 0,
      wipeoutRemaining: 0,
    },
    combo: createComboState(),
    heading,
    air: { pitch: 0, roll: 0, spinRadians: 0, flipRadians: 0, grabSeconds: 0, fromMounted: true, peakHeight: position.y },
    grind: null,
    simulationTime: 0,
    totalTrickScore: 0,
    previousInput: { ...EMPTY_EDGE_INPUT },
    nearMissCooldown: 0,
    recoverTo: 'mounted',
  };
}

function cloneState(state: ArcadeMovementState): ArcadeMovementState {
  return {
    ...state,
    transform: {
      ...state.transform,
      position: { ...state.transform.position },
      rotation: { ...state.transform.rotation },
      velocity: { ...state.transform.velocity },
      angularVelocity: { ...state.transform.angularVelocity },
    },
    board: { ...state.board },
    combo: { ...state.combo },
    air: { ...state.air },
    grind: state.grind ? { ...state.grind } : null,
    previousInput: { ...state.previousInput },
  };
}

function emitTrick(
  state: ArcadeMovementState,
  events: TrickEvent[],
  kind: TrickEvent['kind'],
  value: number,
  label: string,
): void {
  const award = awardTrick(state.combo, state.playerId, kind, value, label, state.simulationTime);
  state.combo = award.combo;
  state.totalTrickScore += award.earnedScore;
  events.push(award.event);
}

export function triggerWipeout(state: ArcadeMovementState, recoverTo: 'mounted' | 'on-foot' = 'mounted'): ArcadeMovementState {
  const next = cloneState(state);
  next.movementMode = 'wiped-out';
  next.recoverTo = recoverTo;
  next.board.wipeoutRemaining = MOVEMENT_TUNING.wipeoutSeconds;
  next.board.boostRemaining = 0;
  next.board.grinding = false;
  next.board.grindRailId = null;
  next.grind = null;
  next.transform.velocity = scale(next.transform.velocity, 0.32);
  next.transform.angularVelocity = { x: 0, y: 0, z: 0 };
  next.combo = { ...next.combo, active: false, score: 0, multiplier: 1 };
  return next;
}

function recoverFromWipeout(state: ArcadeMovementState, dt: number, environment: MovementEnvironment): void {
  state.board.wipeoutRemaining = Math.max(0, state.board.wipeoutRemaining - dt);
  state.transform.velocity = scale(state.transform.velocity, Math.max(0, 1 - dt * 4));
  const surface = environment.surfaceAt(state.transform.position);
  state.transform.position.y = lerp(state.transform.position.y, surface.height + MOVEMENT_TUNING.surfaceOffset, dt * 8);
  if (state.board.wipeoutRemaining <= 0) {
    state.movementMode = state.recoverTo;
    state.board.grounded = true;
    state.air = { pitch: 0, roll: 0, spinRadians: 0, flipRadians: 0, grabSeconds: 0, fromMounted: state.recoverTo === 'mounted', peakHeight: state.transform.position.y };
  }
}

function maybeToggleMount(state: ArcadeMovementState, input: InputSnapshot): void {
  const interactPressed = input.interact && !state.previousInput.interact;
  if (!interactPressed || !state.board.grounded || state.movementMode === 'wiped-out') return;
  if (state.movementMode === 'mounted') {
    state.movementMode = 'on-foot';
    state.board.speed = 0;
    state.transform.velocity.x *= 0.25;
    state.transform.velocity.z *= 0.25;
  } else if (state.movementMode === 'on-foot') {
    state.movementMode = 'mounted';
    state.heading = input.aimYaw;
  }
}

function updateBoost(state: ArcadeMovementState, input: InputSnapshot, dt: number): void {
  const boostPressed = input.boost && !state.previousInput.boost;
  if (boostPressed && state.movementMode === 'mounted' && state.combo.flow >= TUNING.combo.boostCost) {
    state.combo.flow -= TUNING.combo.boostCost;
    state.board.boostRemaining = MOVEMENT_TUNING.boostSeconds;
  }
  state.board.boostRemaining = Math.max(0, state.board.boostRemaining - dt);
}

function resetAir(state: ArcadeMovementState, fromMounted: boolean): void {
  state.air = {
    pitch: 0,
    roll: 0,
    spinRadians: 0,
    flipRadians: 0,
    grabSeconds: 0,
    fromMounted,
    peakHeight: state.transform.position.y,
  };
}

function jump(state: ArcadeMovementState, impulse: number): void {
  state.board.grounded = false;
  state.transform.velocity.y = impulse;
  resetAir(state, state.movementMode === 'mounted');
}

function updateMountedGrounded(state: ArcadeMovementState, input: InputSnapshot, dt: number, environment: MovementEnvironment): void {
  const throttle = clamp(input.moveY, 0, 1);
  const currentSpeed = horizontalLength(state.transform.velocity);
  const steerAuthority = lerp(MOVEMENT_TUNING.minimumSteerSpeed, 1, clamp(currentSpeed / 15, 0, 1));
  const carveMultiplier = input.carve ? 1.35 : 1;
  state.heading += input.moveX * TUNING.board.turnRate * steerAuthority * carveMultiplier * dt;
  const forward = headingVector(state.heading);
  const windDrive = calculateWindDrive(forward, environment.wind.direction, state.board.sailAngle, environment.wind.strength, throttle);
  state.board.sailAngle = lerp(state.board.sailAngle, windDrive.idealSailAngle, dt * 3.8);

  const drag = lerp(MOVEMENT_TUNING.coastDrag, MOVEMENT_TUNING.poweredDrag, throttle);
  let speed = Math.max(0, currentSpeed + windDrive.acceleration * dt - currentSpeed * drag * dt);
  const boosting = state.board.boostRemaining > 0;
  if (boosting) speed += MOVEMENT_TUNING.boostAcceleration * dt;
  speed = Math.min(boosting ? TUNING.board.boostSpeed : TUNING.board.maxSpeed, speed);
  if (input.moveY < -0.1) speed = Math.max(0, speed - Math.abs(input.moveY) * TUNING.board.acceleration * 1.4 * dt);

  const currentDirection = normalizeHorizontal(state.transform.velocity, forward);
  const grip = input.carve ? MOVEMENT_TUNING.carveGrip : MOVEMENT_TUNING.normalGrip;
  const steeredDirection = normalizeHorizontal({
    x: lerp(currentDirection.x, forward.x, grip * dt),
    y: 0,
    z: lerp(currentDirection.z, forward.z, grip * dt),
  }, forward);
  state.transform.velocity.x = steeredDirection.x * speed;
  state.transform.velocity.z = steeredDirection.z * speed;
  state.board.speed = speed;
  const surface = environment.surfaceAt(state.transform.position);
  state.transform.position.y = surface.height + MOVEMENT_TUNING.surfaceOffset;

  const manualJump = input.jump && !state.previousInput.jump;
  const rampJump = speed >= MOVEMENT_TUNING.minimumRampSpeed && (surface.launchImpulse ?? 0) > 0;
  if (manualJump || rampJump) {
    jump(state, manualJump ? TUNING.board.jumpImpulse + Math.min(3, speed * 0.07) : surface.launchImpulse ?? 0);
  }
}

function updateOnFootGrounded(state: ArcadeMovementState, input: InputSnapshot, dt: number, environment: MovementEnvironment): void {
  const forward = headingVector(input.aimYaw);
  const right = { x: forward.z, y: 0, z: -forward.x };
  const wish = add(scale(forward, input.moveY), scale(right, input.moveX));
  const magnitude = Math.min(1, horizontalLength(wish));
  const direction = normalizeHorizontal(wish, forward);
  state.heading = input.aimYaw;
  state.transform.velocity.x = direction.x * magnitude * TUNING.player.footSpeed;
  state.transform.velocity.z = direction.z * magnitude * TUNING.player.footSpeed;
  state.board.speed = horizontalLength(state.transform.velocity);
  const surface = environment.surfaceAt(state.transform.position);
  state.transform.position.y = surface.height + MOVEMENT_TUNING.surfaceOffset;
  if (input.jump && !state.previousInput.jump) jump(state, MOVEMENT_TUNING.onFootJumpImpulse);
  state.transform.position.x += state.transform.velocity.x * dt;
  state.transform.position.z += state.transform.velocity.z * dt;
}

function findGrindRail(state: ArcadeMovementState, rails: readonly RailPath[]): GrindState | null {
  if (state.movementMode !== 'mounted' || state.board.grounded || horizontalLength(state.transform.velocity) < MOVEMENT_TUNING.grindMinimumSpeed) return null;
  let candidate: GrindState | null = null;
  let closest: number = MOVEMENT_TUNING.grindAcquireRadius;
  for (const rail of rails) {
    const hit = distancePointToSegment(state.transform.position, rail.start, rail.end);
    if (hit.distance <= closest) {
      closest = hit.distance;
      candidate = { railId: rail.id, progress: hit.progress, enteredAt: state.simulationTime };
    }
  }
  return candidate;
}

function finishGrind(state: ArcadeMovementState, events: TrickEvent[], rail: RailPath, jumped: boolean): void {
  const duration = Math.max(0.1, state.simulationTime - (state.grind?.enteredAt ?? state.simulationTime));
  emitTrick(state, events, 'grind', Math.round(110 + duration * 65), rail.magical ? 'Ink rail' : 'Rail line');
  state.grind = null;
  state.board.grinding = false;
  state.board.grindRailId = null;
  state.board.grounded = false;
  if (jumped) state.transform.velocity.y = MOVEMENT_TUNING.grindExitLift;
}

function updateGrind(state: ArcadeMovementState, input: InputSnapshot, dt: number, environment: MovementEnvironment, events: TrickEvent[]): boolean {
  if (!state.grind) {
    if (input.grab) state.grind = findGrindRail(state, environment.rails);
    if (!state.grind) return false;
    state.board.grinding = true;
    state.board.grindRailId = state.grind.railId;
  }
  const rail = environment.rails.find((entry) => entry.id === state.grind?.railId);
  if (!rail) {
    state.grind = null;
    state.board.grinding = false;
    state.board.grindRailId = null;
    return false;
  }
  const railVector = subtract(rail.end, rail.start);
  const railLength = Math.max(0.01, Math.hypot(railVector.x, railVector.y, railVector.z));
  const tangent = normalize(railVector);
  const speed = Math.max(MOVEMENT_TUNING.grindMinimumSpeed, state.board.speed);
  state.grind.progress += (speed / railLength) * dt;
  state.heading = yawFromVector(tangent);
  state.transform.position = add(rail.start, scale(railVector, clamp(state.grind.progress, 0, 1)));
  state.transform.position.y += MOVEMENT_TUNING.surfaceOffset;
  state.transform.velocity = scale(tangent, speed);
  state.board.speed = speed;
  const jumped = input.jump && !state.previousInput.jump;
  if (jumped || !input.grab || state.grind.progress >= 1) finishGrind(state, events, rail, jumped);
  return true;
}

function registerAirTricks(state: ArcadeMovementState, events: TrickEvent[], landingScore: number, landingLabel: string): void {
  const spins = Math.floor((Math.abs(state.air.spinRadians) + Math.PI * 0.2) / TAU);
  const flips = Math.floor((Math.abs(state.air.flipRadians) + Math.PI * 0.2) / TAU);
  if (spins > 0) emitTrick(state, events, 'spin', spins * 150, `${spins * 360} spin`);
  if (flips > 0) emitTrick(state, events, 'flip', flips * 220, `${flips * 360} flip`);
  if (state.air.grabSeconds >= MOVEMENT_TUNING.grabScoreSeconds) {
    emitTrick(state, events, 'grab', 120 + Math.round(state.air.grabSeconds * 35), 'Sail grab');
  }
  if (landingScore > 0) emitTrick(state, events, 'clean-landing', landingScore, landingLabel);
}

function updateAir(state: ArcadeMovementState, input: InputSnapshot, dt: number, environment: MovementEnvironment, events: TrickEvent[]): void {
  if (state.air.fromMounted) {
    const spinDelta = input.moveX * MOVEMENT_TUNING.airSpinRate * dt;
    const flipDelta = input.moveY * MOVEMENT_TUNING.airFlipRate * dt;
    state.heading += spinDelta;
    state.air.pitch += flipDelta;
    state.air.spinRadians += spinDelta;
    state.air.flipRadians += flipDelta;
    state.transform.angularVelocity = { x: flipDelta / dt, y: spinDelta / dt, z: 0 };
    if (input.grab) {
      state.air.grabSeconds += dt;
      state.air.roll = Math.sin(state.air.grabSeconds * 7) * 0.18;
    }
  }
  state.transform.velocity.y -= TUNING.board.gravity * dt;
  state.transform.position = add(state.transform.position, scale(state.transform.velocity, dt));
  state.air.peakHeight = Math.max(state.air.peakHeight, state.transform.position.y);
  const surface = environment.surfaceAt(state.transform.position);
  const landingHeight = surface.height + MOVEMENT_TUNING.surfaceOffset;
  if (state.transform.position.y > landingHeight || state.transform.velocity.y > 0) return;

  const impactSpeed = Math.abs(state.transform.velocity.y);
  state.transform.position.y = landingHeight;
  state.transform.velocity.y = 0;
  state.board.grounded = true;
  if (state.air.fromMounted) {
    const landing = scoreLanding({
      forward: headingVector(state.heading),
      velocity: state.transform.velocity,
      pitch: state.air.pitch,
      roll: state.air.roll,
      verticalImpactSpeed: impactSpeed,
    });
    if (landing.wipeout) {
      const wiped = triggerWipeout(state, 'mounted');
      Object.assign(state, wiped);
      return;
    }
    registerAirTricks(state, events, landing.score, landing.label);
  }
  resetAir(state, state.movementMode === 'mounted');
}

function updatePose(state: ArcadeMovementState): void {
  const pitch = state.board.grounded ? 0 : state.air.pitch;
  const roll = state.board.grounded ? 0 : state.air.roll;
  state.transform.rotation = quaternionFromEuler(pitch, state.heading, roll);
  if (state.board.grounded) state.transform.angularVelocity = { x: 0, y: 0, z: 0 };
}

export function stepArcadeMovement(
  previous: ArcadeMovementState,
  input: InputSnapshot,
  environment: MovementEnvironment,
  requestedDt = input.dt,
): MovementStepResult {
  const state = cloneState(previous);
  const dt = clamp(requestedDt, 0, 0.1);
  const events: TrickEvent[] = [];
  if (dt <= 0) return { state, input, trickEvents: events };
  state.simulationTime += dt;
  state.combo = expireCombo(state.combo, state.simulationTime);
  state.nearMissCooldown = Math.max(0, state.nearMissCooldown - dt);
  state.previousInput = { ...previous.previousInput };

  if (state.movementMode === 'wiped-out') {
    recoverFromWipeout(state, dt, environment);
  } else {
    maybeToggleMount(state, input);
    updateBoost(state, input, dt);
    const grinding = updateGrind(state, input, dt, environment, events);
    if (!grinding) {
      if (state.board.grounded && state.movementMode === 'mounted') {
        updateMountedGrounded(state, input, dt, environment);
        state.transform.position.x += state.transform.velocity.x * dt;
        state.transform.position.z += state.transform.velocity.z * dt;
      } else if (state.board.grounded && state.movementMode === 'on-foot') {
        updateOnFootGrounded(state, input, dt, environment);
      } else {
        updateAir(state, input, dt, environment, events);
      }
    }
    if (environment.nearMiss && state.movementMode === 'mounted' && state.nearMissCooldown <= 0 && state.board.speed >= 14) {
      emitTrick(state, events, 'near-miss', 90, 'Whisper pass');
      state.nearMissCooldown = MOVEMENT_TUNING.nearMissCooldown;
    }
  }

  state.board.speed = horizontalLength(state.transform.velocity);
  updatePose(state);
  state.previousInput = { jump: input.jump, boost: input.boost, interact: input.interact, grab: input.grab };
  return { state, input, trickEvents: events };
}
