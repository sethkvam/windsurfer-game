import type {} from '@react-three/fiber';
import type { ProjectileState, WeaponId } from '../../../shared/src/index';

interface WeaponModelProps {
  weapon: WeaponId;
  color?: string;
}

export function WeaponModel({ weapon, color = '#f25f5c' }: WeaponModelProps) {
  if (weapon === 'zephyr-rifle') {
    return (
      <group rotation={[0, 0, -0.08]}>
        <mesh castShadow><boxGeometry args={[0.14, 0.18, 1.3]} /><meshToonMaterial color="#e9e1cc" /></mesh>
        <mesh position={[0, 0.02, 0.58]} castShadow><coneGeometry args={[0.12, 0.44, 5]} /><meshToonMaterial color={color} /></mesh>
        <mesh position={[0, -0.16, -0.25]} rotation={[0.2, 0, 0]}><boxGeometry args={[0.11, 0.4, 0.16]} /><meshToonMaterial color="#1b1720" /></mesh>
      </group>
    );
  }
  if (weapon === 'coral-scatter') {
    return (
      <group>
        <mesh castShadow><cylinderGeometry args={[0.18, 0.25, 0.92, 7]} /><meshToonMaterial color={color} /></mesh>
        <mesh position={[0, 0.51, 0]}><torusGeometry args={[0.2, 0.055, 5, 8]} /><meshToonMaterial color="#d9b560" /></mesh>
        <mesh position={[0, -0.48, 0]}><coneGeometry args={[0.22, 0.4, 6]} /><meshToonMaterial color="#26202d" /></mesh>
      </group>
    );
  }
  return (
    <group>
      <mesh castShadow><icosahedronGeometry args={[0.3, 1]} /><meshToonMaterial color="#6652b8" emissive="#241f50" emissiveIntensity={0.55} /></mesh>
      <mesh rotation={[Math.PI / 2, 0, 0]}><torusGeometry args={[0.42, 0.035, 5, 16]} /><meshToonMaterial color="#d9b560" /></mesh>
    </group>
  );
}

export function ProjectileVisuals({ projectiles }: { projectiles: ProjectileState[] }) {
  return projectiles.map((projectile) => (
    <group key={projectile.id} position={[projectile.position.x, projectile.position.y, projectile.position.z]}>
      <mesh>
        <icosahedronGeometry args={[0.46, 1]} />
        <meshToonMaterial color="#816de0" emissive="#372879" emissiveIntensity={0.8} />
      </mesh>
      <mesh scale={1.7}>
        <sphereGeometry args={[0.45, 8, 6]} />
        <meshBasicMaterial color="#c8bbff" transparent opacity={0.16} depthWrite={false} />
      </mesh>
    </group>
  ));
}
