import type { WarboardPiece, WarboardPieceKind, WarboardSquare } from '../../../../shared/src/index';

export const PIECE_PRESENTATION: Record<WarboardPieceKind, { name: string; mark: string; rule: string; duel: string }> = {
  crown: { name: 'Crown', mark: '✦', rule: 'One square in any direction.', duel: 'Zephyr rifle · balanced · 110 health' },
  rider: { name: 'Rider', mark: '➶', rule: 'One or two squares orthogonally; cannot jump.', duel: 'Coral scatter · fastest · 90 health' },
  gust: { name: 'Gust', mark: '◒', rule: 'One or two squares diagonally; cannot jump.', duel: 'Gale orb · knockback · 78 health' },
  reef: { name: 'Reef', mark: '⬟', rule: 'One square orthogonally.', duel: 'Zephyr rifle · slowest · 145 health' },
};

/** Client-side move preview only. The server remains authoritative. */
export function previewLegalTargets(piece: WarboardPiece, pieces: WarboardPiece[]): WarboardSquare[] {
  if (!piece.alive) return [];
  const { x, y } = piece.square;
  const offsets: Array<readonly [number, number]> = [];
  if (piece.kind === 'crown') {
    for (let dx = -1; dx <= 1; dx += 1) for (let dy = -1; dy <= 1; dy += 1) if (dx || dy) offsets.push([dx, dy]);
  } else if (piece.kind === 'rider') {
    offsets.push([1, 0], [-1, 0], [0, 1], [0, -1], [2, 0], [-2, 0], [0, 2], [0, -2]);
  } else if (piece.kind === 'gust') {
    offsets.push([1, 1], [1, -1], [-1, 1], [-1, -1], [2, 2], [2, -2], [-2, 2], [-2, -2]);
  } else offsets.push([1, 0], [-1, 0], [0, 1], [0, -1]);

  return offsets
    .map(([dx, dy]) => ({ x: x + dx, y: y + dy }))
    .filter((target) => {
      if (target.x < 0 || target.x > 4 || target.y < 0 || target.y > 4) return false;
      const occupant = livingPieceAt(pieces, target);
      if (occupant?.team === piece.team) return false;
      if (Math.max(Math.abs(target.x - x), Math.abs(target.y - y)) < 2) return true;
      const middle = { x: x + Math.sign(target.x - x), y: y + Math.sign(target.y - y) };
      return livingPieceAt(pieces, middle) === undefined;
    });
}

export function livingPieceAt(pieces: WarboardPiece[], square: WarboardSquare): WarboardPiece | undefined {
  return pieces.find((piece) => piece.alive && piece.square.x === square.x && piece.square.y === square.y);
}
