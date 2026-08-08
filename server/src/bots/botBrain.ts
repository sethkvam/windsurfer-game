import type {
  FireRequest,
  InputSnapshot,
  PickupState,
  PlayerState,
  ServerSnapshot,
  Vec3,
  WeaponId,
} from '../../../shared/src/index';

export interface BotMemory {
  inputSequence: number;
  fireSequence: number;
  waypointIndex: number;
  lastFireAt: number;
}

export interface BotDecision {
  input: InputSnapshot;
  fire: FireRequest | null;
  reload: boolean;
  selectWeapon: WeaponId | null;
  interactTargetId: string | null;
  targetKind: 'pickup' | 'opponent' | 'objective' | 'roam';
  targetPosition: Vec3;
  nextMemory: BotMemory;
}

const ROAM_WAYPOINTS: readonly Vec3[] = [
  { x: 76, y: 1, z: 34 },
  { x: 128, y: 1, z: 103 },
  { x: 28, y: 1, z: 176 },
  { x: -91, y: 1, z: 119 },
  { x: -168, y: 1, z: 24 },
  { x: -92, y: 1, z: -110 },
  { x: 15, y: 1, z: -162 },
  { x: 142, y: 1, z: -42 },
];

const GALE_RUN_WAYPOINTS: readonly Vec3[] = [
  { x: 126, y: 1, z: 103 },
  { x: 174, y: 1, z: 77 },
  { x: 209, y: 1, z: 22 },
  { x: 161, y: 1, z: -35 },
  { x: 93, y: 1, z: 7 },
];

const BOT_WEAPON_RANGE: Record<WeaponId, number> = {
  'zephyr-rifle': 145,
  'coral-scatter': 28,
  'gale-orb': 95,
};

const BOT_FIRE_COOLDOWN: Record<WeaponId, number> = {
  'zephyr-rifle': 520,
  'coral-scatter': 920,
  'gale-orb': 1_100,
};

const SANCTUARY_RADIUS = 52;

export function createBotMemory(seed = 0): BotMemory {
  return { inputSequence: 0, fireSequence: 0, waypointIndex: Math.abs(Math.floor(seed)) % ROAM_WAYPOINTS.length, lastFireAt: Number.NEGATIVE_INFINITY };
}

