import { MobileUiTokens } from './MobileUiSpec';

export interface DpBox {
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface HubLayoutResult {
  sideBySide: boolean;
  tv: DpBox;
  list: DpBox;
  columns: number;
}

export interface HubStageFitResult {
  tray: boolean;
  x: number;
  y: number;
  w: number;
  h: number;
  radius: number;
  pad: number;
}

function clamp(value: number, lo: number, hi: number): number {
  return Math.min(hi, Math.max(lo, value));
}

export class HubStageFit {
  static compute(fw: number, fh: number, pw: number, ph: number, outerR: number = 14): HubStageFitResult {
    const safeFw: number = Math.max(1, fw);
    const safeFh: number = Math.max(1, fh);
    const safePw: number = Number.isFinite(pw) && pw > 0.5 ? pw : safeFw;
    const safePh: number = Number.isFinite(ph) && ph > 0.5 ? ph : safeFh;
    const boxR: number = Math.fround(safeFw / safeFh);
    const picR: number = Math.fround(safePw / safePh);
    // Preserve Kotlin Float rounding at the inclusive 4% full-bleed boundary.
    const mismatch: number = Math.fround(Math.max(boxR / picR, picR / boxR)) - 1;
    if (mismatch <= MobileUiTokens.hubLayout.stageMismatchThreshold) {
      return { tray: false, x: 0, y: 0, w: safeFw, h: safeFh, radius: outerR, pad: 0 };
    }

    const pad: number = clamp(
      Math.round(Math.min(safeFw, safeFh) * MobileUiTokens.hubLayout.stagePadRatio),
      MobileUiTokens.hubLayout.stagePadMin,
      MobileUiTokens.hubLayout.stagePadMax,
    );
    const aw: number = Math.max(1, safeFw - pad * 2);
    const ah: number = Math.max(1, safeFh - pad * 2);
    const w: number = aw / ah > picR ? ah * picR : aw;
    const h: number = aw / ah > picR ? ah : aw / picR;
    const radius: number = clamp(
      Math.round(Math.min(outerR - pad * 0.38, Math.min(w, h) * 0.12)),
      MobileUiTokens.hubLayout.stageInnerRadiusMin,
      MobileUiTokens.hubLayout.stageInnerRadiusMax,
    );
    return { tray: true, x: (safeFw - w) / 2, y: (safeFh - h) / 2, w: w, h: h, radius: radius, pad: pad };
  }
}

export class HubLayout {
  static readonly GAP: number = MobileUiTokens.hubLayout.gap;
  static readonly CARD_GAP: number = MobileUiTokens.hubLayout.cardGap;
  static readonly CARD_MIN_W: number = MobileUiTokens.hubLayout.cardMinW;
  static readonly CARD_MAX_W: number = MobileUiTokens.hubLayout.cardMaxW;
  static readonly SIDE_LIST_MIN_W: number = MobileUiTokens.hubLayout.sideListMinW;
  static readonly TV_MAX_FRACTION: number = MobileUiTokens.hubLayout.tvMaxFraction;
  static readonly SIDE_BIAS: number = MobileUiTokens.hubLayout.sideBias;
  static readonly DOCK_ROOM: number = MobileUiTokens.hubLayout.dockRoom;

  static cardHeight(cardW: number): number {
    return cardW * MobileUiTokens.hubLayout.cardAspectHeight / MobileUiTokens.hubLayout.cardAspectWidth;
  }

  static columnsFor(listW: number): number {
    const byMin: number = clamp(Math.floor((listW + HubLayout.CARD_GAP) / (HubLayout.CARD_MIN_W + HubLayout.CARD_GAP)), 1, 4);
    const byMax: number = Math.ceil((listW + HubLayout.CARD_GAP) / (HubLayout.CARD_MAX_W + HubLayout.CARD_GAP));
    return clamp(Math.max(byMin, byMax), 1, 5);
  }

