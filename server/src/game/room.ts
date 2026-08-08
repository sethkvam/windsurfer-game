import {
  MAX_PLAYERS,
  type ClientMessage,
  type CosmeticColor,
  type DamageEvent,
  type InputSnapshot,
  type MatchState,
  type PlayerState,
  type ProjectileState,
  type ServerEvent,
  type ServerSnapshot,
  type Vec3,
  type WeaponId,
} from '../../../shared/src/index';
import { canDamage, damageForWeapon, isInSanctuary, validateFireRequest, type FireAuthorityState } from './combat';
import { SERVER_TUNING, WEAPON_TUNING } from './constants';
import { createPickups, createPlayer } from './factories';
import { OpenWorldActivitiesController } from '../modes/activities/index';
import { WarboardController, type WarboardUpdate } from '../modes/warboard/index';
import {
  add,
  clamp,
  closestRayDistance,
  distanceSquared,
  dot,
  horizontalDistanceSquared,
  length,
  normalize,
  quaternionYaw,
  scale,
  subtract,
  yawForward,
  yawQuaternion,
} from './math';

export interface JoinPlayerOptions {
  id: string;
  name: string;
  color: CosmeticColor;
  isBot?: boolean;
}

export interface RoomError {
  code: string;
  message: string;
}

export interface RoomActionResult {
  events: ServerEvent[];
  error?: RoomError;
}

interface BufferedInput {
  input: InputSnapshot;
  receivedAt: number;
}

interface ServerAirTrick {
  spinRadians: number;
  flipRadians: number;
  grabSeconds: number;
  airborneSeconds: number;
}

export interface AuthoritativeRoomOptions {
  roomId: string;
  now?: number;
  idFactory?: () => string;
}

const noEvents = (): RoomActionResult => ({ events: [] });

export class AuthoritativeRoom {
  readonly id: string;

  private readonly players = new Map<string, PlayerState>();
  private readonly inputs = new Map<string, BufferedInput>();
  private readonly fireAuthority = new Map<string, FireAuthorityState>();
  private readonly airTricks = new Map<string, ServerAirTrick>();
  private readonly idFactory: () => string;
  private projectiles: ProjectileState[] = [];
  private readonly pickups;
  private tickNumber = 0;
  private lastTickAt: number;
  private wind;
  private match: MatchState = {
    mode: 'open-world',
    phase: 'idle',
    startedAt: null,
    endsAt: null,
    scores: {},
    winnerId: null,
  };
  private readonly activities = new OpenWorldActivitiesController();
  private warboard: WarboardController | null = null;
  private warboardStartedAt: number | null = null;

  constructor(options: AuthoritativeRoomOptions) {
    this.id = options.roomId;
    this.lastTickAt = options.now ?? Date.now();
    this.idFactory = options.idFactory ?? (() => globalThis.crypto.randomUUID());
    this.pickups = createPickups(this.lastTickAt);
    this.wind = {
      direction: { x: 0.72, y: 0, z: 0.69 },
      strength: 0.72,
      zone: 'sanctuary-breeze',
      nextShiftAt: this.lastTickAt + 60_000,
    };
  }

  get playerCount(): number {
    return this.players.size;
  }

  get isEmpty(): boolean {
    return this.players.size === 0;
  }

  hasPlayer(playerId: string): boolean {
    return this.players.has(playerId);
  }

  joinPlayer(options: JoinPlayerOptions): PlayerState | null {
    if (this.players.size >= MAX_PLAYERS || this.players.has(options.id)) return null;
    const player = createPlayer(options.id, options.name, options.color, options.isBot ?? false, this.players.size);
    this.players.set(options.id, player);
    this.inputs.delete(options.id);
    this.fireAuthority.set(options.id, { lastFireAt: Number.NEGATIVE_INFINITY, lastFireSequence: -1 });
    this.match.scores[options.id] = 0;
    if (this.warboard && !options.isBot) {
      const storm = this.warboard.getParticipants().find((participant) => participant.team === 'storm');
      if (storm?.isBot) this.warboard.seat('storm', options.id, false);
    }
    return player;
  }

