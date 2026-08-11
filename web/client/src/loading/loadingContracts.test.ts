import { describe, expect, it } from 'vitest';
import { LAZY_ENTRY_CONTRACTS } from './loadingContracts';

describe('lazy game-surface contracts', () => {
  it('keeps networking and session ownership outside render-only chunks', () => {
    for (const contract of Object.values(LAZY_ENTRY_CONTRACTS)) {
      expect(contract.ownsSessionState).toBe(false);
      expect(contract.retryWithoutReload).toBe(true);
    }
  });

  it('does not couple Warboard to open-world Rapier', () => {
    expect(LAZY_ENTRY_CONTRACTS.warboard.requiresOpenWorldPhysics).toBe(false);
    expect(LAZY_ENTRY_CONTRACTS['open-world-physics'].requiresOpenWorldPhysics).toBe(true);
    expect(LAZY_ENTRY_CONTRACTS['gale-run'].requiresOpenWorldPhysics).toBe(true);
    expect(LAZY_ENTRY_CONTRACTS['storm-crown'].requiresOpenWorldPhysics).toBe(true);
  });

  it('defines one independent boundary per requested game surface', () => {
    expect(Object.keys(LAZY_ENTRY_CONTRACTS).sort()).toEqual([
      'gale-run',
      'open-world-physics',
      'storm-crown',
      'warboard',
    ]);
  });
});
