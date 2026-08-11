import {
  MAX_PLAYERS,
  parseClientMessage,
  type ClientMessage,
  type CosmeticColor,
  type RoomLifecycle,
  type ServerEvent,
  type ServerMessage,
} from '../../../shared/src/index';
import { SERVER_TUNING } from './constants';
import { AuthoritativeRoom } from './room';
import { createBotDirector, type BotDirector } from '../bots/index';

export interface ClientTransport {
  send(message: ServerMessage): void;
  close?(code: number, reason: string): void;
}

export interface ServerConnection {
  readonly id: string;
  receive(data: unknown): void;
  close(): void;
}

interface SessionState {
  id: string;
  transport: ClientTransport;
  playerId: string | null;
  roomId: string | null;
  closed: boolean;
}

export interface AuthoritativeGameServerOptions {
  now?: () => number;
  idFactory?: () => string;
}

export class AuthoritativeGameServer {
  private readonly rooms = new Map<string, AuthoritativeRoom>();
  private readonly botDirectors = new Map<string, BotDirector>();
  private readonly sessions = new Map<string, SessionState>();
  private readonly nextSnapshotAt = new Map<string, number>();
  private readonly now: () => number;
  private readonly idFactory: () => string;

  constructor(options: AuthoritativeGameServerOptions = {}) {
    this.now = options.now ?? (() => Date.now());
    this.idFactory = options.idFactory ?? (() => globalThis.crypto.randomUUID());
  }

  openConnection(transport: ClientTransport): ServerConnection {
    const state: SessionState = {
      id: this.idFactory(),
      transport,
      playerId: null,
      roomId: null,
      closed: false,
    };
    this.sessions.set(state.id, state);
    return {
      id: state.id,
      receive: (data) => this.receive(state, data),
      close: () => this.closeSession(state),
    };
  }

  tick(now = this.now()): void {
    const snapshotPeriod = 1_000 / SERVER_TUNING.snapshotHz;
    for (const [roomId, room] of this.rooms) {
      const events = [...(this.botDirectors.get(roomId)?.update(now) ?? []), ...room.step(now)];
      this.broadcastEvents(roomId, events);
      const deadline = this.nextSnapshotAt.get(roomId) ?? now;
      if (now >= deadline) {
        this.broadcast(roomId, { type: 'snapshot', snapshot: room.getSnapshot(now) });
        const elapsedPeriods = Math.floor(Math.max(0, now - deadline) / snapshotPeriod) + 1;
        this.nextSnapshotAt.set(roomId, deadline + elapsedPeriods * snapshotPeriod);
      }
    }
  }

  getRoom(roomId: string): AuthoritativeRoom | undefined {
    return this.rooms.get(roomId);
  }

  addBot(roomId: string, name: string, color: CosmeticColor): string | null {
    const room = this.getOrCreateRoom(roomId);
    const id = this.idFactory();
    const player = room.addBot({ id, name, color });
    if (!player) return null;
    this.broadcast(roomId, { type: 'room-state', room: this.lifecycle(room) });
    return id;
  }

  removeBot(roomId: string, playerId: string): boolean {
    const room = this.rooms.get(roomId);
    const player = room?.getSnapshot(this.now()).players[playerId];
    if (!room || !player?.identity.isBot) return false;
    room.disconnectPlayer(playerId);
    this.botDirectors.get(roomId)?.forget(playerId);
    this.broadcast(roomId, { type: 'room-state', room: this.lifecycle(room) });
    return true;
  }

  private receive(session: SessionState, data: unknown): void {
    if (session.closed) return;
    const decoded = decodeIncoming(data);
    const message = decoded === null ? null : parseClientMessage(decoded);
    if (!message) {
      this.sendError(session, 'invalid-message', 'Message did not match the Windfall protocol.');
      return;
    }

    if (message.type === 'ping') {
      session.transport.send({ type: 'pong', sentAt: message.sentAt, serverTime: this.now() });
      return;
    }
    if (message.type === 'hello') {
      this.join(session, message);
      return;
    }
    if (session.playerId === null || session.roomId === null) {
      this.sendError(session, 'hello-required', 'Send a valid hello message before game input.');
      return;
    }

    const room = this.rooms.get(session.roomId);
    if (!room) {
      this.sendError(session, 'room-closed', 'The room is no longer available.');
      return;
    }
    const result = room.handleMessage(session.playerId, message, this.now());
    if (result.error) this.sendError(session, result.error.code, result.error.message);
    this.broadcastEvents(session.roomId, result.events);
  }

