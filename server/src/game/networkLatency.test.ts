import { describe, expect, it } from 'vitest';
import {
  PROTOCOL_VERSION,
  type ClientMessage,
  type FireRequest,
  type InputSnapshot,
  type ServerMessage,
  type WeaponId,
} from '../../../shared/src/index';
import { AuthoritativeGameServer, type ServerConnection } from './authoritativeServer';
import { SERVER_TUNING } from './constants';
import { AuthoritativeRoom } from './room';

function createIds(prefix: string) {
  let next = 0;
  return () => `${prefix}-${next++}`;
}

function input(sequence: number, overrides: Partial<InputSnapshot> = {}): InputSnapshot {
  return {
    sequence,
    dt: 1 / 30,
    moveX: 0,
    moveY: 1,
    aimYaw: 0,
    aimPitch: 0,
    jump: false,
    boost: false,
    carve: false,
    grab: false,
    interact: false,
    ...overrides,
  };
}

interface JoinedClient {
  connection: ServerConnection;
  messages: ServerMessage[];
  playerId: string;
}

function joinClient(server: AuthoritativeGameServer, name: string, roomId = 'latency'): JoinedClient {
  const messages: ServerMessage[] = [];
  const connection = server.openConnection({ send: (message) => messages.push(message) });
  connection.receive({ type: 'hello', protocol: PROTOCOL_VERSION, name, color: 'ocean', roomId });
  const welcome = messages.find((message) => message.type === 'welcome');
  if (!welcome || welcome.type !== 'welcome') throw new Error(`Expected ${name} to join ${roomId}.`);
  return { connection, messages, playerId: welcome.playerId };
}

function lastSnapshot(messages: ServerMessage[]) {
  const message = messages.filter((candidate) => candidate.type === 'snapshot').at(-1);
  if (!message || message.type !== 'snapshot') throw new Error('Expected a server snapshot.');
  return message.snapshot;
}

describe('integrated multiplayer cadence and authority', () => {
  it('publishes 20 snapshots while accepting 30 authoritative input samples per second', () => {
    let now = 0;
    const server = new AuthoritativeGameServer({ now: () => now, idFactory: createIds('cadence') });
    const first = joinClient(server, 'Mira');
    const observer = joinClient(server, 'Ivo');
    first.messages.length = 0;
    observer.messages.length = 0;

    for (let sequence = 0; sequence < SERVER_TUNING.tickHz; sequence += 1) {
      first.connection.receive({ type: 'input', input: input(sequence) });
      now = ((sequence + 1) * 1_000) / SERVER_TUNING.tickHz;
      server.tick(now);
    }

    const firstSnapshots = first.messages.filter((message) => message.type === 'snapshot');
    const observedSnapshots = observer.messages.filter((message) => message.type === 'snapshot');
    expect(firstSnapshots).toHaveLength(SERVER_TUNING.snapshotHz);
    expect(observedSnapshots).toHaveLength(SERVER_TUNING.snapshotHz);
    const snapshotTimes = observedSnapshots.map((message) => message.type === 'snapshot' ? message.snapshot.serverTime : 0);
    const gaps = snapshotTimes.slice(1).map((time, index) => time - snapshotTimes[index]);
    expect(Math.max(...gaps)).toBeLessThanOrEqual((2_000 / SERVER_TUNING.tickHz) + 0.001);
    expect(Math.min(...gaps)).toBeGreaterThanOrEqual((1_000 / SERVER_TUNING.tickHz) - 0.001);
    const local = lastSnapshot(first.messages);
    const remote = lastSnapshot(observer.messages);
    expect(local.tick).toBe(SERVER_TUNING.tickHz);
    expect(remote.tick).toBe(local.tick);
    expect(remote.players[first.playerId].lastProcessedInput).toBe(SERVER_TUNING.tickHz - 1);
    expect(remote.players[first.playerId].transform).toEqual(local.players[first.playerId].transform);
    expect(remote.players[first.playerId].transform.position.z).toBeGreaterThan(-6);
  });

  it('coalesces an input burst into one simulation step and rejects its replay', () => {
    const room = new AuthoritativeRoom({ roomId: 'burst', now: 0, idFactory: createIds('burst') });
    room.joinPlayer({ id: 'rider', name: 'Rider', color: 'coral' });
    const initial = room.getSnapshot(0).players.rider.transform.position;
    for (let sequence = 0; sequence < 1_000; sequence += 1) {
      expect(room.handleMessage('rider', { type: 'input', input: input(sequence, { dt: 0.1 }) }, 0).error).toBeUndefined();
    }
    room.step(1_000 / SERVER_TUNING.tickHz);
    const after = room.getSnapshot(1_000 / SERVER_TUNING.tickHz).players.rider;
    expect(after.lastProcessedInput).toBe(999);
    expect(Math.hypot(after.transform.position.x - initial.x, after.transform.position.z - initial.z)).toBeLessThan(0.1);
    expect(room.handleMessage('rider', { type: 'input', input: input(999) }, 40).error?.code).toBe('stale-input');
  });

  it('reconciles a disconnect to a bot and removes that bot when a rider rejoins', () => {
    let now = 5_000;
    const server = new AuthoritativeGameServer({ now: () => now, idFactory: createIds('rejoin') });
    const first = joinClient(server, 'Mira', 'rejoin-room');
    const remaining = joinClient(server, 'Ivo', 'rejoin-room');
    first.connection.close();
    now += 50;
    server.tick(now);
    let snapshot = lastSnapshot(remaining.messages);
    expect(snapshot.players[first.playerId]).toBeUndefined();
    expect(Object.values(snapshot.players).filter((player) => player.identity.isBot)).toHaveLength(1);

    const rejoined = joinClient(server, 'Mira Returns', 'rejoin-room');
    now += 50;
    server.tick(now);
    snapshot = lastSnapshot(remaining.messages);
    expect(snapshot.players[rejoined.playerId]?.identity.name).toBe('Mira Returns');
    expect(Object.values(snapshot.players).filter((player) => player.identity.isBot)).toHaveLength(0);
    expect(Object.values(snapshot.players).filter((player) => !player.identity.isBot)).toHaveLength(2);
  });
});