  addBot(options: Omit<JoinPlayerOptions, 'id' | 'isBot'> & { id?: string }): PlayerState | null {
    return this.joinPlayer({ ...options, id: options.id ?? this.idFactory(), isBot: true });
  }

  disconnectPlayer(playerId: string): void {
    this.players.delete(playerId);
    this.inputs.delete(playerId);
    this.fireAuthority.delete(playerId);
    this.airTricks.delete(playerId);
    this.projectiles = this.projectiles.filter((projectile) => projectile.ownerId !== playerId);
    delete this.match.scores[playerId];
    this.activities.removePlayer(playerId);
    this.warboard?.replaceDisconnectedPlayer(playerId);
  }

  /** Server-side hook for arena transitions, bot setup, and deterministic tests. */
  relocatePlayer(playerId: string, position: Vec3): boolean {
    const player = this.players.get(playerId);
    if (!player) return false;
    player.transform.position = { ...position };
    player.transform.velocity = { x: 0, y: 0, z: 0 };
    player.board.speed = 0;
    return true;
  }

  /** Server-side hook for mode loadouts and bot controllers. */
  grantWeapon(playerId: string, weaponId: WeaponId, ammo = WEAPON_TUNING[weaponId].magazine, reserve = 0): boolean {
    const player = this.players.get(playerId);
    if (!player) return false;
    const weapon = player.inventory.weapons[weaponId];
    weapon.ammo = clamp(Math.floor(ammo), 0, WEAPON_TUNING[weaponId].magazine);
    weapon.reserve = Math.max(0, Math.floor(reserve));
    weapon.reloadEndsAt = null;
    return true;
  }

  handleMessage(playerId: string, message: ClientMessage, now = Date.now()): RoomActionResult {
    const player = this.players.get(playerId);
    if (!player) return { events: [], error: { code: 'not-joined', message: 'Join a room before sending game input.' } };

    switch (message.type) {
      case 'input':
        if (message.input.sequence <= player.lastProcessedInput) {
          return { events: [], error: { code: 'stale-input', message: 'Input sequence was already processed.' } };
        }
        player.lastProcessedInput = message.input.sequence;
        this.inputs.set(playerId, { input: message.input, receivedAt: now });
        return noEvents();
      case 'fire':
        return this.fire(player, message.request, now);
      case 'reload':
        return this.startReload(player, now);
      case 'select-weapon':
        if (player.health.eliminated) return noEvents();
        player.inventory.selected = message.weapon;
        return noEvents();
      case 'interact':
        return this.interact(player, message.targetId, now);
      case 'join-mode':
        if (this.activities.supports(message.mode)) {
          this.warboard = null;
          this.warboardStartedAt = null;
          const update = this.activities.start(message.mode, this.players.values(), now);
          this.match = update.match;
          return { events: update.events };
        }
        this.activities.leave();
        if (message.mode === 'warboard') return this.startWarboard(playerId, now);
        this.warboard = null;
        this.warboardStartedAt = null;
        this.match = {
          mode: message.mode,
          phase: message.mode === 'open-world' ? 'idle' : 'lobby',
          startedAt: null,
          endsAt: null,
          scores: Object.fromEntries([...this.players.keys()].map((id) => [id, 0])),
          winnerId: null,
        };
        return { events: [{ type: 'mode', match: structuredClone(this.match) }] };
      case 'rematch':
        if (this.warboard && this.match.mode === 'warboard') {
          return this.applyWarboardUpdate(this.warboard.rematch(playerId, now), now);
        }
        if (this.activities.supports(this.match.mode)) {
          const update = this.activities.rematch(this.players.values(), now);
          if (update) {
            this.match = update.match;
            return { events: update.events };
          }
        }
        if (this.match.phase !== 'results') return { events: [], error: { code: 'rematch-unavailable', message: 'There is no finished match to replay.' } };
        this.match.phase = 'countdown';
        this.match.startedAt = now + 3_000;
        this.match.endsAt = null;
        this.match.winnerId = null;
        this.match.scores = Object.fromEntries([...this.players.keys()].map((id) => [id, 0]));
        return { events: [{ type: 'mode', match: structuredClone(this.match) }] };
      case 'warboard-move':
        return this.warboard
          ? this.applyWarboardUpdate(this.warboard.handleMove(playerId, message.move, now), now)
          : { events: [], error: { code: 'mode-not-ready', message: 'Warboard messages require an active Warboard match.' } };
      case 'warboard-duel-input':
        return this.warboard
          ? this.applyWarboardUpdate(this.warboard.handleDuelInput(playerId, message, now), now)
          : { events: [], error: { code: 'mode-not-ready', message: 'Warboard messages require an active Warboard match.' } };
      case 'hello':
        return { events: [], error: { code: 'already-joined', message: 'This player is already in a room.' } };
      case 'ping':
        return noEvents();
    }
  }

