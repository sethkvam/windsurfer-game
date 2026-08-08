import { useMemo } from 'react';
import { Euler } from 'three';
import { InkEdges, ToonMaterial } from '../rendering/ToonMaterials';
import { GRAPHICS_BUDGETS, PALETTE, type GraphicsQuality } from '../rendering/palette';
import type { WorldPoint } from './worldData';

interface TerrainProps {
  graphicsQuality?: GraphicsQuality;
}

const BEACHES: readonly { position: WorldPoint; scale: WorldPoint; rotation: number }[] = [
  { position: [79, -1.3, 38], scale: [82, 5, 56], rotation: 0.22 },
  { position: [-79, -1.6, 63], scale: [71, 5, 56], rotation: -0.42 },
  { position: [40, -1.5, -88], scale: [73, 5, 58], rotation: 0.55 },
  { position: [-63, -1.5, -80], scale: [62, 5, 48], rotation: -0.35 },
  { position: [28, -1.7, 112], scale: [57, 4, 80], rotation: 0.16 },
];

const ROCKS: readonly { position: WorldPoint; scale: WorldPoint; rotation: WorldPoint; color?: string }[] = [
  { position: [-191, 14, 37], scale: [35, 28, 49], rotation: [0.1, 0.5, -0.08] },
  { position: [-225, 20, 22], scale: [27, 43, 29], rotation: [0.2, -0.2, 0.09] },
  { position: [-174, 9, 68], scale: [30, 22, 25], rotation: [-0.2, 0.1, 0.12] },
  { position: [-43, 20, -203], scale: [47, 35, 31], rotation: [0.12, -0.4, 0.03] },
  { position: [-5, 12, -201], scale: [30, 24, 39], rotation: [0.1, 0.6, -0.1] },
  { position: [175, 9, 10], scale: [35, 24, 36], rotation: [0.2, 0.1, 0.14], color: PALETTE.coral },
  { position: [203, 7, 29], scale: [24, 20, 25], rotation: [-0.15, 0.3, -0.1], color: PALETTE.coralLight },
  { position: [76, 5, 202], scale: [24, 17, 42], rotation: [0.08, 0.8, 0.2], color: PALETTE.coral },
  { position: [122, 3, 208], scale: [22, 13, 31], rotation: [0.12, -0.3, -0.15], color: PALETTE.coralLight },
  { position: [169, 16, 60], scale: [24, 37, 20], rotation: [-0.08, 0.1, -0.05] },
  { position: [169, 17, 92], scale: [26, 39, 22], rotation: [0.1, -0.2, 0.06] },
];

export function IslandTerrain({ graphicsQuality = 'high' }: TerrainProps) {
  const shadows = GRAPHICS_BUDGETS[graphicsQuality].shadows;
  return (
    <group name="island-terrain">
      {BEACHES.map((beach, index) => (
        <mesh
          castShadow={shadows}
          receiveShadow
          key={`${beach.position[0]}-${beach.position[2]}`}
          position={beach.position}
          rotation={[0, beach.rotation, 0]}
          scale={beach.scale}
        >
          <cylinderGeometry args={[1, 1.08, 1, 10]} />
          <ToonMaterial color={index % 2 ? PALETTE.warmIvory : PALETTE.ivory} />
          <InkEdges opacity={0.32} threshold={22} />
        </mesh>
      ))}
      {ROCKS.map((rock, index) => (
        <Rock key={`${rock.position[0]}-${rock.position[2]}`} {...rock} detail={graphicsQuality === 'low' ? 0 : 1} castShadow={shadows} color={rock.color ?? (index % 3 === 0 ? PALETTE.storm : PALETTE.ink)} />
      ))}
      <Sanctuary castShadow={shadows} />
      <HushArch castShadow={shadows} />
      <InkCourt castShadow={shadows} />
      <CoralCave castShadow={shadows} />
      <BellwaterFall castShadow={shadows} />
      <LanternGrove castShadow={shadows} graphicsQuality={graphicsQuality} />
    </group>
  );
}

