import type { ConnectionStatus } from '../../core/gameState';
import type { MatchState, MinigameKind, PlayerState } from '../../../../shared/src/index';
import { botDisplayName } from '../../bots';
import './support.css';

export interface ConnectionOverlayProps {
  status: ConnectionStatus;
  error?: string | null;
  loading?: boolean;
  onRetry?: () => void;
  onLeave?: () => void;
}

export function ConnectionOverlay({ status, error, loading = false, onRetry, onLeave }: ConnectionOverlayProps) {
  if (status === 'connected' && !loading) return null;
  if (status === 'offline') return null;
  const pending = status === 'connecting' || loading;
  return (
    <section
      className="wf-support wf-support--connection"
      role={pending ? 'status' : 'alertdialog'}
      aria-live="assertive"
      aria-modal={pending ? undefined : true}
      aria-labelledby="wf-connection-title"
    >
      <div className="wf-support__panel">
        <WindSpinner still={!pending} />
        <p className="wf-support__eyebrow">{pending ? 'Seeking the room' : status === 'error' ? 'The line snapped' : 'The wind went quiet'}</p>
        <h2 id="wf-connection-title">{pending ? 'Following a distant gust…' : 'Connection lost'}</h2>
        <p>{pending ? 'The local server is gathering the island and its riders.' : error || 'The room closed before the voyage finished.'}</p>
        {!pending && (
          <div className="wf-support__actions">
            {onRetry && <button className="wf-support__primary" onClick={onRetry}>Try the current room</button>}
            {onLeave && <button onClick={onLeave}>Return to title</button>}
          </div>
        )}
      </div>
    </section>
  );
}

export interface ModeInstructionsProps {
  mode: Exclude<MinigameKind, 'open-world'>;
  onContinue?: () => void;
  compact?: boolean;
}

const MODE_COPY: Record<ModeInstructionsProps['mode'], { eyebrow: string; title: string; summary: string; rules: readonly string[] }> = {
  'gale-run': {
    eyebrow: 'Timed wind script',
    title: 'Gale Run',
    summary: 'Carve through every buoy in order. A missed gate adds time; a clean line preserves speed.',
    rules: ['Cross the luminous side of each buoy', 'Missing a gate adds a five-second penalty', 'Fastest corrected time wins'],
  },
  'storm-crown': {
    eyebrow: 'Moving-water contest',
    title: 'Storm Crown',
    summary: 'Hold the wandering eye while warning rings announce waves and violent gusts.',
    rules: ['Only riders inside the eye earn points', 'Incoming hazards ink the water first', 'Highest score when the storm clears wins'],
  },
  warboard: {
    eyebrow: 'Tactical ink court',
    title: 'Warboard',
    summary: 'Move one piece per turn. Challenging an occupied square opens a short real-time duel.',
    rules: ['Crown: one square any direction', 'Rider: up to two straight · Gust: one diagonal · Reef: one straight', 'The duel winner owns the square; take the Crown to win'],
  },
};

export function ModeInstructions({ mode, onContinue, compact = false }: ModeInstructionsProps) {
  const copy = MODE_COPY[mode];
  return (
    <section
      className={`wf-support wf-support--instructions${compact ? ' wf-support--compact' : ''}`}
      aria-labelledby={`instructions-${mode}`}
      aria-modal={compact ? undefined : true}
      role="dialog"
    >
      <div className="wf-support__panel">
        <p className="wf-support__eyebrow">{copy.eyebrow}</p>
        <h2 id={`instructions-${mode}`}>{copy.title}</h2>
        <p>{copy.summary}</p>
        <ol>{copy.rules.map((rule) => <li key={rule}>{rule}</li>)}</ol>
        {onContinue && <button className="wf-support__primary" onClick={onContinue}>Write this match</button>}
      </div>
    </section>
  );
}

export interface ResultsPanelProps {
  match: MatchState;
  players: Record<string, PlayerState>;
  localPlayerId?: string | null;
  onRematch?: () => void;
  onReturn?: () => void;
}

export function ResultsPanel({ match, players, localPlayerId, onRematch, onReturn }: ResultsPanelProps) {
  if (match.phase !== 'results') return null;
  const rows = Object.entries(match.scores)
    .map(([id, score]) => ({ id, score, player: players[id] }))
    .sort((a, b) => b.score - a.score || a.id.localeCompare(b.id));
  const winner = match.winnerId ? players[match.winnerId] : undefined;
  return (
    <section className="wf-support wf-support--results" aria-labelledby="wf-results-title" aria-modal="true" role="dialog">
      <div className="wf-support__panel">
        <p className="wf-support__eyebrow">The weather remembers</p>
        <h2 id="wf-results-title">{winner ? `${botDisplayName(winner.identity)} prevails` : 'The line ends evenly'}</h2>
        <div className="wf-support__scoreboard">
          {rows.map((row, index) => (
            <div key={row.id} className={`${row.id === match.winnerId ? 'is-winner' : ''}${row.id === localPlayerId ? ' is-local' : ''}`}>
              <span>{index + 1}</span>
              <strong>{row.player ? botDisplayName(row.player.identity) : 'Departed rider'}</strong>
              <b>{Math.round(row.score).toLocaleString()}</b>
            </div>
          ))}
        </div>
        <div className="wf-support__actions">
          {onRematch && <button className="wf-support__primary" onClick={onRematch}>Call a rematch</button>}
          {onReturn && <button onClick={onReturn}>Return to the island</button>}
        </div>
      </div>
    </section>
  );
}

export interface ContextPromptProps {
  input: string;
  label: string;
  detail?: string;
  urgent?: boolean;
}

export function ContextPrompt({ input, label, detail, urgent = false }: ContextPromptProps) {
  return (
    <div className={`wf-context-prompt${urgent ? ' wf-context-prompt--urgent' : ''}`} role="status">
      <kbd>{input}</kbd>
      <span><strong>{label}</strong>{detail && <small>{detail}</small>}</span>
    </div>
  );
}

export interface AccessibilityNoticeProps {
  reducedMotion: boolean;
  cameraShake: boolean;
  audioSupported?: boolean;
}

export function AccessibilityNotice({ reducedMotion, cameraShake, audioSupported = true }: AccessibilityNoticeProps) {
  const notices = [
    reducedMotion ? 'Reduced motion active' : null,
    !cameraShake ? 'Camera shake disabled' : null,
    !audioSupported ? 'Web Audio unavailable · playing silently' : null,
  ].filter((notice): notice is string => notice !== null);
  if (notices.length === 0) return null;
  return <aside className="wf-accessibility-notice" aria-label="Active accessibility settings">{notices.join(' · ')}</aside>;
}

function WindSpinner({ still }: { still: boolean }) {
  return <span className={`wf-wind-spinner${still ? ' is-still' : ''}`} aria-hidden="true"><i /><i /><i /></span>;
}
