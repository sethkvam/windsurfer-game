import { useEffect, useMemo, useRef, useState, type CSSProperties } from 'react';
import type { WarboardDuelParticipantSnapshot, WarboardMove, WarboardPiece, WarboardSquare, WarboardState, WarboardTeam } from '../../../../shared/src/index';
import { livingPieceAt, PIECE_PRESENTATION, previewLegalTargets } from './clientRules';
import type { WarboardDuelVisualInput } from './duelView';
import './warboard.css';

export interface WarboardOverlayProps {
  state: WarboardState;
  localTeam: WarboardTeam | null;
  serverTime: number;
  onMove(move: WarboardMove): void;
  onDuelInput(moveX: number, moveY: number, fire: boolean, aimYaw: number): void;
  onVisualInput?(input: WarboardDuelVisualInput | null): void;
  onRematch(): void;
  onExit?(): void;
  reducedMotion?: boolean;
  notice?: string | null;
}

export function WarboardOverlay({
  state,
  localTeam,
  serverTime,
  onMove,
  onDuelInput,
  onVisualInput,
  onRematch,
  onExit,
  reducedMotion = false,
  notice,
}: WarboardOverlayProps) {
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [tutorialOpen, setTutorialOpen] = useState(true);
  const selected = state.pieces.find((piece) => piece.alive && piece.id === selectedId) ?? null;
  const targets = useMemo(() => selected ? previewLegalTargets(selected, state.pieces) : [], [selected, state.pieces]);
  const targetKeys = new Set(targets.map((square) => squareKey(square)));
  const turnRemaining = Math.max(0, state.turnEndsAt - serverTime);
  const localCanAct = localTeam !== null && localTeam === state.turn && !state.duel && !state.winner;
  const duelPieces = state.duel ? {
    attacker: state.pieces.find((piece) => piece.id === state.duel?.attackerPieceId),
    defender: state.pieces.find((piece) => piece.id === state.duel?.defenderPieceId),
  } : null;

  useEffect(() => setSelectedId(null), [state.turn, state.duel, state.winner]);
  useDuelControls(Boolean(state.duel && localTeam), onDuelInput, onVisualInput);

  const chooseSquare = (square: WarboardSquare) => {
    if (!localCanAct) return;
    const occupant = livingPieceAt(state.pieces, square);
    if (occupant?.team === localTeam) {
      setSelectedId(occupant.id);
      return;
    }
    if (selected && targetKeys.has(squareKey(square))) {
      onMove({ pieceId: selected.id, to: square });
      setSelectedId(null);
    }
  };

  return (
    <section className={`wb-shell${reducedMotion ? ' wb-reduced' : ''}`} aria-label="Warboard tactical match">
      <header className="wb-header">
        <div><span className="wb-kicker">Sanctuary table · 5×5</span><h2>Warboard</h2></div>
        <div className={`wb-turn wb-turn--${state.turn}`}>
          <span>{state.winner ? 'Match complete' : state.duel ? 'Capture duel' : state.duelSnapshot?.phase === 'resolved' ? 'Square claimed' : `${capitalize(state.turn)} tide moves`}</span>
          {!state.duel && !state.winner && <strong>{Math.ceil(turnRemaining / 1_000)}s</strong>}
        </div>
        <div className="wb-actions">
          <button type="button" onClick={() => setTutorialOpen(true)}>Rules</button>
          {onExit && <button type="button" onClick={onExit}>Leave table</button>}
        </div>
      </header>

      {!state.duel && !state.winner && state.duelSnapshot?.phase !== 'resolved' && (
        <div className="wb-board-wrap">
          <div className="wb-coordinate wb-coordinate--files" aria-hidden="true"><span>A</span><span>B</span><span>C</span><span>D</span><span>E</span></div>
          <div className="wb-board" role="grid" aria-label="Five by five Warboard">
            {Array.from({ length: 25 }, (_, index) => {
              const square = { x: index % 5, y: Math.floor(index / 5) };
              const occupant = livingPieceAt(state.pieces, square);
              const legal = targetKeys.has(squareKey(square));
              return (
                <button
                  className={`wb-square ${(square.x + square.y) % 2 === 0 ? 'wb-square--ivory' : 'wb-square--ink'}${legal ? ' is-legal' : ''}${occupant?.id === selectedId ? ' is-selected' : ''}`}
                  key={squareKey(square)}
                  type="button"
                  role="gridcell"
                  onClick={() => chooseSquare(square)}
                  aria-label={squareLabel(square, occupant, legal)}
                  disabled={!localCanAct && occupant?.id !== selectedId}
                >
                  {occupant && <PieceToken piece={occupant} />}
                  {legal && <i aria-hidden="true" />}
                </button>
              );
            })}
          </div>
          <div className="wb-coordinate wb-coordinate--ranks" aria-hidden="true"><span>1</span><span>2</span><span>3</span><span>4</span><span>5</span></div>
          <aside className="wb-selection">
            {selected ? (
              <><span>{PIECE_PRESENTATION[selected.kind].mark} {PIECE_PRESENTATION[selected.kind].name}</span><p>{PIECE_PRESENTATION[selected.kind].rule}</p><small>{PIECE_PRESENTATION[selected.kind].duel}</small></>
            ) : (
              <><span>{localTeam ? `You command the ${localTeam} tide` : 'Spectating the table'}</span><p>{localCanAct ? 'Choose one of your pieces, then a marked square.' : 'The ink will stir when your turn begins.'}</p></>
            )}
          </aside>
        </div>
      )}

      {state.duel && duelPieces?.attacker && duelPieces.defender && (
        <DuelPanel
          attacker={duelPieces.attacker}
          defender={duelPieces.defender}
          attackerHealth={state.duel.attackerHealth}
          defenderHealth={state.duel.defenderHealth}
          remaining={Math.max(0, state.duel.endsAt - serverTime)}
          localTeam={localTeam}
          participants={state.duelSnapshot?.participants}
        />
      )}

      {!state.duel && state.lastDuelResult && !state.winner && (
        <div className="wb-capture-feedback" role="status">
          <span>Square secured</span>
          <strong>{pieceName(state, state.lastDuelResult.winnerPieceId)} defeated {pieceName(state, state.lastDuelResult.loserPieceId)}</strong>
          <small>{state.lastDuelResult.square.x + 1} · {state.lastDuelResult.square.y + 1} now answers to the victor</small>
        </div>
      )}

      {state.winner && (
        <div className={`wb-results wb-results--${state.winner}`}>
          <span className="wb-results__sigil">✦</span>
          <p>The opposing Crown returns to ink</p>
          <h3>{capitalize(state.winner)} tide prevails</h3>
          <div><button type="button" onClick={onRematch}>Set the pieces again</button>{onExit && <button type="button" onClick={onExit}>Return to the island</button>}</div>
        </div>
      )}

      {notice && <p className="wb-notice" role="status">{notice}</p>}
      {tutorialOpen && <Tutorial onClose={() => setTutorialOpen(false)} />}
    </section>
  );
}

