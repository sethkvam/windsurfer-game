import type { GraphicsQuality } from '../rendering/palette';
import type { WorldPoint } from './worldData';

export interface PerimeterRouteOptions {
  baseRadius: number;
  radialDrift: number;
  radialRipple: number;
  startAngle?: number;
  subdivisions: number;
  turns: number;
}

export interface RouteDetailPolicy {
  bannerCount: number;
  guideStride: number;
  silhouetteCount: number;
  trailLayers: number;
}

/**
 * Produces a closed, deterministic double-track current. The slow radial drift
 * keeps consecutive laps visually distinct while returning to the same gate.
 */
export function createPerimeterRoutePoints({
  baseRadius,
  radialDrift,
  radialRipple,
  startAngle = 0,
  subdivisions,
  turns,
}: PerimeterRouteOptions): readonly WorldPoint[] {
  if (!Number.isInteger(subdivisions) || subdivisions < 8) {
    throw new Error('Perimeter routes require at least eight subdivisions.');
  }
  if (!(turns > 0)) throw new Error('Perimeter routes require a positive turn count.');

  return Array.from({ length: subdivisions + 1 }, (_, index) => {
    const progress = index / subdivisions;
    const angle = startAngle + progress * turns * Math.PI * 2;
    const radius = baseRadius
      + Math.cos(progress * Math.PI * 2) * radialDrift
      + Math.sin(angle * 3 + progress * Math.PI * 2) * radialRipple;
    return [
      roundCoordinate(Math.cos(angle) * radius),
      roundCoordinate(2.2 + Math.sin(angle * 2) * 1.4),
      roundCoordinate(Math.sin(angle) * radius),
    ] as WorldPoint;
  });
}

export function polylineLength(points: readonly WorldPoint[]): number {
  let length = 0;
  for (let index = 1; index < points.length; index += 1) {
    const previous = points[index - 1];
    const current = points[index];
    length += Math.hypot(
      current[0] - previous[0],
      current[1] - previous[1],
      current[2] - previous[2],
    );
  }
  return length;
}

export function pointDistance(left: WorldPoint, right: WorldPoint): number {
  return Math.hypot(left[0] - right[0], left[1] - right[1], left[2] - right[2]);
}

export function nearestPointDistance(point: WorldPoint, points: readonly WorldPoint[]): number {
  return points.reduce((nearest, candidate) => Math.min(nearest, pointDistance(point, candidate)), Number.POSITIVE_INFINITY);
}

export function selectRoutePoints(points: readonly WorldPoint[], stride: number): readonly WorldPoint[] {
  if (points.length <= 2) return [];
  const safeStride = Math.max(1, Math.floor(stride));
  return points.slice(1, -1).filter((_, index) => index % safeStride === 0);
}

export function sampleRoutePoints(points: readonly WorldPoint[], count: number): readonly WorldPoint[] {
  if (count <= 0 || points.length === 0) return [];
  if (count === 1) return [points[0]];
  return Array.from({ length: Math.min(count, points.length) }, (_, index) => {
    const sourceIndex = Math.round(index * (points.length - 1) / (Math.min(count, points.length) - 1));
    return points[sourceIndex];
  });
}

export function routeDetailPolicy(
  graphicsQuality: GraphicsQuality,
  reducedMotion: boolean,
): RouteDetailPolicy {
  if (reducedMotion) {
    return graphicsQuality === 'low'
      ? { bannerCount: 4, guideStride: 12, silhouetteCount: 3, trailLayers: 1 }
      : { bannerCount: 7, guideStride: 8, silhouetteCount: 5, trailLayers: 1 };
  }
  if (graphicsQuality === 'low') {
    return { bannerCount: 5, guideStride: 10, silhouetteCount: 3, trailLayers: 1 };
  }
  if (graphicsQuality === 'medium') {
    return { bannerCount: 10, guideStride: 6, silhouetteCount: 6, trailLayers: 2 };
  }
  return { bannerCount: 16, guideStride: 3, silhouetteCount: 9, trailLayers: 2 };
}

function roundCoordinate(value: number): number {
  return Math.round(value * 1_000) / 1_000;
}
