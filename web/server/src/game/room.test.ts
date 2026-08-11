import { describe, expect, it } from 'vitest';
import { PROTOCOL_VERSION, type ClientMessage, type CosmeticColor, type FireRequest, type ServerMessage, type WeaponId } from '../../../shared/src/index';
import { AuthoritativeGameServer } from './authoritativeServer';
import { SERVER_TUNING, WEAPON_TUNING } from './constants';
import { AuthoritativeRoom } from './room';

function createIds(prefix = 'id') {
  let next = 0;
  return () => `${prefix}-${next++}`;
}

function createDuelRoom(now = 1_000) {
  const room = new AuthoritativeRoom({ roomId: 'test', now, idFactory: createIds('projectile') });
  room.joinPlayer({ id: 'shooter', name: 'Shooter', color: 'coral' });
  room.joinPlayer({ id: 'target', name: 'Target', color: 'ocean' });
  room.relocatePlayer('shooter', { x: 70, y: 1, z: 0 });
  room.relocatePlayer('target', { x: 70, y: 1, z: 15 });
  return room;
}

function fireMessage(sequence: number, now: number, weapon: WeaponId = 'zephyr-rifle'): Extract<ClientMessage, { type: 'fire' }> {
  const request: FireRequest = {
    sequence,
    weapon,
    origin: { x: 70, y: 1, z: 0 },
    direction: { x: 0, y: 0, z: 1 },
    clientTime: now,
  };
  return { type: 'fire', request };
}

