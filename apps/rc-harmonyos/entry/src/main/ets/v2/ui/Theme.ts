/**
 * Pure TypeScript color palette, typography, spacing, and radius tokens.
 * 1:1 parity with Android `com.rc.android.ui.Theme.kt` and `DesignSystem.kt`.
 */

import { DEFAULT_GLASS_TRANSLUCENCY, GLASS_SCALE_BASELINE } from '../model/Models';
import { MobileUiTokens } from './MobileUiSpec';

export interface RcColorPalette {
  isDark: boolean;
  bg: string;
  bgGrouped: string;
  bgGroupedMuted: string;
  bgCard: string;
  bgField: string;
  separator: string;
  label: string;
  label2: string;
  label3: string;
  accent: string;
  onPrimary: string;
  primaryTop: string;
  primaryBottom: string;
  accentTint: string;
  green: string;
  greenText: string;
  greenTint: string;
  warn: string;
  warnText: string;
  warnTint: string;
  red: string;
  redText: string;
  redTint: string;
  rimHi: string;
  rimMid: string;
  rimLo: string;
  navBtnBg: string;
  navStuck: string;
  iconTileTop: string;
  iconTileBottom: string;
  iconTileOff: string;
  iconTileRim: string;
  iconTileRing: string;
  trustBg: string;
  trustFg: string;
  trustCut: string;
  askGradA: string;
  askGradB: string;
  askGradC: string;
  dockBg: string;
  dockBorder: string;
  dockSpecularTop: string;
  dockSep: string;
  dockDot: string;
  segTrack: string;
  segThumb: string;
  segThumbBorder: string;
  segThumbShadow: string;
  chipBorder: string;
  sheetBg: string;
  sheetBorder: string;
  sheetBackdrop: string;
  popBg: string;
  popBorder: string;
}

export type RcPalette = RcColorPalette;

export const DarkRcPalette: RcColorPalette = {
  isDark: true,
  bg: MobileUiTokens.colors.dark.bg,
  bgGrouped: MobileUiTokens.colors.dark.surface,
  bgGroupedMuted: '#0AFFFFFF',
  bgCard: MobileUiTokens.colors.dark.card,
  bgField: MobileUiTokens.colors.dark.field,
  separator: MobileUiTokens.colors.dark.border,
  label: MobileUiTokens.colors.dark.textPrimary,
  label2: MobileUiTokens.colors.dark.textSecondary,
  label3: MobileUiTokens.colors.dark.textTertiary,
  accent: MobileUiTokens.colors.dark.accent,
  onPrimary: MobileUiTokens.colors.dark.onPrimary,
  primaryTop: '#FFFFFFFF',
  primaryBottom: '#FFE6E7EC',
  accentTint: '#1FFFFFFF',
  green: MobileUiTokens.colors.dark.success,
  greenText: MobileUiTokens.colors.dark.successText,
  greenTint: '#2630D158',
  warn: MobileUiTokens.colors.dark.warning,
  warnText: MobileUiTokens.colors.dark.warningText,
  warnTint: '#26FFD60A',
  red: MobileUiTokens.colors.dark.danger,
  redText: MobileUiTokens.colors.dark.dangerText,
  redTint: MobileUiTokens.colors.dark.dangerTint,
  rimHi: '#3DFFFFFF',
  rimMid: '#0DFFFFFF',
  rimLo: '#17FFFFFF',
  navBtnBg: '#1AFFFFFF',
  navStuck: '#C20E1018',
  iconTileTop: '#26FFFFFF',
  iconTileBottom: '#14FFFFFF',
  iconTileOff: '#0DFFFFFF',
  iconTileRim: '#38FFFFFF',
  iconTileRing: '#10FFFFFF',
  trustBg: '#FFF5F5F7',
  trustFg: '#FF141519',
  trustCut: '#FF181A22',
  askGradA: '#3DFFBA40',
  askGradB: '#1CFFAA32',
  askGradC: '#08FFA028',
  dockBg: MobileUiTokens.colors.dark.dockBg,
  dockBorder: MobileUiTokens.colors.dark.dockBorder,
  dockSpecularTop: '#42FFFFFF',
  dockSep: MobileUiTokens.colors.dark.dockSep,
  dockDot: MobileUiTokens.colors.dark.dockDot,
  segTrack: '#17FFFFFF',
  segThumb: '#30FFFFFF',
  segThumbBorder: '#2EFFFFFF',
  segThumbShadow: '#47000000',
  chipBorder: '#26FFFFFF',
  sheetBg: MobileUiTokens.colors.dark.sheetBg,
  sheetBorder: MobileUiTokens.colors.dark.sheetBorder,
  sheetBackdrop: MobileUiTokens.colors.dark.sheetBackdrop,
  popBg: MobileUiTokens.colors.dark.popBg,
  popBorder: MobileUiTokens.colors.dark.popBorder,
};