  step(now = Date.now()): ServerEvent[] {
    const elapsedSeconds = clamp((now - this.lastTickAt) / 1_000, 0, 0.1);
    this.lastTickAt = now;
    this.tickNumber += 1;
    const events: ServerEvent[] = [];

    if (now >= this.wind.nextShiftAt) this.shiftWind(now);

    for (const player of this.players.values()) {
      this.finishReload(player, now);
      if (player.combo.active && now - player.combo.lastTrickAt > 3_500) {
        player.combo.active = false;
        player.combo.score = 0;
        player.combo.multiplier = 1;
      }
      if (player.health.eliminated) {
        if (player.health.respawnAt !== null && now >= player.health.respawnAt) this.respawn(player);
        continue;
      }
      const buffered = this.inputs.get(player.identity.id);
      if (buffered && now - buffered.receivedAt <= 250) {
        this.simulatePlayer(player, buffered.input, elapsedSeconds, events);
        if (buffered.input.jump) buffered.input = { ...buffered.input, jump: false };
      } else {
        this.simulateIdle(player, elapsedSeconds, events);
      }
      const nearbyPickup = this.pickups.find((pickup) => pickup.active && distanceSquared(player.transform.position, pickup.position) <= SERVER_TUNING.pickupRadius ** 2);
      if (nearbyPickup) events.push(...this.interact(player, nearbyPickup.id, now).events);
    }

    const activityUpdate = this.activities.step(this.players.values(), now);
    if (activityUpdate) {
      this.match = activityUpdate.match;
      events.push(...activityUpdate.events);
      for (const knockback of activityUpdate.knockbacks) {
        const player = this.players.get(knockback.playerId);
        if (player) player.transform.velocity = add(player.transform.velocity, knockback.impulse);
      }
    }

    if (this.warboard) {
      const update = this.warboard.tick(now);
      this.syncWarboardMatch(now);
      events.push(...update.events);
    }

    events.push(...this.stepProjectiles(now, elapsedSeconds));
    for (const pickup of this.pickups) {
      if (!pickup.active && pickup.respawnAt !== null && now >= pickup.respawnAt) {
        pickup.active = true;
        pickup.respawnAt = null;
      }
    }
    return events;
  }

  getSnapshot(now = Date.now()): ServerSnapshot {
    return structuredClone({
      tick: this.tickNumber,
      serverTime: now,
      roomId: this.id,
      players: Object.fromEntries(this.players.entries()),
      projectiles: this.projectiles,
      pickups: this.pickups,
      wind: this.wind,
      match: this.match,
      warboard: this.warboard?.getState() ?? null,
    });
  }

  private startWarboard(playerId: string, now: number): RoomActionResult {
    this.activities.leave();
    const humans = [...this.players.values()].filter((candidate) => !candidate.identity.isBot);
    if (!this.warboard) {
      const sun = humans[0];
      const opponent = humans[1];
      this.warboard = new WarboardController({
        sun: { playerId: sun?.identity.id ?? playerId, isBot: false },
        storm: opponent ? { playerId: opponent.identity.id, isBot: false } : undefined,
        now,
      });
      this.warboardStartedAt = now;
    } else if (this.warboard.teamForPlayer(playerId) === null) {
      const storm = this.warboard.getParticipants().find((participant) => participant.team === 'storm');
      if (storm?.isBot) this.warboard.seat('storm', playerId, false);
    }
    this.syncWarboardMatch(now);
    return { events: [{ type: 'mode', match: structuredClone(this.match) }] };
  }

