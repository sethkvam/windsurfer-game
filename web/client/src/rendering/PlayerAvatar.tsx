import { Billboard, Html } from '@react-three/drei';
import { useFrame } from '@react-three/fiber';
import { useLayoutEffect, useMemo, useRef } from 'react';
import { BufferAttribute, BufferGeometry, Group, Quaternion, Vector3 } from 'three';
import type { PlayerState } from '../../../shared/src';
import { InkEdges, ToonMaterial } from './ToonMaterials';
import { COSMETIC_HEX, PALETTE, type GraphicsQuality } from './palette';

const SAIL_GEOMETRY = new BufferGeometry();
SAIL_GEOMETRY.setAttribute('position', new BufferAttribute(new Float32Array([
  0, -1.35, 0,
  0, 1.25, 0,
  1.34, -1.12, 0,
]), 3));
SAIL_GEOMETRY.computeVertexNormals();

export interface PlayerAvatarProps {
  player: PlayerState;
  local?: boolean;
  smooth?: boolean;
  interpolationRate?: number;
  graphicsQuality?: GraphicsQuality;
  reducedMotion?: boolean;
  showName?: boolean;
}

export function PlayerAvatar({
  player,
  local = false,
  smooth = false,
  interpolationRate = 13,
  graphicsQuality = 'high',
  reducedMotion = false,
  showName = !local,
}: PlayerAvatarProps) {
  const group = useRef<Group>(null);
  const color = COSMETIC_HEX[player.identity.color];
  const mounted = player.movementMode === 'mounted' || player.movementMode === 'wiped-out';
  const targetPosition = useMemo(
    () => new Vector3(player.transform.position.x, player.transform.position.y, player.transform.position.z),
    [player.transform.position.x, player.transform.position.y, player.transform.position.z],
  );
  const targetRotation = useMemo(
    () => new Quaternion(player.transform.rotation.x, player.transform.rotation.y, player.transform.rotation.z, player.transform.rotation.w),
    [player.transform.rotation.w, player.transform.rotation.x, player.transform.rotation.y, player.transform.rotation.z],
  );

  useLayoutEffect(() => {
    if (!group.current) return;
    group.current.position.copy(targetPosition);
    group.current.quaternion.copy(targetRotation);
  }, []); // Set the initial transform once; useFrame owns later interpolation.

  useFrame((_, delta) => {
    if (!group.current) return;
    if (!smooth) {
      group.current.position.copy(targetPosition);
      group.current.quaternion.copy(targetRotation);
      return;
    }

    const alpha = 1 - Math.exp(-interpolationRate * Math.min(delta, 0.1));
    group.current.position.lerp(targetPosition, alpha);
    group.current.quaternion.slerp(targetRotation, alpha);
  });

  const fast = player.board.speed > 20;
  const visibleTrail = mounted && fast && !reducedMotion;

  return (
    <group ref={group} name={`player-${player.identity.id}`}>
      {mounted && (
        <group rotation={player.movementMode === 'wiped-out' ? [0.2, 0, 0.55] : [0, 0, 0]}>
          <mesh castShadow={graphicsQuality !== 'low'} position={[0, 0.18, 0]} scale={[0.72, 0.14, 2.25]}>
            <sphereGeometry args={[1, 16, 8]} />
            <ToonMaterial color={PALETTE.ivory} />
            <InkEdges />
          </mesh>
          <mesh position={[0, 0.37, 0.5]} rotation={[0, 0, -player.board.sailAngle * 0.4]}>
            <cylinderGeometry args={[0.04, 0.055, 3, 7]} />
            <ToonMaterial color={PALETTE.ink} />
          </mesh>
          <mesh castShadow={graphicsQuality !== 'low'} position={[0.03, 1.45, 0.52]} rotation={[0, 0.02, -0.06 - player.board.sailAngle * 0.35]}>
            <primitive attach="geometry" object={SAIL_GEOMETRY} />
            <ToonMaterial color={color} emissive={color} emissiveIntensity={0.08} />
          </mesh>
          <Rider color={color} mounted />
        </group>
      )}
      {!mounted && <Rider color={color} mounted={false} />}

      {visibleTrail && (
        <group position={[0, 0.08, 1.9]}>
          <mesh position={[-0.36, 0, 2.1]} rotation={[Math.PI / 2, 0, 0]} scale={[0.08, 2.7 + player.board.speed * 0.045, 1]}>
            <planeGeometry args={[1, 1]} />
            <meshBasicMaterial color={color} opacity={graphicsQuality === 'low' ? 0.28 : 0.5} transparent depthWrite={false} />
          </mesh>
          <mesh position={[0.36, 0.01, 2.4]} rotation={[Math.PI / 2, 0, 0.04]} scale={[0.055, 2.15 + player.board.speed * 0.035, 1]}>
            <planeGeometry args={[1, 1]} />
            <meshBasicMaterial color={PALETTE.ivory} opacity={0.35} transparent depthWrite={false} />
          </mesh>
        </group>
      )}

      {showName && (
        <Html center distanceFactor={18} position={[0, mounted ? 3.2 : 2.45, 0]} style={{ pointerEvents: 'none' }}>
          <span
            style={{
              background: 'rgba(7, 17, 25, 0.72)',
              border: `1px solid ${color}`,
              borderRadius: 999,
              color: '#f5eedb',
              font: '600 11px/1 ui-sans-serif, system-ui',
              letterSpacing: '0.04em',
              padding: '4px 7px',
              whiteSpace: 'nowrap',
            }}
          >
            {player.identity.name}
          </span>
        </Html>
      )}

      {player.health.eliminated && (
        <Billboard position={[0, 2.2, 0]}>
          <mesh>
            <ringGeometry args={[0.35, 0.55, 12]} />
            <meshBasicMaterial color={PALETTE.coral} opacity={0.8} transparent />
          </mesh>
        </Billboard>
      )}
    </group>
  );
}