export const LightRcPalette: RcColorPalette = {
  isDark: false,
  bg: MobileUiTokens.colors.light.bg,
  bgGrouped: MobileUiTokens.colors.light.surface,
  bgGroupedMuted: '#7AFFFFFF',
  bgCard: MobileUiTokens.colors.light.card,
  bgField: MobileUiTokens.colors.light.field,
  separator: MobileUiTokens.colors.light.border,
  label: MobileUiTokens.colors.light.textPrimary,
  label2: MobileUiTokens.colors.light.textSecondary,
  label3: MobileUiTokens.colors.light.textTertiary,
  accent: MobileUiTokens.colors.light.accent,
  onPrimary: MobileUiTokens.colors.light.onPrimary,
  primaryTop: '#FF2D2E34',
  primaryBottom: '#FF18191D',
  accentTint: '#12000000',
  green: MobileUiTokens.colors.light.success,
  greenText: MobileUiTokens.colors.light.successText,
  greenTint: '#1F34C759',
  warn: MobileUiTokens.colors.light.warning,
  warnText: MobileUiTokens.colors.light.warningText,
  warnTint: '#24FF9F0A',
  red: MobileUiTokens.colors.light.danger,
  redText: MobileUiTokens.colors.light.dangerText,
  redTint: MobileUiTokens.colors.light.dangerTint,
  rimHi: '#FAFFFFFF',
  rimMid: '#52FFFFFF',
  rimLo: '#B8FFFFFF',
  navBtnBg: '#B8FFFFFF',
  navStuck: '#C7F6F8FC',
  iconTileTop: '#F2ECEFF5',
  iconTileBottom: '#E6E2E6EE',
  iconTileOff: '#14767680',
  iconTileRim: '#F2FFFFFF',
  iconTileRing: '#0E000000',
  trustBg: '#FF1D1D1F',
  trustFg: '#FFFFFFFF',
  trustCut: '#FFF6F7FA',
  askGradA: '#3DFFB020',
  askGradB: '#1AFFB028',
  askGradC: '#08FFB028',
  dockBg: MobileUiTokens.colors.light.dockBg,
  dockBorder: MobileUiTokens.colors.light.dockBorder,
  dockSpecularTop: '#FFFFFFFF',
  dockSep: MobileUiTokens.colors.light.dockSep,
  dockDot: MobileUiTokens.colors.light.dockDot,
  segTrack: '#1C767680',
  segThumb: '#FFFFFFFF',
  segThumbBorder: '#59FFFFFF',
  segThumbShadow: '#28000000',
  chipBorder: '#1A000000',
  sheetBg: MobileUiTokens.colors.light.sheetBg,
  sheetBorder: MobileUiTokens.colors.light.sheetBorder,
  sheetBackdrop: MobileUiTokens.colors.light.sheetBackdrop,
  popBg: MobileUiTokens.colors.light.popBg,
  popBorder: MobileUiTokens.colors.light.popBorder,
};

let globalGlassTranslucencyProvider: (() => number) | undefined = undefined;
let cachedDarkTranslucency: number = -1;
let cachedDarkPalette: RcColorPalette = DarkRcPalette;
let cachedLightTranslucency: number = -1;
let cachedLightPalette: RcColorPalette = LightRcPalette;

