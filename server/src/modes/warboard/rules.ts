import type {
  WarboardMove,
  WarboardPiece,
  WarboardPieceKind,
  WarboardSquare,
  WarboardState,
  WarboardTeam,
} from '../../../../shared/src/index';

export const BOARD_SIZE = 5;

export const WARBOARD_RULES: Record<WarboardPieceKind, string> = {
  crown: 'One square in any direction. Lose the Crown and the match ends.',
  rider: 'One or two squares orthogonally. Riders cannot jump another piece.',
  gust: 'One or two squares diagonally. Gusts cannot jump another piece.',
  reef: 'Exactly one square orthogonally. Reefs are slow but toughest in a duel.',
};

export interface MoveValidation {
  ok: boolean;
  piece?: WarboardPiece;
  occupant?: WarboardPiece;
  code?: string;
}

export function createInitialPieces(): WarboardPiece[] {
  return [
    piece('storm-rider', 'storm', 'rider', 0, 0),
    piece('storm-crown', 'storm', 'crown', 2, 0),
    piece('storm-reef', 'storm', 'reef', 4, 0),
    piece('storm-gust-west', 'storm', 'gust', 1, 1),
    piece('storm-gust-east', 'storm', 'gust', 3, 1),
    piece('sun-reef', 'sun', 'reef', 0, 4),
    piece('sun-crown', 'sun', 'crown', 2, 4),
    piece('sun-rider', 'sun', 'rider', 4, 4),
    piece('sun-gust-west', 'sun', 'gust', 1, 3),
    piece('sun-gust-east', 'sun', 'gust', 3, 3),
  ];
}

export function createInitialState(now: number, turnDurationMs: number): WarboardState {
  return {
    pieces: createInitialPieces(),
    turn: 'sun',
    turnEndsAt: now + turnDurationMs,
    duel: null,
    duelSnapshot: null,
    lastDuelResult: null,
    winner: null,
  };
}

export function legalMovesForPiece(pieceToMove: WarboardPiece, pieces: WarboardPiece[]): WarboardSquare[] {
  if (!pieceToMove.alive) return [];
  const candidates = movementCandidates(pieceToMove);
  return candidates.filter((square) => {
    if (!insideBoard(square)) return false;
    const occupant = pieceAt(pieces, square);
    if (occupant?.team === pieceToMove.team) return false;
    return pathIsClear(pieceToMove, square, pieces);
  });
}

export function validateMove(state: WarboardState, team: WarboardTeam, move: WarboardMove): MoveValidation {
  if (state.winner) return { ok: false, code: 'match-complete' };
  if (state.duel) return { ok: false, code: 'duel-active' };
  if (state.turn !== team) return { ok: false, code: 'not-your-turn' };
  const selected = state.pieces.find((candidate) => candidate.id === move.pieceId);
  if (!selected || !selected.alive) return { ok: false, code: 'piece-unavailable' };
  if (selected.team !== team) return { ok: false, code: 'wrong-team' };
  if (!legalMovesForPiece(selected, state.pieces).some((square) => sameSquare(square, move.to))) {
    return { ok: false, code: 'illegal-move' };
  }
  return { ok: true, piece: selected, occupant: pieceAt(state.pieces, move.to) };
}

export function allLegalMoves(state: WarboardState, team: WarboardTeam): WarboardMove[] {
  return state.pieces
    .filter((candidate) => candidate.alive && candidate.team === team)
    .flatMap((candidate) => legalMovesForPiece(candidate, state.pieces).map((to) => ({ pieceId: candidate.id, to })));
}

export function pieceAt(pieces: WarboardPiece[], square: WarboardSquare): WarboardPiece | undefined {
  return pieces.find((candidate) => candidate.alive && sameSquare(candidate.square, square));
}

export const opposingTeam = (team: WarboardTeam): WarboardTeam => team === 'sun' ? 'storm' : 'sun';
export const sameSquare = (left: WarboardSquare, right: WarboardSquare): boolean => left.x === right.x && left.y === right.y;
export const manhattan = (left: WarboardSquare, right: WarboardSquare): number => Math.abs(left.x - right.x) + Math.abs(left.y - right.y);

function piece(id: string, team: WarboardTeam, kind: WarboardPieceKind, x: number, y: number): WarboardPiece {
  return { id, team, kind, square: { x, y }, alive: true };
}

function movementCandidates(pieceToMove: WarboardPiece): WarboardSquare[] {
  const { x, y } = pieceToMove.square;
  const offsets: Array<readonly [number, number]> = [];
  if (pieceToMove.kind === 'crown') {
    for (let dx = -1; dx <= 1; dx += 1) {
      for (let dy = -1; dy <= 1; dy += 1) if (dx !== 0 || dy !== 0) offsets.push([dx, dy]);
    }
  } else if (pieceToMove.kind === 'rider') {
    offsets.push([1, 0], [-1, 0], [0, 1], [0, -1], [2, 0], [-2, 0], [0, 2], [0, -2]);
  } else if (pieceToMove.kind === 'gust') {
    offsets.push([1, 1], [1, -1], [-1, 1], [-1, -1], [2, 2], [2, -2], [-2, 2], [-2, -2]);
  } else {
    offsets.push([1, 0], [-1, 0], [0, 1], [0, -1]);
  }
  return offsets.map(([dx, dy]) => ({ x: x + dx, y: y + dy }));
}

function pathIsClear(pieceToMove: WarboardPiece, destination: WarboardSquare, pieces: WarboardPiece[]): boolean {
  const dx = destination.x - pieceToMove.square.x;
  const dy = destination.y - pieceToMove.square.y;
  if (Math.max(Math.abs(dx), Math.abs(dy)) < 2) return true;
  const middle = {
    x: pieceToMove.square.x + Math.sign(dx),
    y: pieceToMove.square.y + Math.sign(dy),
  };
  return pieceAt(pieces, middle) === undefined;
}

function insideBoard(square: WarboardSquare): boolean {
  return square.x >= 0 && square.x < BOARD_SIZE && square.y >= 0 && square.y < BOARD_SIZE;
}