function PieceToken({ piece }: { piece: WarboardPiece }) {
  const presentation = PIECE_PRESENTATION[piece.kind];
  return <span className={`wb-piece wb-piece--${piece.team} wb-piece--${piece.kind}`} aria-hidden="true"><b>{presentation.mark}</b><small>{presentation.name}</small></span>;
}

function DuelPanel({ attacker, defender, attackerHealth, defenderHealth, remaining, localTeam, participants }: {
  attacker: WarboardPiece;
  defender: WarboardPiece;
  attackerHealth: number;
  defenderHealth: number;
  remaining: number;
  localTeam: WarboardTeam | null;
  participants?: Record<WarboardTeam, WarboardDuelParticipantSnapshot>;
}) {
  const attackerMax = maxHealth(attacker.kind);
  const defenderMax = maxHealth(defender.kind);
  const attackerSnapshot = participants?.[attacker.team];
  const defenderSnapshot = participants?.[defender.team];
  return (
    <div className="wb-duel">
      <div className="wb-duel__wind" aria-hidden="true" />
      <span className="wb-duel__timer">Duel · {(remaining / 1_000).toFixed(1)}s</span>
      <FighterCard piece={attacker} health={attackerSnapshot?.health.current ?? attackerHealth} max={attackerSnapshot?.health.max ?? attackerMax} role="Challenger" local={attacker.team === localTeam} participant={attackerSnapshot} />
      <strong className="wb-duel__versus">versus</strong>
      <FighterCard piece={defender} health={defenderSnapshot?.health.current ?? defenderHealth} max={defenderSnapshot?.health.max ?? defenderMax} role="Keeper" local={defender.team === localTeam} participant={defenderSnapshot} />
      <p className="wb-duel__controls">WASD to move · mouse to aim · left click to fire</p>
    </div>
  );
}

