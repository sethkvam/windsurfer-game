import type { PlayerState, Quat, ServerSnapshot, Vec3 } from '../../../shared/src/index';

export interface SnapshotInterpolatorOptions {
  delayMs?: number;
  maxSnapshots?: number;
}

export class SnapshotInterpolator {
  private readonly snapshots: ServerSnapshot[] = [];
  private readonly delayMs: number;
  private readonly maxSnapshots: number;

  constructor(options: SnapshotInterpolatorOptions = {}) {
    this.delayMs = options.delayMs ?? 100;
    this.maxSnapshots = options.maxSnapshots ?? 24;
  }

  push(snapshot: ServerSnapshot): void {
    const previous = this.snapshots.at(-1);
    if (previous && snapshot.serverTime <= previous.serverTime) return;
    this.snapshots.push(structuredClone(snapshot));
    if (this.snapshots.length > this.maxSnapshots) this.snapshots.splice(0, this.snapshots.length - this.maxSnapshots);
  }

  clear(): void {
    this.snapshots.length = 0;
  }

  sample(localNow: number, localPlayerId?: string): ServerSnapshot | null {
    if (this.snapshots.length === 0) return null;
    const targetTime = localNow - this.delayMs;
    let before = this.snapshots[0];
    let after = this.snapshots.at(-1) ?? before;
    for (let index = 1; index < this.snapshots.length; index += 1) {
      const candidate = this.snapshots[index];
      if (candidate.serverTime >= targetTime) {
        after = candidate;
        before = this.snapshots[index - 1];
        break;
      }
      before = candidate;
    }
    if (before.serverTime >= after.serverTime) return structuredClone(after);
    const alpha = Math.max(0, Math.min(1, (targetTime - before.serverTime) / (after.serverTime - before.serverTime)));
    const result = structuredClone(after);
    for (const [id, latestPlayer] of Object.entries(after.players)) {
      if (id === localPlayerId) continue;
      const earlierPlayer = before.players[id];
      if (!earlierPlayer) continue;
      result.players[id] = interpolatePlayer(earlierPlayer, latestPlayer, alpha);
    }
    return result;
  }
}

function interpolatePlayer(before: PlayerState, after: PlayerState, alpha: number): PlayerState {
  return {
    ...structuredClone(after),
    transform: {
      position: lerpVec3(before.transform.position, after.transform.position, alpha),
      velocity: lerpVec3(before.transform.velocity, after.transform.velocity, alpha),
      angularVelocity: lerpVec3(before.transform.angularVelocity, after.transform.angularVelocity, alpha),
      rotation: nlerpQuat(before.transform.rotation, after.transform.rotation, alpha),
    },
    board: {
      ...after.board,
      speed: lerp(before.board.speed, after.board.speed, alpha),
      boostRemaining: lerp(before.board.boostRemaining, after.board.boostRemaining, alpha),
      wipeoutRemaining: lerp(before.board.wipeoutRemaining, after.board.wipeoutRemaining, alpha),
    },
  };
}

const lerp = (before: number, after: number, alpha: number): number => before + (after - before) * alpha;

function lerpVec3(before: Vec3, after: Vec3, alpha: number): Vec3 {
  return { x: lerp(before.x, after.x, alpha), y: lerp(before.y, after.y, alpha), z: lerp(before.z, after.z, alpha) };
}

function nlerpQuat(before: Quat, after: Quat, alpha: number): Quat {
  const sign = before.x * after.x + before.y * after.y + before.z * after.z + before.w * after.w < 0 ? -1 : 1;
  const candidate = {
    x: lerp(before.x, after.x * sign, alpha),
    y: lerp(before.y, after.y * sign, alpha),
    z: lerp(before.z, after.z * sign, alpha),
    w: lerp(before.w, after.w * sign, alpha),
  };
  const magnitude = Math.hypot(candidate.x, candidate.y, candidate.z, candidate.w) || 1;
  return { x: candidate.x / magnitude, y: candidate.y / magnitude, z: candidate.z / magnitude, w: candidate.w / magnitude };
}
