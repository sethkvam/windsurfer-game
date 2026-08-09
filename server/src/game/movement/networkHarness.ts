import {
  MOVEMENT_FIXED_STEP,
  MOVEMENT_INPUT_HZ,
  MOVEMENT_SNAPSHOT_HZ,
  cloneDeterministicMovementState,
  createDeterministicEnvironmentLookup,
  createDeterministicMovementState,
  stepFixedMovement,
  type DeterministicMovementState,
  type InputSnapshot,
} from '../../../../shared/src/index';

export interface AdverseNetworkConfig {
  seed: number;
  latencyMs: number;
  jitterMs: number;
  lossRate: number;
  duplicationRate: number;
  reorderingRate: number;
  durationSeconds: number;
}

export interface AdverseNetworkMetrics {
  localResponseMs: number;
  corrections: number[];
  maxCorrection: number;
  p95Correction: number;
  acceptedInputs: number;
  uniqueAcceptedInputs: number;
  staleOrDuplicateInputs: number;
  deliveredSnapshots: number;
  finalPredictionError: number;
}

interface InputPacket {
  kind: 'input';
  deliveryTime: number;
  input: InputSnapshot;
}

interface SnapshotPacket {
  kind: 'snapshot';
  deliveryTime: number;
  createdAt: number;
  acknowledgedSequence: number;
  state: DeterministicMovementState;
}

interface PredictedStep {
  at: number;
  input: InputSnapshot;
}

const distance = (a: DeterministicMovementState, b: DeterministicMovementState): number => Math.hypot(
  a.transform.position.x - b.transform.position.x,
  a.transform.position.y - b.transform.position.y,
  a.transform.position.z - b.transform.position.z,
);

function seededRandom(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state = (Math.imul(state, 1_664_525) + 1_013_904_223) >>> 0;
    return state / 0x1_0000_0000;
  };
}

function percentile(values: readonly number[], proportion: number): number {
  if (values.length === 0) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[Math.min(sorted.length - 1, Math.ceil(sorted.length * proportion) - 1)];
}

function traceInput(sequence: number): InputSnapshot {
  const time = sequence / MOVEMENT_INPUT_HZ;
  return {
    sequence,
    dt: 1 / MOVEMENT_INPUT_HZ,
    moveX: time < 3 ? 0.18 : time < 6 ? -0.5 : time < 9 ? 0.72 : -0.12,
    moveY: time < 10.5 ? 1 : time < 11 ? -0.6 : 0.8,
    aimYaw: Math.sin(time * 0.31) * 0.8,
    aimPitch: 0,
    jump: sequence === 38 || sequence === 176 || sequence === 282,
    boost: sequence >= 90 && sequence < 96,
    carve: sequence >= 135 && sequence < 180,
    grab: sequence >= 40 && sequence < 52,
    interact: false,
  };
}

const neutralInput = (): InputSnapshot => ({
  sequence: 0,
  dt: 1 / MOVEMENT_INPUT_HZ,
  moveX: 0,
  moveY: 0,
  aimYaw: 0,
  aimPitch: 0,
  jump: false,
  boost: false,
  carve: false,
  grab: false,
  interact: false,
});

