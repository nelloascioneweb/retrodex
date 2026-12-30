/**
 * Retrodex colour palette, taken from the "night dragon" logo.
 * The app uses a single dark theme on purpose: it matches the logo and
 * the look of the games it runs.
 */
export const Colors = {
  background: '#0F0A24',
  surface: '#1B1340',
  surfaceRaised: '#261B57',
  border: '#33266E',
  primary: '#7A62F0',
  primaryStrong: '#5B3FD9',
  accent: '#7CFFC4',
  accentShadow: '#3FB98A',
  silhouette: '#160B3A',
  text: '#FFFFFF',
  textSecondary: '#B9B0E0',
  textMuted: '#8279AD',
} as const;

export const Spacing = {
  xs: 4,
  sm: 8,
  md: 16,
  lg: 24,
  xl: 32,
} as const;

export const Radius = {
  sm: 8,
  md: 14,
  lg: 20,
} as const;

/**
 * Pixel fonts (SIL Open Font License), loaded in the root layout.
 * `title` is chunky and for short headings only; `label` stays readable for
 * game names and badges.
 */
export const Fonts = {
  title: 'PressStart2P_400Regular',
  label: 'Silkscreen_400Regular',
  labelBold: 'Silkscreen_700Bold',
  /** Whole sentences, with small letters. */
  story: 'Jersey15_400Regular',
} as const;
