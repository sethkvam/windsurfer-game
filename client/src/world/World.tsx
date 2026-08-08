import type { WindState } from '../../../shared/src';
import { Environment } from '../rendering/Environment';
import type { GraphicsQuality } from '../rendering/palette';
import { IslandTerrain } from './IslandTerrain';
import { Ocean } from './Ocean';
import { WindVisuals } from './WindVisuals';
import { WorldFeatures, type WorldFeaturesProps } from './WorldFeatures';
import { WORLD_METADATA, type WorldPoint } from './worldData';

export interface WorldProps extends WorldFeaturesProps {
  wind?: WindState;
  playerFocus?: WorldPoint;
  graphicsQuality?: GraphicsQuality;
  reducedMotion?: boolean;
  stormAmount?: number;
}

export function World({
  wind,
  playerFocus = [0, 0, 0],
  graphicsQuality = 'high',
  reducedMotion = false,
  stormAmount,
  pickups,
  showRouteGuides = true,
  onEnterMode,
}: WorldProps) {
  return (
    <group name="windfall-world">
      <Environment
        graphicsQuality={graphicsQuality}
        stormAmount={stormAmount ?? Math.max(0.12, Math.min(0.82, ((wind?.strength ?? 1) - 0.55) * 0.45))}
      />
      <Ocean graphicsQuality={graphicsQuality} radius={WORLD_METADATA.radius + 190} reducedMotion={reducedMotion} />
      <IslandTerrain graphicsQuality={graphicsQuality} />
      <WorldFeatures
        graphicsQuality={graphicsQuality}
        onEnterMode={onEnterMode}
        pickups={pickups}
        reducedMotion={reducedMotion}
        showRouteGuides={showRouteGuides}
      />
      <WindVisuals
        focus={playerFocus}
        graphicsQuality={graphicsQuality}
        reducedMotion={reducedMotion}
        wind={wind}
      />
    </group>
  );
}

