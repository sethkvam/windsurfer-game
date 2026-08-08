import { Canvas, useFrame, useThree } from '@react-three/fiber';
import { Physics } from '@react-three/rapier';
import { Suspense, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { MinigameKind, PlayerState, ServerEvent, Vec3, WarboardMove, WeaponId, WindState } from '../../shared/src';
import { cueForServerEvent, windfallAudio } from './audio';
import { CombatController, ProjectileVisuals, WindfallNetworkClient, defaultServerUrl } from './combat';
import { selectLocalPlayer, useGameStore } from './core/gameState';
import {
  createArcadeMovementState,
  useKeyboardMouseInput,
  useSpeedResponsiveCamera,
  useWindsurfController,
  type ArcadeMovementState,
  type MovementEnvironment,
} from './movement';
import { PlayerAvatar, RemotePlayerAvatar } from './rendering';
import { GameHud } from './ui/hud';
import { AccessibilityNotice, ConnectionOverlay, ContextPrompt } from './ui/support';
import { World, WorldPhysics, WORLD_METADATA, nearestEntrance, windZoneAt } from './world';
import { GaleRunOverlay, GaleRunScene } from './modes/gale-run';
import { StormCrownOverlay, StormCrownScene } from './modes/storm-crown';
import { WarboardOverlay, WarboardScene, inferWarboardTeam } from './modes/warboard';

const COLOR_OPTIONS = ['coral', 'ocean', 'violet', 'gold', 'ink', 'ivory'] as const;

export function App() {
  const screen = useGameStore((state) => state.screen);
  const connection = useGameStore((state) => state.connection);
  const networkError = useGameStore((state) => state.networkError);
  const snapshot = useGameStore((state) => state.snapshot);
  const player = useGameStore(selectLocalPlayer);
  const localPlayerId = useGameStore((state) => state.localPlayerId);
  const roomId = useGameStore((state) => state.roomId);
  const ping = useGameStore((state) => state.ping);
  const settings = useGameStore((state) => state.settings);
  const debugVisible = useGameStore((state) => state.debugVisible);
  const [fps, setFps] = useState(0);
  const [hitMarker, setHitMarker] = useState(false);
  const [tutorialStep, setTutorialStep] = useState(0);
  const network = useRef<WindfallNetworkClient | null>(null);

  useEffect(() => {
    const client = new WindfallNetworkClient(defaultServerUrl(), {
      onStatus: (status, detail) => useGameStore.getState().setConnection(status, detail),
      onWelcome: (id, nextSnapshot) => useGameStore.getState().receiveWelcome(id, nextSnapshot),
      onSnapshot: (nextSnapshot) => useGameStore.getState().receiveSnapshot(nextSnapshot),
      onPing: (roundTrip) => useGameStore.getState().setPing(roundTrip),
      onError: (code, message) => {
        if (code === 'socket-error' || code === 'invalid-server-message') useGameStore.getState().setConnection('error', message);
        else useGameStore.setState({ networkError: message });
      },
      onEvent: (event) => {
        const id = useGameStore.getState().localPlayerId;
        const cue = cueForServerEvent(event, id);
        if (cue) windfallAudio.play(cue);
        handleServerEvent(event, id, setHitMarker);
      },
    });
    network.current = client;
    return () => client.disconnect();
  }, []);

  useEffect(() => {
    windfallAudio.setMasterVolume(settings.masterVolume);
    windfallAudio.setReducedMotion(settings.reducedMotion);
  }, [settings.masterVolume, settings.reducedMotion]);

  useEffect(() => {
    windfallAudio.updateAmbience(player?.board.speed ?? 0, snapshot?.wind.strength ?? 0.7);
  }, [player?.board.speed, snapshot?.wind.strength]);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.code === 'F3') {
        event.preventDefault();
        useGameStore.getState().toggleDebug();
      }
      if (event.code === 'Escape' && useGameStore.getState().screen !== 'title') {
        document.exitPointerLock?.();
        useGameStore.getState().setScreen(useGameStore.getState().screen === 'pause' ? 'playing' : 'pause');
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  const connect = useCallback((solo = false) => {
    const state = useGameStore.getState();
    setTutorialStep(0);
    state.setConnection('connecting');
    void windfallAudio.unlock().then((ready) => { if (ready) windfallAudio.startAmbience(); });
    network.current?.connect({ name: state.playerName, color: state.color, roomId: solo ? `${state.roomId}-solo` : state.roomId });
  }, []);

  const leave = useCallback(() => {
    network.current?.disconnect();
    windfallAudio.stopAmbience();
    useGameStore.setState({ screen: 'title', snapshot: null, predictedPlayer: null, localPlayerId: null, connection: 'offline', networkError: null });
  }, []);
  const sendWarboardMove = useCallback((move: WarboardMove) => network.current?.sendWarboardMove(move), []);
  const sendWarboardDuelInput = useCallback((moveX: number, moveY: number, fire: boolean, aimYaw: number) => network.current?.sendWarboardDuelInput(moveX, moveY, fire, aimYaw), []);
  const rematchWarboard = useCallback(() => network.current?.rematch(), []);
  const exitWarboard = useCallback(() => network.current?.joinMode('open-world'), []);

  const objective = tutorialObjective(tutorialStep, snapshot?.match.mode ?? 'open-world');
  const entrance = player ? nearestEntrance(player.transform.position) : null;
  const playerNames = snapshot ? Object.fromEntries(Object.entries(snapshot.players).map(([id, rider]) => [id, rider.identity.name])) : {};

  return (
    <main className="shell">
      {screen === 'title' ? (
        <TitleScreen connection={connection} error={networkError} onConnect={connect} />
      ) : (
        <>
          <Canvas
            className="game-canvas"
            camera={{ fov: 58, near: 0.1, far: 1_300, position: [0, 8, 12] }}
            dpr={settings.graphics === 'high' ? [1, 1.65] : settings.graphics === 'medium' ? [1, 1.3] : 1}
            gl={{ antialias: settings.graphics !== 'low', powerPreference: 'high-performance' }}
            shadows={settings.graphics !== 'low'}
          >
            <Suspense fallback={null}>
              {snapshot && localPlayerId && (
                <GameScene
                  localPlayerId={localPlayerId}
                  network={network.current}
                  paused={screen === 'pause'}
                  onTutorialProgress={() => setTutorialStep((step) => Math.min(4, step + 1))}
                />
              )}
            </Suspense>
            <FpsSampler onSample={setFps} />
          </Canvas>
          <GameHud
            connection={connection}
            debugVisible={debugVisible}
            fps={fps}
            hitMarker={hitMarker}
            match={snapshot?.match}
            objective={objective}
            ping={ping}
            player={player}
            reducedMotion={settings.reducedMotion}
            roomId={roomId}
            wind={snapshot?.wind ?? { direction: { x: 0.72, y: 0, z: 0.69 }, strength: 0.72, zone: 'sanctuary-breeze', nextShiftAt: 0 }}
          />
          {snapshot?.match.mode === 'gale-run' && localPlayerId && (
            <GaleRunOverlay
              localPlayerId={localPlayerId}
              match={snapshot.match}
              onExit={() => network.current?.joinMode('open-world')}
              onRematch={() => network.current?.rematch()}
              playerNames={playerNames}
              serverTime={snapshot.serverTime}
            />
          )}
          {snapshot?.match.mode === 'storm-crown' && (
            <StormCrownOverlay
              match={snapshot.match}
              onExit={() => network.current?.joinMode('open-world')}
              onRematch={() => network.current?.rematch()}
              playerNames={playerNames}
              serverTime={snapshot.serverTime}
            />
          )}
          {snapshot?.match.mode === 'warboard' && snapshot.warboard && localPlayerId && (
            <WarboardOverlay
              localTeam={inferWarboardTeam(Object.values(snapshot.players), localPlayerId)}
              onDuelInput={sendWarboardDuelInput}
              onExit={exitWarboard}
              onMove={sendWarboardMove}
              onRematch={rematchWarboard}
              reducedMotion={settings.reducedMotion}
              serverTime={snapshot.serverTime}
              state={snapshot.warboard}
            />
          )}
          {tutorialStep < 4 && screen === 'playing' && snapshot?.match.mode === 'open-world' && <TutorialCard step={tutorialStep} onSkip={() => setTutorialStep(4)} />}
          {entrance && snapshot?.match.mode === 'open-world' && <ContextPrompt input="E" label={`Enter ${entrance.name}`} detail={entrance.prompt} />}
          <AccessibilityNotice audioSupported={windfallAudio.state !== 'unsupported'} cameraShake={settings.cameraShake} reducedMotion={settings.reducedMotion} />
          <ConnectionOverlay error={networkError} onLeave={leave} onRetry={() => connect(false)} status={connection} />
          {screen === 'pause' && <PauseMenu onLeave={leave} onMode={(mode) => { network.current?.joinMode(mode); useGameStore.getState().setScreen('playing'); }} />}
        </>
      )}
    </main>
  );
}

function GameScene({ localPlayerId, network, paused, onTutorialProgress }: { localPlayerId: string; network: WindfallNetworkClient | null; paused: boolean; onTutorialProgress: () => void }) {
  const snapshot = useGameStore((state) => state.snapshot);
  const settings = useGameStore((state) => state.settings);
  const localServerPlayer = snapshot?.players[localPlayerId];
  const focus = useGameStore((state) => state.predictedPlayer?.transform.position ?? localServerPlayer?.transform.position);
  if (!snapshot || !localServerPlayer || !network) return null;
  if (snapshot.match.mode === 'warboard' && snapshot.warboard) {
    return <><WarboardCamera /><WarboardScene state={snapshot.warboard} /></>;
  }
  return (
    <>
      <World
        graphicsQuality={settings.graphics}
        onEnterMode={(mode) => network.joinMode(mode)}
        pickups={snapshot.pickups}
        playerFocus={focus ? [focus.x, focus.y, focus.z] : [0, 0, 0]}
        reducedMotion={settings.reducedMotion}
        stormAmount={snapshot.match.mode === 'storm-crown' ? 0.8 : undefined}
        wind={snapshot.wind}
      />
      <Physics gravity={[0, -9.81, 0]} paused={paused} timeStep="vary">
        <WorldPhysics graphicsQuality={settings.graphics} reducedMotion={settings.reducedMotion} wind={snapshot.wind} />
      </Physics>
      <LocalRider key={localPlayerId} network={network} paused={paused} player={localServerPlayer} wind={snapshot.wind} onTutorialProgress={onTutorialProgress} />
      {Object.values(snapshot.players).filter((remote) => remote.identity.id !== localPlayerId).map((remote) => (
        <RemotePlayerAvatar key={remote.identity.id} graphicsQuality={settings.graphics} player={remote} reducedMotion={settings.reducedMotion} />
      ))}
      <ProjectileVisuals projectiles={snapshot.projectiles} />
      {snapshot.match.mode === 'gale-run' && <GaleRunScene localPlayerId={localPlayerId} match={snapshot.match} reducedMotion={settings.reducedMotion} />}
      {snapshot.match.mode === 'storm-crown' && <StormCrownScene match={snapshot.match} reducedMotion={settings.reducedMotion} serverTime={snapshot.serverTime} />}
    </>
  );
}

function WarboardCamera() {
  const camera = useThree((state) => state.camera);
  useEffect(() => {
    camera.position.set(8.8, 12.5, 11.5);
    camera.lookAt(0, 0, 0);
  }, [camera]);
  return <><color attach="background" args={['#07151d']} /><ambientLight intensity={1.4} /><directionalLight castShadow intensity={3} position={[5, 12, 7]} color="#f1dfb7" /></>;
}

function LocalRider({ player, network, paused, wind, onTutorialProgress }: { player: PlayerState; network: WindfallNetworkClient; paused: boolean; wind: WindState; onTutorialProgress: () => void }) {
  const settings = useGameStore((state) => state.settings);
  const [renderPlayer, setRenderPlayer] = useState(player);
  const renderRef = useRef(renderPlayer);
  const serverPlayerRef = useRef(player);
  const firing = useRef(false);
  const lastFireAt = useRef(0);
  const lastEntranceAt = useRef(0);
  const lastTutorialAt = useRef(0);
  const interactedLastStep = useRef(false);
  const renderedStep = useRef(0);
  const combat = useMemo(() => new CombatController(network), [network]);
  serverPlayerRef.current = player;

  const input = useKeyboardMouseInput(!paused, {
    sensitivity: settings.mouseSensitivity,
    onFireChange: (active) => { firing.current = active; },
    onWeaponStep: (direction) => combat.cycle(serverPlayerRef.current.inventory.selected, direction),
  });

  useEffect(() => {
    setRenderPlayer((current) => ({
      ...current,
      health: player.health,
      inventory: player.inventory,
      score: player.score,
      identity: player.identity,
    }));
  }, [player.health, player.identity, player.inventory, player.score]);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (paused || event.repeat) return;
      if (event.code === 'KeyR') combat.reload();
      if (/^Digit[1-3]$/.test(event.code)) combat.selectByNumber(event.code.slice(-1));
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [combat, paused]);

  const initialState = useMemo(() => movementFromPlayer(player), []);
  const movement = useWindsurfController({
    initialState,
    input,
    enabled: !paused && !player.health.eliminated,
    getEnvironment: (state) => movementEnvironment(state, wind),
    onStep: (result) => {
      renderedStep.current += 1;
      if (renderedStep.current % 2 === 0) network.sendInput(result.input);
      const authority = serverPlayerRef.current;
      const predicted: PlayerState = {
        ...authority,
        transform: result.state.transform,
        movementMode: result.state.movementMode,
        board: result.state.board,
        combo: result.state.combo,
      };
      renderRef.current = predicted;
      if (renderedStep.current % 2 === 0) {
        setRenderPlayer(predicted);
        useGameStore.getState().setPredictedPlayer(predicted);
      }
      const entrance = nearestEntrance(result.state.transform.position);
      if (result.input.interact && !interactedLastStep.current) network.interact(null);
      interactedLastStep.current = result.input.interact;
      if (entrance && result.input.interact && performance.now() - lastEntranceAt.current > 800) {
        lastEntranceAt.current = performance.now();
        network.joinMode(entrance.mode);
      }
      if ((result.state.board.speed > 6 || result.trickEvents.length > 0) && performance.now() - lastTutorialAt.current > 2_500) {
        lastTutorialAt.current = performance.now();
        onTutorialProgress();
      }
    },
  });
  useEffect(() => {
    const predicted = movement.current;
    if (!predicted) return;
    const authoritative = player.transform.position;
    const error = Math.hypot(
      predicted.transform.position.x - authoritative.x,
      predicted.transform.position.y - authoritative.y,
      predicted.transform.position.z - authoritative.z,
    );
    if (player.health.eliminated || error > 8) {
      predicted.transform = structuredClone(player.transform);
      predicted.board = structuredClone(player.board);
      predicted.movementMode = player.movementMode;
    } else if (error > 1.5) {
      predicted.transform.position.x += (authoritative.x - predicted.transform.position.x) * 0.12;
      predicted.transform.position.y += (authoritative.y - predicted.transform.position.y) * 0.12;
      predicted.transform.position.z += (authoritative.z - predicted.transform.position.z) * 0.12;
    }
  }, [movement, player.board, player.health.eliminated, player.movementMode, player.transform]);
  useSpeedResponsiveCamera({ movement, cameraShake: settings.cameraShake, reducedMotion: settings.reducedMotion, aimYaw: input.sample(0).aimYaw });

  useFrame(() => {
    if (!firing.current || paused || performance.now() - lastFireAt.current < 130) return;
    lastFireAt.current = performance.now();
    combat.fire(serverPlayerRef.current, input.sample(0).aimYaw, input.sample(0).aimPitch);
  });

  return <PlayerAvatar graphicsQuality={settings.graphics} local player={renderPlayer} reducedMotion={settings.reducedMotion} showName={false} />;
}

