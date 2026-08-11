export type LazyEntryId = 'open-world-physics' | 'gale-run' | 'storm-crown' | 'warboard';

export interface LazyEntryContract {
  id: LazyEntryId;
  ownsSessionState: false;
  requiresOpenWorldPhysics: boolean;
  retryWithoutReload: true;
}

/** Render-only boundaries: networking and room state remain owned by App. */
export const LAZY_ENTRY_CONTRACTS: Readonly<Record<LazyEntryId, LazyEntryContract>> = {
  'open-world-physics': {
    id: 'open-world-physics',
    ownsSessionState: false,
    requiresOpenWorldPhysics: true,
    retryWithoutReload: true,
  },
  'gale-run': {
    id: 'gale-run',
    ownsSessionState: false,
    requiresOpenWorldPhysics: true,
    retryWithoutReload: true,
  },
  'storm-crown': {
    id: 'storm-crown',
    ownsSessionState: false,
    requiresOpenWorldPhysics: true,
    retryWithoutReload: true,
  },
  warboard: {
    id: 'warboard',
    ownsSessionState: false,
    requiresOpenWorldPhysics: false,
    retryWithoutReload: true,
  },
};
