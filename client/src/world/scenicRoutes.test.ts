import { describe, expect, it } from 'vitest';
import {
  RAIL_COLLIDERS,
  RAMP_COLLIDERS,
} from './physicsData';
import {
  nearestPointDistance,
  pointDistance,
  polylineLength,
  routeDetailPolicy,
  selectRoutePoints,
} from './routeGeometry';
import {
  CORAL_COURT_SHORTCUT_POINTS,
  FARWAKE_PERIMETER_POINTS,
  GRIND_RAILS,
  LANDMARKS,
  MINIGAME_ENTRANCES,
  MOONSPINE_QUILL_POINTS,
  PICKUP_SPAWNS,
  RAMPS,
  SCENIC_CIRCUIT,
  SCENIC_ROUTES,
  WORLD_METADATA,
} from './worldData';

const PRESERVED_LANDMARKS = ['hush-arch', 'moonspine', 'ink-court', 'coral-mouth', 'bellwater-fall', 'sky-quill', 'lantern-grove'];
const PRESERVED_ENTRANCES = ['gale-run-gate', 'storm-crown-gate', 'warboard-gate'];
const PRESERVED_PICKUPS = ['rifle-ruin', 'scatter-cave', 'orb-falls', 'ammo-arch', 'ammo-coral', 'health-storm', 'health-grove', 'tailwind-launch'];

describe('scenic traversal routes', () => {
  it('creates a closed two-minute perimeter circuit without slowing the rider', () => {
    expect(pointDistance(FARWAKE_PERIMETER_POINTS[0], FARWAKE_PERIMETER_POINTS.at(-1)!)).toBeLessThan(0.01);
    expect(SCENIC_CIRCUIT.primaryDistance).toBeCloseTo(polylineLength(FARWAKE_PERIMETER_POINTS), 5);
    expect(SCENIC_CIRCUIT.totalDistance).toBeCloseTo(
      SCENIC_ROUTES.reduce((total, route) => total + polylineLength(route.points), 0),
      5,
    );
    expect(SCENIC_CIRCUIT.assumedSpeed).toBe(30);
    expect(SCENIC_CIRCUIT.expectedSeconds).toBeGreaterThanOrEqual(120);
    expect(SCENIC_CIRCUIT.expectedSeconds).toBeLessThanOrEqual(180);
  });

  it('connects the cave shortcut and cliff rail line directly to the perimeter current', () => {
    for (const endpoint of [CORAL_COURT_SHORTCUT_POINTS[0], CORAL_COURT_SHORTCUT_POINTS.at(-1)!]) {
      expect(nearestPointDistance(endpoint, FARWAKE_PERIMETER_POINTS)).toBeLessThan(0.01);
    }
    for (const endpoint of [MOONSPINE_QUILL_POINTS[0], MOONSPINE_QUILL_POINTS.at(-1)!]) {
      expect(nearestPointDistance(endpoint, FARWAKE_PERIMETER_POINTS)).toBeLessThan(0.01);
    }
    expect(SCENIC_ROUTES.map((route) => route.kind)).toEqual(['wind-current', 'shortcut', 'launch-rail']);
  });

  it('keeps route points reachable inside the authored world', () => {
    for (const route of SCENIC_ROUTES) {
      expect(route.points.length).toBeGreaterThan(2);
      for (let index = 1; index < route.points.length; index += 1) {
        expect(
          pointDistance(route.points[index - 1], route.points[index]),
          `${route.id} segment ${index - 1}-${index}`,
        ).toBeLessThan(100);
      }
      for (const point of route.points) {
        expect(Math.hypot(point[0], point[2])).toBeLessThan(WORLD_METADATA.radius);
      }
    }
  });

  it('backs every authored scenic rail and ramp with a matching physics collider', () => {
    const railIds = new Set(GRIND_RAILS.map((rail) => rail.id));
    const rampIds = new Set(RAMPS.map((ramp) => ramp.id));
    const railColliderIds = new Set(RAIL_COLLIDERS.map((collider) => collider.id));
    const rampColliderIds = new Set(RAMP_COLLIDERS.map((collider) => collider.id));
    for (const route of SCENIC_ROUTES) {
      for (const railId of route.railIds) {
        expect(railIds.has(railId)).toBe(true);
        expect(railColliderIds.has(`physics-${railId}`)).toBe(true);
      }
      for (const rampId of route.rampIds) {
        expect(rampIds.has(rampId)).toBe(true);
        expect(rampColliderIds.has(`physics-${rampId}`)).toBe(true);
      }
    }
  });

  it('preserves every existing landmark, mode gate, and pickup', () => {
    expect(LANDMARKS.map((item) => item.id)).toEqual(PRESERVED_LANDMARKS);
    expect(MINIGAME_ENTRANCES.map((item) => item.id)).toEqual(PRESERVED_ENTRANCES);
    expect(PICKUP_SPAWNS.map((item) => item.id)).toEqual(PRESERVED_PICKUPS);
  });
});

describe('route detail budget', () => {
  it('increases static guidance monotonically across quality levels', () => {
    const low = routeDetailPolicy('low', false);
    const medium = routeDetailPolicy('medium', false);
    const high = routeDetailPolicy('high', false);
    expect(low.bannerCount).toBeLessThan(medium.bannerCount);
    expect(medium.bannerCount).toBeLessThan(high.bannerCount);
    expect(low.silhouetteCount).toBeLessThan(medium.silhouetteCount);
    expect(medium.silhouetteCount).toBeLessThan(high.silhouetteCount);
    expect(low.guideStride).toBeGreaterThan(medium.guideStride);
    expect(medium.guideStride).toBeGreaterThan(high.guideStride);
  });

  it('uses one trail layer and fewer markers under reduced motion', () => {
    const normal = routeDetailPolicy('high', false);
    const reduced = routeDetailPolicy('high', true);
    expect(reduced.trailLayers).toBe(1);
    expect(reduced.bannerCount).toBeLessThan(normal.bannerCount);
    expect(selectRoutePoints(FARWAKE_PERIMETER_POINTS, reduced.guideStride).length)
      .toBeLessThan(selectRoutePoints(FARWAKE_PERIMETER_POINTS, normal.guideStride).length);
  });
});
