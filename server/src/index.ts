import { createServer } from 'node:http';
import { WebSocket, WebSocketServer } from 'ws';
import { PROTOCOL_VERSION } from '../../shared/src/index';
import { AuthoritativeGameServer, SERVER_TUNING } from './game/index';

const port = Number(process.env.WINDFALL_SERVER_PORT ?? 2567);
const httpServer = createServer((request, response) => {
  response.writeHead(request.url === '/health' ? 200 : 404, { 'content-type': 'application/json' });
  response.end(JSON.stringify(request.url === '/health' ? { ok: true, game: 'windfall', protocol: PROTOCOL_VERSION } : { error: 'not-found' }));
});
const websocketServer = new WebSocketServer({ server: httpServer, path: '/room' });
const game = new AuthoritativeGameServer();
const gameTick = setInterval(() => game.tick(), 1_000 / SERVER_TUNING.tickHz);

websocketServer.on('connection', (socket) => {
  const session = game.openConnection({
    send: (message) => {
      if (socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify(message));
    },
    close: (code, reason) => socket.close(code, reason),
  });
  socket.on('message', (raw) => session.receive(raw.toString()));
  socket.on('close', () => session.close());
  socket.on('error', () => session.close());
});

httpServer.listen(port, () => {
  console.log(`[windfall] authoritative server listening on http://localhost:${port}`);
});

function shutdown() {
  clearInterval(gameTick);
  websocketServer.close();
  httpServer.close(() => process.exit(0));
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