function FighterCard({ piece, health, max, role, local, participant }: { piece: WarboardPiece; health: number; max: number; role: string; local: boolean; participant?: WarboardDuelParticipantSnapshot }) {
  const info = PIECE_PRESENTATION[piece.kind];
  const style = { '--wb-health': `${Math.max(0, Math.min(100, (health / max) * 100))}%` } as CSSProperties;
  return (
    <article className={`wb-fighter wb-fighter--${piece.team}${local ? ' is-local' : ''}`}>
      <span>{role}{local ? ' · you' : ''}</span><b>{info.mark}</b><h3>{capitalize(piece.team)} {info.name}</h3><p>{info.duel}</p>
      <div className="wb-health" style={style}><i /><span>{health}</span></div>
      {participant && <small className="wb-weapon">{weaponName(participant.weapon.id)}{participant.weapon.firing ? ' · firing' : participant.lastHitAt !== null ? ' · hit' : ''}</small>}
    </article>
  );
}

function Tutorial({ onClose }: { onClose: () => void }) {
  return (
    <div className="wb-tutorial" role="dialog" aria-modal="true" aria-labelledby="wb-tutorial-title">
      <div>
        <span className="wb-kicker">How the table answers</span><h3 id="wb-tutorial-title">Take the Crown, weather the duel</h3>
        <p>Move a Sun or Storm piece across the 5×5 ink table. Entering an enemy square tears open a brief real-time arena; its winner keeps the square.</p>
        <ul>{Object.entries(PIECE_PRESENTATION).map(([kind, info]) => <li key={kind}><b>{info.mark} {info.name}</b><span>{info.rule}</span><small>{info.duel}</small></li>)}</ul>
        <p className="wb-tutorial__goal"><b>Victory:</b> defeat the opposing Crown in a duel. Turns last 20 seconds; an expired turn is played automatically.</p>
        <button type="button" autoFocus onClick={onClose}>Touch the ink</button>
      </div>
    </div>
  );
}

function useDuelControls(active: boolean, send: WarboardOverlayProps['onDuelInput'], publish?: WarboardOverlayProps['onVisualInput']) {
  const controls = useRef({ left: false, right: false, up: false, down: false, fire: false, aimYaw: 0 });
  const sendRef = useRef(send);
  sendRef.current = send;
  useEffect(() => {
    if (!active) return;
    const key = (event: KeyboardEvent, down: boolean) => {
      if (event.code === 'KeyA') controls.current.left = down;
      else if (event.code === 'KeyD') controls.current.right = down;
      else if (event.code === 'KeyW') controls.current.up = down;
      else if (event.code === 'KeyS') controls.current.down = down;
      else return;
      event.preventDefault();
    };
    const mouseMove = (event: MouseEvent) => {
      controls.current.aimYaw = Math.atan2(event.clientX - window.innerWidth / 2, window.innerHeight / 2 - event.clientY);
    };
    const mouseDown = (event: MouseEvent) => { if (event.button === 0) controls.current.fire = true; };
    const onKeyDown = (event: KeyboardEvent) => key(event, true);
    const onKeyUp = (event: KeyboardEvent) => key(event, false);
    window.addEventListener('keydown', onKeyDown);
    window.addEventListener('keyup', onKeyUp);
    window.addEventListener('mousemove', mouseMove);
    window.addEventListener('mousedown', mouseDown);
    const timer = setInterval(() => {
      const current = controls.current;
      publish?.({ moveX: Number(current.right) - Number(current.left), moveY: Number(current.up) - Number(current.down), aimYaw: current.aimYaw });
      sendRef.current(Number(current.right) - Number(current.left), Number(current.up) - Number(current.down), current.fire, current.aimYaw);
      current.fire = false;
    }, 50);
    return () => {
      clearInterval(timer);
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('keyup', onKeyUp);
      window.removeEventListener('mousemove', mouseMove);
      window.removeEventListener('mousedown', mouseDown);
      publish?.(null);
    };
  }, [active, publish]);
}

function maxHealth(kind: WarboardPiece['kind']): number {
  return kind === 'crown' ? 110 : kind === 'rider' ? 90 : kind === 'gust' ? 78 : 145;
}

function squareKey(square: WarboardSquare): string { return `${square.x}-${square.y}`; }
function capitalize(value: string): string { return value.charAt(0).toUpperCase() + value.slice(1); }
function pieceName(state: WarboardState, pieceId: string): string {
  const piece = state.pieces.find((candidate) => candidate.id === pieceId);
  return piece ? `${capitalize(piece.team)} ${PIECE_PRESENTATION[piece.kind].name}` : pieceId;
}
function weaponName(value: string): string { return value.split('-').map(capitalize).join(' '); }
function squareLabel(square: WarboardSquare, piece: WarboardPiece | undefined, legal: boolean): string {
  const coordinate = `${String.fromCharCode(65 + square.x)}${square.y + 1}`;
  if (!piece) return `${coordinate}, empty${legal ? ', legal destination' : ''}`;
  return `${coordinate}, ${piece.team} ${piece.kind}${legal ? ', capture duel' : ''}`;
}
