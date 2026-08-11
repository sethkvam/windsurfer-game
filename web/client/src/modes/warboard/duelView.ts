import type {
  WarboardDuelParticipantSnapshot,
  WarboardPieceKind,
  Vec3,
} from '../../../../shared/src/index';

export interface WarboardDuelVisualInput {
  moveX: number;
  moveY: number;
  aimYaw: number;
}

export interface WarboardDuelVisualPose {
  position: Vec3;
  aimYaw: number;
}

const VISUAL_PREDICTION_SECONDS = 0.08;
const ARENA_RADIUS = 7;
const PIECE_SPEED: Record<WarboardPieceKind, number> = {
  crown: 4.8,
  rider: 7.2,
  gust: 6.2,
  reef: 3.8,
};

/** Interpolates authoritative snapshots without inventing health, hits, or results. */
export function interpolateDuelPose(
  previous: WarboardDuelParticipantSnapshot,
  current: WarboardDuelParticipantSnapshot,
  alpha: number,
): WarboardDuelVisualPose {
  if (previous.pieceId !== current.pieceId) return snapshotPose(current);
  const t = clamp(alpha, 0, 1);
  return {
    position: {
      x: lerp(previous.transform.position.x, current.transform.position.x, t),
      y: lerp(previous.transform.position.y, current.transform.position.y, t),
      z: lerp(previous.transform.position.z, current.transform.position.z, t),
    },
    aimYaw: lerpAngle(previous.aim.yaw, current.aim.yaw, t),
  };
}

/** A short visual-only lead for the locally controlled fighter; server snapshots always pull it back. */
export function predictLocalDuelPose(
  participant: WarboardDuelParticipantSnapshot,
  input: WarboardDuelVisualInput | null | undefined,
): WarboardDuelVisualPose {
  if (!input) return snapshotPose(participant);
  const magnitude = Math.max(1, Math.hypot(input.moveX, input.moveY));
  const distance = PIECE_SPEED[participant.pieceKind] * VISUAL_PREDICTION_SECONDS;
  return {
    position: {
      x: clamp(participant.transform.position.x + (input.moveX / magnitude) * distance, -ARENA_RADIUS, ARENA_RADIUS),
      y: participant.transform.position.y,
      z: clamp(participant.transform.position.z + (input.moveY / magnitude) * distance, -ARENA_RADIUS, ARENA_RADIUS),
    },
    aimYaw: normalizeAngle(input.aimYaw),
  };
}

function snapshotPose(participant: WarboardDuelParticipantSnapshot): WarboardDuelVisualPose {
  return { position: { ...participant.transform.position }, aimYaw: participant.aim.yaw };
}

function lerp(left: number, right: number, alpha: number): number {
  return left + (right - left) * alpha;
}

function lerpAngle(left: number, right: number, alpha: number): number {
  const difference = normalizeAngle(right - left);
  return normalizeAngle(left + difference * alpha);
}

function normalizeAngle(value: number): number {
  return ((value + Math.PI) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) - Math.PI;
}

const clamp = (value: number, minimum: number, maximum: number): number => Math.max(minimum, Math.min(maximum, value));