  private applyWarboardUpdate(update: WarboardUpdate, now: number): RoomActionResult {
    if (update.error) return { events: update.events, error: update.error };
    this.syncWarboardMatch(now);
    return { events: update.events };
  }

  private syncWarboardMatch(now: number): void {
    if (!this.warboard) return;
    const state = this.warboard.getState();
    const participants = this.warboard.getParticipants();
    const scoreFor = (team: 'sun' | 'storm') => state.pieces.filter((piece) => piece.alive && piece.team === team).length * 100;
    this.match = {
      mode: 'warboard',
      phase: state.winner ? 'results' : 'active',
      startedAt: this.warboardStartedAt ?? now,
      endsAt: state.winner ? now : null,
      scores: Object.fromEntries(participants.map((participant) => [participant.playerId, scoreFor(participant.team)])),
      winnerId: this.warboard.winnerPlayerId(),
    };
  }

  private fire(player: PlayerState, request: Extract<ClientMessage, { type: 'fire' }>['request'], now: number): RoomActionResult {
    const authority = this.fireAuthority.get(player.identity.id);
    if (!authority) return { events: [], error: { code: 'not-joined', message: 'No firing authority exists for this player.' } };
    const validation = validateFireRequest(player, request, authority, now);
    authority.lastFireSequence = Math.max(authority.lastFireSequence, request.sequence);
    if (!validation.ok) return { events: [], error: { code: validation.code, message: validation.message } };

    authority.lastFireAt = now;
    const weapon = player.inventory.weapons[request.weapon];
    weapon.ammo -= 1;
    const events: ServerEvent[] = [{ type: 'shot', playerId: player.identity.id, weapon: request.weapon }];
    const origin = add(player.transform.position, { x: 0, y: 1.4, z: 0 });

    if (request.weapon === 'gale-orb') {
      const tuning = WEAPON_TUNING[request.weapon];
      this.projectiles.push({
        id: this.idFactory(),
        ownerId: player.identity.id,
        weapon: request.weapon,
        position: origin,
        velocity: scale(validation.direction, tuning.projectileSpeed ?? 0),
        expiresAt: now + 4_500,
      });
      return { events };
    }

    const target = this.findHitscanTarget(player, origin, validation.direction, request.weapon);
    if (target) events.push(...this.applyDamage(player, target.player, request.weapon, target.distance, validation.direction, now));
    return { events };
  }

  private findHitscanTarget(
    source: PlayerState,
    origin: Vec3,
    direction: Vec3,
    weapon: Exclude<WeaponId, 'gale-orb'>,
  ): { player: PlayerState; distance: number } | null {
    const tuning = WEAPON_TUNING[weapon];
    let nearest: { player: PlayerState; distance: number } | null = null;
    for (const target of this.players.values()) {
      if (!canDamage(source, target)) continue;
      const targetPoint = add(target.transform.position, { x: 0, y: 1.2, z: 0 });
      const offset = subtract(targetPoint, origin);
      const targetDistance = length(offset);
      if (targetDistance > tuning.range || targetDistance < 0.001) continue;
      if (weapon === 'zephyr-rifle') {
        const ray = closestRayDistance(origin, direction, targetPoint);
        if (ray.along < 0 || ray.along > tuning.range || ray.distanceSquared > 2.4 ** 2) continue;
      } else {
        const targetDirection = normalize(offset);
        if (!targetDirection || dot(targetDirection, direction) < Math.cos(0.24)) continue;
      }
      if (!nearest || targetDistance < nearest.distance) nearest = { player: target, distance: targetDistance };
    }
    return nearest;
  }

