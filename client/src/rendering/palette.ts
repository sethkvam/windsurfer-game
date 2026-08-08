import type { CosmeticColor } from '../../../shared/src';

export const PALETTE = {
  ink: '#101923',
  deepInk: '#071119',
  ivory: '#eee4c7',
  warmIvory: '#d8c698',
  ocean: '#17617a',
  oceanLight: '#39a9b4',
  oceanDark: '#0a3044',
  violet: '#75528f',
  storm: '#392c59',
  coral: '#d55f5d',
  coralLight: '#ef9180',
  gold: '#d3ad55',
  moss: '#547a67',
  sky: '#91c9ce',
  mist: '#c8d9cf',
} as const;

export const COSMETIC_HEX: Record<CosmeticColor, string> = {
  coral: PALETTE.coral,
  ocean: PALETTE.oceanLight,
  violet: '#9a76b6',
  gold: PALETTE.gold,
  ink: '#314253',
  ivory: PALETTE.ivory,
};

export type GraphicsQuality = 'low' | 'medium' | 'high';

export const GRAPHICS_BUDGETS: Record<GraphicsQuality, { windParticles: number; shadows: boolean; waveMarks: number }> = {
  low: { windParticles: 72, shadows: false, waveMarks: 12 },
  medium: { windParticles: 150, shadows: true, waveMarks: 20 },
  high: { windParticles: 280, shadows: true, waveMarks: 30 },
};