function movementFromPlayer(player: PlayerState): ArcadeMovementState {
  const state = createArcadeMovementState(player.identity.id, player.transform.position);
  state.transform = structuredClone(player.transform);
  state.board = structuredClone(player.board);
  state.combo = structuredClone(player.combo);
  state.movementMode = player.movementMode;
  return state;
}

function movementEnvironment(state: ArcadeMovementState, wind: WindState): MovementEnvironment {
  return {
    wind: { direction: wind.direction, strength: wind.strength, zone: wind.zone },
    rails: WORLD_METADATA.rails.map((rail) => ({ id: rail.id, start: pointToVec3(rail.start), end: pointToVec3(rail.end), magical: rail.magical })),
    nearMiss: WORLD_METADATA.landmarks.some((landmark) => Math.hypot(state.transform.position.x - landmark.position[0], state.transform.position.z - landmark.position[2]) < Math.min(12, landmark.radius * 0.35)),
    surfaceAt: (position) => {
      const ramp = WORLD_METADATA.ramps.find((candidate) => Math.hypot(position.x - candidate.position[0], position.z - candidate.position[2]) < Math.max(candidate.scale[0], candidate.scale[2]) * 0.45);
      return { height: 0, normal: { x: 0, y: 1, z: 0 }, rideable: true, launchImpulse: ramp ? 13.5 : undefined };
    },
  };
}