export function decideBotAction(snapshot: ServerSnapshot, botId: string, memory: BotMemory, now: number): BotDecision | null {
  const player = snapshot.players[botId];
  if (!player?.identity.isBot || player.health.eliminated) return null;

  const pickup = choosePickup(player, snapshot.pickups);
  const opponent = chooseOpponent(player, Object.values(snapshot.players));
  const modeObjective = objectiveTarget(snapshot, memory.waypointIndex);
  const shouldScavenge = pickup !== null && (needsPickup(player, pickup) || distance(player.transform.position, pickup.position) < 42);
  const canFight = opponent !== null && !insideSanctuary(player.transform.position) && !insideSanctuary(opponent.transform.position);

  let targetKind: BotDecision['targetKind'];
  let targetPosition: Vec3;
  if (shouldScavenge && pickup) {
    targetKind = 'pickup';
    targetPosition = pickup.position;
  } else if (snapshot.match.mode !== 'open-world' && modeObjective) {
    targetKind = 'objective';
    targetPosition = modeObjective;
  } else if (canFight && opponent) {
    targetKind = 'opponent';
    targetPosition = opponent.transform.position;
  } else {
    targetKind = 'roam';
    targetPosition = ROAM_WAYPOINTS[memory.waypointIndex % ROAM_WAYPOINTS.length];
  }

  const targetDistance = distance(player.transform.position, targetPosition);
  let waypointIndex = memory.waypointIndex;
  if ((targetKind === 'roam' || targetKind === 'objective') && targetDistance < 13) {
    waypointIndex = (waypointIndex + 1) % (snapshot.match.mode === 'gale-run' ? GALE_RUN_WAYPOINTS.length : ROAM_WAYPOINTS.length);
    targetPosition = snapshot.match.mode === 'gale-run' ? GALE_RUN_WAYPOINTS[waypointIndex] : ROAM_WAYPOINTS[waypointIndex];
  }

  const desiredYaw = yawTo(player.transform.position, targetPosition);
  const currentYaw = quaternionYaw(player);
  const yawDelta = wrapAngle(desiredYaw - currentYaw);
  const selectedWeapon = chooseWeapon(player, opponent ? distance(player.transform.position, opponent.transform.position) : Number.POSITIVE_INFINITY);
  const selectedState = player.inventory.weapons[selectedWeapon];
  const selectWeapon = selectedWeapon !== player.inventory.selected ? selectedWeapon : null;
  const reload = selectedState.ammo <= 0 && selectedState.reserve > 0 && selectedState.reloadEndsAt === null;
  const interactionDistance = pickup ? distance(player.transform.position, pickup.position) : Number.POSITIVE_INFINITY;
  const interactTargetId = pickup?.active && interactionDistance <= 6.5 ? pickup.id : null;
  const tickPattern = Math.floor(now / 1_000) + stableHash(botId);
  const jump = player.board.grounded && targetDistance > 24 && tickPattern % 9 === 0;

  const input: InputSnapshot = {
    sequence: memory.inputSequence,
    dt: 1 / 15,
    moveX: clamp(yawDelta * 1.3, -1, 1),
    moveY: targetDistance < 5 ? 0.15 : 1,
    aimYaw: desiredYaw,
    aimPitch: 0,
    jump,
    boost: player.combo.flow >= 35 && Math.abs(yawDelta) < 0.25 && targetDistance > 35,
    carve: Math.abs(yawDelta) > 0.38,
    grab: jump && tickPattern % 2 === 0,
    interact: interactTargetId !== null,
  };

  const fireTarget = canFight ? opponent : null;
  const fireDistance = fireTarget ? distance(player.transform.position, fireTarget.transform.position) : Number.POSITIVE_INFINITY;
  const readyToFire = fireTarget !== null
    && selectWeapon === null
    && selectedState.ammo > 0
    && selectedState.reloadEndsAt === null
    && fireDistance <= BOT_WEAPON_RANGE[selectedWeapon]
    && now - memory.lastFireAt >= BOT_FIRE_COOLDOWN[selectedWeapon];
  const fire = readyToFire && fireTarget
    ? createFireRequest(player, fireTarget, selectedWeapon, memory.fireSequence, now)
    : null;

  return {
    input,
    fire,
    reload,
    selectWeapon,
    interactTargetId,
    targetKind,
    targetPosition,
    nextMemory: {
      inputSequence: memory.inputSequence + 1,
      fireSequence: memory.fireSequence + (fire ? 1 : 0),
      waypointIndex,
      lastFireAt: fire ? now : memory.lastFireAt,
    },
  };
}

function choosePickup(player: PlayerState, pickups: PickupState[]): PickupState | null {
  let nearest: PickupState | null = null;
  let bestScore = Number.POSITIVE_INFINITY;
  for (const pickup of pickups) {
    if (!pickup.active) continue;
    const priority = needsPickup(player, pickup) ? 0 : 90;
    const score = distance(player.transform.position, pickup.position) + priority;
    if (score < bestScore) {
      nearest = pickup;
      bestScore = score;
    }
  }
  return nearest;
}

function needsPickup(player: PlayerState, pickup: PickupState): boolean {
  if (pickup.kind === 'health') return player.health.current < player.health.max * 0.68;
  if (pickup.kind === 'ammo') {
    const weapon = player.inventory.weapons[player.inventory.selected];
    return weapon.ammo + weapon.reserve <= 3;
  }
  if (pickup.kind === 'weapon' && pickup.weapon) {
    const weapon = player.inventory.weapons[pickup.weapon];
    return weapon.ammo + weapon.reserve <= 0;
  }
  return pickup.kind === 'tailwind' && player.inventory.tailwindUntil === null;
}

