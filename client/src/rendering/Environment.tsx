import { Color } from 'three';
import { GRAPHICS_BUDGETS, PALETTE, type GraphicsQuality } from './palette';

export interface EnvironmentProps {
  graphicsQuality?: GraphicsQuality;
  stormAmount?: number;
}

export function Environment({ graphicsQuality = 'high', stormAmount = 0.2 }: EnvironmentProps) {
  const shadows = GRAPHICS_BUDGETS[graphicsQuality].shadows;
  const sky = new Color(PALETTE.sky).lerp(new Color(PALETTE.storm), Math.min(1, Math.max(0, stormAmount)) * 0.48);

  return (
    <>
      <color attach="background" args={[sky]} />
      <fog attach="fog" args={[PALETTE.mist, 145, 690]} />
      <hemisphereLight args={[PALETTE.ivory, PALETTE.oceanDark, 1.65]} />
      <directionalLight
        castShadow={shadows}
        color="#ffe7bd"
        intensity={2.5}
        position={[115, 190, 70]}
        shadow-mapSize-height={graphicsQuality === 'high' ? 2048 : 1024}
        shadow-mapSize-width={graphicsQuality === 'high' ? 2048 : 1024}
        shadow-camera-bottom={-230}
        shadow-camera-far={620}
        shadow-camera-left={-230}
        shadow-camera-right={230}
        shadow-camera-top={230}
      />
      <directionalLight color={PALETTE.violet} intensity={0.72} position={[-130, 45, -170]} />
    </>
  );
}

