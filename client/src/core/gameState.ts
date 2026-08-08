import { create } from 'zustand';
import type { CosmeticColor, MinigameKind, PlayerState, ServerSnapshot } from '../../../shared/src';

export type ConnectionStatus = 'offline' | 'connecting' | 'connected' | 'disconnected' | 'error';
export type Screen = 'title' | 'playing' | 'pause' | 'results';

interface SettingsState {
  masterVolume: number;
  mouseSensitivity: number;
  cameraShake: boolean;
  reducedMotion: boolean;
  graphics: 'low' | 'medium' | 'high';
}

interface GameStore {
  screen: Screen;
  playerName: string;
  color: CosmeticColor;
  roomId: string;
  connection: ConnectionStatus;
  networkError: string | null;
  localPlayerId: string | null;
  snapshot: ServerSnapshot | null;
  predictedPlayer: PlayerState | null;
  ping: number;
  selectedMode: MinigameKind;
  debugVisible: boolean;
  settings: SettingsState;
  setScreen(screen: Screen): void;
  configurePlayer(name: string, color: CosmeticColor, roomId: string): void;
  setConnection(status: ConnectionStatus, error?: string): void;
  receiveWelcome(playerId: string, snapshot: ServerSnapshot): void;
  receiveSnapshot(snapshot: ServerSnapshot): void;
  setPredictedPlayer(player: PlayerState | null): void;
  setPing(ping: number): void;
  setMode(mode: MinigameKind): void;
  toggleDebug(): void;
  updateSettings(settings: Partial<SettingsState>): void;
}

export const useGameStore = create<GameStore>((set) => ({
  screen: 'title',
  playerName: `Rider${Math.floor(100 + Math.random() * 900)}`,
  color: 'coral',
  roomId: 'windfall',
  connection: 'offline',
  networkError: null,
  localPlayerId: null,
  snapshot: null,
  predictedPlayer: null,
  ping: 0,
  selectedMode: 'open-world',
  debugVisible: false,
  settings: { masterVolume: 0.65, mouseSensitivity: 0.65, cameraShake: true, reducedMotion: false, graphics: 'high' },
  setScreen: (screen) => set({ screen }),
  configurePlayer: (playerName, color, roomId) => set({ playerName, color, roomId }),
  setConnection: (connection, error) => set({ connection, networkError: error ?? null }),
  receiveWelcome: (localPlayerId, snapshot) => set({ localPlayerId, snapshot, predictedPlayer: snapshot.players[localPlayerId] ?? null, connection: 'connected', screen: 'playing' }),
  receiveSnapshot: (snapshot) => set({ snapshot }),
  setPredictedPlayer: (predictedPlayer) => set({ predictedPlayer }),
  setPing: (ping) => set({ ping }),
  setMode: (selectedMode) => set({ selectedMode }),
  toggleDebug: () => set((state) => ({ debugVisible: !state.debugVisible })),
  updateSettings: (settings) => set((state) => ({ settings: { ...state.settings, ...settings } })),
}));

export const selectLocalPlayer = (state: GameStore): PlayerState | null =>
  state.predictedPlayer ?? (state.localPlayerId && state.snapshot ? state.snapshot.players[state.localPlayerId] ?? null : null);
