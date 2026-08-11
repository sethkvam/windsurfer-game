import { useEffect, useMemo } from 'react';
import { BufferGeometry, Line, LineBasicMaterial, Vector3 } from 'three';

export interface BrushLineProps {
  points: readonly (readonly [number, number, number])[];
  color: string;
  opacity?: number;
  yOffset?: number;
}

/** A stable, one-pixel world stroke that avoids Line2's instanced buffers during live quality changes. */
export function BrushLine({ points, color, opacity = 1, yOffset = 0 }: BrushLineProps) {
  const geometry = useMemo(
    () => new BufferGeometry().setFromPoints(points.map((point) => new Vector3(point[0], point[1] + yOffset, point[2]))),
    [points, yOffset],
  );
  const material = useMemo(
    () => new LineBasicMaterial({ color, opacity, transparent: opacity < 1, depthWrite: opacity >= 1 }),
    [color, opacity],
  );
  const line = useMemo(() => new Line(geometry, material), [geometry, material]);

  useEffect(() => () => {
    geometry.dispose();
    material.dispose();
  }, [geometry, material]);

  return <primitive object={line} />;
}
