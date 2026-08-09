import { describe, expect, it } from 'vitest';
import {
  GRIND_RAILS,
  MINIGAME_ENTRANCES,
  PLAYER_SPAWNS,
  SANCTUARY,
  TRICK_ROUTES,
  WIND_ZONES,
  WORLD_METADATA,
  isInsideSanctuary,
  nearestEntrance,
  windZoneAt,
} from './worldData';

describe('world gameplay metadata', () => {
  it('keeps every player spawn inside the combat-disabled sanctuary', () => {
    expect(SANCTUARY.combatDisabled).toBe(true);
    expect(PLAYER_SPAWNS).toHaveLength(8);
    for (const spawn of PLAYER_SPAWNS) {
      expect(isInsideSanctuary({ x: spawn[0], z: spawn[2] })).toBe(true);
    }
    expect(isInsideSanctuary({ x: SANCTUARY.radius + 0.1, z: 0 })).toBe(false);
  });

  it('publishes one discoverable entrance for every competitive mode', () => {
    expect(new Set(MINIGAME_ENTRANCES.map((entrance) => entrance.mode))).toEqual(
      new Set(['gale-run', 'storm-crown', 'warboard']),
    );
    for (const entrance of MINIGAME_ENTRANCES) {
      expect(nearestEntrance({ x: entrance.position[0], z: entrance.position[2] })?.id).toBe(entrance.id);
    }
    expect(nearestEntrance({ x: 350, z: 350 })).toBeNull();
  });

  it('uses normalized horizontal wind directions and resolves zones', () => {
    for (const zone of WIND_ZONES) {
      expect(Math.hypot(zone.direction[0], zone.direction[2])).toBeCloseTo(1, 1);
      expect(windZoneAt({ x: zone.center[0], z: zone.center[2] }).id).toBe(zone.id);
    }
  });

  it('keeps route and rail endpoints within the authored play space', () => {
    const points = [
      ...TRICK_ROUTES.flatMap((route) => route.points),
      ...GRIND_RAILS.flatMap((rail) => [rail.start, rail.end]),
    ];
    for (const point of points) {
      expect(Math.hypot(point[0], point[2])).toBeLessThan(WORLD_METADATA.radius);
    }
  });

  it('uses unique ids for gameplay interaction targets', () => {
    const ids = [
      ...WORLD_METADATA.windZones.map((item) => item.id),
      ...WORLD_METADATA.windTunnels.map((item) => item.id),
      ...WORLD_METADATA.rails.map((item) => item.id),
      ...WORLD_METADATA.ramps.map((item) => item.id),
      ...WORLD_METADATA.routes.map((item) => item.id),
      ...WORLD_METADATA.routeBeacons.map((item) => item.id),
      ...WORLD_METADATA.minigameEntrances.map((item) => item.id),
      ...WORLD_METADATA.pickupSpawns.map((item) => item.id),
      ...WORLD_METADATA.landmarks.map((item) => item.id),
    ];
    expect(new Set(ids).size).toBe(ids.length);
  });
});
