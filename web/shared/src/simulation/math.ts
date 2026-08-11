import type { Quat, Vec3 } from '../contracts';

export const TAU = Math.PI * 2;

export const clamp = (value: number, minimum: number, maximum: number): number =>
  Math.min(maximum, Math.max(minimum, value));

export const lerp = (from: number, to: number, amount: number): number =>
  from + (to - from) * clamp(amount, 0, 1);

export const add = (a: Vec3, b: Vec3): Vec3 => ({ x: a.x + b.x, y: a.y + b.y, z: a.z + b.z });
export const subtract = (a: Vec3, b: Vec3): Vec3 => ({ x: a.x - b.x, y: a.y - b.y, z: a.z - b.z });
export const scale = (value: Vec3, amount: number): Vec3 => ({ x: value.x * amount, y: value.y * amount, z: value.z * amount });
export const dot = (a: Vec3, b: Vec3): number => a.x * b.x + a.y * b.y + a.z * b.z;
export const length = (value: Vec3): number => Math.hypot(value.x, value.y, value.z);
export const horizontalLength = (value: Vec3): number => Math.hypot(value.x, value.z);

export function normalize(value: Vec3, fallback: Vec3 = { x: 0, y: 0, z: 1 }): Vec3 {
  const magnitude = length(value);
  return magnitude > 1e-6 ? scale(value, 1 / magnitude) : { ...fallback };
}

export function normalizeHorizontal(value: Vec3, fallback: Vec3 = { x: 0, y: 0, z: 1 }): Vec3 {
  const magnitude = horizontalLength(value);
  return magnitude > 1e-6 ? { x: value.x / magnitude, y: 0, z: value.z / magnitude } : { ...fallback };
}

export const headingVector = (heading: number): Vec3 => ({ x: Math.sin(heading), y: 0, z: Math.cos(heading) });
export const wrapAngle = (angle: number): number => Math.atan2(Math.sin(angle), Math.cos(angle));
export const yawFromVector = (value: Vec3): number => Math.atan2(value.x, value.z);

export function yawFromQuaternion(rotation: Quat): number {
  return Math.atan2(
    2 * (rotation.w * rotation.y + rotation.x * rotation.z),
    1 - 2 * (rotation.y * rotation.y + rotation.z * rotation.z),
  );
}

export function distancePointToSegment(point: Vec3, start: Vec3, end: Vec3): { distance: number; progress: number } {
  const segment = subtract(end, start);
  const segmentLengthSquared = dot(segment, segment);
  const progress = segmentLengthSquared > 1e-6
    ? clamp(dot(subtract(point, start), segment) / segmentLengthSquared, 0, 1)
    : 0;
  return { distance: length(subtract(point, add(start, scale(segment, progress)))), progress };
}

export function quaternionFromEuler(pitch: number, yaw: number, roll: number): Quat {
  const cy = Math.cos(yaw * 0.5);
  const sy = Math.sin(yaw * 0.5);
  const cp = Math.cos(pitch * 0.5);
  const sp = Math.sin(pitch * 0.5);
  const cr = Math.cos(roll * 0.5);
  const sr = Math.sin(roll * 0.5);
  return {
    x: sp * cy * cr + cp * sy * sr,
    y: cp * sy * cr - sp * cy * sr,
    z: cp * cy * sr - sp * sy * cr,
    w: cp * cy * cr + sp * sy * sr,
  };
}
