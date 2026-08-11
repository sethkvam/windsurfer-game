import { describe, expect, it } from 'vitest';
import type { InputSnapshot, PlayerState } from '../../../shared/src';
import { createArcadeMovementState, stepArcadeMovement } from './simulation';
import { MovementPredictionReconciler } from './reconciliation';
import type { ArcadeMovementState, MovementEnvironment } from './types';

const environment: MovementEnvironment = {
  wind: { direction: { x: 0, y: 0, z: 1 }, strength: 1, zone: 'reconcile' },
  surfaceAt: () => ({ height: 0, normal: { x: 0, y: 1, z: 0 }, rideable: true }),
  rails: [],
};

const input = (sequence: number): InputSnapshot => ({
  sequence,
  dt: 1 / 60,
  moveX: sequence < 30 ? 0.25 : -0.2,
  moveY: 1,
  aimYaw: 0,
  aimPitch: 0,
  jump: sequence === 12,
  boost: false,
  carve: false,
  grab: false,
  interact: false,
});

function playerFrom(state: ArcadeMovementState, lastProcessedInput: number): PlayerState {
  return {
    identity: { id: state.playerId, name: 'Rider', color: 'coral', isBot: false },
    transform: structuredClone(state.transform),
    movementMode: state.movementMode,
    board: structuredClone(state.board),
    health: { current: 100, max: 100, eliminated: false, respawnAt: null },
    inventory: {
      selected: 'zephyr-rifle',
      tailwindUntil: null,
      weapons: {
        'zephyr-rifle': { id: 'zephyr-rifle', ammo: 8, reserve: 16, reloadEndsAt: null },
        'coral-scatter': { id: 'coral-scatter', ammo: 0, reserve: 0, reloadEndsAt: null },
        'gale-orb': { id: 'gale-orb', ammo: 0, reserve: 0, reloadEndsAt: null },
      },
    },
    combo: structuredClone(state.combo),
    score: 0,
    lastProcessedInput,
  };
}

describe('movement prediction reconciliation', () => {
  it('replays only unacknowledged fixed-step inputs over an authoritative snapshot', () => {
    const reconciler = new MovementPredictionReconciler();
    let predicted = createArcadeMovementState('rider');
    let authority = createArcadeMovementState('rider');
    for (let sequence = 0; sequence < 60; sequence += 1) {
      predicted = stepArcadeMovement(predicted, input(sequence), environment).state;
      reconciler.record(input(sequence), predicted);
      if (sequence <= 35) authority = stepArcadeMovement(authority, input(sequence), environment).state;
    }
    const expected = structuredClone(predicted.transform);
    predicted.transform.position.x += 3;
    const result = reconciler.reconcile(predicted, playerFrom(authority, 35), () => environment);
    expect(result.replayedInputs).toBe(24);
    expect(result.correction).toBeGreaterThan(2.9);
    expect(result.state.transform).toEqual(expected);
    expect(reconciler.pendingInputCount).toBe(24);
  });

  it('ignores stale acknowledgements and clears pending motion on a hard respawn reset', () => {
    const reconciler = new MovementPredictionReconciler();
    let predicted = createArcadeMovementState('rider');
    for (let sequence = 0; sequence < 12; sequence += 1) {
      predicted = stepArcadeMovement(predicted, input(sequence), environment).state;
      reconciler.record(input(sequence), predicted);
    }
    const first = reconciler.reconcile(predicted, playerFrom(predicted, 6), () => environment);
    expect(first.replayedInputs).toBe(5);
    expect(reconciler.reconcile(first.state, playerFrom(predicted, 5), () => environment).ignoredStaleSnapshot).toBe(true);

    const respawn = playerFrom(createArcadeMovementState('rider', { x: -8, y: 1, z: -6 }), -1);
    const reset = reconciler.reconcile(first.state, respawn, () => environment);
    expect(reset.replayedInputs).toBe(0);
    expect(reset.state.transform).toEqual(respawn.transform);
    expect(reconciler.pendingInputCount).toBe(0);
  });
});
