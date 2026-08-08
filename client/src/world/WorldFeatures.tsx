import { Billboard, Html, Line } from '@react-three/drei';
import { useFrame } from '@react-three/fiber';
import { useMemo, useRef } from 'react';
import { Group, Quaternion, Vector3 } from 'three';
import type { MinigameKind, PickupState } from '../../../shared/src';
import { InkEdges, ToonMaterial } from '../rendering/ToonMaterials';
import { PALETTE, type GraphicsQuality } from '../rendering/palette';
import {
  GRIND_RAILS,
  MINIGAME_ENTRANCES,
  PICKUP_SPAWNS,
  RAMPS,
  TRICK_ROUTES,
  type MinigameEntranceDefinition,
  type RailDefinition,
  type WorldPoint,
} from './worldData';

export interface WorldFeaturesProps {
  graphicsQuality?: GraphicsQuality;
  reducedMotion?: boolean;
  pickups?: readonly PickupState[];
  showRouteGuides?: boolean;
  onEnterMode?: (mode: Exclude<MinigameKind, 'open-world'>) => void;
}

export function WorldFeatures({
  graphicsQuality = 'high',
  reducedMotion = false,
  pickups,
  showRouteGuides = true,
  onEnterMode,
}: WorldFeaturesProps) {
  return (
    <group name="world-features">
      {RAMPS.map((ramp) => (
        <group key={ramp.id} name={ramp.id} position={ramp.position} rotation={[0, ramp.rotationY, 0]} scale={ramp.scale}>
          <mesh castShadow={graphicsQuality !== 'low'} receiveShadow rotation={[-0.22, 0, 0]}>
            <boxGeometry args={[1, 0.24, 1]} />
            <ToonMaterial color={PALETTE.warmIvory} />
            <InkEdges />
          </mesh>
          <mesh position={[0, 0.14, -0.35]} rotation={[-Math.PI / 2, 0, 0]} scale={[0.08, 0.45, 1]}>
            <planeGeometry />
            <meshBasicMaterial color={PALETTE.coral} />
          </mesh>
        </group>
      ))}
      {GRIND_RAILS.map((rail) => (
        <GrindRail key={rail.id} rail={rail} />
      ))}
      {showRouteGuides && TRICK_ROUTES.map((route) => (
        <group key={route.id} name={route.id}>
          <Line
            color={route.color}
            dashed
            dashScale={0.3}
            dashSize={1.2}
            gapSize={2.4}
            opacity={0.28}
            points={route.points.map((point) => [point[0], point[1] + 0.15, point[2]])}
            transparent
            lineWidth={graphicsQuality === 'high' ? 2 : 1}
          />
          {route.points.slice(1, -1).map((point, index) => (
            <mesh key={`${point[0]}-${point[2]}`} position={[point[0], point[1] + 0.2, point[2]]} rotation={[-Math.PI / 2, 0, index * 0.5]}>
              <ringGeometry args={[1.4, 1.75, 3]} />
              <meshBasicMaterial color={route.color} opacity={0.45} transparent />
            </mesh>
          ))}
        </group>
      ))}
      {MINIGAME_ENTRANCES.map((entrance) => (
        <MinigameEntrance key={entrance.id} entrance={entrance} onEnterMode={onEnterMode} reducedMotion={reducedMotion} />
      ))}
      <PickupMarkers pickups={pickups} reducedMotion={reducedMotion} />
      <LaunchPoint position={[26, 4, -151]} yaw={2.75} />
      <LaunchPoint position={[-188, 7, 42]} yaw={1.1} />
      <LaunchPoint position={[102, 3, 199]} yaw={-0.7} />
    </group>
  );
}

function GrindRail({ rail }: { rail: RailDefinition }) {
  const geometry = useMemo(() => {
    const start = new Vector3(...rail.start);
    const end = new Vector3(...rail.end);
    const direction = end.clone().sub(start);
    const midpoint = start.clone().add(end).multiplyScalar(0.5);
    const quaternion = new Quaternion().setFromUnitVectors(new Vector3(0, 1, 0), direction.clone().normalize());
    return { midpoint, quaternion, length: direction.length() };
  }, [rail.end, rail.start]);
  return (
    <group name={rail.id}>
      <mesh position={geometry.midpoint} quaternion={geometry.quaternion}>
        <cylinderGeometry args={[rail.magical ? 0.21 : 0.28, rail.magical ? 0.12 : 0.28, geometry.length, 7]} />
        <ToonMaterial
          color={rail.magical ? PALETTE.gold : PALETTE.coral}
          emissive={rail.magical ? PALETTE.gold : PALETTE.coral}
          emissiveIntensity={rail.magical ? 1.15 : 0.2}
        />
        <InkEdges opacity={0.55} />
      </mesh>
      {[rail.start, rail.end].map((position) => (
        <mesh key={`${position[0]}-${position[2]}`} position={[position[0], position[1] * 0.5, position[2]]}>
          <cylinderGeometry args={[0.34, 0.56, Math.max(1, position[1]), 6]} />
          <ToonMaterial color={PALETTE.ink} />
        </mesh>
      ))}
    </group>
  );
}

