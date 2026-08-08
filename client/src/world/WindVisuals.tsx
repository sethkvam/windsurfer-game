import { Line } from '@react-three/drei';
import { useFrame } from '@react-three/fiber';
import { useMemo, useRef } from 'react';
import { AdditiveBlending, BufferAttribute, BufferGeometry, Group, Points, Vector3 } from 'three';
import type { WindState } from '../../../shared/src';
import { GRAPHICS_BUDGETS, PALETTE, type GraphicsQuality } from '../rendering/palette';
import { WIND_TUNNELS, WIND_ZONES, type WorldPoint } from './worldData';

export interface WindVisualsProps {
  wind?: WindState;
  focus?: WorldPoint;
  graphicsQuality?: GraphicsQuality;
  reducedMotion?: boolean;
}

function hash(index: number, salt: number): number {
  return Math.abs(Math.sin(index * 12.9898 + salt * 78.233) * 43758.5453) % 1;
}

export function WindVisuals({
  wind,
  focus = [0, 0, 0],
  graphicsQuality = 'high',
  reducedMotion = false,
}: WindVisualsProps) {
  const points = useRef<Points>(null);
  const count = GRAPHICS_BUDGETS[graphicsQuality].windParticles;
  const direction = useMemo(() => {
    const vector = wind ? new Vector3(wind.direction.x, wind.direction.y, wind.direction.z) : new Vector3(0.76, 0.08, 0.65);
    return vector.lengthSq() > 0 ? vector.normalize() : new Vector3(1, 0, 0);
  }, [wind?.direction.x, wind?.direction.y, wind?.direction.z]);
  const geometry = useMemo(() => {
    const positions = new Float32Array(count * 3);
    for (let index = 0; index < count; index += 1) {
      positions[index * 3] = (hash(index, 1) - 0.5) * 470;
      positions[index * 3 + 1] = 1.5 + hash(index, 2) * 48;
      positions[index * 3 + 2] = (hash(index, 3) - 0.5) * 470;
    }
    const result = new BufferGeometry();
    result.setAttribute('position', new BufferAttribute(positions, 3));
    return result;
  }, [count]);

  useFrame((_, delta) => {
    if (!points.current || reducedMotion) return;
    const attribute = points.current.geometry.getAttribute('position') as BufferAttribute;
    const array = attribute.array as Float32Array;
    const speed = 21 * (wind?.strength ?? 1);
    for (let index = 0; index < count; index += 1) {
      const offset = index * 3;
      array[offset] += direction.x * speed * delta;
      array[offset + 1] += direction.y * speed * delta;
      array[offset + 2] += direction.z * speed * delta;
      if (array[offset] > 235) array[offset] -= 470;
      if (array[offset] < -235) array[offset] += 470;
      if (array[offset + 2] > 235) array[offset + 2] -= 470;
      if (array[offset + 2] < -235) array[offset + 2] += 470;
      if (array[offset + 1] > 50) array[offset + 1] -= 48;
    }
    attribute.needsUpdate = true;
  });

  return (
    <group name="wind-visuals">
      <points ref={points} geometry={geometry} position={focus}>
        <pointsMaterial
          blending={AdditiveBlending}
          color={PALETTE.ivory}
          depthWrite={false}
          opacity={graphicsQuality === 'low' ? 0.32 : 0.5}
          size={graphicsQuality === 'high' ? 0.9 : 0.72}
          sizeAttenuation
          transparent
        />
      </points>
      {WIND_ZONES.map((zone) => (
        <WindSigil key={zone.id} center={zone.center} color={zone.color} direction={zone.direction} radius={zone.radius} />
      ))}
      {WIND_TUNNELS.map((tunnel) => (
        <group key={tunnel.id}>
          <Line
            color={PALETTE.ivory}
            dashed
            dashScale={0.23}
            dashSize={1.3}
            gapSize={1.7}
            opacity={0.26}
            points={tunnel.points.map((point) => [point[0], point[1], point[2]])}
            transparent
            lineWidth={graphicsQuality === 'high' ? 2.1 : 1.2}
          />
          <Line
            color={PALETTE.gold}
            opacity={0.16}
            points={tunnel.points.map((point) => [point[0], point[1] + 0.35, point[2]])}
            transparent
            lineWidth={graphicsQuality === 'high' ? 5 : 3}
          />
        </group>
      ))}
      <WindBanners reducedMotion={reducedMotion} />
    </group>
  );
}

function WindSigil({ center, radius, direction, color }: { center: WorldPoint; radius: number; direction: WorldPoint; color: string }) {
  const yaw = -Math.atan2(direction[2], direction[0]);
  return (
    <group position={[center[0], 0.12, center[2]]} rotation={[0, yaw, 0]}>
      <mesh position={[radius * 0.48, 0, 0]} rotation={[-Math.PI / 2, 0, -Math.PI / 2]} scale={[0.2, radius * 0.48, 1]}>
        <planeGeometry />
        <meshBasicMaterial color={color} depthWrite={false} opacity={0.13} transparent />
      </mesh>
      <mesh position={[radius * 0.82, 0.01, 0]} rotation={[-Math.PI / 2, 0, 0]}>
        <ringGeometry args={[2.5, 3.2, 3]} />
        <meshBasicMaterial color={color} depthWrite={false} opacity={0.32} transparent />
      </mesh>
    </group>
  );
}

const BANNER_LOCATIONS: readonly { position: WorldPoint; yaw: number; color: string }[] = [
  { position: [42, 0, 30], yaw: 0.7, color: PALETTE.coral },
  { position: [-45, 0, -20], yaw: -1, color: PALETTE.gold },
  { position: [101, 0, 88], yaw: 1.5, color: PALETTE.ivory },
  { position: [-127, 2, -96], yaw: -0.2, color: PALETTE.violet },
  { position: [-66, 1, 139], yaw: 2.2, color: PALETTE.coralLight },
  { position: [20, 1, -125], yaw: 0.1, color: PALETTE.gold },
];

function WindBanners({ reducedMotion }: { reducedMotion: boolean }) {
  const group = useRef<Group>(null);
  useFrame(({ clock }) => {
    if (!group.current || reducedMotion) return;
    group.current.children.forEach((banner, index) => {
      const cloth = banner.children[1];
      if (cloth) cloth.rotation.y = Math.sin(clock.elapsedTime * 2.1 + index) * 0.14;
    });
  });

  return (
    <group ref={group}>
      {BANNER_LOCATIONS.map((banner, index) => (
        <group key={`${banner.position[0]}-${banner.position[2]}`} position={banner.position} rotation={[0, banner.yaw, 0]}>
          <mesh position={[0, 3.2, 0]}>
            <cylinderGeometry args={[0.055, 0.09, 6.4, 6]} />
            <meshToonMaterial color={PALETTE.ink} />
          </mesh>
          <mesh position={[1.15, 5.1, 0]} scale={[2.3, 0.72 + (index % 2) * 0.22, 1]}>
            <planeGeometry />
            <meshToonMaterial color={banner.color} side={2} />
          </mesh>
        </group>
      ))}
    </group>
  );
}
