import { describe, expect, it } from 'vitest';
import { runAdverseMovementNetwork } from '../server/src/game/movement/networkHarness';

describe.each([75, 150, 250])('deterministic adverse movement network at %d ms', (latencyMs) => {
  it('keeps local response immediate and reconciliation corrections bounded', () => {
    const metrics = runAdverseMovementNetwork({
      seed: 0x51a7 + latencyMs,
      latencyMs,
      jitterMs: Math.max(8, latencyMs * 0.18),
      lossRate: 0.035,
      duplicationRate: 0.08,
      reorderingRate: 0.12,
      durationSeconds: 12,
    });
    expect(metrics.localResponseMs).toBeLessThanOrEqual(1000 / 60);
    expect(metrics.deliveredSnapshots).toBeGreaterThan(150);
    expect(metrics.maxCorrection).toBeLessThan(18);
    expect(metrics.p95Correction).toBeLessThan(10);
    expect(metrics.finalPredictionError).toBeLessThan(12);
    expect(metrics.acceptedInputs).toBe(metrics.uniqueAcceptedInputs);
    expect(metrics.staleOrDuplicateInputs).toBeGreaterThan(0);
  });
});
