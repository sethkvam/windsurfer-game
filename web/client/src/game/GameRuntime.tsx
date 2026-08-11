import { Canvas, useFrame, useThree } from '@react-three/fiber';
import { Suspense, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  createOpenWorldMovementEnvironmentLookup,
  type MinigameKind,
  type MovementEnvironmentLookup,
  type PlayerState,
  type ServerEvent,
  type WarboardMove,
  type WarboardTeam,
  type WeaponId,
  type WindState,
} from '../../../shared/src';
import { cueForServerEvent, windfallAudio } from '../audio';
import { CombatController, ProjectileVisuals, WindfallNetworkClient, defaultServerUrl } from '../combat';
import { selectLocalPlayer, useGameStore } from '../core/gameState';
import {
  createArcadeMovementState,
  MovementPredictionReconciler,
  useKeyboardMouseInput,
  useSpeedResponsiveCamera,
  useWindsurfController,
  type ArcadeMovementState,
  type MovementEnvironment,
} from '../movement';
import { PlayerAvatar, RemotePlayerAvatar } from '../rendering';
import {
  LazyGaleRunOverlay,
  LazyGaleRunScene,
  LazyOpenWorldPhysicsLayer,
  LazyStormCrownOverlay,
  LazyStormCrownScene,
  LazyWarboardOverlay,
  LazyWarboardScene,
} from '../loading';
import { GameHud } from '../ui/hud';
import { SettingsPanel } from '../ui/settings/SettingsPanel';
import { AccessibilityNotice, ConnectionOverlay, ContextPrompt } from '../ui/support';
import { World } from '../world/World';
import { WORLD_METADATA, nearestEntrance } from '../world/worldData';
import type { WarboardDuelVisualInput } from '../modes/warboard/duelView';

export interface GameRuntimeProps {
  solo: boolean;
  onLeave(): void;
}

export default function GameRuntime({ solo, onLeave }: GameRuntimeProps) {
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
  const [warboardVisualInput, setWarboardVisualInput] = useState<WarboardDuelVisualInput | null>(null);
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
    const state = useGameStore.getState();
    state.setConnection('connecting');
    client.connect({
      name: state.playerName,
      color: state.color,
      roomId: solo ? `${state.roomId}-solo` : state.roomId,
    });
    return () => client.disconnect();
  }, [solo]);

  useEffect(() => {
    windfallAudio.setMasterVolume(settings.masterVolume);
    windfallAudio.setReducedMotion(settings.reducedMotion);
  }, [settings.masterVolume, settings.reducedMotion]);

  useEffect(() => {
    windfallAudio.updateAmbience(player?.board.speed ?? 0, snapshot?.wind.strength ?? 0.7);
  }, [player?.board.speed, snapshot?.wind.strength]);

  useEffect(() => {
    if (snapshot?.match.mode !== 'warboard' || !snapshot.warboard?.duel) setWarboardVisualInput(null);
  }, [snapshot?.match.mode, snapshot?.warboard?.duel?.startedAt]);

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

  const connect = useCallback(() => {
    const state = useGameStore.getState();
    setTutorialStep(0);
    state.setConnection('connecting');
    network.current?.connect({ name: state.playerName, color: state.color, roomId: solo ? `${state.roomId}-solo` : state.roomId });
  }, [solo]);

  const leave = useCallback(() => {
    network.current?.disconnect();
    windfallAudio.stopAmbience();
    useGameStore.setState({ screen: 'title', snapshot: null, predictedPlayer: null, localPlayerId: null, connection: 'offline', networkError: null });
    onLeave();
  }, [onLeave]);
  const sendWarboardMove = useCallback((move: WarboardMove) => network.current?.sendWarboardMove(move), []);
  const sendWarboardDuelInput = useCallback((moveX: number, moveY: number, fire: boolean, aimYaw: number) => network.current?.sendWarboardDuelInput(moveX, moveY, fire, aimYaw), []);
  const rematchWarboard = useCallback(() => network.current?.rematch(), []);
  const exitWarboard = useCallback(() => network.current?.joinMode('open-world'), []);

  const objective = tutorialObjective(tutorialStep, snapshot?.match.mode ?? 'open-world');
  const entrance = player ? nearestEntrance(player.transform.position) : null;
  const playerNames = snapshot ? Object.fromEntries(Object.entries(snapshot.players).map(([id, rider]) => [id, rider.identity.name])) : {};

  if (screen === 'title' || !snapshot || !localPlayerId) {
    return <RuntimeLoading error={networkError} onLeave={leave} onRetry={connect} status={connection} />;
  }

  return (
    <main className="shell">
      <Canvas
        className="game-canvas"
        camera={{ fov: 58, near: 0.1, far: 1_300, position: [0, 8, 12] }}
        dpr={settings.graphics === 'high' ? [1, 1.65] : settings.graphics === 'medium' ? [1, 1.3] : 1}
        gl={{ antialias: settings.graphics !== 'low', powerPreference: 'high-performance' }}
        shadows={settings.graphics !== 'low'}
      >
        <Suspense fallback={null}>
          <GameScene
            localPlayerId={localPlayerId}
            network={network.current}
            paused={screen === 'pause'}
            onTutorialProgress={() => setTutorialStep((step) => Math.min(4, step + 1))}
            warboardVisualInput={warboardVisualInput}
          />
        </Suspense>
        <FpsSampler onSample={setFps} />
      </Canvas>
      <GameHud
        connection={connection}
        debugVisible={debugVisible}
        fps={fps}
        hitMarker={hitMarker}
        match={snapshot.match}
        objective={objective}
        ping={ping}
        player={player}
        reducedMotion={settings.reducedMotion}
        roomId={roomId}
        wind={snapshot.wind}
      />
      {snapshot.match.mode === 'gale-run' && (
        <LazyGaleRunOverlay
          localPlayerId={localPlayerId}
          match={snapshot.match}
          onExit={() => network.current?.joinMode('open-world')}
          onRematch={() => network.current?.rematch()}
          playerNames={playerNames}
          serverTime={snapshot.serverTime}
        />
      )}
      {snapshot.match.mode === 'storm-crown' && (
        <LazyStormCrownOverlay
          match={snapshot.match}
          onExit={() => network.current?.joinMode('open-world')}
          onRematch={() => network.current?.rematch()}
          playerNames={playerNames}
          serverTime={snapshot.serverTime}
        />
      )}
      {snapshot.match.mode === 'warboard' && snapshot.warboard && (
        <LazyWarboardOverlay
          localTeam={inferWarboardTeam(Object.values(snapshot.players), localPlayerId)}
          onDuelInput={sendWarboardDuelInput}
          onExit={exitWarboard}
          onMove={sendWarboardMove}
          onRematch={rematchWarboard}
          onVisualInput={setWarboardVisualInput}
          reducedMotion={settings.reducedMotion}
          serverTime={snapshot.serverTime}
          state={snapshot.warboard}
        />
      )}
      {tutorialStep < 4 && screen === 'playing' && snapshot.match.mode === 'open-world' && <TutorialCard step={tutorialStep} onSkip={() => setTutorialStep(4)} />}
      {entrance && snapshot.match.mode === 'open-world' && <ContextPrompt input="E" label={`Enter ${entrance.name}`} detail={entrance.prompt} />}
      <AccessibilityNotice audioSupported={windfallAudio.state !== 'unsupported'} cameraShake={settings.cameraShake} reducedMotion={settings.reducedMotion} />
      <ConnectionOverlay error={networkError} onLeave={leave} onRetry={connect} status={connection} />
      {screen === 'pause' && <PauseMenu onLeave={leave} onMode={(mode) => { network.current?.joinMode(mode); useGameStore.getState().setScreen('playing'); }} />}
    </main>
  );
}

