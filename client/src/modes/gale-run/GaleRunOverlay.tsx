import type { CSSProperties } from 'react';
import type { MatchState } from '../../../../shared/src';
import { GALE_RUN_ROUTE } from '../../../../server/src/modes/activities/rules';

export interface GaleRunOverlayProps {
  match: MatchState;
  serverTime: number;
  localPlayerId: string;
  playerNames?: Readonly<Record<string, string>>;
  onRematch?: () => void;
  onExit?: () => void;
}

export function GaleRunOverlay({ match, serverTime, localPlayerId, playerNames = {}, onRematch, onExit }: GaleRunOverlayProps) {
  const view = galeRunView(match, serverTime, localPlayerId);
  if (match.mode !== 'gale-run') return null;
  return (
    <aside aria-live="polite" style={panelStyle}>
      <p style={eyebrowStyle}>Gale Run · buoy slalom</p>
      {match.phase === 'countdown' && <><strong style={heroStyle}>{Math.max(1, Math.ceil(view.countdownMs / 1_000))}</strong><p>Synchronized start. Follow the coral gate.</p></>}
      {match.phase === 'active' && (
        <>
          <strong style={heroStyle}>{formatRaceTime(view.elapsedMs)}</strong>
          <p>Gate {Math.min(view.progress + 1, GALE_RUN_ROUTE.length)} / {GALE_RUN_ROUTE.length} · missed gates add 3 seconds.</p>
          <ol style={listStyle}>{rankActive(match).map(([id, score]) => <li key={id}><span>{playerNames[id] ?? id}</span><b>{score} gates</b></li>)}</ol>
        </>
      )}
      {(match.phase === 'lobby' || match.phase === 'idle') && (
        <><h2 style={headingStyle}>Write a clean line</h2><p>Thread every floating ink ring in order. Return through Hush Gate to finish; skipping ahead costs time.</p></>
      )}
      {match.phase === 'results' && (
        <>
          <h2 style={headingStyle}>{match.winnerId ? `${playerNames[match.winnerId] ?? match.winnerId} takes the wind` : 'A dead heat'}</h2>
          <ol style={listStyle}>{rankResults(match).map(([id, score], index) => <li key={id}><span>{index + 1}. {playerNames[id] ?? id}</span><b>{formatRaceTime(score)}</b></li>)}</ol>
          <div style={actionsStyle}>{onRematch && <button onClick={onRematch}>Ride again</button>}{onExit && <button onClick={onExit}>Return to island</button>}</div>
        </>
      )}
    </aside>
  );
}

export function galeRunView(match: MatchState, serverTime: number, localPlayerId: string) {
  const startedAt = match.startedAt ?? serverTime;
  return {
    countdownMs: Math.max(0, startedAt - serverTime),
    elapsedMs: Math.max(0, serverTime - startedAt),
    progress: match.phase === 'results' ? GALE_RUN_ROUTE.length : Math.floor(match.scores[localPlayerId] ?? 0),
  };
}

export function formatRaceTime(milliseconds: number): string {
  const safe = Math.max(0, milliseconds);
  const minutes = Math.floor(safe / 60_000);
  const seconds = (safe % 60_000) / 1_000;
  return `${minutes}:${seconds.toFixed(2).padStart(5, '0')}`;
}

const rankActive = (match: MatchState) => Object.entries(match.scores).sort((left, right) => right[1] - left[1] || left[0].localeCompare(right[0]));
const rankResults = (match: MatchState) => Object.entries(match.scores).sort((left, right) => left[1] - right[1] || left[0].localeCompare(right[0]));

const panelStyle: CSSProperties = { position: 'fixed', top: 20, left: '50%', transform: 'translateX(-50%)', zIndex: 20, width: 'min(430px, calc(100vw - 32px))', padding: '18px 22px', border: '1px solid rgba(229,217,183,.45)', borderRadius: 8, color: '#f3ead0', background: 'linear-gradient(135deg,rgba(15,25,36,.94),rgba(45,29,61,.9))', boxShadow: '0 18px 60px rgba(0,0,0,.35)', textAlign: 'center', pointerEvents: 'auto' };
const eyebrowStyle: CSSProperties = { margin: 0, color: '#d6b966', fontSize: 12, letterSpacing: '0.16em', textTransform: 'uppercase' };
const heroStyle: CSSProperties = { display: 'block', margin: '8px 0', fontSize: 38, fontVariantNumeric: 'tabular-nums' };
const headingStyle: CSSProperties = { margin: '8px 0', fontSize: 24 };
const listStyle: CSSProperties = { listStyle: 'none', margin: '12px 0', padding: 0, display: 'grid', gap: 5, textAlign: 'left' };
const actionsStyle: CSSProperties = { display: 'flex', justifyContent: 'center', gap: 8, marginTop: 14 };