/**
 * Registers a reactive provider (called by `WindowEnvStore`) so `getRcPalette(isDark)`
 * reads `windowEnv.glassTranslucency` without introducing a `.ts -> .ets` import.
 */
export function registerGlassTranslucencyProvider(provider: () => number): void {
  globalGlassTranslucencyProvider = provider;
}

/**
 * Scales a glass blur radius from user blur strength (0..100).
 * HarmonyOS RenderService applies a much heavier Gaussian blur per unit radius
 * than Android's RenderEffect, so calibrate by 0.30 to match Android's visual clarity.
 */
const OHOS_BLUR_CALIBRATION: number = 0.30;

export function scaleGlassBlurRadius(baseRadius: number, blur: number): number {
  const b: number = Math.max(0, Math.min(100, Math.round(blur)));
  if (b === 0) {
    return 0;
  }
  const scaled: number = baseRadius * OHOS_BLUR_CALIBRATION * (b / GLASS_SCALE_BASELINE);
  return Math.round(scaled * 10) / 10;
}

/**
 * Scales a glass overlay tint alpha from user translucency (0..100).
 * 50 preserves `baseAlpha` verbatim; lower values interpolate up to `maxAlpha`;
 * higher values reduce opacity down to `baseAlpha * minFactor`.
 * 1:1 parity with Android `GlassBackdrop.kt:81-97`.
 */
export function scaleGlassOverlayAlpha(
  baseAlpha: number,
  translucency: number,
  maxAlpha: number = 1.0,
  minFactor: number = 0.28,
  _maxFactor: number = 1.35,
): number {
  const t: number = Math.max(0, Math.min(100, Math.round(translucency)));
  if (t === GLASS_SCALE_BASELINE) {
    return baseAlpha;
  }
  if (t < GLASS_SCALE_BASELINE) {
    const k: number = (GLASS_SCALE_BASELINE - t) / GLASS_SCALE_BASELINE;
    return Math.max(0, Math.min(maxAlpha, baseAlpha + (maxAlpha - baseAlpha) * k));
  }
  const k: number = (t - GLASS_SCALE_BASELINE) / (100 - GLASS_SCALE_BASELINE);
  return Math.max(0, Math.min(maxAlpha, baseAlpha * (1.0 - (1.0 - minFactor) * k)));
}

/**
 * Applies `scaleGlassOverlayAlpha` to an `#AARRGGBB` (or `#RRGGBB`) hex color string.
 * 1:1 parity with Android `Color.withGlassTranslucency` (`GlassBackdrop.kt:99-107`).
 */
export function applyGlassTranslucencyToColor(
  hex: string,
  translucency: number,
  maxAlpha: number = 1.0,
  minFactor: number = 0.28,
  maxFactor: number = 1.35,
): string {
  if (!hex.startsWith('#') || (hex.length !== 9 && hex.length !== 7)) {
    return hex;
  }
  const baseByte: number = hex.length === 9 ? parseInt(hex.substring(1, 3), 16) : 255;
  const rgb: string = hex.length === 9 ? hex.substring(3) : hex.substring(1);
  const baseAlpha: number = baseByte / 255.0;
  const scaled: number = scaleGlassOverlayAlpha(baseAlpha, translucency, maxAlpha, minFactor, maxFactor);
  const nextByte: number = Math.max(0, Math.min(255, Math.round(scaled * 255.0)));
  if (nextByte === baseByte && hex.length === 9) {
    return hex;
  }
  const aHex: string = nextByte.toString(16).padStart(2, '0').toUpperCase();
  return `#${aHex}${rgb}`;
}

/**
 * Scales gradient color stops `[hex, pos]` using `applyGlassTranslucencyToColor`.
 */
export function scaleGlassGradientStops(
  base: Array<[string, number]>,
  translucency: number,
  minFactor: number,
  maxFactor: number = 1.35,
): Array<[string, number]> {
  const t: number = Math.max(0, Math.min(100, Math.round(translucency)));
  if (t === GLASS_SCALE_BASELINE) {
    return base;
  }
  const scaled: Array<[string, number]> = [];
  for (let i = 0; i < base.length; i++) {
    scaled.push([
      applyGlassTranslucencyToColor(base[i][0], t, 1.0, minFactor, maxFactor),
      base[i][1],
    ]);
  }
  return scaled;
}

