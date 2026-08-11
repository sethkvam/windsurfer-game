import {
  PROTOCOL_VERSION,
  type ClientMessage,
  type CosmeticColor,
  type FireRequest,
  type InputSnapshot,
  type MinigameKind,
  type ServerEvent,
  type ServerMessage,
  type ServerSnapshot,
  type Vec3,
  type WarboardMove,
  type WeaponId,
} from '../../../shared/src/index';

export type NetworkStatus = 'offline' | 'connecting' | 'connected' | 'disconnected' | 'error';

export interface WindfallNetworkHandlers {
  onStatus?(status: NetworkStatus, detail?: string): void;
  onWelcome?(playerId: string, snapshot: ServerSnapshot): void;
  onSnapshot?(snapshot: ServerSnapshot): void;
  onEvent?(event: ServerEvent): void;
  onPing?(roundTripMs: number, serverTime: number): void;
  onError?(code: string, message: string): void;
}

export interface ConnectOptions {
  name: string;
  color: CosmeticColor;
  roomId: string;
}

type SocketFactory = (url: string) => WebSocket;

export class WindfallNetworkClient {
  private socket: WebSocket | null = null;
  private pingTimer: ReturnType<typeof setInterval> | null = null;
  private duelInputSequence = 0;

  constructor(
    readonly url: string,
    private readonly handlers: WindfallNetworkHandlers = {},
    private readonly socketFactory: SocketFactory = (socketUrl) => new WebSocket(socketUrl),
  ) {}

  get connected(): boolean {
    return this.socket?.readyState === WebSocket.OPEN;
  }

  connect(options: ConnectOptions): void {
    this.disconnect();
    this.handlers.onStatus?.('connecting');
    const socket = this.socketFactory(this.url);
    this.socket = socket;
    socket.addEventListener('open', () => {
      if (this.socket !== socket) {
        socket.close(1000, 'client disconnect');
        return;
      }
      this.handlers.onStatus?.('connected');
      this.send({ type: 'hello', protocol: PROTOCOL_VERSION, ...options });
      this.pingTimer = setInterval(() => this.send({ type: 'ping', sentAt: performance.now() }), 2_000);
    });
    socket.addEventListener('message', (event) => {
      if (this.socket === socket) void this.receive(event.data);
    });
    socket.addEventListener('error', () => {
      if (this.socket !== socket) return;
      this.handlers.onStatus?.('error', 'The WebSocket connection failed.');
      this.handlers.onError?.('socket-error', 'Could not reach the Windfall room server.');
    });
    socket.addEventListener('close', (event) => {
      const wasCurrent = this.socket === socket;
      if (!wasCurrent) return;
      this.clearPingTimer();
      this.socket = null;
      this.handlers.onStatus?.('disconnected', event.reason || `Connection closed (${event.code}).`);
    });
  }

  disconnect(): void {
    this.clearPingTimer();
    const socket = this.socket;
    this.socket = null;
    // Closing a CONNECTING browser WebSocket emits a noisy console warning.
    // The guarded open listener closes a stale attempt as soon as it settles.
    if (socket?.readyState === WebSocket.OPEN) socket.close(1000, 'client disconnect');
  }

  sendInput(input: InputSnapshot): void {
    this.send({ type: 'input', input });
  }

  fire(request: FireRequest): void {
    this.send({ type: 'fire', request });
  }

  reload(): void {
    this.send({ type: 'reload' });
  }

  selectWeapon(weapon: WeaponId): void {
    this.send({ type: 'select-weapon', weapon });
  }

  interact(targetId: string | null = null): void {
    this.send({ type: 'interact', targetId });
  }

  joinMode(mode: MinigameKind): void {
    this.send({ type: 'join-mode', mode });
  }

  sendWarboardMove(move: WarboardMove): void {
    this.send({ type: 'warboard-move', move });
  }

  sendWarboardDuelInput(moveX: number, moveY: number, fire: boolean, aimYaw: number): void {
    this.send({
      type: 'warboard-duel-input',
      sequence: this.duelInputSequence++,
      dt: 1 / 20,
      moveX,
      moveY,
      fire,
      aimYaw,
    });
  }