  private applyDamage(
    source: PlayerState,
    target: PlayerState,
    weapon: WeaponId,
    distance: number,
    direction: Vec3,
    now: number,
  ): ServerEvent[] {
    if (!canDamage(source, target)) return [];
    const amount = Math.min(target.health.current, damageForWeapon(weapon, distance));
    const knockback = scale(direction, WEAPON_TUNING[weapon].knockback);
    target.health.current -= amount;
    target.transform.velocity = add(target.transform.velocity, knockback);
    const eliminated = target.health.current <= 0;
    const damageEvent: DamageEvent = {
      targetId: target.identity.id,
      sourceId: source.identity.id,
      weapon,
      amount,
      knockback,
      eliminated,
    };
    const events: ServerEvent[] = [{ type: 'damage', event: damageEvent }];
    if (eliminated) {
      target.health.current = 0;
      target.health.eliminated = true;
      target.health.respawnAt = now + SERVER_TUNING.respawnMs;
      target.movementMode = 'wiped-out';
      target.board.wipeoutRemaining = SERVER_TUNING.respawnMs / 1_000;
      source.score += 100;
      this.match.scores[source.identity.id] = (this.match.scores[source.identity.id] ?? 0) + 100;
      events.push({ type: 'elimination', playerId: target.identity.id, byId: source.identity.id });
    }
    return events;
  }

  private startReload(player: PlayerState, now: number): RoomActionResult {
    if (player.health.eliminated) return noEvents();
    const weapon = player.inventory.weapons[player.inventory.selected];
    const magazine = WEAPON_TUNING[weapon.id].magazine;
    if (weapon.reloadEndsAt !== null || weapon.ammo >= magazine || weapon.reserve <= 0) return noEvents();
    weapon.reloadEndsAt = now + WEAPON_TUNING[weapon.id].reloadMs;
    return noEvents();
  }

  private finishReload(player: PlayerState, now: number): void {
    for (const weapon of Object.values(player.inventory.weapons)) {
      if (weapon.reloadEndsAt === null || now < weapon.reloadEndsAt) continue;
      const required = WEAPON_TUNING[weapon.id].magazine - weapon.ammo;
      const transferred = Math.min(required, weapon.reserve);
      weapon.ammo += transferred;
      weapon.reserve -= transferred;
      weapon.reloadEndsAt = null;
    }
  }

  private interact(player: PlayerState, targetId: string | null, now: number): RoomActionResult {
    if (player.health.eliminated) return noEvents();
    if (targetId === null) {
      player.movementMode = player.movementMode === 'mounted' ? 'on-foot' : 'mounted';
      player.board.speed = 0;
      return noEvents();
    }
    const pickup = this.pickups.find((candidate) => candidate.id === targetId && candidate.active);
    if (!pickup) return { events: [], error: { code: 'pickup-unavailable', message: 'That pickup is not available.' } };
    if (distanceSquared(player.transform.position, pickup.position) > SERVER_TUNING.pickupRadius ** 2) {
      return { events: [], error: { code: 'pickup-too-far', message: 'Move closer before collecting that pickup.' } };
    }

    if (pickup.kind === 'weapon' && pickup.weapon) {
      const weapon = player.inventory.weapons[pickup.weapon];
      weapon.ammo = Math.max(weapon.ammo, WEAPON_TUNING[pickup.weapon].magazine);
      weapon.reserve += WEAPON_TUNING[pickup.weapon].pickupAmmo;
      player.inventory.selected = pickup.weapon;
    } else if (pickup.kind === 'ammo') {
      const weapon = player.inventory.weapons[player.inventory.selected];
      weapon.reserve += WEAPON_TUNING[weapon.id].pickupAmmo;
    } else if (pickup.kind === 'health') {
      player.health.current = Math.min(player.health.max, player.health.current + 45);
    } else if (pickup.kind === 'tailwind') {
      player.inventory.tailwindUntil = now + 10_000;
    }
    pickup.active = false;
    pickup.respawnAt = now + SERVER_TUNING.pickupRespawnMs;
    return { events: [{ type: 'pickup', playerId: player.identity.id, pickupId: pickup.id }] };
  }