function pointToVec3(point: readonly [number, number, number]): Vec3 {
  return { x: point[0], y: point[1], z: point[2] };
}

function handleServerEvent(event: ServerEvent, localPlayerId: string | null, setHitMarker: (active: boolean) => void) {
  if (event.type === 'damage' && event.event.sourceId === localPlayerId) {
    setHitMarker(true);
    window.setTimeout(() => setHitMarker(false), 130);
  }
}

function TitleScreen({ connection, error, onConnect }: { connection: string; error: string | null; onConnect: (solo?: boolean) => void }) {
  const { playerName, color, roomId, settings } = useGameStore();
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
        <p className={`connection-line connection-line--${connection}`}>{connection === 'connecting' ? 'Following the wind to the room…' : error ?? 'Local server · no account required'}</p>
      </div>
      <aside className="title-screen__landmarks">Stillwater Sanctuary <i /> Hush Arch <i /> Bellwater Fall</aside>
    </section>
  );
}

function SettingsPanel() {
  const settings = useGameStore((state) => state.settings);
  const update = useGameStore((state) => state.updateSettings);
  return (
    <div className="title-panel settings-panel">
      <label>Master volume <output>{Math.round(settings.masterVolume * 100)}%</output><input type="range" min="0" max="1" step="0.05" value={settings.masterVolume} onChange={(event) => update({ masterVolume: Number(event.target.value) })} /></label>
      <label>Mouse sensitivity <output>{Math.round(settings.mouseSensitivity * 100)}%</output><input type="range" min="0.1" max="1" step="0.05" value={settings.mouseSensitivity} onChange={(event) => update({ mouseSensitivity: Number(event.target.value) })} /></label>
      <label>Graphics <select value={settings.graphics} onChange={(event) => update({ graphics: event.target.value as typeof settings.graphics })}><option value="low">Low</option><option value="medium">Medium</option><option value="high">High</option></select></label>
      <label className="toggle"><input type="checkbox" checked={settings.cameraShake} onChange={(event) => update({ cameraShake: event.target.checked })} /> Camera shake</label>
      <label className="toggle"><input type="checkbox" checked={settings.reducedMotion} onChange={(event) => update({ reducedMotion: event.target.checked })} /> Reduced motion</label>
    </div>
  );
}