function Rock({
  position,
  scale,
  rotation,
  color,
  detail,
  castShadow,
}: {
  position: WorldPoint;
  scale: WorldPoint;
  rotation: WorldPoint;
  color: string;
  detail: number;
  castShadow: boolean;
}) {
  return (
    <mesh castShadow={castShadow} receiveShadow position={position} rotation={rotation} scale={scale}>
      <dodecahedronGeometry args={[1, detail]} />
      <ToonMaterial color={color} />
      <InkEdges opacity={0.65} threshold={14} />
    </mesh>
  );
}

function Sanctuary({ castShadow }: { castShadow: boolean }) {
  return (
    <group name="stillwater-sanctuary">
      <mesh receiveShadow position={[0, -0.45, 0]}>
        <cylinderGeometry args={[52, 56, 1.1, 48]} />
        <ToonMaterial color={PALETTE.ivory} />
        <InkEdges opacity={0.28} threshold={25} />
      </mesh>
      <mesh position={[0, 0.13, 0]} rotation={[-Math.PI / 2, 0, 0]}>
        <ringGeometry args={[45.5, 47, 64]} />
        <meshBasicMaterial color={PALETTE.gold} opacity={0.7} transparent />
      </mesh>
      <mesh position={[0, 0.12, 0]} rotation={[-Math.PI / 2, 0, 0]}>
        <ringGeometry args={[49.5, 50, 64]} />
        <meshBasicMaterial color={PALETTE.oceanLight} opacity={0.45} transparent />
      </mesh>
      {Array.from({ length: 8 }, (_, index) => {
        const angle = (index / 8) * Math.PI * 2;
        return (
          <group key={angle} position={[Math.cos(angle) * 33, 0, Math.sin(angle) * 33]} rotation={[0, -angle, 0]}>
            <mesh castShadow={castShadow} position={[-2.2, 4, 0]}>
              <cylinderGeometry args={[0.65, 1, 8, 7]} />
              <ToonMaterial color={PALETTE.warmIvory} />
              <InkEdges opacity={0.4} />
            </mesh>
            <mesh castShadow={castShadow} position={[2.2, 4, 0]}>
              <cylinderGeometry args={[0.65, 1, 8, 7]} />
              <ToonMaterial color={PALETTE.warmIvory} />
              <InkEdges opacity={0.4} />
            </mesh>
            <mesh castShadow={castShadow} position={[0, 7.75, 0]} rotation={[0, 0, Math.PI / 2]}>
              <cylinderGeometry args={[0.6, 0.6, 5, 7]} />
              <ToonMaterial color={PALETTE.ivory} />
            </mesh>
          </group>
        );
      })}
      <mesh position={[0, 3.8, 0]}>
        <octahedronGeometry args={[2.4, 0]} />
        <ToonMaterial color={PALETTE.gold} emissive={PALETTE.gold} emissiveIntensity={1.6} />
        <pointLight color={PALETTE.gold} distance={45} intensity={5} />
      </mesh>
    </group>
  );
}

function HushArch({ castShadow }: { castShadow: boolean }) {
  return (
    <group name="hush-arch" position={[169, 0, 60]} rotation={[0, 0.2, 0]}>
      <mesh castShadow={castShadow} position={[-15, 18, 0]} scale={[5, 20, 7]}>
        <dodecahedronGeometry args={[1, 0]} />
        <ToonMaterial color={PALETTE.ivory} />
        <InkEdges />
      </mesh>
      <mesh castShadow={castShadow} position={[15, 18, 0]} scale={[5, 20, 7]}>
        <dodecahedronGeometry args={[1, 0]} />
        <ToonMaterial color={PALETTE.ivory} />
        <InkEdges />
      </mesh>
      <mesh castShadow={castShadow} position={[0, 35, 0]} rotation={[Math.PI / 2, 0, 0]} scale={[19, 8, 19]}>
        <torusGeometry args={[1, 0.25, 7, 20, Math.PI]} />
        <ToonMaterial color={PALETTE.warmIvory} />
        <InkEdges />
      </mesh>
    </group>
  );
}

