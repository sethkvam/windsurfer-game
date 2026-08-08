import { Line } from '@react-three/drei';
import { useFrame } from '@react-three/fiber';
import { useMemo, useRef } from 'react';
import type { Group } from 'three';
import type { MatchState } from '../../../../shared/src';
import { GALE_RUN_ROUTE, type GaleCheckpoint } from '../../../../server/src/modes/activities/rules';

export interface GaleRunSceneProps {
  match: MatchState;
  localPlayerId: string;
  checkpoints?: readonly GaleCheckpoint[];
  reducedMotion?: boolean;
}

export function GaleRunScene({ match, localPlayerId, checkpoints = GALE_RUN_ROUTE, reducedMotion = false }: GaleRunSceneProps) {
  const progress = match.phase === 'results' ? checkpoints.length : Math.floor(match.scores[localPlayerId] ?? 0);
  const linePoints = useMemo(
    () => checkpoints.map((checkpoint) => [checkpoint.position.x, checkpoint.position.y + 1.2, checkpoint.position.z] as [number, number, number]),
    [checkpoints],
  );
  return (
    <group name="gale-run-course">
      <Line points={linePoints} color="#d6b966" transparent opacity={0.2} lineWidth={1} dashed dashScale={7} dashSize={2} gapSize={5} />
      {checkpoints.map((checkpoint, index) => (
        <GaleBuoy
          checkpoint={checkpoint}
          complete={index < progress}
          index={index}
          key={checkpoint.id}
          next={index === progress && match.phase !== 'results'}
          reducedMotion={reducedMotion}
        />
      ))}
    </group>
  );
}

function GaleBuoy({ checkpoint, complete, index, next, reducedMotion }: { checkpoint: GaleCheckpoint; complete: boolean; index: number; next: boolean; reducedMotion: boolean }) {
  const group = useRef<Group>(null);
  useFrame(({ clock }) => {
    if (!group.current || reducedMotion) return;
    group.current.position.y = checkpoint.position.y + Math.sin(clock.elapsedTime * 1.7 + index * 0.8) * 0.38;
    group.current.rotation.y = Math.sin(clock.elapsedTime * 0.45 + index) * 0.12;
  });
  const color = complete ? '#728b91' : next ? '#f05f57' : '#e5d9b7';
  const glow = next ? '#ff7368' : complete ? '#172e38' : '#6f5b89';
  return (
    <group ref={group} position={[checkpoint.position.x, checkpoint.position.y, checkpoint.position.z]}>
      <mesh position={[0, 1.5, 0]}>
        <sphereGeometry args={[0.9, 8, 6]} />
        <meshToonMaterial color={color} emissive={glow} emissiveIntensity={next ? 1.2 : 0.25} />
      </mesh>
      <mesh position={[0, 4.5, 0]}>
        <cylinderGeometry args={[0.14, 0.25, 6, 6]} />
        <meshToonMaterial color="#191b26" />
      </mesh>
      <mesh position={[0, 7.2, 0]}>
        <torusGeometry args={[checkpoint.radius * 0.5, next ? 0.36 : 0.22, 6, 24]} />
        <meshToonMaterial color={color} emissive={glow} emissiveIntensity={next ? 1.1 : 0.2} transparent opacity={complete ? 0.42 : 0.88} />
      </mesh>
      {next && (
        <mesh position={[0, 7.2, -0.05]}>
          <circleGeometry args={[checkpoint.radius * 0.43, 28]} />
          <meshBasicMaterial color="#f3dfb0" transparent opacity={0.06} depthWrite={false} />
        </mesh>
      )}
    </group>
  );
}
