import { describe, expect, it } from 'vitest';
import {
  MOVEMENT_FIXED_STEP,
  MOVEMENT_PARITY_EPSILON,
  OPEN_WORLD_MOVEMENT_RAILS,
  createOpenWorldMovementEnvironmentLookup,
  createDeterministicMovementState,
  createDeterministicEnvironmentLookup,
  lookupDeterministicWindZone,
  stepFixedMovement,
  triggerMovementWipeout,
  type InputSnapshot,
} from '../../../../shared/src';
import { stepArcadeMovement } from '../../../../client/src/movement/simulation';
import type { MovementEnvironment } from '../../../../client/src/movement/types';
import { createPlayer } from '../factories';
import { ServerMovementSystem } from './serverMovement';

const sharedEnvironment = createDeterministicEnvironmentLookup({
  fallbackWind: { direction: { x: 0.35, y: 0, z: 0.94 }, strength: 1.05, zone: 'parity-wind' },
  surface: { height: 0, normal: { x: 0, y: 1, z: 0 }, rideable: true },
});

const clientEnvironment: MovementEnvironment = {
  wind: { direction: { x: 0.35, y: 0, z: 0.94 }, strength: 1.05, zone: 'parity-wind' },
  surfaceAt: () => ({ height: 0, normal: { x: 0, y: 1, z: 0 }, rideable: true }),
  rails: [],
};

function traceInput(sequence: number): InputSnapshot {
  return {
    sequence,
    dt: MOVEMENT_FIXED_STEP,
    moveX: sequence < 180 ? 0.35 : sequence < 360 ? -0.42 : 0.12,
    moveY: sequence > 420 && sequence < 480 ? 0.6 : 1,
    aimYaw: 0.7,
    aimPitch: 0,
    jump: sequence === 90 || sequence === 330,
    boost: sequence >= 150 && sequence < 170,
    carve: sequence >= 240 && sequence < 310,
    grab: sequence >= 92 && sequence < 116,
    interact: sequence === 400 || sequence === 440,
  };
}

describe('shared client/server movement parity', () => {
  it('runs a ten-second mixed movement trace without accumulated adapter divergence', () => {
    const player = createPlayer('parity-rider', 'Parity', 'coral', false, 0);
    player.combo.flow = 100;
    const server = new ServerMovementSystem();
    let client = createDeterministicMovementState(player.identity.id, player.transform.position);
    client.combo.flow = 100;
    let maximumDivergence = 0;

    for (let sequence = 0; sequence < 600; sequence += 1) {
      const input = traceInput(sequence);
      client = stepArcadeMovement(client, input, clientEnvironment, MOVEMENT_FIXED_STEP).state;
      server.stepPlayer(player, input, sharedEnvironment, MOVEMENT_FIXED_STEP, sequence * MOVEMENT_FIXED_STEP * 1_000);
      maximumDivergence = Math.max(maximumDivergence, Math.hypot(
        client.transform.position.x - player.transform.position.x,
        client.transform.position.y - player.transform.position.y,
        client.transform.position.z - player.transform.position.z,
      ));
    }

    expect(maximumDivergence).toBeLessThanOrEqual(MOVEMENT_PARITY_EPSILON);
    expect(player.transform).toEqual(client.transform);
    expect(player.board).toEqual(client.board);
    expect(player.movementMode).toBe(client.movementMode);
  });

  it('selects wind zones deterministically without framework or browser state', () => {
    const fallback = { direction: { x: 0, y: 0, z: 1 }, strength: 0.5, zone: 'fallback' };
    const zones = [
      { id: 'wide', center: { x: 0, y: 0, z: 0 }, radius: 20, direction: { x: 1, y: 0, z: 0 }, strength: 0.8 },
      { id: 'near', center: { x: 8, y: 0, z: 0 }, radius: 10, direction: { x: -1, y: 0, z: 0 }, strength: 1.2 },
    ];
    expect(lookupDeterministicWindZone({ x: 7, y: 0, z: 0 }, zones, fallback).zone).toBe('near');
    expect(lookupDeterministicWindZone({ x: 40, y: 0, z: 0 }, zones, fallback)).toEqual(fallback);
  });

  it('keeps canonical traversal geometry complete and scales zone and fallback wind equally', () => {
    expect(OPEN_WORLD_MOVEMENT_RAILS.find((rail) => rail.id === 'moonspine-home')).toEqual({
      id: 'moonspine-home',
      start: { x: -181, y: 18, z: 23 },
      end: { x: -235, y: 10, z: -2 },
      magical: false,
    });
    const lookup = createOpenWorldMovementEnvironmentLookup(
      { direction: { x: 0, y: 0, z: 1 }, strength: 0.5, zone: 'fallback' },
      false,
      1.18,
    );
    expect(lookup.sample({ x: 0, y: 0, z: 0 }).wind).toMatchObject({ zone: 'sanctuary-breath', strength: 0.55 * 1.18 });
    expect(lookup.sample({ x: 500, y: 0, z: 500 }).wind).toMatchObject({ zone: 'fallback', strength: 0.5 * 1.18 });
  });
});

