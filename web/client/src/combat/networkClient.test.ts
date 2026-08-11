import { afterEach, describe, expect, it, vi } from 'vitest';
import { WindfallNetworkClient, type NetworkStatus } from './networkClient';

class ControlledWebSocket extends EventTarget {
  readyState: number = WebSocket.CONNECTING;
  readonly sent: string[] = [];
  readonly closeCalls: Array<{ code?: number; reason?: string }> = [];

  open(): void {
    this.readyState = WebSocket.OPEN;
    this.dispatchEvent(new Event('open'));
  }

  send(payload: string): void {
    this.sent.push(payload);
  }

  close(code?: number, reason?: string): void {
    this.closeCalls.push({ code, reason });
    this.readyState = WebSocket.CLOSED;
    this.dispatchEvent(new CloseEvent('close', { code: code ?? 1000, reason }));
  }
}

describe('WindfallNetworkClient lifecycle', () => {
  afterEach(() => vi.useRealTimers());

  it('defers disconnecting a socket until its connection attempt settles', () => {
    const socket = new ControlledWebSocket();
    const statuses: NetworkStatus[] = [];
    const client = new WindfallNetworkClient(
      'ws://localhost/room',
      { onStatus: (status) => statuses.push(status) },
      () => socket as unknown as WebSocket,
    );

    client.connect({ name: 'Rider', color: 'coral', roomId: 'strict-mode' });
    client.disconnect();

    expect(socket.closeCalls).toEqual([]);
    socket.open();
    expect(socket.closeCalls).toEqual([{ code: 1000, reason: 'client disconnect' }]);
    expect(socket.sent).toEqual([]);
    expect(statuses).toEqual(['connecting']);
  });

  it('ignores stale socket events without stopping the current ping loop', () => {
    vi.useFakeTimers();
    const first = new ControlledWebSocket();
    const second = new ControlledWebSocket();
    const sockets = [first, second];
    const statuses: NetworkStatus[] = [];
    const errors: string[] = [];
    const client = new WindfallNetworkClient(
      'ws://localhost/room',
      {
        onStatus: (status) => statuses.push(status),
        onError: (_code, message) => errors.push(message),
      },
      () => sockets.shift() as unknown as WebSocket,
    );

    client.connect({ name: 'First', color: 'coral', roomId: 'reconnect' });
    client.connect({ name: 'Second', color: 'ocean', roomId: 'reconnect' });
    second.open();
    first.dispatchEvent(new Event('error'));
    first.open();
    vi.advanceTimersByTime(2_000);

    expect(first.closeCalls).toEqual([{ code: 1000, reason: 'client disconnect' }]);
    expect(first.sent).toEqual([]);
    expect(second.sent.map((payload) => JSON.parse(payload).type)).toEqual(['hello', 'ping']);
    expect(statuses).toEqual(['connecting', 'connecting', 'connected']);
    expect(errors).toEqual([]);
    client.disconnect();
  });
});