/**
 * Scales the 7 glass surface tokens of an `RcColorPalette` by user `translucency` (0..100).
 * 1:1 parity with Android `RcColorPalette.withGlassTranslucency` (`Theme.kt:316-341`).
 */
export function withGlassTranslucency(palette: RcColorPalette, translucency: number): RcColorPalette {
  const t: number = Math.max(0, Math.min(100, Math.round(translucency)));
  if (t === GLASS_SCALE_BASELINE) {
    return palette;
  }
  const bgGrouped: string = palette.isDark
    ? applyGlassTranslucencyToColor(palette.bgGrouped, t, 0.22, 0.45, 1.65)
    : applyGlassTranslucencyToColor(palette.bgGrouped, t, 0.96, 0.36, 1.25);
  const bgGroupedMuted: string = palette.isDark
    ? applyGlassTranslucencyToColor(palette.bgGroupedMuted, t, 0.12, 0.45, 1.65)
    : applyGlassTranslucencyToColor(palette.bgGroupedMuted, t, 0.72, 0.36, 1.30);
  const navBtnBg: string = palette.isDark
    ? applyGlassTranslucencyToColor(palette.navBtnBg, t, 0.24, 0.45, 1.65)
    : applyGlassTranslucencyToColor(palette.navBtnBg, t, 0.96, 0.36, 1.25);
  const navStuck: string = palette.isDark
    ? applyGlassTranslucencyToColor(palette.navStuck, t)
    : applyGlassTranslucencyToColor(palette.navStuck, t, 0.96, 0.36, 1.25);
  const dockBg: string = palette.isDark
    ? applyGlassTranslucencyToColor(palette.dockBg, t)
    : applyGlassTranslucencyToColor(palette.dockBg, t, 1.0, 0.34, 1.25);
  const sheetBg: string = palette.isDark
    ? applyGlassTranslucencyToColor(palette.sheetBg, t)
    : applyGlassTranslucencyToColor(palette.sheetBg, t, 1.0, 0.42, 1.15);
  const popBg: string = palette.isDark
    ? applyGlassTranslucencyToColor(palette.popBg, t)
    : applyGlassTranslucencyToColor(palette.popBg, t, 1.0, 0.42, 1.15);

  return {
    isDark: palette.isDark,
    bg: palette.bg,
    bgGrouped: bgGrouped,
    bgGroupedMuted: bgGroupedMuted,
    bgCard: palette.bgCard,
    bgField: palette.bgField,
    separator: palette.separator,
    label: palette.label,
    label2: palette.label2,
    label3: palette.label3,
    accent: palette.accent,
    onPrimary: palette.onPrimary,
    primaryTop: palette.primaryTop,
    primaryBottom: palette.primaryBottom,
    accentTint: palette.accentTint,
    green: palette.green,
    greenText: palette.greenText,
    greenTint: palette.greenTint,
    warn: palette.warn,
    warnText: palette.warnText,
    warnTint: palette.warnTint,
    red: palette.red,
    redText: palette.redText,
    redTint: palette.redTint,
    rimHi: palette.rimHi,
    rimMid: palette.rimMid,
    rimLo: palette.rimLo,
    navBtnBg: navBtnBg,
    navStuck: navStuck,
    iconTileTop: palette.iconTileTop,
    iconTileBottom: palette.iconTileBottom,
    iconTileOff: palette.iconTileOff,
    iconTileRim: palette.iconTileRim,
    iconTileRing: palette.iconTileRing,
    trustBg: palette.trustBg,
    trustFg: palette.trustFg,
    trustCut: palette.trustCut,
    askGradA: palette.askGradA,
    askGradB: palette.askGradB,
    askGradC: palette.askGradC,
    dockBg: dockBg,
    dockBorder: palette.dockBorder,
    dockSpecularTop: palette.dockSpecularTop,
    dockSep: palette.dockSep,
    dockDot: palette.dockDot,
    segTrack: palette.segTrack,
    segThumb: palette.segThumb,
    segThumbBorder: palette.segThumbBorder,
    segThumbShadow: palette.segThumbShadow,
    chipBorder: palette.chipBorder,
    sheetBg: sheetBg,
    sheetBorder: palette.sheetBorder,
    sheetBackdrop: palette.sheetBackdrop,
    popBg: popBg,
    popBorder: palette.popBorder,
  };
}