  private simulatePlayer(player: PlayerState, input: InputSnapshot, dt: number, events: ServerEvent[]): void {
    if (dt <= 0) return;
    const mounted = player.movementMode === 'mounted';
    const tuning = mounted ? SERVER_TUNING.mounted : SERVER_TUNING.onFoot;
    const oldYaw = quaternionYaw(player.transform.rotation);
    const yaw = mounted
      ? oldYaw + input.moveX * SERVER_TUNING.mounted.turnRate * dt
      : input.aimYaw;
    const forward = yawForward(yaw);
    player.transform.rotation = yawQuaternion(yaw);
    player.transform.angularVelocity = { x: 0, y: (yaw - oldYaw) / dt, z: 0 };

    if (mounted) {
      const windDirection = normalize(this.wind.direction) ?? { x: 0, y: 0, z: 1 };
      const windAlignment = Math.abs(dot(forward, windDirection));
      const windDrive = 0.28 + windAlignment * 0.72;
      const throttle = Math.max(0, input.moveY);
      const tailwind = player.inventory.tailwindUntil !== null && player.inventory.tailwindUntil > this.lastTickAt ? 1.18 : 1;
      const boosting = input.boost && player.combo.flow >= 35;
      const targetSpeed = SERVER_TUNING.mounted.maxSpeed * windDrive * throttle * tailwind * (boosting ? 1.28 : 1);
      const change = clamp(targetSpeed - player.board.speed, -tuning.acceleration * dt * 1.8, tuning.acceleration * dt);
      player.board.speed = Math.max(0, player.board.speed + change);
      if (boosting) {
        player.combo.flow = Math.max(0, player.combo.flow - 24 * dt);
        player.board.boostRemaining = 0.15;
      } else {
        player.board.boostRemaining = Math.max(0, player.board.boostRemaining - dt);
      }
      player.board.sailAngle = Math.atan2(windDirection.x, windDirection.z) - yaw;
      player.transform.velocity.x = forward.x * player.board.speed;
      player.transform.velocity.z = forward.z * player.board.speed;
    } else {
      const right = { x: forward.z, y: 0, z: -forward.x };
      const desired = add(scale(forward, input.moveY), scale(right, input.moveX));
      const desiredDirection = normalize(desired) ?? { x: 0, y: 0, z: 0 };
      player.transform.velocity.x = desiredDirection.x * tuning.maxSpeed;
      player.transform.velocity.z = desiredDirection.z * tuning.maxSpeed;
      player.board.speed = Math.hypot(player.transform.velocity.x, player.transform.velocity.z);
    }

    if (input.jump && player.board.grounded) {
      player.transform.velocity.y = tuning.jumpSpeed;
      player.board.grounded = false;
      this.airTricks.set(player.identity.id, { spinRadians: 0, flipRadians: 0, grabSeconds: 0, airborneSeconds: 0 });
    }
    if (!player.board.grounded) {
      player.transform.velocity.y -= tuning.gravity * dt;
      const trick = this.airTricks.get(player.identity.id);
      if (trick) {
        trick.airborneSeconds += dt;
        if (mounted) {
          trick.spinRadians += Math.abs(input.moveX) * Math.PI * 1.85 * dt;
          trick.flipRadians += Math.abs(input.moveY) * Math.PI * 1.65 * dt;
          if (input.grab) trick.grabSeconds += dt;
        }
      }
    }
    player.transform.position = add(player.transform.position, scale(player.transform.velocity, dt));
    if (player.transform.position.y <= 1) {
      const landed = !player.board.grounded;
      player.transform.position.y = 1;
      player.transform.velocity.y = 0;
      player.board.grounded = true;
      if (landed) this.finishAirTrick(player, events);
    }
  }

  private simulateIdle(player: PlayerState, dt: number, events: ServerEvent[]): void {
    player.board.speed = Math.max(0, player.board.speed - 12 * dt);
    player.transform.velocity.x *= Math.max(0, 1 - 8 * dt);
    player.transform.velocity.z *= Math.max(0, 1 - 8 * dt);
    if (!player.board.grounded) {
      player.transform.velocity.y -= SERVER_TUNING.mounted.gravity * dt;
      player.transform.position = add(player.transform.position, scale(player.transform.velocity, dt));
      if (player.transform.position.y <= 1) {
        player.transform.position.y = 1;
        player.transform.velocity.y = 0;
        player.board.grounded = true;
        this.finishAirTrick(player, events);
      }
    }
  }

