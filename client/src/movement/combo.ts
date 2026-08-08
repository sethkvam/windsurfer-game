import type { ComboState, TrickEvent, TrickKind } from '../../../shared/src';
import { TUNING } from '../core/tuning';
import { clamp } from './math';
import { MOVEMENT_TUNING } from './movementTuning';

export interface ComboAward {
  combo: ComboState;
  event: TrickEvent;
  earnedScore: number;
}

export function createComboState(): ComboState {
  return { score: 0, multiplier: 1, flow: 0, active: false, lastTrickAt: 0 };
}

export function expireCombo(combo: ComboState, now: number): ComboState {
  if (!combo.active || now - combo.lastTrickAt <= TUNING.combo.timeoutSeconds) return combo;
  return { ...combo, score: 0, multiplier: 1, active: false };
}

export function awardTrick(
  combo: ComboState,
  playerId: string,
  kind: TrickKind,
  value: number,
  label: string,
  now: number,
): ComboAward {
  const current = expireCombo(combo, now);
  const earnedScore = Math.round(value * current.multiplier);
  const next: ComboState = {
    score: current.score + earnedScore,
    multiplier: Math.min(MOVEMENT_TUNING.maximumComboMultiplier, current.multiplier + MOVEMENT_TUNING.comboMultiplierStep),
    flow: clamp(current.flow + value * MOVEMENT_TUNING.flowPerPoint, 0, TUNING.combo.maxFlow),
    active: true,
    lastTrickAt: now,
  };
  return {
    combo: next,
    earnedScore,
    event: { playerId, kind, value, combo: next.score, label, serverTime: now * 1000 },
  };
}