  private join(session: SessionState, message: Extract<ClientMessage, { type: 'hello' }>): void {
    if (session.playerId !== null) {
      this.sendError(session, 'already-joined', 'This connection has already joined a room.');
      return;
    }
    const room = this.getOrCreateRoom(message.roomId);
    if (room.playerCount >= MAX_PLAYERS) {
      this.sendError(session, 'room-full', 'The wind circle already has eight riders.');
      session.transport.close?.(1013, 'room full');
      this.closeSession(session);
      return;
    }
    const playerId = this.idFactory();
    const player = room.joinPlayer({ id: playerId, name: message.name, color: message.color });
    if (!player) {
      this.sendError(session, 'join-failed', 'The room could not accept this rider.');
      return;
    }
    session.playerId = playerId;
    session.roomId = room.id;
    this.botDirectors.get(room.id)?.reconcilePopulation(this.now());
    session.transport.send({
      type: 'welcome',
      playerId,
      room: this.lifecycle(room),
      snapshot: room.getSnapshot(this.now()),
    });
    this.broadcast(room.id, { type: 'room-state', room: this.lifecycle(room) });
  }

  private closeSession(session: SessionState): void {
    if (session.closed) return;
    session.closed = true;
    this.sessions.delete(session.id);
    if (session.roomId === null || session.playerId === null) return;
    const room = this.rooms.get(session.roomId);
    if (!room) return;
    room.disconnectPlayer(session.playerId);
    this.botDirectors.get(session.roomId)?.forget(session.playerId);
    const hasConnectedRider = [...this.sessions.values()].some((candidate) => candidate.roomId === session.roomId);
    if (!hasConnectedRider) {
      this.rooms.delete(session.roomId);
      this.botDirectors.delete(session.roomId);
      this.nextSnapshotAt.delete(session.roomId);
    } else {
      this.botDirectors.get(session.roomId)?.reconcilePopulation(this.now());
      this.broadcast(session.roomId, { type: 'room-state', room: this.lifecycle(room) });
    }
  }

  private getOrCreateRoom(roomId: string): AuthoritativeRoom {
    let room = this.rooms.get(roomId);
    if (!room) {
      room = new AuthoritativeRoom({ roomId, now: this.now(), idFactory: this.idFactory });
      this.rooms.set(roomId, room);
      this.botDirectors.set(roomId, createBotDirector(room, { idFactory: this.idFactory }));
    }
    return room;
  }

  private lifecycle(room: AuthoritativeRoom): RoomLifecycle {
    const match = room.getSnapshot(this.now()).match;
    const playing = match.phase === 'countdown' || match.phase === 'active';
    return {
      roomId: room.id,
      capacity: MAX_PLAYERS,
      playerCount: room.playerCount,
      status: playing ? 'playing' : 'open',
    };
  }

  private broadcastEvents(roomId: string, events: ServerEvent[]): void {
    for (const event of events) this.broadcast(roomId, { type: 'event', event });
  }

  private broadcast(roomId: string, message: ServerMessage): void {
    for (const session of this.sessions.values()) {
      if (!session.closed && session.roomId === roomId) session.transport.send(message);
    }
  }

  private sendError(session: SessionState, code: string, message: string): void {
    session.transport.send({ type: 'error', code, message });
  }
}

function decodeIncoming(data: unknown): unknown | null {
  if (typeof data === 'string') {
    try {
      return JSON.parse(data) as unknown;
    } catch {
      return null;
    }
  }
  if (data instanceof ArrayBuffer) {
    try {
      return JSON.parse(new TextDecoder().decode(data)) as unknown;
    } catch {
      return null;
    }
  }
  if (ArrayBuffer.isView(data)) {
    try {
      return JSON.parse(new TextDecoder().decode(data as ArrayBufferView<ArrayBuffer>)) as unknown;
    } catch {
      return null;
    }
  }
  return typeof data === 'object' && data !== null ? data : null;
}