  private finishAirTrick(player: PlayerState, events: ServerEvent[]): void {
    const trick = this.airTricks.get(player.identity.id);
    this.airTricks.delete(player.identity.id);
    if (!trick || trick.airborneSeconds < 0.35 || player.movementMode !== 'mounted') return;
    const spins = Math.floor((trick.spinRadians + Math.PI * 0.4) / (Math.PI * 2));
    const flips = Math.floor((trick.flipRadians + Math.PI * 0.4) / (Math.PI * 2));
    const kind = spins > 0 ? 'spin' : flips > 0 ? 'flip' : trick.grabSeconds >= 0.2 ? 'grab' : 'clean-landing';
    const base = spins > 0 ? spins * 150 : flips > 0 ? flips * 220 : kind === 'grab' ? 125 : 70;
    const label = spins > 0 ? `${spins * 360} spin` : flips > 0 ? `${flips * 360} flip` : kind === 'grab' ? 'Sail grab' : 'Clean landing';
    const multiplier = player.combo.active ? Math.min(4, player.combo.multiplier + 0.35) : 1;
    const earned = Math.round(base * multiplier);
    player.combo.active = true;
    player.combo.multiplier = multiplier;
    player.combo.score += earned;
    player.combo.flow = Math.min(100, player.combo.flow + base * 0.06);
    player.combo.lastTrickAt = this.lastTickAt;
    player.score += earned;
    if (this.match.mode === 'open-world') this.match.scores[player.identity.id] = player.score;
    events.push({
      type: 'trick',
      event: { playerId: player.identity.id, kind, value: earned, combo: player.combo.score, label, serverTime: this.lastTickAt },
    });
  }

  private stepProjectiles(now: number, dt: number): ServerEvent[] {
    const events: ServerEvent[] = [];
    const survivors: ProjectileState[] = [];
    for (const projectile of this.projectiles) {
      if (now >= projectile.expiresAt) continue;
      const source = this.players.get(projectile.ownerId);
      if (!source) continue;
      const oldPosition = projectile.position;
      const nextPosition = add(oldPosition, scale(projectile.velocity, dt));
      const direction = normalize(projectile.velocity) ?? { x: 0, y: 0, z: 1 };
      const segmentLength = length(subtract(nextPosition, oldPosition));
      let hit: PlayerState | null = null;
      for (const target of this.players.values()) {
        if (!canDamage(source, target)) continue;
        const targetPoint = add(target.transform.position, { x: 0, y: 1.1, z: 0 });
        const ray = closestRayDistance(oldPosition, direction, targetPoint);
        if (ray.along >= 0 && ray.along <= segmentLength && ray.distanceSquared <= 2.8 ** 2) {
          hit = target;
          break;
        }
      }
      if (hit) {
        events.push(...this.applyDamage(source, hit, projectile.weapon, 0, direction, now));
      } else {
        projectile.position = nextPosition;
        survivors.push(projectile);
      }
    }
    this.projectiles = survivors;
    return events;
  }

  private respawn(player: PlayerState): void {
    const spawnIndex = [...this.players.keys()].indexOf(player.identity.id);
    const replacement = createPlayer(
      player.identity.id,
      player.identity.name,
      player.identity.color,
      player.identity.isBot,
      Math.max(0, spawnIndex),
    );
    replacement.score = player.score;
    replacement.inventory = player.inventory;
    for (const weapon of Object.values(replacement.inventory.weapons)) weapon.reloadEndsAt = null;
    Object.assign(player, replacement);
    this.inputs.delete(player.identity.id);
    this.airTricks.delete(player.identity.id);
  }

  private shiftWind(now: number): void {
    const angle = Math.atan2(this.wind.direction.z, this.wind.direction.x) + Math.PI * 0.38;
    this.wind = {
      direction: { x: Math.cos(angle), y: 0, z: Math.sin(angle) },
      strength: 0.62 + ((this.tickNumber % 5) * 0.06),
      zone: this.tickNumber % 2 === 0 ? 'violet-crosswind' : 'ocean-tailwind',
      nextShiftAt: now + 60_000,
    };
  }
}
