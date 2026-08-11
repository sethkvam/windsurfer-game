import type { ConnectionStatus } from '../../core/gameState';
import type { MatchState, PlayerState, WindState } from '../../../../shared/src';
import './hud.css';

export interface GameHudProps {
  player: PlayerState | null;
  wind: WindState;
  match?: MatchState;
  connection?: ConnectionStatus;
  roomId?: string;
  ping?: number;
  fps?: number;
  objective?: string;
  debugVisible?: boolean;
  reducedMotion?: boolean;
  hitMarker?: boolean;
}

const MODE_TITLES: Record<MatchState['mode'], string> = {
  'open-world': 'Free roam',
  'gale-run': 'Gale Run',
  'storm-crown': 'Storm Crown',
  warboard: 'Warboard',
};

export function GameHud({
  player,
  wind,
  match,
  connection = 'offline',
  roomId = 'windfall',
  ping = 0,
  fps = 0,
  objective,
  debugVisible = false,
  reducedMotion = false,
  hitMarker = false,
}: GameHudProps) {
  if (!player) {
    return (
      <div className="wf-hud wf-hud--waiting" aria-live="polite">
        <div className="wf-hud__connection-card">
          <span className={`wf-hud__status-dot wf-hud__status-dot--${connection}`} />
          {connection === 'connecting' ? 'Following the wind to the room…' : 'Waiting for a rider…'}
        </div>
      </div>
    );
  }

  const weapon = player.inventory.weapons[player.inventory.selected];
  const healthPercent = percentage(player.health.current, player.health.max);
  const flowPercent = Math.max(0, Math.min(100, player.combo.flow));
  const windAngle = Math.atan2(wind.direction.x, wind.direction.z) * (180 / Math.PI);
  const objectiveText = objective ?? matchObjective(match);
  const isMounted = player.movementMode === 'mounted';

  return (
    <div className={`wf-hud${reducedMotion ? ' wf-hud--reduced-motion' : ''}`}>
      <header className="wf-hud__topbar">
        <section className="wf-hud__objective" aria-live="polite">
          <span className="wf-hud__kicker">{match ? MODE_TITLES[match.mode] : 'Free roam'}</span>
          <strong>{objectiveText}</strong>
        </section>
        <section className="wf-hud__wind" aria-label={`Wind ${wind.zone}, strength ${wind.strength.toFixed(1)}`}>
          <div className="wf-hud__wind-arrow" style={{ transform: `rotate(${windAngle}deg)` }} aria-hidden="true">↑</div>
          <div>
            <span className="wf-hud__kicker">Wind · {wind.zone}</span>
            <strong>{wind.strength < 0.8 ? 'Tender' : wind.strength < 1.25 ? 'Fresh' : 'Wild'}</strong>
          </div>
        </section>
      </header>

      <div className="wf-hud__reticle" aria-hidden="true">
        <i /><i /><i /><i />
        {hitMarker && <b className="wf-hud__hit-marker">×</b>}
      </div>

      {player.combo.active && (
        <section className="wf-hud__combo" aria-live="polite">
          <span>FLOW SCRIPT</span>
          <strong>{Math.round(player.combo.score).toLocaleString()}</strong>
          <em>×{player.combo.multiplier.toFixed(1)}</em>
        </section>
      )}

      <section className="wf-hud__speed" aria-label={`Speed ${Math.round(player.board.speed)}`}>
        <span className="wf-hud__kicker">{isMounted ? 'Board speed' : 'On foot'}</span>
        <div><strong>{Math.round(player.board.speed)}</strong><small> kn</small></div>
        <div className="wf-hud__speed-strokes" aria-hidden="true">
          {Array.from({ length: 7 }, (_, index) => <i key={index} className={player.board.speed >= index * 8 ? 'is-lit' : ''} />)}
        </div>
      </section>

      <section className="wf-hud__score" aria-label={`Score ${player.score}`}>
        <span className="wf-hud__kicker">Ink gathered</span>
        <strong>{player.score.toLocaleString()}</strong>
      </section>

      <footer className="wf-hud__bottom">
        <section className="wf-hud__vitals">
          <Meter label="Vigor" value={healthPercent} tone={healthPercent <= 25 ? 'danger' : 'health'} display={`${Math.ceil(player.health.current)}`} />
          <div className="wf-hud__weapon">
            <span className="wf-hud__kicker">{weaponLabel(weapon.id)}</span>
            <strong>{weapon.ammo}</strong><span> / {weapon.reserve}</span>
            {weapon.reloadEndsAt !== null && <em>Re-threading…</em>}
          </div>
        </section>

        <section className="wf-hud__flow">
          <Meter label="Flow" value={flowPercent} tone="flow" display={`${Math.round(flowPercent)}%`} />
          <span className="wf-hud__flow-prompt">{flowPercent >= 35 ? 'SHIFT · Spend the gust' : 'Link tricks to summon a gust'}</span>
        </section>

        <section className="wf-hud__state">
          <span className="wf-hud__kicker">Rider state</span>
          <strong>{stateLabel(player)}</strong>
          <small>{player.board.grinding ? `Rail · ${player.board.grindRailId ?? 'unknown'}` : player.health.eliminated ? 'Returning soon' : 'E · mount / dismount'}</small>
        </section>
      </footer>

      {debugVisible && (
        <aside className="wf-hud__debug" aria-label="Debug information">
          <header>Windfall telemetry</header>
          <dl>
            <dt>FPS</dt><dd>{fps || '—'}</dd>
            <dt>Ping</dt><dd>{Math.round(ping)} ms</dd>
            <dt>Network</dt><dd>{connection}</dd>
            <dt>Room</dt><dd>{roomId}</dd>
            <dt>State</dt><dd>{player.movementMode}</dd>
            <dt>Wind</dt><dd>{wind.strength.toFixed(2)} · {wind.zone}</dd>
            <dt>Position</dt><dd>{formatPosition(player)}</dd>
            <dt>Velocity</dt><dd>{formatVelocity(player)}</dd>
            <dt>Input ack</dt><dd>#{player.lastProcessedInput}</dd>
          </dl>
        </aside>
      )}
    </div>
  );
}

