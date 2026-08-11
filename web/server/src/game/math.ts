import type { Quat, Vec3 } from '../../../shared/src/index';

export const add = (a: Vec3, b: Vec3): Vec3 => ({ x: a.x + b.x, y: a.y + b.y, z: a.z + b.z });
export const subtract = (a: Vec3, b: Vec3): Vec3 => ({ x: a.x - b.x, y: a.y - b.y, z: a.z - b.z });
export const scale = (value: Vec3, amount: number): Vec3 => ({ x: value.x * amount, y: value.y * amount, z: value.z * amount });
export const dot = (a: Vec3, b: Vec3): number => a.x * b.x + a.y * b.y + a.z * b.z;
export const lengthSquared = (value: Vec3): number => dot(value, value);
export const length = (value: Vec3): number => Math.sqrt(lengthSquared(value));
export const distanceSquared = (a: Vec3, b: Vec3): number => lengthSquared(subtract(a, b));
export const horizontalDistanceSquared = (a: Vec3, b: Vec3): number => {
  const x = a.x - b.x;
  const z = a.z - b.z;
  return x * x + z * z;
};

export function normalize(value: Vec3): Vec3 | null {
  const magnitude = length(value);
  if (!Number.isFinite(magnitude) || magnitude < 0.0001) return null;
  return scale(value, 1 / magnitude);
}

export const yawForward = (yaw: number): Vec3 => ({ x: Math.sin(yaw), y: 0, z: Math.cos(yaw) });
export const yawQuaternion = (yaw: number): Quat => ({ x: 0, y: Math.sin(yaw / 2), z: 0, w: Math.cos(yaw / 2) });

export function quaternionYaw(rotation: Quat): number {
  return Math.atan2(
    2 * (rotation.w * rotation.y + rotation.x * rotation.z),
    1 - 2 * (rotation.y * rotation.y + rotation.z * rotation.z),
  );
}

export const clamp = (value: number, minimum: number, maximum: number): number =>
  Math.max(minimum, Math.min(maximum, value));

export function closestRayDistance(origin: Vec3, direction: Vec3, point: Vec3): { along: number; distanceSquared: number } {
  const offset = subtract(point, origin);
  const along = dot(offset, direction);
  const closest = add(origin, scale(direction, Math.max(0, along)));
  return { along, distanceSquared: distanceSquared(closest, point) };
}
