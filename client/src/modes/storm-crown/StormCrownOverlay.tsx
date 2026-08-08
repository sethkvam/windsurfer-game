import type { CSSProperties } from 'react';
import type { MatchState } from '../../../../shared/src';
import { stormHazardsAt } from '../../../../server/src/modes/activities/rules';

export interface StormCrownOverlayProps {
  match: MatchState;
  serverTime: number;
  playerNames?: Readonly<Record<string, string>>;
  onRematch?: () => void;
  onExit?: () => void;
}

export function StormCrownOverlay({ match, serverTime, playerNames = {}, onRematch, onExit }: StormCrownOverlayProps) {
  if (match.mode !== 'storm-crown') return null;
  const startedAt = match.startedAt ?? serverTime;
  const countdown = Math.max(0, startedAt - serverTime);
  const remaining = Math.max(0, (match.endsAt ?? serverTime) - serverTime);
  const warning = stormHazardsAt(startedAt, serverTime).find((hazard) => hazard.phase === 'warning' || hazard.phase === 'impact');
  const scores = Object.entries(match.scores).sort((left, right) => right[1] - left[1] || left[0].localeCompare(right[0]));
  return (
    <aside aria-live="polite" style={panelStyle}>
      <p style={eyebrowStyle}>Storm Crown · hold the wandering eye</p>
      {match.phase === 'countdown' && <><strong style={heroStyle}>{Math.max(1, Math.ceil(countdown / 1_000))}</strong><p>The Crown moves. Stay inside its gold ring.</p></>}
      {(match.phase === 'lobby' || match.phase === 'idle') && <><h2 style={headingStyle}>Rule the rough water</h2><p>Occupy the moving Crown to score. Coral warnings signal a gust; violet rings signal a rising wave.</p></>}
      {match.phase === 'active' && (
        <>
          <strong style={heroStyle}>{Math.ceil(remaining / 1_000)}s</strong>
          {warning && <p role="alert" style={{ color: warning.kind === 'gust' ? '#ff8178' : '#b49aef', fontWeight: 700 }}>{warning.kind === 'gust' ? 'GUST BREAKING — CARVE!' : 'WAVE RISING — JUMP!'}</p>}
          <ol style={listStyle}>{scores.map(([id, score]) => <li key={id}><span>{playerNames[id] ?? id}</span><b>{score.toFixed(1)}</b></li>)}</ol>
        </>
      )}
      {match.phase === 'results' && (
        <>
          <h2 style={headingStyle}>{match.winnerId ? `${playerNames[match.winnerId] ?? match.winnerId} wears the Crown` : 'The storm keeps its Crown'}</h2>
          <ol style={listStyle}>{scores.map(([id, score], index) => <li key={id}><span>{index + 1}. {playerNames[id] ?? id}</span><b>{score.toFixed(1)}</b></li>)}</ol>
          <div style={actionsStyle}>{onRematch && <button onClick={onRematch}>Rematch</button>}{onExit && <button onClick={onExit}>Return to island</button>}</div>
        </>
      )}
    </aside>
  );
}

const panelStyle: CSSProperties = { position: 'fixed', top: 20, left: '50%', transform: 'translateX(-50%)', zIndex: 20, width: 'min(430px, calc(100vw - 32px))', padding: '18px 22px', border: '1px solid rgba(145,116,207,.55)', borderRadius: 8, color: '#f3ead0', background: 'linear-gradient(135deg,rgba(13,27,39,.94),rgba(50,27,68,.92))', boxShadow: '0 18px 60px rgba(0,0,0,.4)', textAlign: 'center', pointerEvents: 'auto' };
const eyebrowStyle: CSSProperties = { margin: 0, color: '#d6b966', fontSize: 12, letterSpacing: '0.16em', textTransform: 'uppercase' };
const heroStyle: CSSProperties = { display: 'block', margin: '8px 0', fontSize: 38, fontVariantNumeric: 'tabular-nums' };
const headingStyle: CSSProperties = { margin: '8px 0', fontSize: 24 };
const listStyle: CSSProperties = { listStyle: 'none', margin: '12px 0', padding: 0, display: 'grid', gap: 5, textAlign: 'left' };
const actionsStyle: CSSProperties = { display: 'flex', justifyContent: 'center', gap: 8, marginTop: 14 };