export function getRcPalette(isDark: boolean, translucency?: number): RcPalette {
  const rawT: number = translucency !== undefined
    ? translucency
    : (globalGlassTranslucencyProvider !== undefined
      ? globalGlassTranslucencyProvider()
      : DEFAULT_GLASS_TRANSLUCENCY);
  const t: number = Math.max(0, Math.min(100, Math.round(rawT)));
  if (isDark) {
    if (cachedDarkTranslucency !== t) {
      cachedDarkTranslucency = t;
      cachedDarkPalette = withGlassTranslucency(DarkRcPalette, t);
    }
    return cachedDarkPalette;
  }
  if (cachedLightTranslucency !== t) {
    cachedLightTranslucency = t;
    cachedLightPalette = withGlassTranslucency(LightRcPalette, t);
  }
  return cachedLightPalette;
}

/** Text colors used on dark floating surfaces (popovers, capsule, key bar). */
export interface RcInkTokens {
  primary: string;
  secondary: string;
  tertiary: string;
  hairline: string;
  fill: string;
  thumb: string;
  accent: string;
  onAccent: string;
  accentTint: string;
}

export const RcInk: RcInkTokens = {
  primary: '#FFF5F5F7',
  secondary: '#9EEBEBF5',
  tertiary: '#5CEBEBF5',
  hairline: '#29FFFFFF',
  fill: '#1EFFFFFF',
  thumb: '#38FFFFFF',
  accent: '#FFF5F5F7',
  onAccent: '#FF141519',
  accentTint: '#2EFFFFFF',
};

export interface RcTextStyleToken {
  fontSize: number;
  fontWeight: number;
  letterSpacing: number;
  fontFamily: string;
}

export interface RcTypographyTokens {
  headlineMedium: RcTextStyleToken;
  titleMedium: RcTextStyleToken;
  subtitleMedium: RcTextStyleToken;
  bodyMedium: RcTextStyleToken;
  captionSmall: RcTextStyleToken;
  labelSmall: RcTextStyleToken;
}

/** Typography scale matching Android `RcTypography` (`Theme.kt:299-319`). */
export const RcTypography: RcTypographyTokens = {
  headlineMedium: {
    fontSize: 22,
    fontWeight: 600,
    letterSpacing: -0.4,
    fontFamily: '',
  },
  titleMedium: {
    fontSize: 17,
    fontWeight: 600,
    letterSpacing: -0.25,
    fontFamily: '',
  },
  subtitleMedium: {
    fontSize: 15,
    fontWeight: 500,
    letterSpacing: 0,
    fontFamily: '',
  },
  bodyMedium: {
    fontSize: 14,
    fontWeight: 400,
    letterSpacing: 0,
    fontFamily: '',
  },
  captionSmall: {
    fontSize: 12,
    fontWeight: 400,
    letterSpacing: 0,
    fontFamily: '',
  },
  labelSmall: {
    fontSize: 11,
    fontWeight: 400,
    letterSpacing: 0,
    fontFamily: 'monospace',
  },
};

export interface RcSpacingTokens {
  xs: number;
  sm: number;
  md: number;
  lg: number;
  xl: number;
  xxl: number;
  pageHorizontal: number;
  sheetPadding: number;
  groupGap: number;
}

export const RcSpacing: RcSpacingTokens = {
  xs: 4,
  sm: 8,
  md: 12,
  lg: 16,
  xl: 20,
  xxl: 24,
  pageHorizontal: 16,
  sheetPadding: 18,
  groupGap: 12,
};

