import { useFrame } from '@react-three/fiber';
import { useMemo, useRef } from 'react';
import { AdditiveBlending, Color, DoubleSide, Group, ShaderMaterial, Vector2 } from 'three';
import { GRAPHICS_BUDGETS, PALETTE, type GraphicsQuality } from '../rendering/palette';

const OCEAN_VERTEX = /* glsl */ `
  uniform float uTime;
  uniform float uMotion;
  varying float vWave;
  varying vec2 vUv;
  void main() {
    vUv = uv;
    vec3 p = position;
    float broad = sin((p.x + p.y * 0.35) * 0.035 + uTime * 1.15);
    float chop = cos((p.y - p.x * 0.22) * 0.075 - uTime * 1.7);
    vWave = broad * 0.6 + chop * 0.4;
    p.z += vWave * uMotion;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(p, 1.0);
  }
`;

const OCEAN_FRAGMENT = /* glsl */ `
  uniform vec3 uDeep;
  uniform vec3 uLight;
  uniform vec3 uInk;
  varying float vWave;
  varying vec2 vUv;
  void main() {
    float band = step(-0.15, vWave) * 0.55 + step(0.5, vWave) * 0.45;
    float brush = sin((vUv.x * 1.7 + vUv.y) * 190.0) * 0.025;
    vec3 water = mix(uDeep, uLight, clamp(band + brush, 0.0, 1.0));
    float edgeInk = smoothstep(0.46, 0.5, abs(fract((vUv.x + vUv.y * 0.6) * 23.0) - 0.5));
    water = mix(water, uInk, edgeInk * 0.035);
    gl_FragColor = vec4(water, 0.98);
  }
`;

export interface OceanProps {
  graphicsQuality?: GraphicsQuality;
  reducedMotion?: boolean;
  radius?: number;
}

export function Ocean({ graphicsQuality = 'high', reducedMotion = false, radius = 520 }: OceanProps) {
  const material = useRef<ShaderMaterial>(null);
  const waveGroup = useRef<Group>(null);
  const waveMarks = GRAPHICS_BUDGETS[graphicsQuality].waveMarks;
  const waveSeeds = useMemo(
    () => Array.from({ length: waveMarks }, (_, index) => ({
      x: Math.sin(index * 91.73) * 320,
      z: Math.cos(index * 43.21) * 320,
      scale: 3 + (index % 5) * 1.7,
      phase: index * 0.39,
    })),
    [waveMarks],
  );

  useFrame(({ clock }) => {
    if (material.current) material.current.uniforms.uTime.value = reducedMotion ? 0.7 : clock.elapsedTime;
    if (waveGroup.current && !reducedMotion) {
      waveGroup.current.children.forEach((child, index) => {
        child.position.y = 0.11 + Math.sin(clock.elapsedTime * 1.2 + waveSeeds[index].phase) * 0.08;
      });
    }
  });

  return (
    <group name="ocean">
      <mesh receiveShadow rotation={[-Math.PI / 2, 0, 0]} position={[0, -0.16, 0]}>
        <planeGeometry args={[radius * 2, radius * 2, graphicsQuality === 'low' ? 32 : 72, graphicsQuality === 'low' ? 32 : 72]} />
        <shaderMaterial
          ref={material}
          fragmentShader={OCEAN_FRAGMENT}
          side={DoubleSide}
          uniforms={{
            uTime: { value: 0 },
            uMotion: { value: reducedMotion ? 0.12 : graphicsQuality === 'low' ? 0.42 : 0.8 },
            uDeep: { value: new Color(PALETTE.oceanDark) },
            uLight: { value: new Color(PALETTE.oceanLight) },
            uInk: { value: new Color(PALETTE.ink) },
          }}
          vertexShader={OCEAN_VERTEX}
        />
      </mesh>
      <group ref={waveGroup}>
        {waveSeeds.map((wave, index) => (
          <mesh
            key={`${wave.x}-${wave.z}`}
            position={[wave.x, 0.12, wave.z]}
            rotation={[-Math.PI / 2, 0, index * 0.47]}
            scale={[wave.scale * 2.8, wave.scale, 1]}
          >
            <ringGeometry args={[0.93, 1, 24, 1, 0.15, Math.PI * 0.9]} />
            <meshBasicMaterial
              blending={AdditiveBlending}
              color={index % 4 === 0 ? PALETTE.coralLight : PALETTE.ivory}
              depthWrite={false}
              opacity={index % 4 === 0 ? 0.2 : 0.28}
              side={DoubleSide}
              transparent
            />
          </mesh>
        ))}
      </group>
      <mesh position={[0, -4, 0]} rotation={[-Math.PI / 2, 0, 0]}>
        <planeGeometry args={[radius * 2.2, radius * 2.2]} />
        <meshBasicMaterial color={PALETTE.deepInk} />
      </mesh>
    </group>
  );
}

export function OceanCompass({ direction = [1, 0] }: { direction?: readonly [number, number] }) {
  const normalized = useMemo(() => new Vector2(direction[0], direction[1]).normalize(), [direction]);
  return (
    <group position={[0, 0.04, 0]} rotation={[0, -Math.atan2(normalized.y, normalized.x), 0]}>
      <mesh position={[28, 0, 0]} rotation={[-Math.PI / 2, 0, -Math.PI / 2]} scale={[2.2, 42, 1]}>
        <planeGeometry />
        <meshBasicMaterial color={PALETTE.gold} opacity={0.12} transparent depthWrite={false} />
      </mesh>
    </group>
  );
}