function Meter({ label, value, tone, display }: { label: string; value: number; tone: 'health' | 'danger' | 'flow'; display: string }) {
  const safeValue = Math.max(0, Math.min(100, value));
  return (
    <div className={`wf-meter wf-meter--${tone}`}>
      <div className="wf-meter__label"><span>{label}</span><strong>{display}</strong></div>
      <div
        className="wf-meter__track"
        role="progressbar"
        aria-label={label}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={Math.round(safeValue)}
      >
        <i style={{ width: `${safeValue}%` }} />
      </div>
    </div>
  );
}

function percentage(value: number, max: number): number {
  return max <= 0 ? 0 : Math.max(0, Math.min(100, (value / max) * 100));
}

function weaponLabel(id: PlayerState['inventory']['selected']): string {
  if (id === 'zephyr-rifle') return 'Zephyr Needle';
  if (id === 'coral-scatter') return 'Coral Fan';
  return 'Gust Bell';
}

function stateLabel(player: PlayerState): string {
  if (player.health.eliminated) return 'Scattered';
  if (player.movementMode === 'wiped-out') return 'Wipeout';
  if (player.movementMode === 'dueling') return 'Ink duel';
  if (player.board.grinding) return 'Grinding';
  if (!player.board.grounded) return 'Airborne';
  return player.movementMode === 'mounted' ? 'Windsurfing' : 'Exploring';
}

function matchObjective(match?: MatchState): string {
  if (!match || match.mode === 'open-world') return 'Read the wind · find a route';
  if (match.phase === 'countdown') return 'Ready your sail';
  if (match.phase === 'results') return match.winnerId ? 'A winner is written' : 'The wind calls it even';
  if (match.mode === 'gale-run') return 'Thread every buoy in order';
  if (match.mode === 'storm-crown') return 'Hold the wandering eye';
  return 'Take the opposing Crown';
}

function formatPosition(player: PlayerState): string {
  const { x, y, z } = player.transform.position;
  return `${x.toFixed(1)}, ${y.toFixed(1)}, ${z.toFixed(1)}`;
}

function formatVelocity(player: PlayerState): string {
  const { x, y, z } = player.transform.velocity;
  return `${x.toFixed(1)}, ${y.toFixed(1)}, ${z.toFixed(1)}`;
}