  rematch(): void {
    this.send({ type: 'rematch' });
  }

  private send(message: ClientMessage): void {
    if (!this.connected) return;
    this.socket?.send(JSON.stringify(message));
  }

  private async receive(raw: unknown): Promise<void> {
    let text: string;
    if (typeof raw === 'string') text = raw;
    else if (raw instanceof Blob) text = await raw.text();
    else if (raw instanceof ArrayBuffer) text = new TextDecoder().decode(raw);
    else {
      this.handlers.onError?.('invalid-server-message', 'The server sent an unsupported message payload.');
      return;
    }
    let decoded: unknown;
    try {
      decoded = JSON.parse(text) as unknown;
    } catch {
      this.handlers.onError?.('invalid-server-message', 'The server sent malformed JSON.');
      return;
    }
    const message = parseServerMessage(decoded);
    if (!message) {
      this.handlers.onError?.('invalid-server-message', 'The server response did not match the expected protocol.');
      return;
    }
    switch (message.type) {
      case 'welcome':
        this.handlers.onWelcome?.(message.playerId, message.snapshot);
        break;
      case 'snapshot':
        this.handlers.onSnapshot?.(message.snapshot);
        break;
      case 'event':
        this.handlers.onEvent?.(message.event);
        break;
      case 'pong':
        this.handlers.onPing?.(Math.max(0, performance.now() - message.sentAt), message.serverTime);
        break;
      case 'error':
        this.handlers.onError?.(message.code, message.message);
        break;
      case 'room-state':
        break;
    }
  }

  private clearPingTimer(): void {
    if (this.pingTimer !== null) clearInterval(this.pingTimer);
    this.pingTimer = null;
  }
}

export function defaultServerUrl(): string {
  if (typeof window === 'undefined') return 'ws://localhost:2567/room';
  const configured = import.meta.env.VITE_WINDFALL_SERVER_URL as string | undefined;
  if (configured) return configured;
  const protocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
  return `${protocol}//${window.location.hostname}:2567/room`;
}

function parseServerMessage(value: unknown): ServerMessage | null {
  if (!isRecord(value) || typeof value.type !== 'string') return null;
  if (value.type === 'welcome' && typeof value.playerId === 'string' && isRoom(value.room) && isSnapshot(value.snapshot)) {
    return value as unknown as ServerMessage;
  }
  if (value.type === 'snapshot' && isSnapshot(value.snapshot)) return value as unknown as ServerMessage;
  if (value.type === 'event' && isRecord(value.event) && typeof value.event.type === 'string') return value as unknown as ServerMessage;
  if (value.type === 'room-state' && isRoom(value.room)) return value as unknown as ServerMessage;
  if (value.type === 'pong' && isFiniteNumber(value.sentAt) && isFiniteNumber(value.serverTime)) return value as unknown as ServerMessage;
  if (value.type === 'error' && typeof value.code === 'string' && typeof value.message === 'string') return value as unknown as ServerMessage;
  return null;
}

function isSnapshot(value: unknown): boolean {
  return isRecord(value)
    && Number.isInteger(value.tick)
    && isFiniteNumber(value.serverTime)
    && typeof value.roomId === 'string'
    && isRecord(value.players)
    && Array.isArray(value.projectiles)
    && Array.isArray(value.pickups)
    && isRecord(value.wind)
    && isRecord(value.match);
}

function isRoom(value: unknown): boolean {
  return isRecord(value)
    && typeof value.roomId === 'string'
    && Number.isInteger(value.capacity)
    && Number.isInteger(value.playerCount)
    && (value.status === 'open' || value.status === 'playing' || value.status === 'closed');
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isFiniteNumber(value: unknown): value is number {
  return typeof value === 'number' && Number.isFinite(value);
}

export function aimDirection(yaw: number, pitch: number): Vec3 {
  const horizontal = Math.cos(pitch);
  return {
    x: Math.sin(yaw) * horizontal,
    y: Math.sin(pitch),
    z: Math.cos(yaw) * horizontal,
  };
}
