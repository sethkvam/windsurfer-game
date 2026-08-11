import type { Quat, Vec3 } from '../../../shared/src';

export const TAU = Math.PI * 2;

export function clamp(value: number, minimum: number, maximum: number): number {
  return Math.min(maximum, Math.max(minimum, value));
}

export function lerp(from: number, to: number, amount: number): number {
  return from + (to - from) * clamp(amount, 0, 1);
}

export function add(a: Vec3, b: Vec3): Vec3 {
  return { x: a.x + b.x, y: a.y + b.y, z: a.z + b.z };
}

export function subtract(a: Vec3, b: Vec3): Vec3 {
  return { x: a.x - b.x, y: a.y - b.y, z: a.z - b.z };
}

export function scale(vector: Vec3, amount: number): Vec3 {
  return { x: vector.x * amount, y: vector.y * amount, z: vector.z * amount };
}

export function dot(a: Vec3, b: Vec3): number {
  return a.x * b.x + a.y * b.y + a.z * b.z;
}

export function length(vector: Vec3): number {
  return Math.hypot(vector.x, vector.y, vector.z);
}

export function horizontalLength(vector: Vec3): number {
  return Math.hypot(vector.x, vector.z);
}

export function normalize(vector: Vec3, fallback: Vec3 = { x: 0, y: 0, z: 1 }): Vec3 {
  const magnitude = length(vector);
  return magnitude > 1e-6 ? scale(vector, 1 / magnitude) : { ...fallback };
}

export function normalizeHorizontal(vector: Vec3, fallback: Vec3 = { x: 0, y: 0, z: 1 }): Vec3 {
  const magnitude = horizontalLength(vector);
  return magnitude > 1e-6 ? { x: vector.x / magnitude, y: 0, z: vector.z / magnitude } : { ...fallback };
}

export function headingVector(heading: number): Vec3 {
  return { x: Math.sin(heading), y: 0, z: Math.cos(heading) };
}

export function wrapAngle(angle: number): number {
  return Math.atan2(Math.sin(angle), Math.cos(angle));
}

export function yawFromVector(vector: Vec3): number {
  return Math.atan2(vector.x, vector.z);
}

export function distancePointToSegment(point: Vec3, start: Vec3, end: Vec3): { distance: number; progress: number } {
  const segment = subtract(end, start);
  const lengthSquared = dot(segment, segment);
  const progress = lengthSquared > 1e-6 ? clamp(dot(subtract(point, start), segment) / lengthSquared, 0, 1) : 0;
  const closest = add(start, scale(segment, progress));
  return { distance: length(subtract(point, closest)), progress };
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