export interface RcRadiusTokens {
  card: number;
  floatingGlass: number;
  sheet: number;
  button: number;
  tile: number;
  chip: number;
  pill: number;
}

export const RcRadii: RcRadiusTokens = {
  card: 22,
  floatingGlass: 20,
  sheet: 30,
  button: 15,
  tile: 11,
  chip: 10,
  pill: 999,
};

/** FloatingGlass fill gradients matching Android translucent dark obsidian (`0x5C..0x73`). */
export const FROSTED_DARK_GLASS_FILL: Array<[string, number]> = [
  ['#5C14151A', 0.0],
  ['#730D0E12', 1.0],
];

export const FROSTED_LIGHT_GLASS_FILL: Array<[string, number]> = [
  ['#D6FFFFFF', 0.0],
  ['#A3FFFFFF', 1.0],
];

export const OVERLAY_DARK_GLASS_FILL: Array<[string, number]> = [
  ['#B82E303A', 0.0],
  ['#AD16171E', 1.0],
];

export const PLAIN_DARK_GLASS_FILL: Array<[string, number]> = [
  ['#C42E303A', 0.0],
  ['#B5181921', 1.0],
];

export const PLAIN_LIGHT_GLASS_FILL: Array<[string, number]> = [
  ['#DBFFFFFF', 0.0],
  ['#C2F4F6FA', 1.0],
];

/** 4-stop diagonal specular rim stops matching Android `DesignSystem.kt:109-120`. */
export const DARK_GLASS_RIM_STOPS: Array<[number, string]> = [
  [0.0, '#6BFFFFFF'],
  [0.32, '#1AFFFFFF'],
  [0.60, '#08FFFFFF'],
  [1.0, '#2EFFFFFF'],
];

export const LIGHT_GLASS_RIM_STOPS: Array<[number, string]> = [
  [0.0, '#FAFFFFFF'],
  [0.35, '#59FFFFFF'],
  [0.65, '#26FFFFFF'],
  [1.0, '#D1FFFFFF'],
];

/** macOS 26 Tahoe Air Liquid Glass + Liquid Lens tokens (ultra-clear low-haze glass, zero dots). */
export const AIR_DARK_GLASS_FILL: Array<[string, number]> = [
  ['#24FFFFFF', 0.0],
  ['#3D181C26', 0.48],
  ['#5210141E', 1.0],
];

export const AIR_LIGHT_GLASS_FILL: Array<[string, number]> = [
  ['#8AFFFFFF', 0.0],
  ['#61F4F7FC', 0.48],
  ['#7AEBF0F8', 1.0],
];

export const AIR_DARK_SHEEN_STOPS: Array<[string, number]> = [
  ['#38FFFFFF', 0.0],
  ['#12FFFFFF', 0.28],
  ['#00FFFFFF', 0.56],
  ['#18FFFFFF', 1.0],
];

export const AIR_LIGHT_SHEEN_STOPS: Array<[string, number]> = [
  ['#8CFFFFFF', 0.0],
  ['#1AFFFFFF', 0.34],
  ['#00FFFFFF', 0.62],
  ['#2EFFFFFF', 1.0],
];

export const LIQUID_LENS_DARK_FILL: Array<[string, number]> = [
  ['#42FFFFFF', 0.0],
  ['#334DA3FF', 0.48],
  ['#2E5AC8FA', 1.0],
];

export const LIQUID_LENS_LIGHT_FILL: Array<[string, number]> = [
  ['#DBFFFFFF', 0.0],
  ['#ADF2F7FF', 1.0],
];

export const LIQUID_LENS_DARK_RIM: string = '#99FFFFFF';
export const LIQUID_LENS_LIGHT_RIM: string = '#FFFFFFFF';
export const LIQUID_LENS_ACCENT_DARK: string = '#5AC8FA';
export const LIQUID_LENS_ACCENT_LIGHT: string = '#007AFF';
export const LIQUID_LENS_INACTIVE_DARK: string = '#8FFFFFFF';
export const LIQUID_LENS_INACTIVE_LIGHT: string = '#8A0F172A';

