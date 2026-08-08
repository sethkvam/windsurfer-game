import type {} from '@react-three/fiber';
import type { WarboardPiece, WarboardState, WarboardSquare } from '../../../../shared/src/index';

export interface WarboardSceneProps {
  state: WarboardState;
  selectedPieceId?: string | null;
  onSquareClick?(square: WarboardSquare): void;
}

const TILE_SIZE = 2.15;

export function WarboardScene({ state, selectedPieceId, onSquareClick }: WarboardSceneProps) {
  return (
    <group position={[0, 0.35, 0]}>
      <mesh position={[0, -0.34, 0]} receiveShadow>
        <boxGeometry args={[12.2, 0.55, 12.2]} />
        <meshToonMaterial color="#171925" />
      </mesh>
      {Array.from({ length: 25 }, (_, index) => {
        const x = index % 5;
        const y = Math.floor(index / 5);
        const pale = (x + y) % 2 === 0;
        return (
          <mesh
            key={`${x}-${y}`}
            position={[(x - 2) * TILE_SIZE, 0, (y - 2) * TILE_SIZE]}
            receiveShadow
            onClick={(event) => { event.stopPropagation(); onSquareClick?.({ x, y }); }}
          >
            <boxGeometry args={[TILE_SIZE - 0.07, 0.18, TILE_SIZE - 0.07]} />
            <meshToonMaterial color={pale ? '#d9d0b6' : '#273c48'} emissive={pale ? '#342e24' : '#101a28'} emissiveIntensity={0.18} />
          </mesh>
        );
      })}
      {state.pieces.filter((piece) => piece.alive).map((piece) => (
        <BoardPiece key={piece.id} piece={piece} selected={piece.id === selectedPieceId} />
      ))}
      <mesh position={[0, 0.04, 0]} rotation={[Math.PI / 2, 0, 0]}>
        <torusGeometry args={[6.15, 0.07, 5, 48]} />
        <meshBasicMaterial color={state.duel ? '#e47770' : '#d8b764'} transparent opacity={state.duel ? 0.9 : 0.45} />
      </mesh>
    </group>
  );
}

function BoardPiece({ piece, selected }: { piece: WarboardPiece; selected: boolean }) {
  const color = piece.team === 'sun' ? '#d7ad55' : '#8067b3';
  const ink = piece.team === 'sun' ? '#4b251d' : '#161426';
  const position: [number, number, number] = [(piece.square.x - 2) * TILE_SIZE, 0.55, (piece.square.y - 2) * TILE_SIZE];
  return (
    <group position={position} scale={selected ? 1.13 : 1}>
      <mesh position={[0, -0.28, 0]} receiveShadow>
        <cylinderGeometry args={[0.7, 0.82, 0.3, 8]} />
        <meshToonMaterial color={ink} emissive={selected ? color : '#000000'} emissiveIntensity={selected ? 0.45 : 0} />
      </mesh>
      {piece.kind === 'crown' && (
        <group>
          <mesh castShadow><cylinderGeometry args={[0.42, 0.58, 1.15, 7]} /><meshToonMaterial color={color} /></mesh>
          <mesh position={[0, 0.72, 0]} rotation={[Math.PI / 2, 0, 0]}><torusGeometry args={[0.48, 0.1, 5, 9]} /><meshToonMaterial color="#efe4c8" /></mesh>
        </group>
      )}
      {piece.kind === 'rider' && (
        <group rotation={[0, 0, -0.2]}>
          <mesh castShadow><coneGeometry args={[0.55, 1.5, 5]} /><meshToonMaterial color={color} /></mesh>
          <mesh position={[0.25, 0.05, 0]} rotation={[0, 0, Math.PI / 2]}><boxGeometry args={[0.16, 1.15, 0.16]} /><meshToonMaterial color="#efe4c8" /></mesh>
        </group>
      )}
      {piece.kind === 'gust' && (
        <group>
          <mesh castShadow><icosahedronGeometry args={[0.55, 1]} /><meshToonMaterial color={color} emissive={color} emissiveIntensity={0.18} /></mesh>
          <mesh rotation={[Math.PI / 2, 0, 0]}><torusGeometry args={[0.77, 0.06, 5, 18]} /><meshToonMaterial color="#efe4c8" /></mesh>
        </group>
      )}
      {piece.kind === 'reef' && (
        <group>
          <mesh castShadow><dodecahedronGeometry args={[0.68, 0]} /><meshToonMaterial color={color} /></mesh>
          <mesh position={[0, 0.6, 0]}><octahedronGeometry args={[0.34, 0]} /><meshToonMaterial color={ink} /></mesh>
        </group>
      )}
    </group>
  );
}