function InkCourt({ castShadow }: { castShadow: boolean }) {
  const columns = useMemo(() => Array.from({ length: 9 }, (_, index) => ({
    x: (index % 3) * 13 - 13,
    z: Math.floor(index / 3) * 13 - 13,
    height: 6 + ((index * 7) % 5) * 2,
  })), []);
  return (
    <group name="ink-court" position={[-92, 1, 119]} rotation={[0, -0.18, 0]}>
      <mesh receiveShadow position={[0, -0.7, 0]} scale={[35, 1.8, 35]}>
        <cylinderGeometry args={[1, 1.05, 1, 8]} />
        <ToonMaterial color={PALETTE.storm} />
        <InkEdges />
      </mesh>
      {columns.map((column, index) => (
        <mesh key={`${column.x}-${column.z}`} castShadow={castShadow} position={[column.x, column.height / 2, column.z]} rotation={[0, index * 0.31, index % 2 ? 0.03 : -0.05]}>
          <cylinderGeometry args={[1.3, 1.8, column.height, 6]} />
          <ToonMaterial color={index === 4 ? PALETTE.gold : PALETTE.ivory} />
          <InkEdges />
        </mesh>
      ))}
    </group>
  );
}

function CoralCave({ castShadow }: { castShadow: boolean }) {
  return (
    <group name="coral-mouth-cave" position={[174, 1, 11]} rotation={[0, -0.6, 0]}>
      <mesh castShadow={castShadow} rotation={[Math.PI / 2, 0, 0]} scale={[16, 13, 18]}>
        <torusGeometry args={[1, 0.42, 7, 14, Math.PI * 1.65]} />
        <ToonMaterial color={PALETTE.coral} />
        <InkEdges />
      </mesh>
      <mesh position={[0, 8, -2]} scale={[11, 9, 1]}>
        <circleGeometry args={[1, 18]} />
        <meshBasicMaterial color={PALETTE.deepInk} />
      </mesh>
    </group>
  );
}

function BellwaterFall({ castShadow }: { castShadow: boolean }) {
  return (
    <group name="bellwater-fall" position={[-35, 0, -205]}>
      <mesh castShadow={castShadow} position={[0, 24, -2]} scale={[28, 14, 18]}>
        <dodecahedronGeometry args={[1, 1]} />
        <ToonMaterial color={PALETTE.storm} />
        <InkEdges />
      </mesh>
      <mesh position={[0, 13, 15]} scale={[11, 26, 1]}>
        <planeGeometry />
        <meshBasicMaterial color={PALETTE.oceanLight} opacity={0.62} transparent depthWrite={false} />
      </mesh>
      <mesh position={[0, 1.2, 17]} rotation={[-Math.PI / 2, 0, 0]} scale={[17, 9, 1]}>
        <circleGeometry args={[1, 24]} />
        <meshBasicMaterial color={PALETTE.ivory} opacity={0.5} transparent depthWrite={false} />
      </mesh>
    </group>
  );
}

function LanternGrove({ castShadow, graphicsQuality }: { castShadow: boolean; graphicsQuality: GraphicsQuality }) {
  const count = graphicsQuality === 'low' ? 12 : 24;
  return (
    <group name="lantern-grove" position={[0, 0, 105]}>
      {Array.from({ length: count }, (_, index) => {
        const angle = index * 2.399;
        const radius = 7 + (index % 6) * 4.1;
        const height = 4 + (index % 4) * 1.7;
        const position: WorldPoint = [Math.cos(angle) * radius, height / 2, Math.sin(angle) * radius];
        return (
          <group key={index} position={position} rotation={new Euler(0, angle, index % 2 ? 0.06 : -0.06)}>
            <mesh castShadow={castShadow}>
              <cylinderGeometry args={[0.24, 0.5, height, 6]} />
              <ToonMaterial color={PALETTE.ink} />
            </mesh>
            <mesh position={[0, height * 0.44, 0]} scale={[1.7, 2.5, 1.2]}>
              <octahedronGeometry args={[1, 0]} />
              <ToonMaterial color={index % 3 === 0 ? PALETTE.coral : PALETTE.gold} emissive={index % 3 === 0 ? PALETTE.coral : PALETTE.gold} emissiveIntensity={0.32} />
            </mesh>
          </group>
        );
      })}
    </group>
  );
}