function ControlsPanel() {
  return <div className="title-panel controls-grid">{[['WASD', 'steer / move'], ['Mouse', 'camera / aim'], ['Space', 'jump'], ['Q', 'grab / grind'], ['Shift', 'flow boost'], ['E', 'mount / enter'], ['Click', 'fire / carve'], ['R · 1–3', 'reload / weapon'], ['Esc', 'pause'], ['F3', 'telemetry']].map(([key, action]) => <div key={key}><kbd>{key}</kbd><span>{action}</span></div>)}</div>;
}

function PauseMenu({ onLeave, onMode }: { onLeave: () => void; onMode: (mode: Exclude<MinigameKind, 'open-world'>) => void }) {
  return <div className="pause-overlay"><section><p className="eyebrow">The wind waits</p><h2>Paused</h2><SettingsPanel /><p className="pause-label">Activity journal · fast travel for this vertical slice</p><div className="activity-actions"><button onClick={() => onMode('gale-run')}>Gale Run</button><button onClick={() => onMode('storm-crown')}>Storm Crown</button><button onClick={() => onMode('warboard')}>Warboard</button></div><div className="pause-actions"><button className="primary-action" onClick={() => useGameStore.getState().setScreen('playing')}>Return</button><button onClick={onLeave}>Leave room</button></div></section></div>;
}

