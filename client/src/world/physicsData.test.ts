import { describe, expect, it } from 'vitest';
import { DEBRIS_SEEDS, RAIL_COLLIDERS, RAMP_COLLIDERS, SANCTUARY_COLLIDER, debrisCount } from './physicsData';
import { GRIND_RAILS, RAMPS, SANCTUARY } from './worldData';

describe('world physics budget', () => {
  it('matches fixed collider descriptors to authored sanctuary and routes', () => {
    expect(SANCTUARY_COLLIDER.radius).toBe(SANCTUARY.radius);
    expect(RAMP_COLLIDERS).toHaveLength(RAMPS.length);
    expect(RAIL_COLLIDERS).toHaveLength(GRIND_RAILS.length);
    for (const collider of [...RAMP_COLLIDERS, ...RAIL_COLLIDERS]) {
      expect(collider.halfExtents.every((extent) => extent > 0)).toBe(true);
    }
  });

  it('scales debris down predictably and minimizes reduced motion', () => {
    expect(debrisCount('low', false)).toBe(2);
    expect(debrisCount('medium', false)).toBe(4);
    expect(debrisCount('high', false)).toBe(DEBRIS_SEEDS.length);
    expect(debrisCount('high', true)).toBe(1);
  });
});

