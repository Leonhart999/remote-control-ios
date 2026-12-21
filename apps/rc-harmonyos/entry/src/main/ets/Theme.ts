export type ThemeMode = 'system' | 'light' | 'dark';

export interface RcRadiusTokens {
  card: number;
  cardLarge: number;
  banner: number;
  sheet: number;
  tile: number;
  input: number;
  pill: number;
  keyChip: number;
}

export const RcRadius: RcRadiusTokens = {
  card: 20,
  cardLarge: 22,
  banner: 16,
  sheet: 24,
  tile: 11,
  input: 12,
  pill: 15,
  keyChip: 10,
};

export interface RcShadowTokens {
  cardRadius: number;
  cardOffsetY: number;
  floatingRadius: number;
  floatingOffsetY: number;
}

export const RcShadow: RcShadowTokens = {
  cardRadius: 16,
  cardOffsetY: 4,
  floatingRadius: 24,
  floatingOffsetY: 8,
};

export interface RcColorPalette {
  isDark: boolean;
  bg: string;
  bgGrouped: string;
  bgGroupedSolid: string;
  bgGroupedMuted: string;
  bgGroupedMutedSolid: string;
  bgBannerGlass: string;
  bgBannerSolid: string;
  bgField: string;
  separator: string;
  label: string;
  label2: string;
  label3: string;
  accent: string;
  onPrimary: string;
  accentTint: string;
  green: string;
  greenText: string;
  warn: string;
  warnText: string;
  red: string;
  redText: string;
  redTint: string;
  rimHi: string;
  rimLo: string;
  navBtnBg: string;
  navStuck: string;
  navStuckGlass: string;
  iconTileTop: string;
  iconTileBottom: string;
  iconTileOff: string;
  iconTileRim: string;
  iconTileRing: string;
  askTileTop: string;
  askTileBottom: string;
  askTileBorder: string;
  trustBg: string;
  trustFg: string;
  trustCut: string;
  askBg: string;
  segTrack: string;
  segThumb: string;
  segThumbBorder: string;
  chipBorder: string;
  rowPressed: string;
  pillPressed: string;
  sheetBg: string;
  sheetBorder: string;
  sheetBackdrop: string;
  shadowColor: string;
  shadowStrong: string;
  heroBgStart: string;
  heroBgEnd: string;
  heroBorder: string;
  qrTintBg: string;
  qrTintFg: string;
  pasteBtnBg: string;
  wallpaperTop: string;
  wallpaperMid: string;
  wallpaperBottom: string;
  ambientGlowPrimary: string;
  ambientGlowSecondary: string;
  keyBarBgGlass: string;
  keyBarBgSolid: string;
  keyBarBorder: string;
  keyChipBg: string;
  keyChipBorder: string;
  keyChipPressed: string;
  keyDraftBg: string;
  keyDraftPlaceholder: string;
  keyCopyBg: string;
}

export const DarkRcPalette: RcColorPalette = {
  isDark: true,
  bg: '#05060A',
  bgGrouped: '#18FFFFFF',
  bgGroupedSolid: '#171923',
  bgGroupedMuted: '#0CFFFFFF',
  bgGroupedMutedSolid: '#11131B',
  bgBannerGlass: '#A8181A24',
  bgBannerSolid: '#EB181A24',
  bgField: '#1AFFFFFF',
  separator: '#16FFFFFF',
  label: '#F5F5F7',
  label2: '#99EBEBF5',
  label3: '#57EBEBF5',
  accent: '#F5F5F7',
  onPrimary: '#141519',
  accentTint: '#1FFFFFFF',
  green: '#30D158',
  greenText: '#30D158',
  warn: '#FFD60A',
  warnText: '#FFD60A',
  red: '#FF453A',
  redText: '#FF6961',
  redTint: '#29FF453A',
  rimHi: '#3DFFFFFF',
  rimLo: '#17FFFFFF',
  navBtnBg: '#1AFFFFFF',
  navStuck: '#EB0E1018',
  navStuckGlass: '#7A0E1018',
  iconTileTop: '#26FFFFFF',
  iconTileBottom: '#14FFFFFF',
  iconTileOff: '#0DFFFFFF',
  iconTileRim: '#38FFFFFF',
  iconTileRing: '#10FFFFFF',
  askTileTop: '#42FFAA32',
  askTileBottom: '#1FFFAA32',
  askTileBorder: '#55FFAA32',
  trustBg: '#F5F5F7',
  trustFg: '#141519',
  trustCut: '#181A22',
  askBg: '#26FFAA32',
  segTrack: '#17FFFFFF',
  segThumb: '#30FFFFFF',
  segThumbBorder: '#2EFFFFFF',
  chipBorder: '#26FFFFFF',
  rowPressed: '#1AFFFFFF',
  pillPressed: '#30FFFFFF',
  sheetBg: '#F21C1D24',
  sheetBorder: '#2EFFFFFF',
  sheetBackdrop: '#8F000000',
  shadowColor: '#4D000000',
  shadowStrong: '#7A000000',
  heroBgStart: '#380A84FF',
  heroBgEnd: '#1C64D2FF',
  heroBorder: '#4264B9FF',
  qrTintBg: '#260A84FF',
  qrTintFg: '#0A84FF',
  pasteBtnBg: '#2B2D36',
  wallpaperTop: '#040711',
  wallpaperMid: '#060A16',
  wallpaperBottom: '#05060C',
  ambientGlowPrimary: '#142563EB',
  ambientGlowSecondary: '#126366F1',
  keyBarBgGlass: '#9912141C',
  keyBarBgSolid: '#EB12141C',
  keyBarBorder: '#24FFFFFF',
  keyChipBg: '#1FFFFFFF',
  keyChipBorder: '#2EFFFFFF',
  keyChipPressed: '#38FFFFFF',
  keyDraftBg: '#1EFFFFFF',
  keyDraftPlaceholder: '#70EBEBF5',
  keyCopyBg: '#24FFFFFF',
};