function chooseOpponent(player: PlayerState, players: PlayerState[]): PlayerState | null {
  let nearest: PlayerState | null = null;
  let nearestDistance = Number.POSITIVE_INFINITY;
  for (const candidate of players) {
    if (candidate.identity.id === player.identity.id || candidate.health.eliminated) continue;
    const candidateDistance = distance(player.transform.position, candidate.transform.position);
    if (candidateDistance < nearestDistance) {
      nearest = candidate;
      nearestDistance = candidateDistance;
    }
  }
  return nearest;
}

function objectiveTarget(snapshot: ServerSnapshot, waypointIndex: number): Vec3 | null {
  if (snapshot.match.mode === 'gale-run') return GALE_RUN_WAYPOINTS[waypointIndex % GALE_RUN_WAYPOINTS.length];
  if (snapshot.match.mode === 'storm-crown') return { x: -155, y: 1, z: -116 };
  if (snapshot.match.mode === 'warboard') return null;
  return null;
}

function chooseWeapon(player: PlayerState, opponentDistance: number): WeaponId {
  const usable = (id: WeaponId) => {
    const state = player.inventory.weapons[id];
    return state.ammo > 0 || state.reserve > 0;
  };
  if (opponentDistance <= 24 && usable('coral-scatter')) return 'coral-scatter';
  if (opponentDistance >= 70 && usable('zephyr-rifle')) return 'zephyr-rifle';
  if (usable('gale-orb')) return 'gale-orb';
  if (usable('zephyr-rifle')) return 'zephyr-rifle';
  if (usable('coral-scatter')) return 'coral-scatter';
  return player.inventory.selected;
}

function createFireRequest(source: PlayerState, target: PlayerState, weapon: WeaponId, sequence: number, now: number): FireRequest {
  const origin = source.transform.position;
  const targetPoint = { x: target.transform.position.x, y: target.transform.position.y + 1.2, z: target.transform.position.z };
  const direction = normalize({ x: targetPoint.x - origin.x, y: targetPoint.y - (origin.y + 1.4), z: targetPoint.z - origin.z });
  return { sequence, weapon, origin: { ...origin }, direction, clientTime: now };
}

function quaternionYaw(player: PlayerState): number {
  const rotation = player.transform.rotation;
  return Math.atan2(
    2 * (rotation.w * rotation.y + rotation.x * rotation.z),
    1 - 2 * (rotation.y * rotation.y + rotation.z * rotation.z),
  );
}

function yawTo(from: Vec3, to: Vec3): number {
  return Math.atan2(to.x - from.x, to.z - from.z);
}

function wrapAngle(angle: number): number {
  let wrapped = angle;
  while (wrapped > Math.PI) wrapped -= Math.PI * 2;
  while (wrapped < -Math.PI) wrapped += Math.PI * 2;
  return wrapped;
}

function insideSanctuary(position: Vec3): boolean {
  return Math.hypot(position.x, position.z) <= SANCTUARY_RADIUS;
}

function distance(a: Vec3, b: Vec3): number {
  return Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}

function normalize(value: Vec3): Vec3 {
  const magnitude = Math.hypot(value.x, value.y, value.z);
  return magnitude > 0.0001
    ? { x: value.x / magnitude, y: value.y / magnitude, z: value.z / magnitude }
    : { x: 0, y: 0, z: 1 };
}

function clamp(value: number, minimum: number, maximum: number): number {
  return Math.max(minimum, Math.min(maximum, value));
}

function stableHash(value: string): number {
  let hash = 0;
  for (let index = 0; index < value.length; index += 1) hash = ((hash << 5) - hash + value.charCodeAt(index)) | 0;
  return Math.abs(hash);
}

