import type { ComboState, InputSnapshot, TrickEvent, TrickKind, Vec3 } from '../contracts';
import {
  add,
  clamp,
  distancePointToSegment,
  dot,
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
import { MOVEMENT_TUNING } from './tuning';
import type {
  DeterministicMovementState,
  FixedMovementStepInput,
  FixedMovementStepOutput,
  MovementEnvironmentSample,
  MovementJumpState,
  MovementRail,
  MovementTransition,
} from './types';
import { calculateMovementWindResponse } from './wind';

const EMPTY_EDGE_INPUT = { jump: false, boost: false, interact: false, grab: false };

const createComboState = (): ComboState => ({ score: 0, multiplier: 1, flow: 0, active: false, lastTrickAt: 0 });

export function createDeterministicMovementState(
  playerId: string,
  position: Vec3 = { x: 0, y: MOVEMENT_TUNING.surfaceOffset, z: 0 },
  heading = 0,
): DeterministicMovementState {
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

export function cloneDeterministicMovementState(state: DeterministicMovementState): DeterministicMovementState {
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

function expireCombo(combo: ComboState, now: number): ComboState {
  if (!combo.active || now - combo.lastTrickAt <= MOVEMENT_TUNING.comboTimeoutSeconds) return combo;
  return { ...combo, score: 0, multiplier: 1, active: false };
}

function emitTrick(
  state: DeterministicMovementState,
  events: TrickEvent[],
  kind: TrickKind,
  value: number,
  label: string,
): void {
  const current = expireCombo(state.combo, state.simulationTime);
  const earnedScore = Math.round(value * current.multiplier);
  state.combo = {
    score: current.score + earnedScore,
    multiplier: Math.min(MOVEMENT_TUNING.maximumComboMultiplier, current.multiplier + MOVEMENT_TUNING.comboMultiplierStep),
    flow: clamp(current.flow + value * MOVEMENT_TUNING.flowPerPoint, 0, MOVEMENT_TUNING.maximumFlow),
    active: true,
    lastTrickAt: state.simulationTime,
  };
  state.totalTrickScore += earnedScore;
  events.push({ playerId: state.playerId, kind, value, combo: state.combo.score, label, serverTime: state.simulationTime * 1_000 });
}

export function triggerMovementWipeout(
  state: DeterministicMovementState,
  recoverTo: 'mounted' | 'on-foot' = 'mounted',
): DeterministicMovementState {
  const next = cloneDeterministicMovementState(state);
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

function resetAir(state: DeterministicMovementState, fromMounted: boolean): void {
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

function jump(state: DeterministicMovementState, impulse: number): void {
  state.board.grounded = false;
  state.transform.velocity.y = impulse;
  resetAir(state, state.movementMode === 'mounted');
}

function recoverFromWipeout(
  state: DeterministicMovementState,
  environment: MovementEnvironmentSample,
  transitions: MovementTransition[],
  dt: number,
): void {
  state.board.wipeoutRemaining = Math.max(0, state.board.wipeoutRemaining - dt);
  state.transform.velocity = scale(state.transform.velocity, Math.max(0, 1 - dt * 4));
  state.transform.position.y = lerp(
    state.transform.position.y,
    environment.surface.height + MOVEMENT_TUNING.surfaceOffset,
    dt * 8,
  );
  if (state.board.wipeoutRemaining <= 0) {
    state.movementMode = state.recoverTo;
    state.board.grounded = true;
    resetAir(state, state.recoverTo === 'mounted');
    transitions.push({ kind: 'recovered', at: state.simulationTime });
  }
}

function maybeToggleMount(state: DeterministicMovementState, input: InputSnapshot, transitions: MovementTransition[]): void {
  const pressed = input.interact && !state.previousInput.interact;
  if (!pressed || !state.board.grounded || state.movementMode === 'wiped-out') return;
  if (state.movementMode === 'mounted') {
    state.movementMode = 'on-foot';
    state.board.speed = 0;
    state.transform.velocity.x *= 0.25;
    state.transform.velocity.z *= 0.25;
    transitions.push({ kind: 'dismounted', at: state.simulationTime });
  } else if (state.movementMode === 'on-foot') {
    state.movementMode = 'mounted';
    state.heading = input.aimYaw;
    transitions.push({ kind: 'mounted', at: state.simulationTime });
  }
}

function updateBoost(state: DeterministicMovementState, input: InputSnapshot, transitions: MovementTransition[], dt: number): void {
  const wasBoosting = state.board.boostRemaining > 0;
  const pressed = input.boost && !state.previousInput.boost;
  if (pressed && state.movementMode === 'mounted' && state.combo.flow >= MOVEMENT_TUNING.boostFlowCost) {
    state.combo.flow -= MOVEMENT_TUNING.boostFlowCost;
    state.board.boostRemaining = MOVEMENT_TUNING.boostSeconds;
    transitions.push({ kind: 'boost-started', at: state.simulationTime });
  }
  state.board.boostRemaining = Math.max(0, state.board.boostRemaining - dt);
  if (wasBoosting && state.board.boostRemaining === 0) transitions.push({ kind: 'boost-ended', at: state.simulationTime });
}

function updateMountedGrounded(
  state: DeterministicMovementState,
  input: InputSnapshot,
  environment: MovementEnvironmentSample,
  transitions: MovementTransition[],
  dt: number,
): void {
  const throttle = clamp(input.moveY, 0, 1);
  const currentSpeed = horizontalLength(state.transform.velocity);
  const steerAuthority = lerp(MOVEMENT_TUNING.minimumSteerSpeed, 1, clamp(currentSpeed / 15, 0, 1));
  state.heading += input.moveX * MOVEMENT_TUNING.mountedTurnRate * steerAuthority * (input.carve ? 1.35 : 1) * dt;
  const forward = headingVector(state.heading);
  const windResponse = calculateMovementWindResponse(forward, environment.wind, state.board.sailAngle, throttle);
  state.board.sailAngle = lerp(state.board.sailAngle, windResponse.idealSailAngle, dt * 3.8);
  const drag = lerp(MOVEMENT_TUNING.coastDrag, MOVEMENT_TUNING.poweredDrag, throttle);
  let speed = Math.max(0, currentSpeed + windResponse.acceleration * dt - currentSpeed * drag * dt);
  const boosting = state.board.boostRemaining > 0;
  if (boosting) speed += MOVEMENT_TUNING.boostAcceleration * dt;
  speed = Math.min(boosting ? MOVEMENT_TUNING.boostSpeed : MOVEMENT_TUNING.maxMountedSpeed, speed);
  if (input.moveY < -0.1) {
    speed = Math.max(0, speed - Math.abs(input.moveY) * MOVEMENT_TUNING.mountedAcceleration * 1.4 * dt);
  }
  const currentDirection = normalizeHorizontal(state.transform.velocity, forward);
  const grip = input.carve ? MOVEMENT_TUNING.carveGrip : MOVEMENT_TUNING.normalGrip;
  const direction = normalizeHorizontal({
    x: lerp(currentDirection.x, forward.x, grip * dt),
    y: 0,
    z: lerp(currentDirection.z, forward.z, grip * dt),
  }, forward);
  state.transform.velocity.x = direction.x * speed;
  state.transform.velocity.z = direction.z * speed;
  state.transform.position.y = environment.surface.height + MOVEMENT_TUNING.surfaceOffset;
  state.board.speed = speed;
  const manualJump = input.jump && !state.previousInput.jump;
  const rampJump = speed >= MOVEMENT_TUNING.minimumRampSpeed && (environment.surface.launchImpulse ?? 0) > 0;
  if (manualJump || rampJump) {
    jump(state, manualJump ? MOVEMENT_TUNING.mountedJumpImpulse + Math.min(3, speed * 0.07) : environment.surface.launchImpulse ?? 0);
    transitions.push({ kind: 'jumped', at: state.simulationTime });
  }
}

function updateOnFootGrounded(
  state: DeterministicMovementState,
  input: InputSnapshot,
  environment: MovementEnvironmentSample,
  transitions: MovementTransition[],
  dt: number,
): void {
  const forward = headingVector(input.aimYaw);
  const right = { x: forward.z, y: 0, z: -forward.x };
  const wish = add(scale(forward, input.moveY), scale(right, input.moveX));
  const direction = normalizeHorizontal(wish, forward);
  const magnitude = Math.min(1, horizontalLength(wish));
  state.heading = input.aimYaw;
  state.transform.velocity.x = direction.x * magnitude * MOVEMENT_TUNING.footSpeed;
  state.transform.velocity.z = direction.z * magnitude * MOVEMENT_TUNING.footSpeed;
  state.transform.position.y = environment.surface.height + MOVEMENT_TUNING.surfaceOffset;
  state.board.speed = horizontalLength(state.transform.velocity);
  if (input.jump && !state.previousInput.jump) {
    jump(state, MOVEMENT_TUNING.onFootJumpImpulse);
    transitions.push({ kind: 'jumped', at: state.simulationTime });
  }
  state.transform.position.x += state.transform.velocity.x * dt;
  state.transform.position.z += state.transform.velocity.z * dt;
}

function findGrindRail(state: DeterministicMovementState, rails: readonly MovementRail[]) {
  if (state.movementMode !== 'mounted' || state.board.grounded || horizontalLength(state.transform.velocity) < MOVEMENT_TUNING.grindMinimumSpeed) return null;
  let candidate = null as DeterministicMovementState['grind'];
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

function finishGrind(
  state: DeterministicMovementState,
  events: TrickEvent[],
  transitions: MovementTransition[],
  rail: MovementRail,
  jumped: boolean,
): void {
  const duration = Math.max(0.1, state.simulationTime - (state.grind?.enteredAt ?? state.simulationTime));
  emitTrick(state, events, 'grind', Math.round(110 + duration * 65), rail.magical ? 'Ink rail' : 'Rail line');
  state.grind = null;
  state.board.grinding = false;
  state.board.grindRailId = null;
  state.board.grounded = false;
  if (jumped) state.transform.velocity.y = MOVEMENT_TUNING.grindExitLift;
  transitions.push({ kind: 'grind-ended', at: state.simulationTime, railId: rail.id });
}

function updateGrind(
  state: DeterministicMovementState,
  input: InputSnapshot,
  environment: MovementEnvironmentSample,
  events: TrickEvent[],
  transitions: MovementTransition[],
  dt: number,
): boolean {
  if (!state.grind) {
    if (input.grab) state.grind = findGrindRail(state, environment.rails);
    if (!state.grind) return false;
    state.board.grinding = true;
    state.board.grindRailId = state.grind.railId;
    transitions.push({ kind: 'grind-started', at: state.simulationTime, railId: state.grind.railId });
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
  if (jumped || !input.grab || state.grind.progress >= 1) finishGrind(state, events, transitions, rail, jumped);
  return true;
}

function landingQuality(state: DeterministicMovementState, impactSpeed: number) {
  const directionAlignment = clamp(dot(normalizeHorizontal(headingVector(state.heading)), normalizeHorizontal(state.transform.velocity)), -1, 1);
  const travelAlignment = clamp((directionAlignment + 0.2) / 1.2, 0, 1);
  const fullRotationAlignment = (radians: number) => {
    const nearest = Math.round(radians / TAU) * TAU;
    return 1 - clamp(Math.abs(radians - nearest) / (Math.PI * 0.72), 0, 1);
  };
  const upright = fullRotationAlignment(state.air.pitch) * fullRotationAlignment(state.air.roll);
  const impactPenalty = clamp((impactSpeed - 8) / 16, 0, 1);
  const quality = clamp(travelAlignment * 0.5 + upright * 0.5 - impactPenalty * 0.42, 0, 1);
  const wipeout = quality < MOVEMENT_TUNING.badLandingThreshold || impactSpeed > 25;
  if (wipeout) return { score: 0, label: 'Wipeout', wipeout: true } as const;
  if (quality >= 0.9) return { score: 180, label: 'Perfect landing', wipeout: false } as const;
  if (quality >= 0.72) return { score: 110, label: 'Clean landing', wipeout: false } as const;
  return { score: 45, label: 'Sketchy landing', wipeout: false } as const;
}

function registerAirTricks(state: DeterministicMovementState, events: TrickEvent[], landingScore: number, landingLabel: string): void {
  const spins = Math.floor((Math.abs(state.air.spinRadians) + Math.PI * 0.2) / TAU);
  const flips = Math.floor((Math.abs(state.air.flipRadians) + Math.PI * 0.2) / TAU);
  if (spins > 0) emitTrick(state, events, 'spin', spins * 150, `${spins * 360} spin`);
  if (flips > 0) emitTrick(state, events, 'flip', flips * 220, `${flips * 360} flip`);
  if (state.air.grabSeconds >= MOVEMENT_TUNING.grabScoreSeconds) {
    emitTrick(state, events, 'grab', 120 + Math.round(state.air.grabSeconds * 35), 'Sail grab');
  }
  if (landingScore > 0) emitTrick(state, events, 'clean-landing', landingScore, landingLabel);
}

function updateAir(
  state: DeterministicMovementState,
  input: InputSnapshot,
  environment: MovementEnvironmentSample,
  events: TrickEvent[],
  transitions: MovementTransition[],
  dt: number,
): void {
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
  state.transform.velocity.y -= MOVEMENT_TUNING.gravity * dt;
  state.transform.position = add(state.transform.position, scale(state.transform.velocity, dt));
  state.air.peakHeight = Math.max(state.air.peakHeight, state.transform.position.y);
  const landingHeight = environment.surface.height + MOVEMENT_TUNING.surfaceOffset;
  if (state.transform.position.y > landingHeight || state.transform.velocity.y > 0) return;
  const impactSpeed = Math.abs(state.transform.velocity.y);
  state.transform.position.y = landingHeight;
  state.transform.velocity.y = 0;
  state.board.grounded = true;
  if (state.air.fromMounted) {
    const landing = landingQuality(state, impactSpeed);
    if (landing.wipeout) {
      Object.assign(state, triggerMovementWipeout(state, 'mounted'));
      transitions.push({ kind: 'wiped-out', at: state.simulationTime, impactSpeed });
      return;
    }
    registerAirTricks(state, events, landing.score, landing.label);
  }
  resetAir(state, state.movementMode === 'mounted');
  transitions.push({ kind: 'landed', at: state.simulationTime, impactSpeed });
}

function updatePose(state: DeterministicMovementState): void {
  const pitch = state.board.grounded ? 0 : state.air.pitch;
  const roll = state.board.grounded ? 0 : state.air.roll;
  state.transform.rotation = quaternionFromEuler(pitch, state.heading, roll);
  if (state.board.grounded) state.transform.angularVelocity = { x: 0, y: 0, z: 0 };
}

function jumpState(state: DeterministicMovementState, transitions: readonly MovementTransition[]): MovementJumpState {
  const landed = transitions.find((transition) => transition.kind === 'landed');
  const wipedOut = transitions.find((transition) => transition.kind === 'wiped-out');
  return {
    phase: wipedOut ? 'wiped-out' : landed ? 'landed' : state.board.grounded ? 'grounded' : state.transform.velocity.y >= 0 ? 'rising' : 'falling',
    verticalVelocity: state.transform.velocity.y,
    peakHeight: state.air.peakHeight,
    landingImpact: landed?.impactSpeed ?? wipedOut?.impactSpeed ?? null,
  };
}

export function stepFixedMovement(step: FixedMovementStepInput): FixedMovementStepOutput {
  const state = cloneDeterministicMovementState(step.state);
  const transitions: MovementTransition[] = [];
  const trickEvents: TrickEvent[] = [];
  state.simulationTime += step.dt;
  state.combo = expireCombo(state.combo, state.simulationTime);
  state.nearMissCooldown = Math.max(0, state.nearMissCooldown - step.dt);

  if (state.movementMode === 'wiped-out') {
    recoverFromWipeout(state, step.environment, transitions, step.dt);
  } else {
    maybeToggleMount(state, step.input, transitions);
    updateBoost(state, step.input, transitions, step.dt);
    const grinding = updateGrind(state, step.input, step.environment, trickEvents, transitions, step.dt);
    if (!grinding) {
      if (state.board.grounded && state.movementMode === 'mounted') {
        updateMountedGrounded(state, step.input, step.environment, transitions, step.dt);
        state.transform.position.x += state.transform.velocity.x * step.dt;
        state.transform.position.z += state.transform.velocity.z * step.dt;
      } else if (state.board.grounded && state.movementMode === 'on-foot') {
        updateOnFootGrounded(state, step.input, step.environment, transitions, step.dt);
      } else {
        updateAir(state, step.input, step.environment, trickEvents, transitions, step.dt);
      }
    }
    if (step.environment.nearMiss && state.movementMode === 'mounted' && state.nearMissCooldown <= 0 && state.board.speed >= 14) {
      emitTrick(state, trickEvents, 'near-miss', 90, 'Whisper pass');
      state.nearMissCooldown = MOVEMENT_TUNING.nearMissCooldown;
      transitions.push({ kind: 'near-miss', at: state.simulationTime });
    }
  }

  state.board.speed = horizontalLength(state.transform.velocity);
  updatePose(state);
  state.previousInput = {
    jump: step.input.jump,
    boost: step.input.boost,
    interact: step.input.interact,
    grab: step.input.grab,
  };
  return {
    state,
    input: step.input,
    windResponse: calculateMovementWindResponse(headingVector(state.heading), step.environment.wind, state.board.sailAngle, Math.max(0, step.input.moveY)),
    jump: jumpState(state, transitions),
    flow: state.combo.flow,
    transitions,
    trickEvents,
  };
}
