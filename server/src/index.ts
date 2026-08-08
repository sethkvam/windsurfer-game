import { createServer } from 'node:http';
import { WebSocketServer, type WebSocket } from 'ws';
import { MAX_PLAYERS, PROTOCOL_VERSION, parseClientMessage, type ServerMessage, type ServerSnapshot } from '../../shared/src/index';

const port = Number(process.env.WINDFALL_SERVER_PORT ?? 2567);
const httpServer = createServer((request, response) => {
  response.writeHead(request.url === '/health' ? 200 : 404, { 'content-type': 'application/json' });
  response.end(JSON.stringify(request.url === '/health' ? { ok: true, game: 'windfall', protocol: PROTOCOL_VERSION } : { error: 'not-found' }));
});
const sockets = new Set<WebSocket>();
const websocketServer = new WebSocketServer({ server: httpServer, path: '/room' });

const initialSnapshot = (): ServerSnapshot => ({
  tick: 0,
  serverTime: Date.now(),
  roomId: 'windfall',
  players: {},
  projectiles: [],
  pickups: [],
  wind: { direction: { x: 0.72, y: 0, z: 0.69 }, strength: 0.72, zone: 'sanctuary-breeze', nextShiftAt: Date.now() + 60_000 },
  match: { mode: 'open-world', phase: 'idle', startedAt: null, endsAt: null, scores: {}, winnerId: null },
  warboard: null,
});

function send(socket: WebSocket, message: ServerMessage) {
  if (socket.readyState === socket.OPEN) socket.send(JSON.stringify(message));
}

websocketServer.on('connection', (socket) => {
  if (sockets.size >= MAX_PLAYERS) {
    send(socket, { type: 'error', code: 'room-full', message: 'The wind circle already has eight riders.' });
    socket.close(1013, 'room full');
    return;
  }
  sockets.add(socket);

  socket.on('message', (raw) => {
    let decoded: unknown;
    try { decoded = JSON.parse(raw.toString()); } catch { decoded = null; }
    const message = parseClientMessage(decoded);
    if (!message) {
      send(socket, { type: 'error', code: 'invalid-message', message: 'Message did not match the Windfall protocol.' });
      return;
    }
    if (message.type === 'hello') {
      send(socket, {
        type: 'welcome',
        playerId: crypto.randomUUID(),
        room: { roomId: message.roomId, capacity: MAX_PLAYERS, playerCount: sockets.size, status: 'open' },
        snapshot: { ...initialSnapshot(), roomId: message.roomId },
      });
    } else if (message.type === 'ping') {
      send(socket, { type: 'pong', sentAt: message.sentAt, serverTime: Date.now() });
    }
  });

  socket.on('close', () => sockets.delete(socket));
});

httpServer.listen(port, () => {
  console.log(`[windfall] authoritative server listening on http://localhost:${port}`);
});

function shutdown() {
  websocketServer.close();
  httpServer.close(() => process.exit(0));
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