function MinigameEntrance({
  entrance,
  reducedMotion,
  onEnterMode,
}: {
  entrance: MinigameEntranceDefinition;
  reducedMotion: boolean;
  onEnterMode?: (mode: MinigameEntranceDefinition['mode']) => void;
}) {
  const group = useRef<Group>(null);
  useFrame(({ clock }, delta) => {
    if (!group.current || reducedMotion) return;
    group.current.rotation.y += delta * 0.36;
    group.current.position.y = entrance.position[1] + Math.sin(clock.elapsedTime * 1.25 + entrance.position[0]) * 0.28;
  });
  const color = entrance.mode === 'gale-run' ? PALETTE.oceanLight : entrance.mode === 'storm-crown' ? PALETTE.violet : PALETTE.gold;
  return (
    <group
      ref={group}
      name={entrance.id}
      position={entrance.position}
      onClick={(event) => {
        event.stopPropagation();
        onEnterMode?.(entrance.mode);
      }}
    >
      <mesh rotation={[Math.PI / 2, 0, 0]}>
        <torusGeometry args={[5.2, 0.38, 7, 28]} />
        <ToonMaterial color={color} emissive={color} emissiveIntensity={0.85} />
        <InkEdges />
      </mesh>
      <mesh rotation={[0, 0, Math.PI / 4]}>
        <octahedronGeometry args={[1.25, 0]} />
        <ToonMaterial color={PALETTE.ivory} emissive={color} emissiveIntensity={0.4} />
        <InkEdges />
      </mesh>
      <Html center distanceFactor={24} position={[0, 7.2, 0]} style={{ pointerEvents: 'none' }}>
        <div
          style={{
            background: 'rgba(7,17,25,.82)',
            border: `1px solid ${color}`,
            color: '#f5eedb',
            fontFamily: 'ui-sans-serif, system-ui',
            letterSpacing: '.04em',
            minWidth: 130,
            padding: '7px 9px',
            textAlign: 'center',
            whiteSpace: 'nowrap',
          }}
        >
          <strong style={{ display: 'block', fontFamily: 'Georgia, serif', fontSize: 16 }}>{entrance.name}</strong>
          <small style={{ color: '#c8d9cf' }}>{entrance.prompt}</small>
        </div>
      </Html>
    </group>
  );
}

function PickupMarkers({ pickups, reducedMotion }: { pickups?: readonly PickupState[]; reducedMotion: boolean }) {
  const visiblePickups = pickups
    ? pickups.filter((pickup) => pickup.active).map((pickup) => ({
        id: pickup.id,
        kind: pickup.kind,
        position: [pickup.position.x, pickup.position.y, pickup.position.z] as WorldPoint,
      }))
    : PICKUP_SPAWNS;
  return (
    <group name="pickup-markers">
      {visiblePickups.map((spawn, index) => (
        <PickupMarker key={spawn.id} index={index} kind={spawn.kind} position={spawn.position} reducedMotion={reducedMotion} />
      ))}
    </group>
  );
}

function PickupMarker({ position, kind, index, reducedMotion }: { position: WorldPoint; kind: string; index: number; reducedMotion: boolean }) {
  const group = useRef<Group>(null);
  useFrame(({ clock }, delta) => {
    if (!group.current || reducedMotion) return;
    group.current.rotation.y += delta * 0.7;
    group.current.position.y = position[1] + Math.sin(clock.elapsedTime * 1.8 + index) * 0.22;
  });
  const color = kind === 'health' ? PALETTE.coral : kind === 'ammo' ? PALETTE.gold : kind === 'tailwind' ? PALETTE.oceanLight : PALETTE.ivory;
  return (
    <group ref={group} name={`pickup-${kind}`} position={position}>
      <mesh castShadow>
        {kind === 'health' ? <octahedronGeometry args={[0.8, 0]} /> : kind === 'ammo' ? <cylinderGeometry args={[0.5, 0.7, 1.4, 6]} /> : <dodecahedronGeometry args={[0.8, 0]} />}
        <ToonMaterial color={color} emissive={color} emissiveIntensity={0.65} />
        <InkEdges />
      </mesh>
      <Billboard position={[0, -0.85, 0]}>
        <mesh rotation={[0, 0, Math.PI / 4]}>
          <ringGeometry args={[0.85, 1, 4]} />
          <meshBasicMaterial color={color} opacity={0.42} transparent />
        </mesh>
      </Billboard>
    </group>
  );
}

function LaunchPoint({ position, yaw }: { position: WorldPoint; yaw: number }) {
  return (
    <group position={position} rotation={[0, yaw, 0]}>
      <mesh rotation={[-0.23, 0, 0]} scale={[8, 1.2, 13]}>
        <boxGeometry />
        <ToonMaterial color={PALETTE.ivory} />
        <InkEdges />
      </mesh>
      <mesh position={[0, 1, -4]} rotation={[-Math.PI / 2, 0, 0]} scale={[2.2, 4, 1]}>
        <planeGeometry />
        <meshBasicMaterial color={PALETTE.coral} />
      </mesh>
    </group>
  );
}