export const LightRcPalette: RcColorPalette = {
  isDark: false,
  bg: '#EEF1F6',
  bgGrouped: '#D9FFFFFF',
  bgGroupedSolid: '#FFFFFF',
  bgGroupedMuted: '#99FFFFFF',
  bgGroupedMutedSolid: '#F7F8FB',
  bgBannerGlass: '#D4FFFFFF',
  bgBannerSolid: '#FFFFFF',
  bgField: '#1C767680',
  separator: '#1A3C3C43',
  label: '#1D1D1F',
  label2: '#9E3C3C43',
  label3: '#613C3C43',
  accent: '#1D1D1F',
  onPrimary: '#FFFFFF',
  accentTint: '#12000000',
  green: '#34C759',
  greenText: '#248A3D',
  warn: '#FF9F0A',
  warnText: '#B86800',
  red: '#FF3B30',
  redText: '#D70015',
  redTint: '#1CFF3B30',
  rimHi: '#F5FFFFFF',
  rimLo: '#B8FFFFFF',
  navBtnBg: '#CCFFFFFF',
  navStuck: '#F0F4F7FC',
  navStuckGlass: '#94F6F8FC',
  iconTileTop: '#F2ECEFF5',
  iconTileBottom: '#E6E2E6EE',
  iconTileOff: '#14767680',
  iconTileRim: '#F2FFFFFF',
  iconTileRing: '#0E000000',
  askTileTop: '#38FF9F0A',
  askTileBottom: '#18FF9F0A',
  askTileBorder: '#4DFF9F0A',
  trustBg: '#1D1D1F',
  trustFg: '#FFFFFF',
  trustCut: '#F6F7FA',
  askBg: '#26FFB020',
  segTrack: '#1C767680',
  segThumb: '#FFFFFF',
  segThumbBorder: '#59FFFFFF',
  chipBorder: '#1A000000',
  rowPressed: '#0F000000',
  pillPressed: '#1F000000',
  sheetBg: '#F8FAFBFE',
  sheetBorder: '#B8FFFFFF',
  sheetBackdrop: '#42121622',
  shadowColor: '#14121A2B',
  shadowStrong: '#24121A2B',
  heroBgStart: '#21007AFF',
  heroBgEnd: '#175AC8FA',
  heroBorder: '#33007AFF',
  qrTintBg: '#1F007AFF',
  qrTintFg: '#007AFF',
  pasteBtnBg: '#E6E9F0',
  wallpaperTop: '#E6ECF4',
  wallpaperMid: '#EFF2F7',
  wallpaperBottom: '#F2EFEA',
  ambientGlowPrimary: '#1893C5FD',
  ambientGlowSecondary: '#16FDBA74',
  keyBarBgGlass: '#9912141C',
  keyBarBgSolid: '#EB12141C',
  keyBarBorder: '#24FFFFFF',
  keyChipBg: '#1FFFFFFF',
  keyChipBorder: '#2EFFFFFF',
  keyChipPressed: '#38FFFFFF',
  keyDraftBg: '#1EFFFFFF',
  keyDraftPlaceholder: '#70EBEBF5',
  keyCopyBg: '#24FFFFFF',
};

export function paletteFor(isDark: boolean): RcColorPalette {
  return isDark ? DarkRcPalette : LightRcPalette;
}

export function resolvePalette(themeMode: ThemeMode, systemDark: boolean): RcColorPalette {
  if (themeMode === 'dark') return DarkRcPalette;
  if (themeMode === 'light') return LightRcPalette;
  return paletteFor(systemDark);
}

export function surfaceCardBg(palette: RcColorPalette, liveGlass: boolean, muted: boolean = false): string {
  if (muted) {
    return liveGlass ? palette.bgGroupedMuted : palette.bgGroupedMutedSolid;
  }
  return liveGlass ? palette.bgGrouped : palette.bgGroupedSolid;
}

export function surfaceBannerBg(palette: RcColorPalette, liveGlass: boolean): string {
  return liveGlass ? palette.bgBannerGlass : palette.bgBannerSolid;
}
