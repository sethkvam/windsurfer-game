import { useFrame } from '@react-three/fiber';
import {
  CuboidCollider,
  CylinderCollider,
  RigidBody,
  type RapierRigidBody,
} from '@react-three/rapier';
import { useRef } from 'react';
import type { WindState } from '../../../shared/src/index';
import { ToonMaterial } from '../rendering/ToonMaterials';
import type { GraphicsQuality } from '../rendering/palette';
import {
  DEBRIS_SEEDS,
  RAIL_COLLIDERS,
  RAMP_COLLIDERS,
  SANCTUARY_COLLIDER,
  debrisCount,
} from './physicsData';

export interface WorldPhysicsProps {
  graphicsQuality?: GraphicsQuality;
  reducedMotion?: boolean;
  wind?: WindState;
}

/** Must be mounted under the lead-owned `<Physics>` provider. */
export function WorldPhysics({ graphicsQuality = 'high', reducedMotion = false, wind }: WorldPhysicsProps) {
  const bodies = useRef<(RapierRigidBody | null)[]>([]);
  const count = debrisCount(graphicsQuality, reducedMotion);
  const direction = wind?.direction ?? { x: 0.72, y: 0, z: 0.69 };
  const strength = wind?.strength ?? 0.72;

  useFrame((_, delta) => {
    for (let index = 0; index < count; index += 1) {
      const body = bodies.current[index];
      if (!body) continue;
      const position = body.translation();
      if (position.y < -8 || Math.hypot(position.x, position.z) > 185) {
        const seed = DEBRIS_SEEDS[index];
        body.setTranslation({ x: seed.position[0], y: seed.position[1], z: seed.position[2] }, true);
        body.setLinvel({ x: 0, y: 0, z: 0 }, true);
        body.setAngvel({ x: 0, y: 0, z: 0 }, true);
        continue;
      }
      if (!reducedMotion) {
        const flutter = Math.sin((index + 1) * 2.3 + position.x * 0.08) * 0.04;
        body.applyImpulse({
          x: direction.x * strength * delta * 0.17,
          y: (0.04 + flutter) * delta,
          z: direction.z * strength * delta * 0.17,
        }, true);
        body.applyTorqueImpulse({ x: flutter * delta, y: 0.02 * delta, z: -flutter * delta }, true);
      }
    }
  });

  return (
    <group name="world-physics">
      <CylinderCollider
        args={[SANCTUARY_COLLIDER.halfHeight, SANCTUARY_COLLIDER.radius]}
        friction={0.8}
        position={SANCTUARY_COLLIDER.position}
      />
      {[...RAMP_COLLIDERS, ...RAIL_COLLIDERS].map((collider) => (
        <CuboidCollider
          key={collider.id}
          args={[collider.halfExtents[0], collider.halfExtents[1], collider.halfExtents[2]]}
          friction={0.55}
          position={collider.position}
          restitution={0.15}
          rotation={collider.rotation}
        />
      ))}
      {DEBRIS_SEEDS.slice(0, count).map((seed, index) => (
        <RigidBody
          key={seed.id}
          ref={(body) => { bodies.current[index] = body; }}
          angularDamping={1.2}
          canSleep
          colliders="ball"
          friction={0.45}
          gravityScale={reducedMotion ? 0.8 : 0.32}
          linearDamping={0.65}
          position={seed.position}
          restitution={0.52}
        >
          <mesh castShadow={graphicsQuality !== 'low'} scale={seed.scale}>
            <tetrahedronGeometry args={[1, 0]} />
            <ToonMaterial color={seed.color} emissive={seed.color} emissiveIntensity={0.08} />
          </mesh>
        </RigidBody>
      ))}
    </group>
  );
}