describe('fixed movement transitions', () => {
  it('reports mounted, on-foot, jump, landing, and boost state', () => {
    let state = createDeterministicMovementState('transition-rider', { x: 0, y: 1, z: 0 });
    state.combo.flow = 100;
    const step = (overrides: Partial<InputSnapshot>) => {
      const input = { ...traceInput(0), moveX: 0, moveY: 0, boost: false, jump: false, interact: false, grab: false, ...overrides };
      const result = stepFixedMovement({ state, input, environment: sharedEnvironment.sample(state.transform.position), dt: MOVEMENT_FIXED_STEP });
      state = result.state;
      return result;
    };

    expect(step({ sequence: 0, interact: true }).transitions).toContainEqual(expect.objectContaining({ kind: 'dismounted' }));
    step({ sequence: 1, interact: false });
    expect(step({ sequence: 2, interact: true }).transitions).toContainEqual(expect.objectContaining({ kind: 'mounted' }));
    step({ sequence: 3, interact: false });
    expect(step({ sequence: 4, boost: true }).transitions).toContainEqual(expect.objectContaining({ kind: 'boost-started' }));
    step({ sequence: 5, boost: false });
    expect(step({ sequence: 6, jump: true }).transitions).toContainEqual(expect.objectContaining({ kind: 'jumped' }));
    let landed = false;
    for (let sequence = 7; sequence < 180 && !landed; sequence += 1) {
      landed = step({ sequence }).transitions.some((transition) => transition.kind === 'landed');
    }
    expect(landed).toBe(true);
  });

  it('locks wiped-out movement and reports deterministic recovery', () => {
    let state = triggerMovementWipeout(createDeterministicMovementState('wiped-rider', { x: 0, y: 1, z: 0 }));
    let recovered = false;
    for (let sequence = 0; sequence < 120 && !recovered; sequence += 1) {
      const result = stepFixedMovement({
        state,
        input: traceInput(sequence),
        environment: sharedEnvironment.sample(state.transform.position),
        dt: MOVEMENT_FIXED_STEP,
      });
      state = result.state;
      recovered = result.transitions.some((transition) => transition.kind === 'recovered');
    }
    expect(recovered).toBe(true);
    expect(state.movementMode).toBe('mounted');
    expect(state.board.grounded).toBe(true);
  });

  it('drops hidden prediction state when an authoritative respawn is projected', () => {
    const server = new ServerMovementSystem();
    const player = createPlayer('respawn-rider', 'Respawn', 'ocean', false, 0);
    for (let sequence = 0; sequence < 120; sequence += 1) {
      server.stepPlayer(player, traceInput(sequence), sharedEnvironment, MOVEMENT_FIXED_STEP, sequence * MOVEMENT_FIXED_STEP * 1_000);
    }
    expect(Math.hypot(player.transform.position.x + 8, player.transform.position.z + 6)).toBeGreaterThan(1);
    const replacement = createPlayer(player.identity.id, player.identity.name, player.identity.color, false, 0);
    Object.assign(player, replacement);
    server.resetPlayer(player.identity.id);
    server.stepPlayer(player, { ...traceInput(121), moveX: 0, moveY: 0 }, sharedEnvironment, MOVEMENT_FIXED_STEP, 3_000);
    expect(Math.hypot(player.transform.position.x + 8, player.transform.position.z + 6)).toBeLessThan(0.01);
  });
});
