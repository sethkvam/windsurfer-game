import {
  MOVEMENT_FIXED_STEP,
  cloneDeterministicMovementState,
  createDeterministicMovementState,
  yawFromQuaternion,
  type InputSnapshot,
  type PlayerState,
} from '../../../shared/src';
import { stepArcadeMovement } from './simulation';
import type { ArcadeMovementState, MovementEnvironment } from './types';

interface BufferedPredictedInput {
  input: InputSnapshot;
  state: ArcadeMovementState;
}

export interface MovementReconciliationOptions {
  hardReset?: boolean;
}

export interface MovementReconciliationResult {
  state: ArcadeMovementState;
  correction: number;
  replayedInputs: number;
  acknowledgedSequence: number;
  ignoredStaleSnapshot: boolean;
}

export type ReconciliationEnvironment = (state: ArcadeMovementState) => MovementEnvironment;

function correctionDistance(a: ArcadeMovementState, b: ArcadeMovementState): number {
  return Math.hypot(
    a.transform.position.x - b.transform.position.x,
    a.transform.position.y - b.transform.position.y,
    a.transform.position.z - b.transform.position.z,
  );
}

function projectAuthoritativeState(
  hidden: ArcadeMovementState,
  player: PlayerState,
  previousInput: InputSnapshot | null,
  simulationTime: number,
): ArcadeMovementState {
  const state = cloneDeterministicMovementState(hidden);
  state.playerId = player.identity.id;
  state.transform = structuredClone(player.transform);
  state.movementMode = player.movementMode;
  state.board = structuredClone(player.board);
  state.combo = { ...player.combo, lastTrickAt: hidden.combo.lastTrickAt };
  state.heading = player.board.grounded ? yawFromQuaternion(player.transform.rotation) : hidden.heading;
  state.simulationTime = simulationTime;
  state.previousInput = previousInput
    ? { jump: previousInput.jump, boost: previousInput.boost, interact: previousInput.interact, grab: previousInput.grab }
    : { jump: false, boost: false, interact: false, grab: false };
  return state;
}

/**
 * Buffers the exact 60 Hz prediction trace and replays only inputs newer than
 * the server's acknowledged sequence. Snapshot order is monotonic even if a
 * transport or test harness reorders deliveries.
 */
export class MovementPredictionReconciler {
  private entries: BufferedPredictedInput[] = [];
  private lastAcknowledgedSequence = -1;
  private lastAuthorityState: ArcadeMovementState | null = null;

  get pendingInputCount(): number {
    return this.entries.length;
  }

  record(input: InputSnapshot, predictedState: ArcadeMovementState): void {
    if (input.sequence <= this.lastAcknowledgedSequence) return;
    const existing = this.entries.find((entry) => entry.input.sequence === input.sequence);
    if (existing) {
      existing.input = { ...input };
      existing.state = cloneDeterministicMovementState(predictedState);
      return;
    }
    this.entries.push({ input: { ...input }, state: cloneDeterministicMovementState(predictedState) });
    this.entries.sort((a, b) => a.input.sequence - b.input.sequence);
    if (this.entries.length > 360) this.entries.splice(0, this.entries.length - 360);
  }

  clear(): void {
    this.entries = [];
    this.lastAcknowledgedSequence = -1;
    this.lastAuthorityState = null;
  }

  reconcile(
    predicted: ArcadeMovementState,
    authoritative: PlayerState,
    environmentFor: ReconciliationEnvironment,
    options: MovementReconciliationOptions = {},
  ): MovementReconciliationResult {
    const acknowledgedSequence = authoritative.lastProcessedInput;
    const respawnReset = acknowledgedSequence === -1 && this.lastAcknowledgedSequence >= 0;
    const hardReset = options.hardReset === true || respawnReset;
    if (acknowledgedSequence < this.lastAcknowledgedSequence && !hardReset) {
      return {
        state: cloneDeterministicMovementState(predicted),
        correction: 0,
        replayedInputs: 0,
        acknowledgedSequence,
        ignoredStaleSnapshot: true,
      };
    }

    const acknowledgedEntry = [...this.entries]
      .reverse()
      .find((entry) => entry.input.sequence <= acknowledgedSequence) ?? null;
    const pending = hardReset
      ? []
      : this.entries.filter((entry) => entry.input.sequence > acknowledgedSequence);
    const hidden = hardReset
      ? createDeterministicMovementState(authoritative.identity.id, authoritative.transform.position, yawFromQuaternion(authoritative.transform.rotation))
      : acknowledgedEntry?.state ?? this.lastAuthorityState ?? predicted;
    const baseTime = hardReset
      ? predicted.simulationTime
      : Math.max(0, predicted.simulationTime - pending.length * MOVEMENT_FIXED_STEP);
    let reconciled = projectAuthoritativeState(
      hidden,
      authoritative,
      acknowledgedEntry?.input ?? null,
      baseTime,
    );
    this.lastAuthorityState = cloneDeterministicMovementState(reconciled);

    for (const entry of pending) {
      reconciled = stepArcadeMovement(
        reconciled,
        { ...entry.input, dt: MOVEMENT_FIXED_STEP },
        environmentFor(reconciled),
        MOVEMENT_FIXED_STEP,
      ).state;
      entry.state = cloneDeterministicMovementState(reconciled);
    }
    this.entries = pending;
    this.lastAcknowledgedSequence = acknowledgedSequence;
    return {
      state: reconciled,
      correction: correctionDistance(predicted, reconciled),
      replayedInputs: pending.length,
      acknowledgedSequence,
      ignoredStaleSnapshot: false,
    };
  }
}
