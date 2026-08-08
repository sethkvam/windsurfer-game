import { Edges } from '@react-three/drei';
import { DataTexture, NearestFilter, RedFormat, type ColorRepresentation } from 'three';
import { PALETTE } from './palette';

export interface ToonMaterialProps {
  color: ColorRepresentation;
  emissive?: ColorRepresentation;
  emissiveIntensity?: number;
  opacity?: number;
  transparent?: boolean;
}

const TOON_GRADIENT = new DataTexture(new Uint8Array([46, 154, 255]), 3, 1, RedFormat);
TOON_GRADIENT.minFilter = NearestFilter;
TOON_GRADIENT.magFilter = NearestFilter;
TOON_GRADIENT.needsUpdate = true;

export function ToonMaterial({
  color,
  emissive = PALETTE.deepInk,
  emissiveIntensity = 0,
  opacity = 1,
  transparent = opacity < 1,
}: ToonMaterialProps) {
  return (
    <meshToonMaterial
      color={color}
      emissive={emissive}
      emissiveIntensity={emissiveIntensity}
      gradientMap={TOON_GRADIENT}
      opacity={opacity}
      transparent={transparent}
    />
  );
}

export interface InkEdgesProps {
  color?: string;
  opacity?: number;
  threshold?: number;
}

export function InkEdges({ color = PALETTE.ink, opacity = 0.7, threshold = 18 }: InkEdgesProps) {
  return <Edges color={color} opacity={opacity} threshold={threshold} transparent scale={1.002} />;
}