function Rider({ color, mounted }: { color: string; mounted: boolean }) {
  return (
    <group position={mounted ? [0, 0.62, -0.32] : [0, 0, 0]} rotation={mounted ? [-0.06, 0, 0] : [0, 0, 0]}>
      <mesh castShadow position={[0, mounted ? 0.88 : 1.12, 0]} scale={[0.45, 0.72, 0.34]}>
        <capsuleGeometry args={[0.45, 0.72, 5, 10]} />
        <ToonMaterial color={color} />
        <InkEdges />
      </mesh>
      <mesh castShadow position={[0, mounted ? 1.82 : 2.05, 0]}>
        <sphereGeometry args={[0.36, 12, 8]} />
        <ToonMaterial color={PALETTE.warmIvory} />
        <InkEdges />
      </mesh>
      <mesh position={[0, mounted ? 2.03 : 2.27, 0.02]} scale={[0.42, 0.12, 0.45]}>
        <sphereGeometry args={[1, 10, 6]} />
        <ToonMaterial color={PALETTE.ink} />
      </mesh>
      <mesh position={mounted ? [0.28, 1.08, 0.18] : [0.42, 1.05, 0]} rotation={[0, 0, mounted ? -0.45 : -0.15]}>
        <capsuleGeometry args={[0.1, 0.75, 4, 7]} />
        <ToonMaterial color={color} />
      </mesh>
      <mesh position={mounted ? [-0.28, 1.08, 0.18] : [-0.42, 1.05, 0]} rotation={[0, 0, mounted ? 0.45 : 0.15]}>
        <capsuleGeometry args={[0.1, 0.75, 4, 7]} />
        <ToonMaterial color={color} />
      </mesh>
    </group>
  );
}

export function RemotePlayerAvatar(props: Omit<PlayerAvatarProps, 'local' | 'smooth'>) {
  return <PlayerAvatar {...props} local={false} smooth />;
}
