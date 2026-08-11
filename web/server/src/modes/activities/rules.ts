import type { Vec3 } from '../../../../shared/src';

export interface GaleCheckpoint {
  id: string;
  label: string;
  position: Vec3;
  radius: number;
}

export const GALE_RUN_RULES = {
  countdownMs: 3_000,
  maximumDurationMs: 105_000,
  missedCheckpointPenaltyMs: 3_000,
} as const;

export const GALE_RUN_ROUTE: readonly GaleCheckpoint[] = [
  { id: 'hush-gate', label: 'Hush Gate', position: { x: -82, y: 0, z: -78 }, radius: 14 },
  { id: 'needle-turn', label: 'Needle Turn', position: { x: -188, y: 0, z: -42 }, radius: 15 },
  { id: 'violet-teeth', label: 'Violet Teeth', position: { x: -246, y: 0, z: 92 }, radius: 16 },
  { id: 'bellwater', label: 'Bellwater Fall', position: { x: -136, y: 0, z: 208 }, radius: 15 },
  { id: 'sky-script', label: 'Sky Script', position: { x: 24, y: 0, z: 266 }, radius: 17 },
  { id: 'coral-arc', label: 'Coral Arc', position: { x: 178, y: 0, z: 184 }, radius: 16 },
  { id: 'storm-glass', label: 'Storm Glass', position: { x: 244, y: 0, z: 20 }, radius: 15 },
  { id: 'golden-lee', label: 'Golden Lee', position: { x: 134, y: 0, z: -154 }, radius: 16 },
  { id: 'inkwake', label: 'Inkwake', position: { x: -12, y: 0, z: -218 }, radius: 15 },
  { id: 'hush-return', label: 'Hush Return', position: { x: -82, y: 0, z: -78 }, radius: 14 },
] as const;

export const STORM_CROWN_RULES = {
  countdownMs: 3_000,
  durationMs: 45_000,
  pointsPerSecond: 10,
  zoneRadius: 34,
  zoneBase: { x: 114, y: 0.5, z: 86 },
  zoneDriftX: 24,
  zoneDriftZ: 18,
  zonePeriodMs: 13_000,
  gustPeriodMs: 5_000,
  gustWarningMs: 1_000,
  wavePeriodMs: 7_500,
  waveWarningMs: 1_200,
  gustImpulse: 17,
  waveImpulse: 12,
} as const;

export type StormHazardKind = 'gust' | 'wave';
export type StormHazardPhase = 'calm' | 'warning' | 'impact';

export interface StormHazardState {
  kind: StormHazardKind;
  phase: StormHazardPhase;
  sequence: number;
  impactAt: number;
  direction: Vec3;
}

export function stormZoneAt(startedAt: number, now: number): Vec3 {
  const phase = ((now - startedAt) / STORM_CROWN_RULES.zonePeriodMs) * Math.PI * 2;
  return {
    x: STORM_CROWN_RULES.zoneBase.x + Math.sin(phase) * STORM_CROWN_RULES.zoneDriftX,
    y: STORM_CROWN_RULES.zoneBase.y,
    z: STORM_CROWN_RULES.zoneBase.z + Math.sin(phase * 0.7 + 0.8) * STORM_CROWN_RULES.zoneDriftZ,
  };
}

function hazardState(kind: StormHazardKind, startedAt: number, now: number): StormHazardState {
  const period = kind === 'gust' ? STORM_CROWN_RULES.gustPeriodMs : STORM_CROWN_RULES.wavePeriodMs;
  const warning = kind === 'gust' ? STORM_CROWN_RULES.gustWarningMs : STORM_CROWN_RULES.waveWarningMs;
  const elapsed = Math.max(0, now - startedAt);
  const impactNumber = Math.max(1, Math.ceil(elapsed / period));
  const sequence = impactNumber - 1;
  const impactAt = startedAt + impactNumber * period;
  const untilImpact = impactAt - now;
  const angle = sequence * 2.399 + (kind === 'wave' ? 1.2 : 0);
  return {
    kind,
    phase: untilImpact >= 0 && untilImpact <= 80 ? 'impact' : untilImpact > 0 && untilImpact <= warning ? 'warning' : 'calm',
    sequence,
    impactAt,
    direction: { x: Math.cos(angle), y: kind === 'wave' ? 0.28 : 0.08, z: Math.sin(angle) },
  };
}

export function stormHazardsAt(startedAt: number, now: number): readonly StormHazardState[] {
  return [hazardState('gust', startedAt, now), hazardState('wave', startedAt, now)];
}