  static compute(w: number, h: number, pcRatio: number, dockRoom: number = HubLayout.DOCK_ROOM,
    forceSide: boolean | null = null, stackedH: number | null = null): HubLayoutResult {
    const ratio: number = Number.isFinite(pcRatio) && pcRatio > 0.1 ? pcRatio : 16 / 9;
    const aw: number = Math.max(w, 1);
    const ah: number = Math.max(h, 1);
    const sah: number = stackedH !== null ? Math.max(stackedH, 1) : ah;
    const sideAvailH: number = Math.max(1, ah - dockRoom);
    const listMin: number = Math.max(HubLayout.SIDE_LIST_MIN_W, 2 * HubLayout.CARD_MIN_W + HubLayout.CARD_GAP,
      Math.min(370, Math.round(aw * 0.34)));
    const sideW: number = Math.max(0, Math.min(sideAvailH * ratio, aw - HubLayout.GAP - listMin));
    const sideArea: number = sideW * (sideW / ratio);

    const topCols: number = Math.max(2, HubLayout.columnsFor(aw));
    const cardW: number = (aw - (topCols - 1) * HubLayout.CARD_GAP) / topCols;
    const minRow: number = HubLayout.cardHeight(cardW) + dockRoom;
    const topH: number = Math.max(0, Math.min(aw / ratio, sah * HubLayout.TV_MAX_FRACTION, sah - HubLayout.GAP - minRow));
    const topArea: number = Math.min(aw, topH * ratio) * topH;
    if (forceSide ?? (sideArea >= HubLayout.SIDE_BIAS * topArea && sideW > 0)) {
      const tvW: number = clamp(sideW, aw * 0.35, Math.max(aw * 0.35, aw - HubLayout.GAP - listMin));
      const tvH: number = Math.min(sideAvailH, tvW / ratio);
      const list: DpBox = { x: tvW + HubLayout.GAP, y: 0, w: Math.max(1, aw - tvW - HubLayout.GAP), h: ah };
      const tv: DpBox = { x: 0, y: Math.max(0, (sideAvailH - tvH) / 2), w: tvW, h: tvH };
      return { sideBySide: true, tv: tv, list: list, columns: HubLayout.columnsFor(list.w) };
    }
    const tvH: number = Math.max(topH, 60);
    const tvW: number = Math.min(aw, tvH * ratio);
    const tv: DpBox = { x: Math.max(0, (aw - tvW) / 2), y: 0, w: tvW, h: tvH };
    const list: DpBox = { x: 0, y: tvH + HubLayout.GAP, w: aw, h: Math.max(1, sah - tvH - HubLayout.GAP) };
    return { sideBySide: false, tv: tv, list: list, columns: topCols };
  }
}

// Fixed macOS 26 Tahoe dimensions from MobileUiSpec (matching Android/iOS 1:1).
export const DOCK_TILE_SIZE: number = MobileUiTokens.dock.tileSize;
export const DOCK_PAD_H: number = MobileUiTokens.dock.padH;
export const DOCK_GAP: number = MobileUiTokens.dock.gap;
export const DOCK_DIVIDER_MARGIN: number = MobileUiTokens.dock.dividerMargin;

export interface DockMetrics {
  tileDp: number;
  gapDp: number;
  needsScroll: boolean;
}

export function dockContentWidth(tileDp: number, totalIcons: number): number {
  const icons: number = Math.max(0, totalIcons);
  if (icons <= 1) {
    return DOCK_PAD_H * 2 + icons * tileDp;
  }
  return DOCK_PAD_H * 2 + icons * tileDp + (icons - 2) * DOCK_GAP + 2 * DOCK_DIVIDER_MARGIN + 1;
}

export function computeDockMetrics(availW: number, totalIcons: number, _compact: boolean): DockMetrics {
  const fullNeed: number = dockContentWidth(DOCK_TILE_SIZE, totalIcons);
  return {
    tileDp: DOCK_TILE_SIZE,
    gapDp: DOCK_GAP,
    needsScroll: availW > 0 && fullNeed > availW,
  };
}
