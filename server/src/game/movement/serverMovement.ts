import {
  MOVEMENT_FIXED_STEP,
  clamp,
  createDeterministicMovementState,
  stepFixedMovement,
  yawFromQuaternion,
  type DeterministicMovementState,
  type InputSnapshot,
  type MovementEnvironmentLookup,
  type PlayerState,
  type ServerEvent,
} from '../../../../shared/src/index';

interface PlayerMovementSession {
  state: DeterministicMovementState;
  accumulator: number;
  lastTrickAtMs: number;
}

const cloneTransform = (transform: PlayerState['transform']): PlayerState['transform'] => ({
  position: { ...transform.position },
  rotation: { ...transform.rotation },
  velocity: { ...transform.velocity },
  angularVelocity: { ...transform.angularVelocity },
});

function createSession(player: PlayerState): PlayerMovementSession {
  const heading = yawFromQuaternion(player.transform.rotation);
  const state = createDeterministicMovementState(player.identity.id, player.transform.position, heading);
  state.transform = cloneTransform(player.transform);
  state.movementMode = player.movementMode;
  state.board = { ...player.board };
  state.combo = { ...player.combo, lastTrickAt: 0 };
  return { state, accumulator: 0, lastTrickAtMs: player.combo.lastTrickAt };
}

function synchronizeExternalAuthority(session: PlayerMovementSession, player: PlayerState): void {
  const hiddenComboTime = session.state.combo.lastTrickAt;
  const externallyChangedMode = session.state.movementMode !== player.movementMode;
  session.state.transform = cloneTransform(player.transform);
  session.state.board = { ...player.board };
  session.state.movementMode = player.movementMode;
  session.state.combo = { ...player.combo, lastTrickAt: hiddenComboTime };
  if (externallyChangedMode) {
    session.state.heading = yawFromQuaternion(player.transform.rotation);
    session.state.recoverTo = player.movementMode === 'on-foot' ? 'on-foot' : 'mounted';
  }
}

function projectAuthority(session: PlayerMovementSession, player: PlayerState): void {
  player.transform = cloneTransform(session.state.transform);
  player.movementMode = session.state.movementMode;
  player.board = { ...session.state.board };
  player.combo = { ...session.state.combo, lastTrickAt: session.lastTrickAtMs };
}

/** Node adapter that owns fixed-step accumulation and projects the pure state into PlayerState. */
export class ServerMovementSystem {
  private readonly sessions = new Map<string, PlayerMovementSession>();

  stepPlayer(
    player: PlayerState,
    input: InputSnapshot,
    environment: MovementEnvironmentLookup,
    elapsedSeconds: number,
    nowMs: number,
  ): ServerEvent[] {
    let session = this.sessions.get(player.identity.id);
    if (!session) {
      session = createSession(player);
      this.sessions.set(player.identity.id, session);
    }
    synchronizeExternalAuthority(session, player);
    session.accumulator = Math.min(session.accumulator + clamp(elapsedSeconds, 0, 0.1), 0.1);
    const events: ServerEvent[] = [];
    while (session.accumulator + Number.EPSILON >= MOVEMENT_FIXED_STEP) {
      const beforeTotal = session.state.totalTrickScore;
      const result = stepFixedMovement({
        state: session.state,
        input: { ...input, dt: MOVEMENT_FIXED_STEP },
        environment: environment.sample(session.state.transform.position),
        dt: MOVEMENT_FIXED_STEP,
      });
      session.state = result.state;
      session.accumulator -= MOVEMENT_FIXED_STEP;
      const scoreDelta = session.state.totalTrickScore - beforeTotal;
      if (scoreDelta > 0) player.score += scoreDelta;
      if (result.trickEvents.length > 0) session.lastTrickAtMs = nowMs;
      for (const event of result.trickEvents) {
        events.push({
          type: 'trick',
          event: { ...event, value: Math.max(1, event.value), serverTime: nowMs },
        });
      }
    }
    projectAuthority(session, player);
    return events;
  }

  resetPlayer(playerId: string): void {
    this.sessions.delete(playerId);
  }
}