/** Deterministic prediction/replay harness; it deliberately contains no timers or browser APIs. */
export function runAdverseMovementNetwork(config: AdverseNetworkConfig): AdverseNetworkMetrics {
  const random = seededRandom(config.seed);
  const environment = createDeterministicEnvironmentLookup({
    fallbackWind: { direction: { x: 0.72, y: 0, z: 0.69 }, strength: 0.72, zone: 'baseline' },
    zones: [
      { id: 'east-crosswind', center: { x: 24, y: 0, z: 40 }, radius: 30, direction: { x: -0.35, y: 0, z: 0.94 }, strength: 1.15 },
      { id: 'north-tailwind', center: { x: -40, y: 0, z: 95 }, radius: 34, direction: { x: 0.18, y: 0, z: 0.98 }, strength: 1.3 },
    ],
    surface: { height: 0, normal: { x: 0, y: 1, z: 0 }, rideable: true },
  });
  let predicted = createDeterministicMovementState('network-rider');
  let authority = createDeterministicMovementState('network-rider');
  predicted.combo.flow = 100;
  authority.combo.flow = 100;
  let currentClientInput = neutralInput();
  let currentServerInput = neutralInput();
  let nextSequence = 0;
  let acknowledgedSequence = -1;
  let latestAppliedSnapshotAt = -1;
  let localResponseMs = Number.POSITIVE_INFINITY;
  const inputPackets: InputPacket[] = [];
  const snapshotPackets: SnapshotPacket[] = [];
  const predictedSteps: PredictedStep[] = [];
  const corrections: number[] = [];
  const acceptedSequences = new Set<number>();
  let acceptedInputs = 0;
  let staleOrDuplicateInputs = 0;
  let deliveredSnapshots = 0;
  const initialPosition = { ...predicted.transform.position };

  const deliveryDelay = (): number => {
    const oneWay = config.latencyMs / 2;
    const jitter = (random() * 2 - 1) * config.jitterMs;
    const reorder = random() < config.reorderingRate ? random() * (oneWay + config.jitterMs) : 0;
    return Math.max(0, oneWay + jitter + reorder);
  };

  const enqueueInput = (input: InputSnapshot, nowMs: number): void => {
    if (random() < config.lossRate) return;
    inputPackets.push({ kind: 'input', input, deliveryTime: nowMs + deliveryDelay() });
    if (random() < config.duplicationRate) {
      inputPackets.push({ kind: 'input', input: { ...input }, deliveryTime: nowMs + deliveryDelay() });
    }
  };

  const enqueueSnapshot = (nowMs: number): void => {
    if (random() < config.lossRate * 0.5) return;
    const packet: SnapshotPacket = {
      kind: 'snapshot',
      createdAt: nowMs,
      deliveryTime: nowMs + deliveryDelay(),
      acknowledgedSequence,
      state: cloneDeterministicMovementState(authority),
    };
    snapshotPackets.push(packet);
    if (random() < config.duplicationRate * 0.5) {
      snapshotPackets.push({ ...packet, state: cloneDeterministicMovementState(packet.state), deliveryTime: nowMs + deliveryDelay() });
    }
  };

  const totalTicks = Math.round(config.durationSeconds / MOVEMENT_FIXED_STEP);
  for (let tick = 0; tick < totalTicks; tick += 1) {
    const nowMs = tick * MOVEMENT_FIXED_STEP * 1_000;
    if (tick % (60 / MOVEMENT_INPUT_HZ) === 0) {
      currentClientInput = traceInput(nextSequence++);
      enqueueInput(currentClientInput, nowMs);
    }
    predicted = stepFixedMovement({
      state: predicted,
      input: { ...currentClientInput, dt: MOVEMENT_FIXED_STEP },
      environment: environment.sample(predicted.transform.position),
      dt: MOVEMENT_FIXED_STEP,
    }).state;
    predictedSteps.push({ at: nowMs, input: currentClientInput });
    if (!Number.isFinite(localResponseMs)) {
      const moved = Math.hypot(
        predicted.transform.position.x - initialPosition.x,
        predicted.transform.position.z - initialPosition.z,
      );
      if (moved > 0.001) localResponseMs = nowMs;
    }

    const readyInputs = inputPackets
      .filter((packet) => packet.deliveryTime <= nowMs)
      .sort((a, b) => a.deliveryTime - b.deliveryTime);
    for (const packet of readyInputs) {
      const index = inputPackets.indexOf(packet);
      if (index >= 0) inputPackets.splice(index, 1);
      if (packet.input.sequence <= acknowledgedSequence) {
        staleOrDuplicateInputs += 1;
        continue;
      }
      acknowledgedSequence = packet.input.sequence;
      currentServerInput = packet.input;
      acceptedSequences.add(packet.input.sequence);
      acceptedInputs += 1;
    }
    authority = stepFixedMovement({
      state: authority,
      input: { ...currentServerInput, dt: MOVEMENT_FIXED_STEP },
      environment: environment.sample(authority.transform.position),
      dt: MOVEMENT_FIXED_STEP,
    }).state;

    if (tick % (60 / MOVEMENT_SNAPSHOT_HZ) === 0) enqueueSnapshot(nowMs);
    const readySnapshots = snapshotPackets
      .filter((packet) => packet.deliveryTime <= nowMs)
      .sort((a, b) => a.deliveryTime - b.deliveryTime);
    for (const packet of readySnapshots) {
      const index = snapshotPackets.indexOf(packet);
      if (index >= 0) snapshotPackets.splice(index, 1);
      if (packet.createdAt <= latestAppliedSnapshotAt) continue;
      latestAppliedSnapshotAt = packet.createdAt;
      let reconciled = cloneDeterministicMovementState(packet.state);
      for (const replay of predictedSteps) {
        if (replay.at <= packet.createdAt || replay.at > nowMs) continue;
        reconciled = stepFixedMovement({
          state: reconciled,
          input: { ...replay.input, dt: MOVEMENT_FIXED_STEP },
          environment: environment.sample(reconciled.transform.position),
          dt: MOVEMENT_FIXED_STEP,
        }).state;
      }
      corrections.push(distance(predicted, reconciled));
      predicted = reconciled;
      deliveredSnapshots += 1;
    }
    const trimBefore = latestAppliedSnapshotAt - 500;
    while (predictedSteps.length > 0 && predictedSteps[0].at < trimBefore) predictedSteps.shift();
  }

  return {
    localResponseMs,
    corrections,
    maxCorrection: Math.max(0, ...corrections),
    p95Correction: percentile(corrections, 0.95),
    acceptedInputs,
    uniqueAcceptedInputs: acceptedSequences.size,
    staleOrDuplicateInputs,
    deliveredSnapshots,
    finalPredictionError: distance(predicted, authority),
  };
}
