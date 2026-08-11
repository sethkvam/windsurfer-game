import { useLayoutEffect, useRef } from 'react';
import {
  type BufferGeometry,
  DataTexture,
  EdgesGeometry,
  LineSegments,
  Mesh,
  NearestFilter,
  RedFormat,
  type ColorRepresentation,
} from 'three';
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
  const lines = useRef<LineSegments>(null);
  const sourceGeometry = useRef<BufferGeometry | null>(null);
  const sourceThreshold = useRef<number | null>(null);

  useLayoutEffect(() => {
    const lineSegments = lines.current;
    const parent = lineSegments?.parent;
    if (!lineSegments || !(parent instanceof Mesh)) return;
    if (sourceGeometry.current === parent.geometry && sourceThreshold.current === threshold) return;

    // Drei's fat-line Edges implementation uses instanced buffers. When a
    // quality switch replaces a parent's geometry, those buffers can retain
    // the old vertex capacity for one frame and WebGL rejects the draw. Native
    // line segments rebuild directly from the current parent geometry and keep
    // quality changes safe without changing the visual contract.
    const nextGeometry = new EdgesGeometry(parent.geometry, threshold);
    const previousGeometry = lineSegments.geometry;
    lineSegments.geometry = nextGeometry;
    previousGeometry.dispose();
    sourceGeometry.current = parent.geometry;
    sourceThreshold.current = threshold;
  });

  return (
    <lineSegments ref={lines} scale={1.002}>
      <lineBasicMaterial
        color={color}
        depthWrite={false}
        opacity={opacity}
        transparent={opacity < 1}
      />
    </lineSegments>
  );
}
