import { useRef } from 'react';
import { useFrame } from '@react-three/fiber';
import type { Group } from 'three';
import type {
  WarboardDuelParticipantSnapshot,
  WarboardDuelProjectileSnapshot,
  WarboardPiece,
  WarboardState,
  WarboardSquare,
  WarboardTeam,
} from '../../../../shared/src/index';
import { predictLocalDuelPose, type WarboardDuelVisualInput } from './duelView';

export interface WarboardSceneProps {
  state: WarboardState;
  selectedPieceId?: string | null;
  onSquareClick?(square: WarboardSquare): void;
  /** Optional visual-only input lead. Authority continues to come from state.duelSnapshot. */
  localPrediction?: WarboardDuelVisualInput | null;
  localTeam?: WarboardTeam | null;
}

const TILE_SIZE = 2.15;

export function WarboardScene({ state, selectedPieceId, onSquareClick, localPrediction, localTeam }: WarboardSceneProps) {
  if (state.duelSnapshot) {
    return <DuelArena snapshot={state.duelSnapshot} localPrediction={localPrediction} localTeam={localTeam} />;
  }
  return <TacticalBoard state={state} selectedPieceId={selectedPieceId} onSquareClick={onSquareClick} />;
}

function TacticalBoard({ state, selectedPieceId, onSquareClick }: Pick<WarboardSceneProps, 'state' | 'selectedPieceId' | 'onSquareClick'>) {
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
        <meshBasicMaterial color="#d8b764" transparent opacity={0.45} />
      </mesh>
    </group>
  );
}

function DuelArena({ snapshot, localPrediction, localTeam }: {
  snapshot: NonNullable<WarboardState['duelSnapshot']>;
  localPrediction?: WarboardDuelVisualInput | null;
  localTeam?: WarboardTeam | null;
}) {
  const resolved = snapshot.phase === 'resolved';
  return (
    <group>
      <mesh position={[0, -0.45, 0]} receiveShadow>
        <cylinderGeometry args={[8.3, 8.8, 0.8, 48]} />
        <meshToonMaterial color="#111d29" emissive="#172b3c" emissiveIntensity={0.4} />
      </mesh>
      <mesh position={[0, 0.02, 0]} rotation={[Math.PI / 2, 0, 0]}>
        <circleGeometry args={[7.7, 64]} />
        <meshToonMaterial color="#203848" emissive={resolved ? winnerColor(snapshot.result?.winnerPieceId, snapshot.participants) : '#10212e'} emissiveIntensity={resolved ? 0.65 : 0.25} />
      </mesh>
      <gridHelper args={[15, 15, '#b49758', '#315163']} position={[0, 0.05, 0]} />
      <mesh position={[0, 0.55, 0]} rotation={[Math.PI / 2, 0, 0]}>
        <torusGeometry args={[7.75, 0.22, 10, 64]} />
        <meshToonMaterial color={resolved ? '#f0c96d' : '#668ea0'} emissive={resolved ? '#8b5a24' : '#172c3a'} emissiveIntensity={0.7} />
      </mesh>
      {(['sun', 'storm'] as const).map((team) => (
        <DuelFighter
          key={`${snapshot.id}-${team}`}
          participant={snapshot.participants[team]}
          prediction={team === localTeam ? localPrediction : null}
          resolved={resolved}
          won={snapshot.result?.winnerPieceId === snapshot.participants[team].pieceId}
        />
      ))}
      {snapshot.projectiles.map((projectile) => <DuelProjectile key={projectile.id} projectile={projectile} />)}
      {resolved && snapshot.result && <SquareControlFeedback winnerTeam={teamForPiece(snapshot.result.winnerPieceId, snapshot.participants)} />}
      <pointLight position={[0, 4, 0]} intensity={resolved ? 9 : 5} color={resolved ? winnerColor(snapshot.result?.winnerPieceId, snapshot.participants) : '#77c7d5'} distance={18} />
    </group>
  );
}