function GameScene({
  localPlayerId,
  network,
  paused,
  onTutorialProgress,
  warboardVisualInput,
}: {
  localPlayerId: string;
  network: WindfallNetworkClient | null;
  paused: boolean;
  onTutorialProgress: () => void;
  warboardVisualInput: WarboardDuelVisualInput | null;
}) {
  const snapshot = useGameStore((state) => state.snapshot);
  const settings = useGameStore((state) => state.settings);
  const localServerPlayer = snapshot?.players[localPlayerId];
  const focus = useGameStore((state) => state.predictedPlayer?.transform.position ?? localServerPlayer?.transform.position);
  if (!snapshot || !localServerPlayer || !network) return null;
  if (snapshot.match.mode === 'warboard' && snapshot.warboard) {
    return (
      <>
        <WarboardCamera />
        <LazyWarboardScene
          localPrediction={warboardVisualInput}
          localTeam={inferWarboardTeam(Object.values(snapshot.players), localPlayerId)}
          state={snapshot.warboard}
        />
      </>
    );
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
      <LazyOpenWorldPhysicsLayer graphicsQuality={settings.graphics} paused={paused} reducedMotion={settings.reducedMotion} wind={snapshot.wind} />
      <LocalRider key={localPlayerId} network={network} paused={paused} player={localServerPlayer} wind={snapshot.wind} onTutorialProgress={onTutorialProgress} />
      {Object.values(snapshot.players).filter((remote) => remote.identity.id !== localPlayerId).map((remote) => (
        <RemotePlayerAvatar key={remote.identity.id} graphicsQuality={settings.graphics} player={remote} reducedMotion={settings.reducedMotion} />
      ))}
      <ProjectileVisuals projectiles={snapshot.projectiles} />
      {snapshot.match.mode === 'gale-run' && <LazyGaleRunScene localPlayerId={localPlayerId} match={snapshot.match} reducedMotion={settings.reducedMotion} />}
      {snapshot.match.mode === 'storm-crown' && <LazyStormCrownScene match={snapshot.match} reducedMotion={settings.reducedMotion} serverTime={snapshot.serverTime} />}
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
  const serverPlayerRef = useRef(player);
  const reconciliation = useRef(new MovementPredictionReconciler());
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
  const tailwindStrengthMultiplier = player.inventory.tailwindUntil !== null && player.inventory.tailwindUntil > Date.now() ? 1.18 : 1;
  const movementLookup = useMemo(() => createOpenWorldMovementEnvironmentLookup(
    { direction: wind.direction, strength: wind.strength, zone: wind.zone },
    (position) => WORLD_METADATA.landmarks.some((landmark) => Math.hypot(
      position.x - landmark.position[0],
      position.z - landmark.position[2],
    ) < Math.min(12, landmark.radius * 0.35)),
    tailwindStrengthMultiplier,
  ), [
    player.inventory.tailwindUntil,
    tailwindStrengthMultiplier,
    wind.direction.x,
    wind.direction.y,
    wind.direction.z,
    wind.strength,
    wind.zone,
  ]);
  const movement = useWindsurfController({
    initialState,
    input,
    enabled: !paused && !player.health.eliminated,
    getEnvironment: (state) => movementEnvironment(state, movementLookup),
    onStep: (result) => {
      renderedStep.current += 1;
      reconciliation.current.record(result.input, result.state);
      if (renderedStep.current % 2 === 0) network.sendInput(result.input);
      const authority = serverPlayerRef.current;
      const predicted: PlayerState = {
        ...authority,
        transform: result.state.transform,
        movementMode: result.state.movementMode,
        board: result.state.board,
        combo: result.state.combo,
      };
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
    const reconciled = reconciliation.current.reconcile(
      predicted,
      player,
      (state) => movementEnvironment(state, movementLookup),
      { hardReset: player.health.eliminated },
    );
    Object.assign(predicted, reconciled.state);
    const nextPlayer: PlayerState = {
      ...player,
      transform: reconciled.state.transform,
      movementMode: reconciled.state.movementMode,
      board: reconciled.state.board,
      combo: reconciled.state.combo,
    };
    setRenderPlayer(nextPlayer);
    useGameStore.getState().setPredictedPlayer(nextPlayer);
  }, [movement, movementLookup, player]);
  useSpeedResponsiveCamera({ movement, cameraShake: settings.cameraShake, reducedMotion: settings.reducedMotion, aimYaw: input.peek().aimYaw });

  useFrame(() => {
    if (!firing.current || paused || performance.now() - lastFireAt.current < 130) return;
    lastFireAt.current = performance.now();
    const aim = input.peek();
    combat.fire(serverPlayerRef.current, aim.aimYaw, aim.aimPitch);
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

function movementEnvironment(state: ArcadeMovementState, lookup: MovementEnvironmentLookup): MovementEnvironment {
  const sample = lookup.sample(state.transform.position);
  return {
    wind: sample.wind,
    rails: sample.rails,
    nearMiss: sample.nearMiss,
    surfaceAt: (position) => lookup.sample(position).surface,
  };
}

function inferWarboardTeam(players: PlayerState[], localPlayerId: string): WarboardTeam | null {
  const humans = players.filter((player) => !player.identity.isBot);
  const index = humans.findIndex((player) => player.identity.id === localPlayerId);
  if (index === 0) return 'sun';
  if (index === 1) return 'storm';
  return null;
}

function handleServerEvent(event: ServerEvent, localPlayerId: string | null, setHitMarker: (active: boolean) => void) {
  if (event.type === 'damage' && event.event.sourceId === localPlayerId) {
    setHitMarker(true);
    window.setTimeout(() => setHitMarker(false), 130);
  }
}

function PauseMenu({ onLeave, onMode }: { onLeave: () => void; onMode: (mode: Exclude<MinigameKind, 'open-world'>) => void }) {
  return <div className="pause-overlay"><section><p className="eyebrow">The wind waits</p><h2>Paused</h2><SettingsPanel /><p className="pause-label">Activity journal · fast travel for this vertical slice</p><div className="activity-actions"><button onClick={() => onMode('gale-run')}>Gale Run</button><button onClick={() => onMode('storm-crown')}>Storm Crown</button><button onClick={() => onMode('warboard')}>Warboard</button></div><div className="pause-actions"><button className="primary-action" onClick={() => useGameStore.getState().setScreen('playing')}>Return</button><button onClick={onLeave}>Leave room</button></div></section></div>;
}

function RuntimeLoading({ error, onLeave, onRetry, status }: { error: string | null; onLeave(): void; onRetry(): void; status: string }) {
  return (
    <main className="shell">
      <section className="runtime-loading" role="status">
        <p className="eyebrow">Preparing the island</p>
        <h1>Following the wind…</h1>
        <p>{error ?? (status === 'connected' ? 'Joining the authoritative room.' : 'Loading the open water and room state.')}</p>
        <div className="play-actions">
          {error && <button className="primary-action" onClick={onRetry}>Retry connection</button>}
          <button onClick={onLeave}>Return to title</button>
        </div>
      </section>
    </main>
  );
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
