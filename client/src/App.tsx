import { lazy, Suspense, useState } from 'react';
import { windfallAudio } from './audio';
import { useGameStore } from './core/gameState';
import { SettingsPanel } from './ui/settings/SettingsPanel';

const GameRuntime = lazy(() => import('./game/GameRuntime'));
const COLOR_OPTIONS = ['coral', 'ocean', 'violet', 'gold', 'ink', 'ivory'] as const;

interface LaunchRequest {
  solo: boolean;
  nonce: number;
}

export function App() {
  const connection = useGameStore((state) => state.connection);
  const networkError = useGameStore((state) => state.networkError);
  const [launch, setLaunch] = useState<LaunchRequest | null>(null);

  const begin = (solo: boolean) => {
    useGameStore.getState().setConnection('connecting');
    void windfallAudio.unlock().then((ready) => { if (ready) windfallAudio.startAmbience(); });
    setLaunch({ solo, nonce: performance.now() });
  };

  if (launch) {
    return (
      <Suspense fallback={<RuntimeChunkFallback />}>
        <GameRuntime key={launch.nonce} solo={launch.solo} onLeave={() => setLaunch(null)} />
      </Suspense>
    );
  }

  return (
    <main className="shell">
      <TitleScreen connection={connection} error={networkError} onConnect={begin} />
    </main>
  );
}

function TitleScreen({ connection, error, onConnect }: { connection: string; error: string | null; onConnect(solo: boolean): void }) {
  const { playerName, color, roomId } = useGameStore();
  const [panel, setPanel] = useState<'play' | 'settings' | 'controls'>('play');
  return (
    <section className="title-screen">
      <div className="title-screen__wash" />
      <div className="title-screen__content">
        <p className="eyebrow">A calligraphic multiplayer odyssey</p>
        <h1>Windfall</h1>
        <p className="title-screen__lede">Ride the unruly weather. Write impossible lines across an island that remembers every storm.</p>
        <nav className="title-tabs" aria-label="Title menu">
          <button className={panel === 'play' ? 'is-active' : ''} onClick={() => setPanel('play')}>Play</button>
          <button className={panel === 'settings' ? 'is-active' : ''} onClick={() => setPanel('settings')}>Settings</button>
          <button className={panel === 'controls' ? 'is-active' : ''} onClick={() => setPanel('controls')}>Controls</button>
        </nav>
        {panel === 'play' && (
          <div className="title-panel title-panel--play">
            <label>Rider name<input maxLength={18} value={playerName} onChange={(event) => useGameStore.getState().configurePlayer(event.target.value, color, roomId)} /></label>
            <label>Local room<input maxLength={24} value={roomId} onChange={(event) => useGameStore.getState().configurePlayer(playerName, color, event.target.value)} /></label>
            <fieldset><legend>Ink color</legend><div className="color-picks">{COLOR_OPTIONS.map((option) => <button aria-label={option} className={color === option ? 'is-active' : ''} key={option} onClick={() => useGameStore.getState().configurePlayer(playerName, option, roomId)} data-color={option} />)}</div></fieldset>
            <div className="play-actions">
              <button className="primary-action" disabled={!playerName.trim() || connection === 'connecting'} onClick={() => onConnect(true)}>Solo voyage</button>
              <button disabled={!playerName.trim() || connection === 'connecting'} onClick={() => onConnect(false)}>Host local</button>
              <button disabled={!playerName.trim() || connection === 'connecting'} onClick={() => onConnect(false)}>Join room</button>
            </div>
            <small>Open a second browser window with the same room name for multiplayer.</small>
          </div>
        )}
        {panel === 'settings' && <SettingsPanel />}
        {panel === 'controls' && <ControlsPanel />}
        <p className={`connection-line connection-line--${connection}`}>{connection === 'connecting' ? 'Preparing the game runtime…' : error ?? 'Local server · no account required'}</p>
      </div>
      <aside className="title-screen__landmarks">Stillwater Sanctuary <i /> Hush Arch <i /> Bellwater Fall</aside>
    </section>
  );
}

function ControlsPanel() {
  return <div className="title-panel controls-grid">{[['WASD', 'steer / move'], ['Mouse', 'camera / aim'], ['Space', 'jump'], ['Q', 'grab / grind'], ['Shift', 'flow boost'], ['E', 'mount / enter'], ['Click', 'fire / carve'], ['R · 1–3', 'reload / weapon'], ['Esc', 'pause'], ['F3', 'telemetry']].map(([key, action]) => <div key={key}><kbd>{key}</kbd><span>{action}</span></div>)}</div>;
}

function RuntimeChunkFallback() {
  return (
    <main className="shell">
      <section className="runtime-loading" role="status">
        <p className="eyebrow">Preparing the island</p>
        <h1>Following the wind…</h1>
        <p>Loading the game runtime while your room choice stays intact.</p>
      </section>
    </main>
  );
}