/** Ambient wallpaper vertical gradient stops matching Android `Theme.kt:212-258`. */
export function getAmbientWallpaperStops(isDark: boolean): Array<[string, number]> {
  if (isDark) {
    return [
      ['#FF040711', 0.0],
      ['#FF060A16', 0.5],
      ['#FF05060C', 1.0],
    ];
  }
  return [
    ['#FFE7EDF5', 0.0],
    ['#FFF0F2F6', 0.52],
    ['#FFF3EEE9', 1.0],
  ];
}

/** Radial glow blob descriptor matching Android `Theme.kt:220-295`. */
export interface AmbientBlobSpec {
  centerX: number;
  centerY: number;
  radiusFactor: number;
  stops: Array<[number, string]>;
}

const DARK_AMBIENT_BLOBS: Array<AmbientBlobSpec> = [
  {
    centerX: 0.20,
    centerY: 0.24,
    radiusFactor: 0.65,
    stops: [
      [0.0, '#3018C996'],
      [0.55, '#120B7BB5'],
      [1.0, '#00000000'],
    ],
  },
  {
    centerX: 0.84,
    centerY: 0.20,
    radiusFactor: 0.62,
    stops: [
      [0.0, '#28009CE6'],
      [0.60, '#1055359E'],
      [1.0, '#00000000'],
    ],
  },
  {
    centerX: 0.55,
    centerY: 0.92,
    radiusFactor: 0.60,
    stops: [
      [0.0, '#2932155A'],
      [0.70, '#00000000'],
      [1.0, '#00000000'],
    ],
  },
];

const LIGHT_AMBIENT_BLOBS: Array<AmbientBlobSpec> = [
  {
    centerX: 0.82,
    centerY: 0.16,
    radiusFactor: 0.68,
    stops: [
      [0.0, '#5CA9C6E8'],
      [0.65, '#1CA9C6E8'],
      [1.0, '#00000000'],
    ],
  },
  {
    centerX: 0.16,
    centerY: 0.22,
    radiusFactor: 0.54,
    stops: [
      [0.0, '#47CDDBEA'],
      [0.65, '#00000000'],
      [1.0, '#00000000'],
    ],
  },
  {
    centerX: 0.22,
    centerY: 0.86,
    radiusFactor: 0.66,
    stops: [
      [0.0, '#4AF1C9A3'],
      [0.68, '#00000000'],
      [1.0, '#00000000'],
    ],
  },
  {
    centerX: 0.84,
    centerY: 0.88,
    radiusFactor: 0.52,
    stops: [
      [0.0, '#3CF4DCC2'],
      [0.70, '#00000000'],
      [1.0, '#00000000'],
    ],
  },
];

export function getAmbientWallpaperBlobs(isDark: boolean): Array<AmbientBlobSpec> {
  return isDark ? DARK_AMBIENT_BLOBS : LIGHT_AMBIENT_BLOBS;
}

/**
 * Convert an ArkUI `#AARRGGBB` (or `#RRGGBB`) hex string to a CSS `rgba(r,g,b,a)` string
 * for `CanvasRenderingContext2D`, optionally multiplying alpha by `alphaScale`.
 */
export function argbToCssRgba(hex: string, alphaScale: number = 1.0): string {
  const clean: string = hex.startsWith('#') ? hex.substring(1) : hex;
  let a: number = 255;
  let r: number = 0;
  let g: number = 0;
  let b: number = 0;
  if (clean.length === 8) {
    a = parseInt(clean.substring(0, 2), 16);
    r = parseInt(clean.substring(2, 4), 16);
    g = parseInt(clean.substring(4, 6), 16);
    b = parseInt(clean.substring(6, 8), 16);
  } else if (clean.length === 6) {
    r = parseInt(clean.substring(0, 2), 16);
    g = parseInt(clean.substring(2, 4), 16);
    b = parseInt(clean.substring(4, 6), 16);
  }
  const finalAlpha: number = Math.max(0, Math.min(1, (a / 255) * alphaScale));
  return `rgba(${r}, ${g}, ${b}, ${finalAlpha.toFixed(4)})`;
}