describe('integrated combat and pickup boundaries', () => {
  it('keeps the sanctuary boundary inclusive and allows combat immediately outside it', () => {
    const room = duelRoom();
    room.relocatePlayer('shooter', { x: SERVER_TUNING.sanctuaryRadius, y: 1, z: 0 });
    let message = fire(0, 1_000, 'zephyr-rifle', { x: SERVER_TUNING.sanctuaryRadius, y: 1, z: 0 }, { x: 1, y: 0, z: 0 });
    expect(room.handleMessage('shooter', message, 1_000).error?.code).toBe('sanctuary');
    expect(room.getSnapshot(1_000).players.target.health.current).toBe(100);

    const justOutside = SERVER_TUNING.sanctuaryRadius + 0.01;
    room.relocatePlayer('shooter', { x: justOutside, y: 1, z: 0 });
    room.relocatePlayer('target', { x: 70, y: 1, z: 0 });
    message = fire(1, 1_000, 'zephyr-rifle', { x: justOutside, y: 1, z: 0 }, { x: 1, y: 0, z: 0 });
    expect(room.handleMessage('shooter', message, 1_000).events.some((event) => event.type === 'damage')).toBe(true);
    expect(room.getSnapshot(1_000).players.target.health.current).toBe(66);
  });

  it('auto-collects both discoverable weapons and authoritatively fires the scatter weapon', () => {
    const room = duelRoom();
    room.relocatePlayer('shooter', { x: 65, y: 1, z: 28 });
    let events = room.step(1_033);
    expect(events).toContainEqual({ type: 'pickup', playerId: 'shooter', pickupId: 'weapon-scatter-east' });
    let snapshot = room.getSnapshot(1_033);
    expect(snapshot.players.shooter.inventory.selected).toBe('coral-scatter');
    expect(snapshot.players.shooter.inventory.weapons['coral-scatter']).toMatchObject({ ammo: 4, reserve: 8 });
    expect(snapshot.pickups.find((pickup) => pickup.id === 'weapon-scatter-east')?.active).toBe(false);

    room.relocatePlayer('shooter', { x: -72, y: 1, z: -18 });
    events = room.step(1_066);
    expect(events).toContainEqual({ type: 'pickup', playerId: 'shooter', pickupId: 'weapon-orb-west' });
    snapshot = room.getSnapshot(1_066);
    expect(snapshot.players.shooter.inventory.selected).toBe('gale-orb');
    expect(snapshot.players.shooter.inventory.weapons['gale-orb']).toMatchObject({ ammo: 3, reserve: 6 });

    room.handleMessage('shooter', { type: 'select-weapon', weapon: 'coral-scatter' }, 1_100);
    room.relocatePlayer('shooter', { x: 70, y: 1, z: 0 });
    room.relocatePlayer('target', { x: 70, y: 1, z: 4 });
    const result = room.handleMessage(
      'shooter',
      fire(0, 1_100, 'coral-scatter', { x: 70, y: 1, z: 0 }, { x: 0, y: 0, z: 1 }),
      1_100,
    );
    expect(result.events.some((event) => event.type === 'damage')).toBe(true);
    expect(room.getSnapshot(1_100).players.target.health.current).toBeLessThan(60);
  });
});

function duelRoom(): AuthoritativeRoom {
  const room = new AuthoritativeRoom({ roomId: 'combat-audit', now: 1_000, idFactory: createIds('combat-audit') });
  room.joinPlayer({ id: 'shooter', name: 'Shooter', color: 'coral' });
  room.joinPlayer({ id: 'target', name: 'Target', color: 'ocean' });
  room.relocatePlayer('shooter', { x: 70, y: 1, z: 0 });
  room.relocatePlayer('target', { x: 70, y: 1, z: 15 });
  return room;
}

function fire(sequence: number, now: number, weapon: WeaponId, origin: FireRequest['origin'], direction: FireRequest['direction']): Extract<ClientMessage, { type: 'fire' }> {
  return { type: 'fire', request: { sequence, weapon, origin, direction, clientTime: now } };
}