describe('authoritative combat', () => {
  it('validates weapon identity, ammo, origin, and direction before damage', () => {
    const room = createDuelRoom();
    const initial = room.getSnapshot(1_000);

    const mismatch = room.handleMessage('shooter', fireMessage(1, 1_000, 'coral-scatter'), 1_000);
    expect(mismatch.error?.code).toBe('weapon-mismatch');
    expect(room.getSnapshot(1_000).players.target.health.current).toBe(100);

    room.handleMessage('shooter', { type: 'select-weapon', weapon: 'gale-orb' }, 1_000);
    const empty = room.handleMessage('shooter', fireMessage(2, 1_000, 'gale-orb'), 1_000);
    expect(empty.error?.code).toBe('empty');

    room.handleMessage('shooter', { type: 'select-weapon', weapon: 'zephyr-rifle' }, 1_000);
    const spoofed = fireMessage(3, 1_000);
    spoofed.request.origin.x = -500;
    expect(room.handleMessage('shooter', spoofed, 1_000).error?.code).toBe('invalid-origin');
    const zeroDirection = fireMessage(4, 1_000);
    zeroDirection.request.direction = { x: 0, y: 0, z: 0 };
    expect(room.handleMessage('shooter', zeroDirection, 1_000).error?.code).toBe('invalid-direction');

    const after = room.getSnapshot(1_000);
    expect(after.players.target.health.current).toBe(100);
    expect(after.players.shooter.inventory.weapons['zephyr-rifle'].ammo).toBe(
      initial.players.shooter.inventory.weapons['zephyr-rifle'].ammo,
    );
  });

  it('denies firing from and damage into the sanctuary', () => {
    const room = createDuelRoom();
    room.relocatePlayer('shooter', { x: 0, y: 1, z: 0 });
    const beforeAmmo = room.getSnapshot(1_000).players.shooter.inventory.weapons['zephyr-rifle'].ammo;
    const fromSanctuary = fireMessage(1, 1_000);
    fromSanctuary.request.origin = { x: 0, y: 1, z: 0 };
    fromSanctuary.request.direction = { x: 1, y: 0, z: 0 };
    expect(room.handleMessage('shooter', fromSanctuary, 1_000).error?.code).toBe('sanctuary');
    expect(room.getSnapshot(1_000).players.shooter.inventory.weapons['zephyr-rifle'].ammo).toBe(beforeAmmo);

    room.relocatePlayer('shooter', { x: 70, y: 1, z: 0 });
    room.relocatePlayer('target', { x: 45, y: 1, z: 0 });
    const towardSanctuary = fireMessage(2, 1_000);
    towardSanctuary.request.direction = { x: -1, y: 0, z: 0 };
    const result = room.handleMessage('shooter', towardSanctuary, 1_000);
    expect(result.events.some((event) => event.type === 'damage')).toBe(false);
    expect(room.getSnapshot(1_000).players.target.health.current).toBe(100);
  });

  it('enforces cooldown, consumes ammo, and completes reloads from server time', () => {
    const room = createDuelRoom();
    const first = room.handleMessage('shooter', fireMessage(1, 1_000), 1_000);
    expect(first.events.some((event) => event.type === 'damage')).toBe(true);
    expect(room.getSnapshot(1_000).players.shooter.inventory.weapons['zephyr-rifle'].ammo).toBe(7);

    expect(room.handleMessage('shooter', fireMessage(2, 1_100), 1_100).error?.code).toBe('cooldown');
    expect(room.getSnapshot(1_100).players.shooter.inventory.weapons['zephyr-rifle'].ammo).toBe(7);
    expect(room.handleMessage('shooter', fireMessage(3, 1_360), 1_360).error).toBeUndefined();
    expect(room.getSnapshot(1_360).players.shooter.inventory.weapons['zephyr-rifle'].ammo).toBe(6);

    room.handleMessage('shooter', { type: 'reload' }, 1_360);
    const reloadAt = 1_360 + WEAPON_TUNING['zephyr-rifle'].reloadMs;
    room.step(reloadAt - 1);
    expect(room.getSnapshot(reloadAt - 1).players.shooter.inventory.weapons['zephyr-rifle'].ammo).toBe(6);
    room.step(reloadAt);
    const weapon = room.getSnapshot(reloadAt).players.shooter.inventory.weapons['zephyr-rifle'];
    expect(weapon.ammo).toBe(8);
    expect(weapon.reserve).toBe(14);
    expect(weapon.reloadEndsAt).toBeNull();
  });

  it('eliminates and respawns after three seconds without accepting client damage', () => {
    const room = createDuelRoom();
    const shotTimes = [1_000, 1_360, 1_720];
    shotTimes.forEach((time, index) => room.handleMessage('shooter', fireMessage(index + 1, time), time));
    const eliminated = room.getSnapshot(1_720).players.target;
    expect(eliminated.health).toEqual({ current: 0, max: 100, eliminated: true, respawnAt: 4_720 });
    expect(eliminated.movementMode).toBe('wiped-out');
    expect(room.getSnapshot(1_720).players.shooter.score).toBe(100);

    room.step(4_719);
    expect(room.getSnapshot(4_719).players.target.health.eliminated).toBe(true);
    room.step(4_720);
    const respawned = room.getSnapshot(4_720).players.target;
    expect(respawned.health).toEqual({ current: 100, max: 100, eliminated: false, respawnAt: null });
    expect(respawned.movementMode).toBe('mounted');
    expect(Math.hypot(respawned.transform.position.x, respawned.transform.position.z)).toBeLessThan(SERVER_TUNING.sanctuaryRadius);
  });

  it('spawns a server projectile and applies gust knockback on collision', () => {
    const room = createDuelRoom();
    room.grantWeapon('shooter', 'gale-orb', 1);
    room.handleMessage('shooter', { type: 'select-weapon', weapon: 'gale-orb' }, 1_000);
    const result = room.handleMessage('shooter', fireMessage(1, 1_000, 'gale-orb'), 1_000);
    expect(result.events).toContainEqual({ type: 'shot', playerId: 'shooter', weapon: 'gale-orb' });
    expect(room.getSnapshot(1_000).projectiles).toHaveLength(1);

    let collisionEvents = [] as ReturnType<typeof room.step>;
    for (let time = 1_033; time <= 1_700 && collisionEvents.length === 0; time += 33) collisionEvents = room.step(time);
    const damage = collisionEvents.find((event) => event.type === 'damage');
    expect(damage?.type).toBe('damage');
    expect(room.getSnapshot(1_700).players.target.transform.velocity.z).toBeGreaterThan(15);
  });
});

