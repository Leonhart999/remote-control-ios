export type ThemeMode = 'system' | 'light' | 'dark';

export interface RcColorPalette {
  isDark: boolean;
  bg: string;
  bgGrouped: string;
  bgGroupedMuted: string;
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
  iconTileTop: string;
  iconTileBottom: string;
  iconTileOff: string;
  iconTileRim: string;
  iconTileRing: string;
  trustBg: string;
  trustFg: string;
  trustCut: string;
  askBg: string;
  segTrack: string;
  segThumb: string;
  segThumbBorder: string;
  chipBorder: string;
  sheetBg: string;
  sheetBorder: string;
  sheetBackdrop: string;
  heroBgStart: string;
  heroBgEnd: string;
  heroBorder: string;
  wallpaperTop: string;
  wallpaperMid: string;
  wallpaperBottom: string;
}

export const DarkRcPalette: RcColorPalette = {
  isDark: true,
  bg: '#05060A',
  bgGrouped: '#14FFFFFF',
  bgGroupedMuted: '#0AFFFFFF',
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
  navStuck: '#C20E1018',
  iconTileTop: '#26FFFFFF',
  iconTileBottom: '#14FFFFFF',
  iconTileOff: '#0DFFFFFF',
  iconTileRim: '#38FFFFFF',
  iconTileRing: '#10FFFFFF',
  trustBg: '#F5F5F7',
  trustFg: '#141519',
  trustCut: '#181A22',
  askBg: '#26FFAA32',
  segTrack: '#17FFFFFF',
  segThumb: '#30FFFFFF',
  segThumbBorder: '#2EFFFFFF',
  chipBorder: '#26FFFFFF',
  sheetBg: '#F21C1D24',
  sheetBorder: '#2EFFFFFF',
  sheetBackdrop: '#8F000000',
  heroBgStart: '#380A84FF',
  heroBgEnd: '#1C64D2FF',
  heroBorder: '#4264B9FF',
  wallpaperTop: '#040711',
  wallpaperMid: '#060A16',
  wallpaperBottom: '#05060C',
};

export const LightRcPalette: RcColorPalette = {
  isDark: false,
  bg: '#EEF1F6',
  bgGrouped: '#C7FFFFFF',
  bgGroupedMuted: '#7AFFFFFF',
  bgField: '#1C767680',
  separator: '#1C3C3C43',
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
  rimHi: '#FAFFFFFF',
  rimLo: '#B8FFFFFF',
  navBtnBg: '#B8FFFFFF',
  navStuck: '#C7F6F8FC',
  iconTileTop: '#F2ECEFF5',
  iconTileBottom: '#E6E2E6EE',
  iconTileOff: '#14767680',
  iconTileRim: '#F2FFFFFF',
  iconTileRing: '#0E000000',
  trustBg: '#1D1D1F',
  trustFg: '#FFFFFF',
  trustCut: '#F6F7FA',
  askBg: '#26FFB020',
  segTrack: '#1C767680',
  segThumb: '#FFFFFF',
  segThumbBorder: '#59FFFFFF',
  chipBorder: '#1A000000',
  sheetBg: '#F5FAFBFE',
  sheetBorder: '#A6FFFFFF',
  sheetBackdrop: '#42121622',
  heroBgStart: '#21007AFF',
  heroBgEnd: '#175AC8FA',
  heroBorder: '#33007AFF',
  wallpaperTop: '#E7EDF5',
  wallpaperMid: '#F0F2F6',
  wallpaperBottom: '#F3EEE9',
};

export function paletteFor(isDark: boolean): RcColorPalette {
  return isDark ? DarkRcPalette : LightRcPalette;
}

export function resolvePalette(themeMode: ThemeMode, systemDark: boolean): RcColorPalette {
  if (themeMode === 'dark') return DarkRcPalette;
  if (themeMode === 'light') return LightRcPalette;
  return paletteFor(systemDark);
}
