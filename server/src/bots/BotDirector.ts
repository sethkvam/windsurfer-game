import type { ClientMessage, CosmeticColor, ServerEvent, ServerSnapshot } from '../../../shared/src/index';
import type { AuthoritativeRoom } from '../game/room';
import { createBotMemory, decideBotAction, type BotMemory } from './botBrain';

export interface BotRoom {
  readonly id: string;
  addBot(options: { id?: string; name: string; color: CosmeticColor }): { identity: { id: string } } | null;
  disconnectPlayer(playerId: string): void;
  getSnapshot(now?: number): ServerSnapshot;
  handleMessage(playerId: string, message: ClientMessage, now?: number): { events: ServerEvent[]; error?: { code: string; message: string } };
}

export interface BotDirectorOptions {
  minimumPopulation?: number;
  thinkIntervalMs?: number;
  idFactory?: () => string;
}

const BOT_PROFILES: readonly { name: string; color: CosmeticColor }[] = [
  { name: 'Morrow Quill', color: 'violet' },
  { name: 'Tide Finch', color: 'coral' },
  { name: 'Sable Reed', color: 'gold' },
];

export class BotDirector {
  private readonly memories = new Map<string, BotMemory>();
  private readonly ownedBotIds = new Set<string>();
  private readonly minimumPopulation: number;
  private readonly thinkIntervalMs: number;
  private readonly idFactory: () => string;
  private lastThinkAt = Number.NEGATIVE_INFINITY;

  constructor(private readonly room: BotRoom, options: BotDirectorOptions = {}) {
    this.minimumPopulation = Math.max(1, Math.floor(options.minimumPopulation ?? 2));
    this.thinkIntervalMs = Math.max(33, options.thinkIntervalMs ?? 66);
    this.idFactory = options.idFactory ?? (() => globalThis.crypto.randomUUID());
  }

  /** Adds a companion for solo rooms and removes director-owned bots once enough humans arrive. */
  reconcilePopulation(now = Date.now()): string[] {
    const snapshot = this.room.getSnapshot(now);
    const humans = Object.values(snapshot.players).filter((player) => !player.identity.isBot);
    const bots = Object.values(snapshot.players).filter((player) => player.identity.isBot);
    const changed: string[] = [];

    if (humans.length >= this.minimumPopulation) {
      for (const botId of this.ownedBotIds) {
        if (!snapshot.players[botId]) continue;
        this.room.disconnectPlayer(botId);
        this.memories.delete(botId);
        changed.push(botId);
      }
      this.ownedBotIds.clear();
      return changed;
    }

    const desiredBots = Math.max(0, this.minimumPopulation - humans.length);
    for (let index = bots.length; index < desiredBots; index += 1) {
      const profile = BOT_PROFILES[index % BOT_PROFILES.length];
      const id = this.idFactory();
      const player = this.room.addBot({ id, name: profile.name, color: profile.color });
      if (!player) break;
      this.ownedBotIds.add(id);
      this.memories.set(id, createBotMemory(stableHash(id)));
      changed.push(id);
    }
    return changed;
  }

  /** Sends validated bot messages through the same authoritative room path as human input. */
  update(now = Date.now()): ServerEvent[] {
    if (now - this.lastThinkAt < this.thinkIntervalMs) return [];
    this.lastThinkAt = now;
    const snapshot = this.room.getSnapshot(now);
    const events: ServerEvent[] = [];

    for (const player of Object.values(snapshot.players)) {
      if (!player.identity.isBot) continue;
      const memory = this.memories.get(player.identity.id) ?? createBotMemory(stableHash(player.identity.id));
      const decision = decideBotAction(snapshot, player.identity.id, memory, now);
      if (!decision) continue;
      this.memories.set(player.identity.id, decision.nextMemory);

      if (decision.selectWeapon) this.forward(player.identity.id, { type: 'select-weapon', weapon: decision.selectWeapon }, now, events);
      if (decision.reload) this.forward(player.identity.id, { type: 'reload' }, now, events);
      this.forward(player.identity.id, { type: 'input', input: decision.input }, now, events);
      if (decision.interactTargetId) this.forward(player.identity.id, { type: 'interact', targetId: decision.interactTargetId }, now, events);
      if (decision.fire) this.forward(player.identity.id, { type: 'fire', request: decision.fire }, now, events);
    }
    return events;
  }

  forget(playerId: string): void {
    this.memories.delete(playerId);
    this.ownedBotIds.delete(playerId);
  }

  private forward(playerId: string, message: ClientMessage, now: number, events: ServerEvent[]): void {
    const result = this.room.handleMessage(playerId, message, now);
    events.push(...result.events);
  }
}

export function createBotDirector(room: AuthoritativeRoom, options?: BotDirectorOptions): BotDirector {
  return new BotDirector(room, options);
}

function stableHash(value: string): number {
  let hash = 0;
  for (let index = 0; index < value.length; index += 1) hash = ((hash << 5) - hash + value.charCodeAt(index)) | 0;
  return Math.abs(hash);
}

