import { useFrame } from '@react-three/fiber';
import { useMemo, useRef } from 'react';
import type { Group } from 'three';
import type { MatchState } from '../../../../shared/src';
import { STORM_CROWN_RULES, stormHazardsAt, stormZoneAt } from '../../../../server/src/modes/activities/rules';

export interface StormCrownSceneProps {
  match: MatchState;
  serverTime: number;
  reducedMotion?: boolean;
}

export function StormCrownScene({ match, serverTime, reducedMotion = false }: StormCrownSceneProps) {
  const zone = useRef<Group>(null);
  const startedAt = match.startedAt ?? serverTime;
  const center = stormZoneAt(startedAt, serverTime);
  const hazards = useMemo(() => stormHazardsAt(startedAt, serverTime), [serverTime, startedAt]);
  const warning = hazards.find((hazard) => hazard.phase === 'warning' || hazard.phase === 'impact');
  useFrame(({ clock }, dt) => {
    if (!zone.current) return;
    const blend = reducedMotion ? 1 : 1 - Math.exp(-dt * 5);
    zone.current.position.x += (center.x - zone.current.position.x) * blend;
    zone.current.position.z += (center.z - zone.current.position.z) * blend;
    zone.current.position.y = center.y + (reducedMotion ? 0 : Math.sin(clock.elapsedTime * 1.8) * 0.35);
    if (!reducedMotion) zone.current.rotation.z = Math.sin(clock.elapsedTime * 0.7) * 0.025;
  });
  if (match.mode !== 'storm-crown') return null;
  const warningColor = warning?.kind === 'gust' ? '#ef625d' : warning?.kind === 'wave' ? '#9174cf' : '#d6b966';
  return (
    <group name="storm-crown-arena">
      <group ref={zone} position={[center.x, center.y, center.z]}>
        <mesh rotation={[-Math.PI / 2, 0, 0]}>
          <circleGeometry args={[STORM_CROWN_RULES.zoneRadius, 48]} />
          <meshToonMaterial color="#2d657b" emissive={warningColor} emissiveIntensity={warning ? 0.72 : 0.24} transparent opacity={0.26} depthWrite={false} />
        </mesh>
        <mesh rotation={[Math.PI / 2, 0, 0]} position={[0, 0.2, 0]}>
          <torusGeometry args={[STORM_CROWN_RULES.zoneRadius, warning ? 1.2 : 0.65, 8, 64]} />
          <meshToonMaterial color={warningColor} emissive={warningColor} emissiveIntensity={warning ? 1.4 : 0.5} />
        </mesh>
        <mesh position={[0, 9, 0]} rotation={[0, 0, Math.PI / 4]}>
          <torusGeometry args={[3.4, 0.7, 6, 4]} />
          <meshToonMaterial color="#eadcaf" emissive="#7953a6" emissiveIntensity={0.8} />
        </mesh>
        {warning && <HazardWarning kind={warning.kind} direction={[warning.direction.x, warning.direction.y, warning.direction.z]} />}
      </group>
    </group>
  );
}

function HazardWarning({ kind, direction }: { kind: 'gust' | 'wave'; direction: [number, number, number] }) {
  const angle = Math.atan2(direction[0], direction[2]);
  return (
    <group rotation={[0, angle, 0]}>
      {[0, 1, 2].map((index) => (
        <mesh key={index} position={[0, 0.4 + index * 0.15, -22 + index * 9]} rotation={[Math.PI / 2, 0, 0]}>
          <torusGeometry args={[8 + index * 3, 0.35, 5, 28]} />
          <meshBasicMaterial color={kind === 'gust' ? '#ef625d' : '#9c80e3'} transparent opacity={0.55 - index * 0.1} />
        </mesh>
      ))}
    </group>
  );
}