function DuelFighter({ participant, prediction, resolved, won }: {
  participant: WarboardDuelParticipantSnapshot;
  prediction?: WarboardDuelVisualInput | null;
  resolved: boolean;
  won: boolean;
}) {
  const group = useRef<Group>(null);
  const pose = predictLocalDuelPose(participant, prediction);
  useFrame((_, delta) => {
    if (!group.current) return;
    const blend = 1 - Math.pow(prediction ? 0.00002 : 0.002, Math.min(delta, 0.1));
    group.current.position.x += (pose.position.x - group.current.position.x) * blend;
    group.current.position.y += (pose.position.y - group.current.position.y) * blend;
    group.current.position.z += (pose.position.z - group.current.position.z) * blend;
    group.current.rotation.y += shortestAngle(group.current.rotation.y, pose.aimYaw) * blend;
  });
  const color = participant.team === 'sun' ? '#e1b85d' : '#9b7dd0';
  const dark = participant.team === 'sun' ? '#6d3e22' : '#30234d';
  const healthRatio = participant.health.max > 0 ? participant.health.current / participant.health.max : 0;
  const eliminated = participant.health.eliminated || (resolved && !won);
  return (
    <group
      ref={group}
      position={[pose.position.x, pose.position.y, pose.position.z]}
      rotation={[eliminated ? 0.5 : 0, pose.aimYaw, eliminated ? (participant.team === 'sun' ? -1.1 : 1.1) : 0]}
      scale={eliminated ? 0.78 : won && resolved ? 1.18 : 1}
    >
      <mesh castShadow position={[0, 0.65, 0]}>
        {participant.pieceKind === 'reef' ? <dodecahedronGeometry args={[0.8, 0]} /> : participant.pieceKind === 'gust' ? <icosahedronGeometry args={[0.72, 1]} /> : participant.pieceKind === 'rider' ? <coneGeometry args={[0.7, 1.7, 5]} /> : <cylinderGeometry args={[0.5, 0.72, 1.5, 7]} />}
        <meshToonMaterial color={color} emissive={participant.lastHitAt !== null ? '#e15047' : dark} emissiveIntensity={participant.lastHitAt !== null ? 0.85 : 0.25} />
      </mesh>
      <mesh castShadow position={[0, 0.8, 0.72]} rotation={[Math.PI / 2, 0, 0]}>
        <cylinderGeometry args={[0.11, 0.16, 1.15, 8]} />
        <meshToonMaterial color="#e8e0cb" emissive={participant.weapon.firing ? '#ff8d55' : '#17232b'} emissiveIntensity={participant.weapon.firing ? 2 : 0.15} />
      </mesh>
      {participant.weapon.firing && <mesh position={[0, 0.8, 1.4]}><sphereGeometry args={[0.22, 8, 8]} /><meshBasicMaterial color="#ffb361" /></mesh>}
      <group position={[0, 2.05, 0]}>
        <mesh position={[-0.6 + 1.2 * healthRatio / 2, 0, 0]} scale={[Math.max(0.001, healthRatio), 1, 1]}>
          <boxGeometry args={[1.2, 0.12, 0.08]} />
          <meshBasicMaterial color={healthRatio > 0.35 ? color : '#ee665d'} />
        </mesh>
        <mesh position={[0, 0, -0.05]}><boxGeometry args={[1.28, 0.18, 0.06]} /><meshBasicMaterial color="#111820" /></mesh>
      </group>
      <mesh position={[0, 0.05, 0]} rotation={[Math.PI / 2, 0, 0]}>
        <ringGeometry args={[0.85, 1, 24]} />
        <meshBasicMaterial color={color} transparent opacity={prediction ? 0.95 : 0.5} />
      </mesh>
    </group>
  );
}

function DuelProjectile({ projectile }: { projectile: WarboardDuelProjectileSnapshot }) {
  const color = projectile.weapon === 'gale-orb' ? '#9e91ff' : projectile.weapon === 'coral-scatter' ? '#ff815e' : '#f5d47a';
  const size = projectile.weapon === 'gale-orb' ? 0.3 : projectile.weapon === 'coral-scatter' ? 0.16 : 0.12;
  return (
    <group position={[projectile.position.x, projectile.position.y, projectile.position.z]}>
      <mesh><sphereGeometry args={[size, 10, 10]} /><meshBasicMaterial color={color} /></mesh>
      <pointLight color={color} intensity={3} distance={3} />
    </group>
  );
}