function TutorialCard({ step, onSkip }: { step: number; onSkip: () => void }) {
  const copy = [
    ['Catch the first breath', 'WASD trims the sail and steers. Follow the wind arrow; crosswind builds speed fastest.'],
    ['Write above the water', 'SPACE launches. Turn in the air, hold Q to grab, and align with your momentum to land cleanly.'],
    ['Spend the flow', 'Link tricks, rails, and close passes. When Flow reaches 35%, hold SHIFT for a burst.'],
    ['Leave the board', 'Press E to dismount, explore ruins, collect weapons, and enter the three glowing activity gates.'],
  ][step];
  return <aside className="tutorial-card"><span>{step + 1} / 4</span><h2>{copy[0]}</h2><p>{copy[1]}</p><button onClick={onSkip}>Skip tutorial</button></aside>;
}

function tutorialObjective(step: number, mode: MinigameKind): string {
  if (mode === 'gale-run') return 'Thread every buoy in order';
  if (mode === 'storm-crown') return 'Hold the wandering eye';
  if (mode === 'warboard') return 'Take the opposing Crown';
  return ['WASD · catch the crosswind', 'SPACE · jump and land aligned', 'Link tricks · SHIFT at 35% Flow', 'Explore · E at glowing gates', 'Read the wind · choose your route'][step] ?? 'Read the wind';
}

function FpsSampler({ onSample }: { onSample: (fps: number) => void }) {
  const frames = useRef(0);
  const elapsed = useRef(0);
  useFrame((_, delta) => {
    frames.current += 1;
    elapsed.current += delta;
    if (elapsed.current >= 0.5) {
      onSample(Math.round(frames.current / elapsed.current));
      frames.current = 0;
      elapsed.current = 0;
    }
  });
  return null;
}