describe('network boundary', () => {
  it('rejects malformed JSON and out-of-range input without mutating room state', () => {
    let now = 5_000;
    const messages: ServerMessage[] = [];
    const server = new AuthoritativeGameServer({ now: () => now, idFactory: createIds('network') });
    const connection = server.openConnection({ send: (message) => messages.push(message) });

    connection.receive('{nope');
    expect(messages.at(-1)).toMatchObject({ type: 'error', code: 'invalid-message' });
    connection.receive({ type: 'hello', protocol: PROTOCOL_VERSION, name: '  Mira  ', color: 'violet' satisfies CosmeticColor, roomId: 'windfall' });
    const welcome = messages.find((message) => message.type === 'welcome');
    expect(welcome?.type).toBe('welcome');
    if (!welcome || welcome.type !== 'welcome') throw new Error('expected welcome');
    expect(welcome.snapshot.players[welcome.playerId].identity.name).toBe('Mira');

    connection.receive({
      type: 'input',
      input: { sequence: 1, dt: 0.016, moveX: 99, moveY: 1, aimYaw: 0, aimPitch: 0, jump: false, boost: false, carve: false, grab: false, interact: false },
    });
    expect(messages.at(-1)).toMatchObject({ type: 'error', code: 'invalid-message' });
    now += 33;
    server.tick(now);
    const room = server.getRoom('windfall');
    expect(room?.getSnapshot(now).players[welcome.playerId].lastProcessedInput).toBe(-1);
  });

  it('synchronizes two sessions and removes a disconnected rider', () => {
    let now = 8_000;
    const firstMessages: ServerMessage[] = [];
    const secondMessages: ServerMessage[] = [];
    const server = new AuthoritativeGameServer({ now: () => now, idFactory: createIds('sync') });
    const first = server.openConnection({ send: (message) => firstMessages.push(message) });
    const second = server.openConnection({ send: (message) => secondMessages.push(message) });
    first.receive({ type: 'hello', protocol: PROTOCOL_VERSION, name: 'Mira', color: 'coral', roomId: 'shared' });
    second.receive({ type: 'hello', protocol: PROTOCOL_VERSION, name: 'Ivo', color: 'ocean', roomId: 'shared' });
    const firstWelcome = firstMessages.find((message) => message.type === 'welcome');
    const secondWelcome = secondMessages.find((message) => message.type === 'welcome');
    if (!firstWelcome || firstWelcome.type !== 'welcome' || !secondWelcome || secondWelcome.type !== 'welcome') {
      throw new Error('expected two welcome messages');
    }

    first.receive({
      type: 'input',
      input: { sequence: 0, dt: 0.016, moveX: 0, moveY: 1, aimYaw: 0, aimPitch: 0, jump: false, boost: false, carve: false, grab: false, interact: false },
    });
    now += 50;
    server.tick(now);
    const synchronized = secondMessages.at(-1);
    expect(synchronized?.type).toBe('snapshot');
    if (!synchronized || synchronized.type !== 'snapshot') throw new Error('expected synchronized snapshot');
    expect(Object.keys(synchronized.snapshot.players)).toHaveLength(2);
    expect(synchronized.snapshot.players[firstWelcome.playerId].lastProcessedInput).toBe(0);
    expect(synchronized.snapshot.players[firstWelcome.playerId].transform.position.z).toBeGreaterThan(-6);

    first.close();
    expect(secondMessages.at(-1)).toMatchObject({ type: 'room-state', room: { playerCount: 2 } });
    now += 50;
    server.tick(now);
    const afterClose = secondMessages.at(-1);
    expect(afterClose?.type).toBe('snapshot');
    if (!afterClose || afterClose.type !== 'snapshot') throw new Error('expected post-close snapshot');
    expect(afterClose.snapshot.players[firstWelcome.playerId]).toBeUndefined();
    expect(afterClose.snapshot.players[secondWelcome.playerId]).toBeDefined();
    expect(Object.values(afterClose.snapshot.players)).toHaveLength(2);
    expect(Object.values(afterClose.snapshot.players).some((player) => player.identity.isBot)).toBe(true);
  });

  it('caps each room at eight server-owned players', () => {
    const server = new AuthoritativeGameServer({ now: () => 12_000, idFactory: createIds('capacity') });
    for (let index = 0; index < 8; index += 1) {
      const messages: ServerMessage[] = [];
      const connection = server.openConnection({ send: (message) => messages.push(message) });
      connection.receive({ type: 'hello', protocol: PROTOCOL_VERSION, name: `Rider ${index}`, color: 'gold', roomId: 'full' });
      expect(messages.some((message) => message.type === 'welcome')).toBe(true);
    }
    const rejected: ServerMessage[] = [];
    let closeCode = 0;
    const ninth = server.openConnection({
      send: (message) => rejected.push(message),
      close: (code) => { closeCode = code; },
    });
    ninth.receive({ type: 'hello', protocol: PROTOCOL_VERSION, name: 'Ninth', color: 'ink', roomId: 'full' });
    expect(rejected.at(-1)).toMatchObject({ type: 'error', code: 'room-full' });
    expect(closeCode).toBe(1013);
    expect(server.getRoom('full')?.playerCount).toBe(8);
  });
});