function SquareControlFeedback({ winnerTeam }: { winnerTeam: WarboardTeam }) {
  const color = winnerTeam === 'sun' ? '#e1b85d' : '#9b7dd0';
  return (
    <group position={[0, 0.12, 0]}>
      <mesh rotation={[Math.PI / 2, 0, 0]}><ringGeometry args={[1.4, 2.2, 32]} /><meshBasicMaterial color={color} transparent opacity={0.75} /></mesh>
      <mesh position={[0, 0.38, 0]}><octahedronGeometry args={[0.65, 0]} /><meshToonMaterial color={color} emissive={color} emissiveIntensity={0.8} /></mesh>
    </group>
  );
}

function BoardPiece({ piece, selected }: { piece: WarboardPiece; selected: boolean }) {
  const color = piece.team === 'sun' ? '#d7ad55' : '#8067b3';
  const ink = piece.team === 'sun' ? '#4b251d' : '#161426';
  const position: [number, number, number] = [(piece.square.x - 2) * TILE_SIZE, 0.55, (piece.square.y - 2) * TILE_SIZE];
  return (
    <group position={position} scale={selected ? 1.13 : 1}>
      <mesh position={[0, -0.28, 0]} receiveShadow><cylinderGeometry args={[0.7, 0.82, 0.3, 8]} /><meshToonMaterial color={ink} emissive={selected ? color : '#000000'} emissiveIntensity={selected ? 0.45 : 0} /></mesh>
      {piece.kind === 'crown' && <group><mesh castShadow><cylinderGeometry args={[0.42, 0.58, 1.15, 7]} /><meshToonMaterial color={color} /></mesh><mesh position={[0, 0.72, 0]} rotation={[Math.PI / 2, 0, 0]}><torusGeometry args={[0.48, 0.1, 5, 9]} /><meshToonMaterial color="#efe4c8" /></mesh></group>}
      {piece.kind === 'rider' && <group rotation={[0, 0, -0.2]}><mesh castShadow><coneGeometry args={[0.55, 1.5, 5]} /><meshToonMaterial color={color} /></mesh><mesh position={[0.25, 0.05, 0]} rotation={[0, 0, Math.PI / 2]}><boxGeometry args={[0.16, 1.15, 0.16]} /><meshToonMaterial color="#efe4c8" /></mesh></group>}
      {piece.kind === 'gust' && <group><mesh castShadow><icosahedronGeometry args={[0.55, 1]} /><meshToonMaterial color={color} emissive={color} emissiveIntensity={0.18} /></mesh><mesh rotation={[Math.PI / 2, 0, 0]}><torusGeometry args={[0.77, 0.06, 5, 18]} /><meshToonMaterial color="#efe4c8" /></mesh></group>}
      {piece.kind === 'reef' && <group><mesh castShadow><dodecahedronGeometry args={[0.68, 0]} /><meshToonMaterial color={color} /></mesh><mesh position={[0, 0.6, 0]}><octahedronGeometry args={[0.34, 0]} /><meshToonMaterial color={ink} /></mesh></group>}
    </group>
  );
}

function teamForPiece(pieceId: string, participants: NonNullable<WarboardState['duelSnapshot']>['participants']): WarboardTeam {
  return participants.sun.pieceId === pieceId ? 'sun' : 'storm';
}

function winnerColor(pieceId: string | undefined, participants: NonNullable<WarboardState['duelSnapshot']>['participants']): string {
  if (!pieceId) return '#77c7d5';
  return teamForPiece(pieceId, participants) === 'sun' ? '#e1b85d' : '#9b7dd0';
}

function shortestAngle(left: number, right: number): number {
  return ((right - left + Math.PI) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) - Math.PI;
}
