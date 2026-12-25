import { componentUtils, curves, LengthMetrics, UIContext } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { getActiveAbilityContext } from '../../entryability/EntryAbility';
import {
  AppLayer,
  DeviceItem,
  HINT_ELEVATED,
  HINT_LOCKED,
  HINT_NO_DISPLAY,
  isBlockingHint,
  keepCardOrder,
  MAX_VIRTUAL_DISPLAYS,
  MonitorInfo,
  RunningWindowItem,
  SessionPhase,
  StreamMeta,
  VDISP_KIND_PERSISTENT,
  VDRIVER_INSTALLED,
} from '../model/Models';
import { LiveStatsStore, liveStatsStore } from '../state/LiveStatsStore';
import { RcAppStore, rcAppStore } from '../state/RcAppStore';
import { WindowEnvStore, windowEnv } from '../state/WindowEnvStore';
import { RcStrings, stringsFor, virtualMonitorOrdinal } from './AppStrings';
import {
  AmbientHalo,
  AmbientWallpaperBackground,
  LiquidNavCircleButton,
  NavBackButton,
  RcMediaIcons,
  RcSymbols,
  StatusDot,
  SubtleGlassRing,
} from './DesignSystem';
import type { DockIconAsset } from './DockIconNormalizer';
import { GlassRimStroke } from './GlassBackdrop';
import {
  computeDockMetrics,
  dockContentWidth,
  DockMetrics,
  HubLayout,
  HubLayoutResult,
  HubStageFit,
  HubStageFitResult,
} from './HubLayout';
import { MobileUiTokens } from './MobileUiSpec';
import { MacNoDisplayHintContent } from './MacHostUi';
import {
  animateMonitorPill,
  animateScale,
  SCALE_PRESS_BUTTON,
  SCALE_PRESS_PILL,
} from './Motion';
import { HubFlingTutorialOverlay, OnboardingModule, OnboardingStore } from './OnboardingGuide';
import {
  argbToCssRgba,
  getRcPalette,
  RcPalette,
  scaleGlassBlurRadius,
  scaleGlassGradientStops,
} from './Theme';
import { HubStageVideoSurface } from './VideoSurface';
import { NoDisplayHintContent } from './VirtualDisplayUi';

const HUB_PAD_H: number = 14;
const HUB_TV_CORNER_RADIUS: number = 14;
const HUB_WIDE_TOP_BAR_H: number = 48;
const HUB_WIDE_TOP_BAR_COMPACT_H: number = 44;
const HUB_TOP_BAR_GAP: number = 4;
const HUB_MONITOR_PILL_VIEWPORT_ID: string = 'rc_hub_monitor_pill_viewport';
const HUB_TV_STAGE_ID: string = 'rc_hub_tv_stage';
const HUB_FLING_TAB_EXPAND_VP: number = 10;

function monitorStableKey(m: MonitorInfo): string {
  return `${m.index}_${m.id}_${m.width}x${m.height}_${m.hz}_${m.primary ? 1 : 0}_${m.isVirtual ? 1 : 0}_${m.slot}`;
}

function monitorTabElementId(index: number): string {
  return `rc_hub_monitor_tab_${index}`;
}

interface WindowRectVp {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

interface TabLocalBounds {
  x: number;
  w: number;
}

export interface DockAppEntry {
  appKey: string;
  appName: string;
  count: number;
}

interface AppVisual {
  bg: string;
  fg: string;
  monogram: string;
}

const APP_VISUAL_PALETTE: ReadonlyArray<string> = [
  '#FF3B82F6',
  '#FF8B5CF6',
  '#FF10B981',
  '#FFF59E0B',
  '#FFEF4444',
  '#FF06B6D4',
  '#FFEC4899',
  '#FF6366F1',
];

function hashString(input: string): number {
  let h: number = 0;
  for (let i = 0; i < input.length; i++) {
    h = ((h << 5) - h + input.charCodeAt(i)) | 0;
  }
  return Math.abs(h);
}

function appVisualFor(appKey: string, appName: string): AppVisual {
  const label: string = (appName.length > 0 ? appName : appKey).trim();
  const seed: string = appKey.length > 0 ? appKey : label;
  const bg: string = APP_VISUAL_PALETTE[hashString(seed) % APP_VISUAL_PALETTE.length];
  const monogram: string = label.length > 0 ? label.substring(0, 1).toUpperCase() : '?';
  return {
    bg: bg,
    fg: '#FFFFFFFF',
    monogram: monogram,
  };
}

export function showHubNoDisplay(
  phase: SessionPhase,
  hasFirstFrame: boolean,
  hintCode: number,
  monitorCount: number,
  dismissed: boolean,
): boolean {
  if (dismissed) {
    return false;
  }
  const eligiblePhase: boolean =
    phase === SessionPhase.Connecting ||
    phase === SessionPhase.WaitingConsent ||
    phase === SessionPhase.Connected;
  if (!eligiblePhase) {
    return false;
  }
  if (hintCode === HINT_NO_DISPLAY) {
    return true;
  }
  return !hasFirstFrame && monitorCount === 0 && hintCode === HINT_NO_DISPLAY;
}

export function formatConnectionStatus(
  phase: SessionPhase,
  _sessionMessage: string,
  pathKind: string,
  rttMs: number,
  _fps: number,
  strings: RcStrings,
): string {
  switch (phase) {
    case SessionPhase.Connected: {
      const parts: string[] = [];
      if (pathKind === 'lan' || pathKind === 'lan_direct') {
        parts.push(strings.statusLanDirect);
      } else if (pathKind === 'direct' || pathKind === 'p2p') {
        parts.push(strings.statusDirect);
      } else if (pathKind === 'relay') {
        parts.push(strings.statusRelay);
      } else if (pathKind === 'public') {
        parts.push(strings.statusTryingDirect);
      }
      if (rttMs > 0) {
        parts.push(`${Math.round(rttMs)} ms`);
      }
      if (parts.length === 0) {
        parts.push(strings.hubConnected);
      }
      return parts.join(' · ');
    }
    case SessionPhase.WaitingConsent:
      return strings.hubWaitingConsent;
    case SessionPhase.Connecting:
      return strings.hubConnecting;
    case SessionPhase.Paused:
      return strings.hubWaitingDirect;
    case SessionPhase.Disconnected:
      return strings.hubDisconnected;
    case SessionPhase.Error:
      return strings.hubConnFailed;
    case SessionPhase.Idle:
    default:
      return '';
  }
}

export function cleanWindowSubtitle(win: RunningWindowItem, _strings: RcStrings): string {
  const title: string = win.title.trim();
  const app: string = win.appName.trim();
  if (title.length === 0 || (app.length > 0 && title.toLowerCase() === app.toLowerCase())) {
    return '';
  }
  const suffixes: string[] = [
    ` - ${app}`,
    ` — ${app}`,
    ` – ${app}`,
    ` | ${app}`,
    ' - Visual Studio Code',
    ' - Google Chrome',
    ' - Microsoft Edge',
    ' — Mozilla Firefox',
  ];
  let cleaned: string = title;
  const lowerTitle: string = cleaned.toLowerCase();
  for (let i = 0; i < suffixes.length; i++) {
    const suffix: string = suffixes[i];
    if (suffix.length <= 3) {
      continue;
    }
    if (cleaned.length > suffix.length && lowerTitle.endsWith(suffix.toLowerCase())) {
      cleaned = cleaned.substring(0, cleaned.length - suffix.length).trim();
      break;
    }
  }
  return (app.length > 0 && cleaned.toLowerCase() === app.toLowerCase()) ? '' : cleaned;
}

function traceCanvasRoundedRect(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  radius: number,
): void {
  const r: number = Math.max(0, Math.min(radius, Math.min(w, h) / 2));
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  if (r > 0) {
    ctx.arc(x + w - r, y + r, r, -Math.PI / 2, 0, false);
  }
  ctx.lineTo(x + w, y + h - r);
  if (r > 0) {
    ctx.arc(x + w - r, y + h - r, r, 0, Math.PI / 2, false);
  }
  ctx.lineTo(x + r, y + h);
  if (r > 0) {
    ctx.arc(x + r, y + h - r, r, Math.PI / 2, Math.PI, false);
  }
  ctx.lineTo(x, y + r);
  if (r > 0) {
    ctx.arc(x + r, y + r, r, Math.PI, Math.PI * 1.5, false);
  }
  ctx.closePath();
}

/**
 * Crisp diagonal OpenInFull icon matching Android `Icons.Rounded.OpenInFull`.
 */
@ComponentV2
struct OpenInFullIcon {
  @Param iconSize: number = 13;
  @Param tint: string = '#FFFFFFFF';

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  @Monitor('iconSize', 'tint')
  onPropChange(): void {
    this.draw();
  }

  private draw(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.clearRect(0, 0, w, h);
    const u: number = Math.min(w, h) / 24;
    ctx.strokeStyle = argbToCssRgba(this.tint);
    ctx.lineWidth = Math.max(1.2, 2.2 * u);
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    // Top-right corner arrow
    ctx.beginPath();
    ctx.moveTo(14 * u, 4 * u);
    ctx.lineTo(20 * u, 4 * u);
    ctx.lineTo(20 * u, 10 * u);
    ctx.moveTo(20 * u, 4 * u);
    ctx.lineTo(13.5 * u, 10.5 * u);
    // Bottom-left corner arrow
    ctx.moveTo(10 * u, 20 * u);
    ctx.lineTo(4 * u, 20 * u);
    ctx.lineTo(4 * u, 14 * u);
    ctx.moveTo(4 * u, 20 * u);
    ctx.lineTo(10.5 * u, 13.5 * u);
    ctx.stroke();
  }

  build() {
    Canvas(this.ctx)
      .width(this.iconSize)
      .height(this.iconSize)
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)
      .onReady(() => {
        this.ready = true;
        this.draw();
      })
      .onAreaChange(() => {
        this.draw();
      })
  }
}

function isRemoteControlApp(appKey: string): boolean {
  const k: string = appKey.toLowerCase();
  return k === 'remote-control' || k.startsWith('remote-control.exe');
}

function queryWindowRectVp(uiContext: UIContext, elementId: string): WindowRectVp | null {
  try {
    const info: componentUtils.ComponentInfo = uiContext.getComponentUtils().getRectangleById(elementId);
    if (!info || !info.size || !info.windowOffset) {
      return null;
    }
    const w: number = uiContext.px2vp(info.size.width);
    const h: number = uiContext.px2vp(info.size.height);
    if (w <= 0 || h <= 0) {
      return null;
    }
    const left: number = uiContext.px2vp(info.windowOffset.x);
    const top: number = uiContext.px2vp(info.windowOffset.y);
    return {
      left: left,
      top: top,
      right: left + w,
      bottom: top + h,
    };
  } catch {
    return null;
  }
}

function intersectRect(a: WindowRectVp, b: WindowRectVp): WindowRectVp | null {
  const left: number = Math.max(a.left, b.left);
  const top: number = Math.max(a.top, b.top);
  const right: number = Math.min(a.right, b.right);
  const bottom: number = Math.min(a.bottom, b.bottom);
  if (right <= left || bottom <= top) {
    return null;
  }
  return { left: left, top: top, right: right, bottom: bottom };
}

function expandRect(r: WindowRectVp, pad: number): WindowRectVp {
  return {
    left: r.left - pad,
    top: r.top - pad,
    right: r.right + pad,
    bottom: r.bottom + pad,
  };
}

function pointInRect(x: number, y: number, r: WindowRectVp): boolean {
  return x >= r.left && x <= r.right && y >= r.top && y <= r.bottom;
}

function extractFingerWindowPos(event: GestureEvent): [number, number] | null {
  if (event.fingerList && event.fingerList.length > 0) {
    const f = event.fingerList[0];
    return [f.globalX, f.globalY];
  }
  return null;
}

/**
 * Monitor spaces switcher pill with a single spring-animated sliding thumb
 * in horizontal Scroll content coordinates.
 */
@ComponentV2
export struct MonitorSpacesPill {
  @Param monitors: MonitorInfo[] = [];
  @Param currentIndex: number = 0;
  @Param hostMac: boolean = false;
  @Param vdriverStatus: number = VDRIVER_INSTALLED;
  @Param sessionPhase: SessionPhase = SessionPhase.Connected;
  @Param compact: boolean = false;
  @Param hotTargetMonitorIndex: number | null = null;
  @Event onSelectMonitor: (index: number) => void = () => {};
  @Event onCreateDisplay: () => void = () => {};
  @Event onCloseVirtualDisplay: (id: string) => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private thumbX: number = 0;
  @Local private thumbW: number = 0;
  @Local private thumbReady: boolean = false;

  private readonly scroller: Scroller = new Scroller();
  private readonly tabBounds: Map<string, TabLocalBounds> = new Map<string, TabLocalBounds>();
  private env: WindowEnvStore = windowEnv;
  private mounted: boolean = true;
  private thumbSyncTimer: number = -1;
  private pendingThumbAnimated: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
  }

  aboutToDisappear(): void {
    this.mounted = false;
    if (this.thumbSyncTimer !== -1) {
      clearTimeout(this.thumbSyncTimer);
      this.thumbSyncTimer = -1;
    }
  }

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get virtualCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.monitors.length; i++) {
      if (this.monitors[i].isVirtual) {
        count++;
      }
    }
    return count;
  }

  @Computed
  get showAddVirtualButton(): boolean {
    return !(this.hostMac && this.vdriverStatus !== VDRIVER_INSTALLED);
  }

  @Computed
  get canAddVirtual(): boolean {
    return this.sessionPhase === SessionPhase.Connected && this.virtualCount < MAX_VIRTUAL_DISPLAYS;
  }

  @Monitor('monitors')
  onMonitorsChanged(): void {
    const validKeys: Set<string> = new Set<string>();
    for (let i = 0; i < this.monitors.length; i++) {
      validKeys.add(monitorStableKey(this.monitors[i]));
    }
    const staleKeys: string[] = [];
    this.tabBounds.forEach((_val: TabLocalBounds, key: string): void => {
      if (!validKeys.has(key)) {
        staleKeys.push(key);
      }
    });
    for (let i = 0; i < staleKeys.length; i++) {
      this.tabBounds.delete(staleKeys[i]);
    }
    this.scheduleSyncThumb(true);
  }

  @Monitor('currentIndex')
  onCurrentIndexChanged(): void {
    this.scheduleSyncThumb(true);
  }

  private scheduleSyncThumb(animated: boolean): void {
    this.pendingThumbAnimated = this.pendingThumbAnimated || animated;
    if (this.thumbSyncTimer !== -1) {
      return;
    }
    this.thumbSyncTimer = setTimeout((): void => {
      this.thumbSyncTimer = -1;
      const anim: boolean = this.pendingThumbAnimated;
      this.pendingThumbAnimated = false;
      if (!this.mounted) {
        return;
      }
      this.syncThumbToCurrent(anim);
    }, 16);
  }

  private findCurrentMonitor(): MonitorInfo | null {
    for (let i = 0; i < this.monitors.length; i++) {
      if (this.monitors[i].index === this.currentIndex) {
        return this.monitors[i];
      }
    }
    return this.monitors.length > 0 ? this.monitors[0] : null;
  }

  private syncThumbToCurrent(animated: boolean): void {
    const active: MonitorInfo | null = this.findCurrentMonitor();
    if (active === null) {
      this.thumbReady = false;
      this.thumbW = 0;
      return;
    }
    const bounds: TabLocalBounds | undefined = this.tabBounds.get(monitorStableKey(active));
    if (bounds === undefined || bounds.w <= 0) {
      return;
    }
    if (!animated || !this.thumbReady) {
      this.thumbX = bounds.x;
      this.thumbW = bounds.w;
      this.thumbReady = true;
    } else {
      animateMonitorPill(this.getUIContext(), (): void => {
        this.thumbX = bounds.x;
        this.thumbW = bounds.w;
      });
    }
    const scrollTarget: number = Math.max(0, bounds.x - 24);
    this.scroller.scrollTo({ xOffset: scrollTarget, yOffset: 0, animation: animated });
  }

  private onTabMeasured(m: MonitorInfo, newArea: Area): void {
    const x: number = typeof newArea.position.x === 'number' ? newArea.position.x : 0;
    const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
    if (w <= 0) {
      return;
    }
    const key: string = monitorStableKey(m);
    const prev: TabLocalBounds | undefined = this.tabBounds.get(key);
    if (prev !== undefined && Math.abs(prev.x - x) < 0.5 && Math.abs(prev.w - w) < 0.5) {
      return;
    }
    this.tabBounds.set(key, { x: x, w: w });
    if (m.index === this.currentIndex) {
      this.scheduleSyncThumb(this.thumbReady);
    }
  }

  build() {
    Row() {
      Scroll(this.scroller) {
        Stack({ alignContent: Alignment.Start }) {
          if (this.thumbReady && this.thumbW > 0) {
            Column()
              .width(this.thumbW)
              .height(this.compact ? 26 : 30)
              .borderRadius(999)
              .backgroundColor(this.palette.segThumb)
              .border({ width: 0.7, color: this.palette.segThumbBorder, radius: 999 })
              .shadow({
                radius: 6,
                color: this.palette.segThumbShadow,
                offsetX: 0,
                offsetY: 2,
              })
              .translate({ x: this.thumbX })
              .hitTestBehavior(HitTestMode.None)
          }

          Row({ space: 2 }) {
            ForEach(this.monitors, (m: MonitorInfo, idx: number) => {
              Row({ space: 5 }) {
                Text(this.strings.monitorTitleAt(this.monitors, idx))
                  .fontSize(this.compact ? 11.5 : 12.5)
                  .fontWeight(600)
                  .fontColor((m.index === this.currentIndex || this.hotTargetMonitorIndex === m.index)
                    ? this.palette.label
                    : this.palette.label2)
                  .maxLines(1)

                if (m.isVirtual && this.strings.monitorKind(m.kind).length > 0) {
                  Row() {
                    Text(this.strings.monitorKind(m.kind))
                      .fontSize(10)
                      .fontWeight(600)
                      .fontColor(this.palette.label2)
                      .maxLines(1)
                  }
                  .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                  .borderRadius(999)
                  .backgroundColor(this.palette.bgField)
                }

                if (m.shortRes.length > 0 && !this.compact) {
                  Text(m.shortRes)
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.label3)
                    .maxLines(1)
                }

                if (m.isVirtual && m.kind !== VDISP_KIND_PERSISTENT && m.id.length > 0) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph(RcSymbols.CLOSE)
                      .fontSize(10)
                      .fontColor([this.palette.label2])
                      .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                  }
                  .width(17)
                  .height(17)
                  .borderRadius(8.5)
                  .backgroundColor(this.env.isDark ? '#1CFFFFFF' : '#14000000')
                  .accessibilityText(this.strings.closeVirtualDisplay)
                  .onClick(() => {
                    this.onHaptic();
                    this.onCloseVirtualDisplay(m.id);
                  })
                }
              }
              .id(monitorTabElementId(m.index))
              .height(this.compact ? 26 : 30)
              .padding({
                left: this.compact ? 9 : 12,
                right: (m.isVirtual && m.kind !== VDISP_KIND_PERSISTENT && m.id.length > 0)
                  ? 8
                  : (this.compact ? 9 : 12),
              })
              .borderRadius(999)
              .border({
                width: this.hotTargetMonitorIndex === m.index ? 2.0 : 0,
                color: this.hotTargetMonitorIndex === m.index
                  ? (this.env.isDark ? '#EBFFFFFF' : this.palette.accent)
                  : '#00000000',
                radius: 999,
              })
              .backgroundColor(this.hotTargetMonitorIndex === m.index
                ? (this.env.isDark ? '#24FFFFFF' : '#1F0A84FF')
                : '#00000000')
              .scale({
                x: this.hotTargetMonitorIndex === m.index ? 1.05 : 1.0,
                y: this.hotTargetMonitorIndex === m.index ? 1.05 : 1.0,
              })
              .animation({ curve: curves.interpolatingSpring(0, 1, 500, 32.2) })
              .alignItems(VerticalAlign.Center)
              .onAreaChange((_oldArea: Area, newArea: Area) => {
                this.onTabMeasured(m, newArea);
              })
              .onClick(() => {
                if (m.index !== this.currentIndex) {
                  this.onHaptic();
                  this.onSelectMonitor(m.index);
                }
              })
            }, (m: MonitorInfo, idx: number) => `${monitorStableKey(m)}_v${virtualMonitorOrdinal(this.monitors, idx)}_k${m.kind}`)

            if (this.showAddVirtualButton) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(RcSymbols.PLUS)
                  .fontSize(this.compact ? 13 : 15)
                  .fontColor([this.palette.label2])
                  .renderingStrategy(SymbolRenderingStrategy.SINGLE)
              }
              .width(this.compact ? 26 : 30)
              .height(this.compact ? 26 : 30)
              .borderRadius(999)
              .opacity(this.canAddVirtual ? 1.0 : 0.35)
              .enabled(this.canAddVirtual)
              .accessibilityText(this.strings.createVirtualDisplay)
              .onClick(() => {
                if (!this.canAddVirtual) {
                  return;
                }
                this.onHaptic();
                this.onCreateDisplay();
              })
            }
          }
          .alignItems(VerticalAlign.Center)
        }
        .height(this.compact ? 26 : 30)
      }
      .id(HUB_MONITOR_PILL_VIEWPORT_ID)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .clip(true)
    }
    .constraintSize({ maxWidth: '100%' })
    .padding({ left: 3, right: 3, top: 3, bottom: 3 })
    .borderRadius(999)
    .clip(true)
    .backgroundColor(this.palette.segTrack)
    .border({ width: 0.7, color: this.palette.chipBorder, radius: 999 })
    .alignItems(VerticalAlign.Center)
  }
}

const TAHOE_DOCK_FILL_DARK: Array<[string, number]> = [
  ['#1CFFFFFF', 0.0],
  ['#2B141824', 0.48],
  ['#3D0D101A', 1.0],
];

const TAHOE_DOCK_FILL_LIGHT: Array<[string, number]> = [
  ['#66FFFFFF', 0.0],
  ['#45F4F7FC', 0.48],
  ['#59ECEFF8', 1.0],
];

const TAHOE_DOCK_SHEEN_DARK: Array<[string, number]> = [
  ['#2EFFFFFF', 0.0],
  ['#0AFFFFFF', 0.36],
  ['#00FFFFFF', 0.58],
  ['#14FFFFFF', 1.0],
];

const TAHOE_DOCK_SHEEN_LIGHT: Array<[string, number]> = [
  ['#80FFFFFF', 0.0],
  ['#14FFFFFF', 0.36],
  ['#00FFFFFF', 0.58],
  ['#14FFFFFF', 1.0],
];

const TAHOE_DOCK_RIM_DARK: Array<[number, string]> = [
  [0.0, '#ADFFFFFF'],
  [0.34, '#29FFFFFF'],
  [0.64, '#14FFFFFF'],
  [1.0, '#66FFFFFF'],
];

const TAHOE_DOCK_RIM_LIGHT: Array<[number, string]> = [
  [0.0, '#F5FFFFFF'],
  [0.34, '#140F172A'],
  [0.64, '#1F0F172A'],
  [1.0, '#D9FFFFFF'],
];

/**
 * 2x2 macOS-style Launchpad squircle icon for the pinned "All" item in MacOsFloatingDock,
 * matching Android `LaunchpadGridIcon` (`HubScreen.kt`).
 */
@ComponentV2
struct LaunchpadGridIcon {
  @Param iconSize: number = MobileUiTokens.dock.tileSize;
  @Param active: boolean = false;

  private env: WindowEnvStore = windowEnv;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  @Monitor('iconSize', 'active', 'env.isDark')
  onVisualChange(): void {
    this.draw();
  }

  private draw(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    const isDark: boolean = this.env.isDark;
    const r: number = Math.min(w, h) * (MobileUiTokens.dock.iconRadius / MobileUiTokens.dock.tileSize);

    ctx.clearRect(0, 0, w, h);

    // 1. Squircle base gradient fill
    ctx.save();
    traceCanvasRoundedRect(ctx, 0, 0, w, h, r);
    const baseGrad: CanvasGradient = ctx.createLinearGradient(0, 0, 0, h);
    if (isDark) {
      baseGrad.addColorStop(0.0, argbToCssRgba('#FF424652'));
      baseGrad.addColorStop(1.0, argbToCssRgba('#FF20222B'));
    } else {
      baseGrad.addColorStop(0.0, argbToCssRgba('#FFFFFFFF'));
      baseGrad.addColorStop(1.0, argbToCssRgba('#FFE4EAF4'));
    }
    ctx.fillStyle = baseGrad;
    ctx.fill();

    // 2. Top 38% specular sheen clipped inside squircle
    ctx.clip();
    const sheenH: number = h * 0.38;
    const sheenGrad: CanvasGradient = ctx.createLinearGradient(0, 0, 0, sheenH);
    sheenGrad.addColorStop(0.0, argbToCssRgba(isDark ? '#29FFFFFF' : '#B8FFFFFF'));
    sheenGrad.addColorStop(1.0, 'rgba(255, 255, 255, 0)');
    ctx.fillStyle = sheenGrad;
    ctx.fillRect(0, 0, w, sheenH);
    ctx.restore();

    // 3. 2x2 vibrant macOS Launchpad rounded squares inside glyphSize = iconSize * 0.72 (24u grid)
    const glyphSize: number = Math.min(w, h) * 0.72;
    const gx: number = (w - glyphSize) * 0.5;
    const gy: number = (h - glyphSize) * 0.5;
    const u: number = glyphSize / 24.0;
    const cellSize: number = 8.4 * u;
    const cellR: number = 2.4 * u;
    const cells: Array<[number, number, string, string]> = [
      [2.4 * u, 2.4 * u, '#FF5AC8FA', '#FF0A84FF'],
      [13.2 * u, 2.4 * u, '#FF63E686', '#FF30D158'],
      [2.4 * u, 13.2 * u, '#FFFFB340', '#FFFF7A00'],
      [13.2 * u, 13.2 * u, '#FFFF6482', '#FFFF2D55'],
    ];
    for (let i = 0; i < cells.length; i++) {
      const cx: number = gx + cells[i][0];
      const cy: number = gy + cells[i][1];
      const cellGrad: CanvasGradient = ctx.createLinearGradient(cx, cy, cx, cy + cellSize);
      cellGrad.addColorStop(0.0, argbToCssRgba(cells[i][2]));
      cellGrad.addColorStop(1.0, argbToCssRgba(cells[i][3]));
      ctx.fillStyle = cellGrad;
      traceCanvasRoundedRect(ctx, cx, cy, cellSize, cellSize, cellR);
      ctx.fill();
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Canvas(this.ctx)
        .width(this.iconSize)
        .height(this.iconSize)
        .hitTestBehavior(HitTestMode.None)
        .focusable(false)
        .onReady(() => {
          this.ready = true;
          this.draw();
        })
        .onAreaChange(() => {
          this.draw();
        })
    }
    .width(this.iconSize)
    .height(this.iconSize)
    .borderRadius(this.iconSize * (MobileUiTokens.dock.iconRadius / MobileUiTokens.dock.tileSize))
    .hitTestBehavior(HitTestMode.None)
  }
}

/**
 * 1vp inset vertical inner meniscus stroke for the Tahoe Air Dock tray (`HubScreen.kt`).
 */
@ComponentV2
struct DockInnerMeniscus {
  @Param trayW: number = 0;
  @Param trayH: number = 0;
  @Param cornerRadius: number = MobileUiTokens.dock.radius;

  private env: WindowEnvStore = windowEnv;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  @Monitor('trayW', 'trayH', 'cornerRadius', 'env.isDark')
  onVisualChange(): void {
    this.draw();
  }

  private draw(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 4 || h <= 4) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.clearRect(0, 0, w, h);
    const inset: number = 1.0;
    const rw: number = Math.max(1, w - inset * 2);
    const rh: number = Math.max(1, h - inset * 2);
    const r: number = Math.max(1, this.cornerRadius - 1.0);
    const grad: CanvasGradient = ctx.createLinearGradient(0, inset, 0, inset + rh);
    if (this.env.isDark) {
      grad.addColorStop(0.0, argbToCssRgba('#70FFFFFF'));
      grad.addColorStop(0.20, 'rgba(255, 255, 255, 0)');
      grad.addColorStop(0.80, 'rgba(255, 255, 255, 0)');
      grad.addColorStop(1.0, argbToCssRgba('#24FFFFFF'));
    } else {
      grad.addColorStop(0.0, argbToCssRgba('#EBFFFFFF'));
      grad.addColorStop(0.20, 'rgba(255, 255, 255, 0)');
      grad.addColorStop(0.80, 'rgba(255, 255, 255, 0)');
      grad.addColorStop(1.0, 'rgba(255, 255, 255, 0)');
    }
    traceCanvasRoundedRect(ctx, inset, inset, rw, rh, r);
    ctx.lineWidth = 1.0;
    ctx.strokeStyle = grad;
    ctx.stroke();
  }

  build() {
    Canvas(this.ctx)
      .width(this.trayW)
      .height(this.trayH)
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)
      .onReady(() => {
        this.ready = true;
        this.draw();
      })
      .onAreaChange(() => {
        this.draw();
      })
  }
}

/**
 * Lightweight GPU-only animated Dock icon tile matching macOS Tahoe proportions.
 * Transforms and opacity apply strictly to the inner icon box so outer hit targets remain rock-solid.
 */
@ComponentV2
struct DockIconTile {
  @Param entry: DockAppEntry = { appKey: '', appName: '', count: 0 };
  @Param index: number = 0;
  @Param tileSize: number = MobileUiTokens.dock.tileSize;
  @Param trayHeight: number = MobileUiTokens.dock.trayHeight;
  @Param padV: number = MobileUiTokens.dock.padV;
  @Param compact: boolean = false;
  @Param selected: boolean = false;
  @Param dimmed: boolean = false;
  @Param waveIndex: number = -99;
  @Param waveToken: number = 0;
  @Param iconBitmap: image.PixelMap | undefined = undefined;
  @Param isRemoteControl: boolean = false;
  @Param isLaunchpad: boolean = false;
  @Event onSelect: () => void = () => {};

  @Local private pressScaleX: number = 1.0;
  @Local private pressScaleY: number = 1.0;
  @Local private pressOffsetY: number = 0;
  @Local private waveScaleX: number = 1.0;
  @Local private waveScaleY: number = 1.0;
  @Local private waveOffsetY: number = 0;

  private env: WindowEnvStore = windowEnv;
  private phase2TimerId: number = -1;
  private phase3TimerId: number = -1;

  aboutToDisappear(): void {
    this.clearWaveTimers();
  }

  private clearWaveTimers(): void {
    if (this.phase2TimerId >= 0) {
      clearTimeout(this.phase2TimerId);
      this.phase2TimerId = -1;
    }
    if (this.phase3TimerId >= 0) {
      clearTimeout(this.phase3TimerId);
      this.phase3TimerId = -1;
    }
  }

  @Monitor('waveToken')
  onWaveTokenChanged(): void {
    if (this.waveToken <= 0) {
      return;
    }
    const dist: number = Math.abs(this.index - this.waveIndex);
    if (dist > 1) {
      return;
    }
    this.clearWaveTimers();
    if (dist === 0) {
      // 3-phase tap bounce: P1 110ms -> P2 90ms -> P3 spring (0.54, 440)
      try {
        this.getUIContext().animateTo({ duration: 110, curve: Curve.EaseOut }, () => {
          this.waveOffsetY = -4.5;
          this.waveScaleX = 1.08;
          this.waveScaleY = 1.12;
        });
      } catch {
        this.waveOffsetY = -4.5;
        this.waveScaleX = 1.08;
        this.waveScaleY = 1.12;
      }
      this.phase2TimerId = setTimeout(() => {
        this.phase2TimerId = -1;
        try {
          this.getUIContext().animateTo({ duration: 90, curve: Curve.EaseInOut }, () => {
            this.waveOffsetY = 1.0;
            this.waveScaleX = 1.04;
            this.waveScaleY = 0.95;
          });
        } catch {
          this.waveOffsetY = 1.0;
          this.waveScaleX = 1.04;
          this.waveScaleY = 0.95;
        }
      }, 110);
      this.phase3TimerId = setTimeout(() => {
        this.phase3TimerId = -1;
        try {
          this.getUIContext().animateTo(
            { curve: curves.interpolatingSpring(0, 1, 440, 22.65) },
            () => {
              this.waveOffsetY = 0;
              this.waveScaleX = 1.0;
              this.waveScaleY = 1.0;
            },
          );
        } catch {
          this.waveOffsetY = 0;
          this.waveScaleX = 1.0;
          this.waveScaleY = 1.0;
        }
      }, 200);
    } else {
      // Neighbor sympathetic wave: 105ms -> spring (0.56, 420)
      try {
        this.getUIContext().animateTo({ duration: 105, curve: Curve.EaseOut }, () => {
          this.waveOffsetY = -2.0;
          this.waveScaleX = 1.05;
          this.waveScaleY = 1.05;
        });
      } catch {
        this.waveOffsetY = -2.0;
        this.waveScaleX = 1.05;
        this.waveScaleY = 1.05;
      }
      this.phase2TimerId = setTimeout(() => {
        this.phase2TimerId = -1;
        try {
          this.getUIContext().animateTo(
            { curve: curves.interpolatingSpring(0, 1, 420, 22.95) },
            () => {
              this.waveOffsetY = 0;
              this.waveScaleX = 1.0;
              this.waveScaleY = 1.0;
            },
          );
        } catch {
          this.waveOffsetY = 0;
          this.waveScaleX = 1.0;
          this.waveScaleY = 1.0;
        }
      }, 105);
    }
  }

  private handleTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      try {
        this.getUIContext().animateTo({ duration: 65, curve: Curve.FastOutSlowIn }, () => {
          this.pressScaleX = 1.07;
          this.pressScaleY = 0.82;
          this.pressOffsetY = 1.5;
        });
      } catch {
        this.pressScaleX = 1.07;
        this.pressScaleY = 0.82;
        this.pressOffsetY = 1.5;
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      try {
        this.getUIContext().animateTo(
          { curve: curves.interpolatingSpring(0, 1, 580, 37.57) },
          () => {
            this.pressScaleX = 1.0;
            this.pressScaleY = 1.0;
            this.pressOffsetY = 0;
          },
        );
      } catch {
        this.pressScaleX = 1.0;
        this.pressScaleY = 1.0;
        this.pressOffsetY = 0;
      }
    }
  }

  @Computed
  get iconSize(): number {
    return this.tileSize;
  }

  @Computed
  get dotSize(): number {
    return MobileUiTokens.dock.dotSize;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.isLaunchpad) {
          LaunchpadGridIcon({
            iconSize: this.iconSize,
            active: this.selected,
          })
        } else if (this.iconBitmap !== undefined) {
          Image(this.iconBitmap)
            .width(this.iconSize)
            .height(this.iconSize)
            .objectFit(ImageFit.Contain)
            .interpolation(ImageInterpolation.High)
            .draggable(false)
        } else if (this.isRemoteControl) {
          Image($r('app.media.app_icon'))
            .width(this.iconSize)
            .height(this.iconSize)
            .borderRadius(MobileUiTokens.dock.iconRadius)
            .objectFit(ImageFit.Cover)
            .interpolation(ImageInterpolation.High)
            .draggable(false)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Text(appVisualFor(this.entry.appKey, this.entry.appName).monogram)
              .fontSize(Math.round(this.iconSize * 0.44))
              .fontWeight(this.selected ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(appVisualFor(this.entry.appKey, this.entry.appName).fg)
          }
          .width(this.iconSize)
          .height(this.iconSize)
          .borderRadius(MobileUiTokens.dock.iconRadius)
          .backgroundColor(appVisualFor(this.entry.appKey, this.entry.appName).bg)
        }
      }
      .width(this.iconSize)
      .height(this.iconSize)
      .scale({
        x: this.pressScaleX * this.waveScaleX,
        y: this.pressScaleY * this.waveScaleY,
      })
      .translate({ x: 0, y: this.pressOffsetY + this.waveOffsetY })
      .hitTestBehavior(HitTestMode.None)

      if (this.selected) {
        Stack({ alignContent: Alignment.Bottom }) {
          Column()
            .width(this.dotSize)
            .height(this.dotSize)
            .borderRadius(this.dotSize / 2)
            .backgroundColor(this.env.isDark ? '#D9FFFFFF' : '#8C1D1D1F')
            .margin({ bottom: Math.max(2, (this.padV - this.dotSize) * 0.5) })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width(this.tileSize)
    .height(this.trayHeight)
    .accessibilityText(this.entry.appName)
    .onTouch((event: TouchEvent) => this.handleTouch(event))
    .onClick(() => this.onSelect())
  }
}

/**
 * Floating macOS 26 Tahoe Air Liquid Glass app filter dock.
 */
@ComponentV2
export struct MacOsFloatingDock {
  @Param apps: DockAppEntry[] = [];
  @Param selectedAppKey: string | null = null;
  @Param availableWidth: number = 320;
  @Param sideBySide: boolean = false;
  @Param compact: boolean = false;
  @Param assetsRevision: number = 0;
  @Param store: RcAppStore = rcAppStore;
  @Event onSelectApp: (appKey: string | null) => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private waveIndex: number = -99;
  @Local private waveToken: number = 0;

  private env: WindowEnvStore = windowEnv;
  private readonly dockScroller: Scroller = new Scroller();

  @Computed
  get isCompact(): boolean {
    return this.compact;
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get metrics(): DockMetrics {
    return computeDockMetrics(this.availableWidth, this.apps.length + 1, this.isCompact);
  }

  @Computed
  get trayHeight(): number {
    return MobileUiTokens.dock.trayHeight;
  }

  @Computed
  get padV(): number {
    return MobileUiTokens.dock.padV;
  }

  @Computed
  get padH(): number {
    return MobileUiTokens.dock.padH;
  }

  @Computed
  get trayRadius(): number {
    return MobileUiTokens.dock.radius;
  }

  @Computed
  get dividerH(): number {
    return MobileUiTokens.dock.dividerHeight;
  }

  @Computed
  get dividerMargin(): number {
    return MobileUiTokens.dock.dividerMargin;
  }

  @Computed
  get dockWidth(): number {
    const maxW: number = Math.max(120, this.availableWidth);
    if (this.metrics.needsScroll) {
      return maxW;
    }
    const contentW: number = dockContentWidth(MobileUiTokens.dock.tileSize, this.apps.length + 1);
    return Math.min(maxW, Math.ceil(contentW));
  }

  @Computed
  get trayFillStops(): Array<[string, number]> {
    return scaleGlassGradientStops(
      this.env.isDark ? TAHOE_DOCK_FILL_DARK : TAHOE_DOCK_FILL_LIGHT,
      this.env.glassTranslucency,
      this.env.isDark ? 0.30 : 0.34,
      this.env.isDark ? 1.38 : 1.25,
    );
  }

  @Computed
  get trayBlurRadius(): number {
    return Math.max(0, Math.round(scaleGlassBlurRadius(14, this.env.glassBlur)));
  }

  private resolveDockBitmap(appKey: string): image.PixelMap | undefined {
    const rev: number = this.assetsRevision;
    if (rev < 0) {
      return undefined;
    }
    const dockAsset: DockIconAsset | undefined = this.store.dockIcons.get(appKey);
    if (dockAsset !== undefined) {
      return dockAsset.bitmap;
    }
    return this.store.appIcons.get(appKey);
  }

  private triggerWave(tileIdx: number): void {
    this.waveIndex = tileIdx;
    this.waveToken += 1;
  }

  @Builder
  private buildDockContent(): void {
    Row() {
      // Pinned "All" Launchpad tile (index 0 in wave coordinates)
      DockIconTile({
        entry: { appKey: '__all__', appName: this.strings.hubAllApps, count: this.apps.length },
        index: 0,
        tileSize: MobileUiTokens.dock.tileSize,
        trayHeight: this.trayHeight,
        padV: this.padV,
        compact: this.isCompact,
        selected: this.selectedAppKey === null,
        dimmed: this.selectedAppKey !== null,
        waveIndex: this.waveIndex,
        waveToken: this.waveToken,
        isLaunchpad: true,
        onSelect: () => {
          this.onHaptic();
          this.triggerWave(0);
          if (this.selectedAppKey !== null) {
            this.onSelectApp(null);
          }
        },
      })

      // Strictly centered divider sharing exact centerY with All & app tiles
      Column()
        .width(1)
        .height(this.dividerH)
        .margin({
          left: this.dividerMargin,
          right: this.dividerMargin,
        })
        .backgroundColor(this.env.isDark ? '#38FFFFFF' : '#290F172A')

      // App list with identical slot height and strict vertical centering
      if (this.metrics.needsScroll) {
        Scroll(this.dockScroller) {
          Row({ space: MobileUiTokens.dock.gap }) {
            ForEach(this.apps, (entry: DockAppEntry, index: number) => {
              DockIconTile({
                entry: entry,
                index: index + 1,
                tileSize: MobileUiTokens.dock.tileSize,
                trayHeight: this.trayHeight,
                padV: this.padV,
                compact: this.isCompact,
                selected: this.selectedAppKey === entry.appKey,
                dimmed: this.selectedAppKey !== null && this.selectedAppKey !== entry.appKey,
                waveIndex: this.waveIndex,
                waveToken: this.waveToken,
                iconBitmap: this.resolveDockBitmap(entry.appKey),
                isRemoteControl: isRemoteControlApp(entry.appKey),
                onSelect: () => {
                  this.onHaptic();
                  this.triggerWave(index + 1);
                  this.onSelectApp(this.selectedAppKey === entry.appKey ? null : entry.appKey);
                },
              })
            }, (entry: DockAppEntry) => entry.appKey)
          }
          .height(this.trayHeight)
          .alignItems(VerticalAlign.Center)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(16) })
        .layoutWeight(1)
        .height(this.trayHeight)
        .clip(false)
      } else {
        Row({ space: MobileUiTokens.dock.gap }) {
          ForEach(this.apps, (entry: DockAppEntry, index: number) => {
            DockIconTile({
              entry: entry,
              index: index + 1,
              tileSize: MobileUiTokens.dock.tileSize,
              trayHeight: this.trayHeight,
              padV: this.padV,
              compact: this.isCompact,
              selected: this.selectedAppKey === entry.appKey,
              dimmed: this.selectedAppKey !== null && this.selectedAppKey !== entry.appKey,
              waveIndex: this.waveIndex,
              waveToken: this.waveToken,
              iconBitmap: this.resolveDockBitmap(entry.appKey),
              isRemoteControl: isRemoteControlApp(entry.appKey),
              onSelect: () => {
                this.onHaptic();
                this.triggerWave(index + 1);
                this.onSelectApp(this.selectedAppKey === entry.appKey ? null : entry.appKey);
              },
            })
          }, (entry: DockAppEntry) => entry.appKey)
        }
        .height(this.trayHeight)
        .alignItems(VerticalAlign.Center)
      }
    }
    .width(this.dockWidth)
    .height(this.trayHeight)
    .padding({
      left: this.padH,
      right: this.padH,
    })
    .alignItems(VerticalAlign.Center)
    .clip(false)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 0. Dedicated outer shadow layer separated from the translucent glass fill
      Column()
        .width(this.dockWidth)
        .height(this.trayHeight)
        .borderRadius(this.trayRadius)
        .shadow({
          radius: this.isCompact ? 18 : 22,
          color: this.env.isDark ? '#5C000000' : '#1E0F172A',
          offsetX: 0,
          offsetY: 6,
        })
        .hitTestBehavior(HitTestMode.None)

      // 1. macOS 26 Tahoe Air Liquid Glass tray backdrop
      Stack({ alignContent: Alignment.TopStart }) {
        // Frosted vertical sheen
        Column()
          .width(this.dockWidth)
          .height(this.trayHeight)
          .linearGradient({
            angle: 180,
            colors: this.env.isDark ? TAHOE_DOCK_SHEEN_DARK : TAHOE_DOCK_SHEEN_LIGHT,
          })
          .hitTestBehavior(HitTestMode.None)

        // 4-stop diagonal specular rim
        GlassRimStroke({
          strokeW: this.dockWidth,
          strokeH: this.trayHeight,
          cornerRadius: this.trayRadius,
          strokeWidth: 1.0,
          stops: this.env.isDark ? TAHOE_DOCK_RIM_DARK : TAHOE_DOCK_RIM_LIGHT,
        })

        // 1vp inset vertical inner meniscus stroke
        DockInnerMeniscus({
          trayW: this.dockWidth,
          trayH: this.trayHeight,
          cornerRadius: this.trayRadius,
        })
      }
      .width(this.dockWidth)
      .height(this.trayHeight)
      .borderRadius(this.trayRadius)
      .clip(true)
      .backgroundEffect({
        radius: this.trayBlurRadius,
        saturation: 2.0,
        brightness: 1.0,
        color: '#00000000',
      })
      .linearGradient({
        angle: 180,
        colors: this.trayFillStops,
      })
      .hitTestBehavior(HitTestMode.None)

      // 2. Dock tiles (All + divider + apps)
      this.buildDockContent()
    }
    .width(this.dockWidth)
    .height(this.trayHeight)
    .clip(false)
  }
}

/**
 * Single Mission Control window thumbnail card matching Android `WindowThumbCard` (`HubScreen.kt`).
 * Long-press + pan fling gesture is mounted ONLY when `flingEnabled` is true.
 */
@ComponentV2
struct WindowThumbCard {
  @Param win: RunningWindowItem = new RunningWindowItem({
    hwnd: 0,
    id: '',
    appKey: '',
    appName: '',
    title: '',
  });
  @Param cardHeight: number = 112;
  @Param isActive: boolean = false;
  @Param isPinned: boolean = false;
  @Param pulseToken: number = 0;
  @Param isDraggingThis: boolean = false;
  @Param flingEnabled: boolean = false;
  @Param assetsRevision: number = 0;
  @Param store: RcAppStore = rcAppStore;
  @Event onTapCard: (win: RunningWindowItem) => void = () => {};
  @Event onFlingStart: (win: RunningWindowItem, gx: number, gy: number) => void = () => {};
  @Event onFlingMove: (gx: number, gy: number) => void = () => {};
  @Event onFlingEnd: () => void = () => {};
  @Event onFlingCancel: () => void = () => {};

  @Local private pressed: boolean = false;
  @Local private popScale: number = 1.0;
  private env: WindowEnvStore = windowEnv;
  private popTimerId: number = -1;

  aboutToDisappear(): void {
    this.clearPopTimer();
  }

  private clearPopTimer(): void {
    if (this.popTimerId >= 0) {
      clearTimeout(this.popTimerId);
      this.popTimerId = -1;
    }
  }

  @Monitor('isPinned', 'pulseToken')
  onPopPulseChanged(): void {
    this.clearPopTimer();
    if (this.isPinned && this.pulseToken > 0) {
      this.popScale = 0.96;
      try {
        this.getUIContext().animateTo(
          { curve: curves.interpolatingSpring(0, 1, 400, 20.8) },
          () => {
            this.popScale = 1.035;
          },
        );
      } catch {
        this.popScale = 1.035;
      }
      this.popTimerId = setTimeout(() => {
        this.popTimerId = -1;
        try {
          this.getUIContext().animateTo(
            { curve: curves.interpolatingSpring(0, 1, 200, 20.36) },
            () => {
              this.popScale = 1.0;
            },
          );
        } catch {
          this.popScale = 1.0;
        }
      }, 140);
    } else if (this.popScale !== 1.0) {
      try {
        this.getUIContext().animateTo(
          { curve: curves.interpolatingSpring(0, 1, 200, 20.36) },
          () => {
            this.popScale = 1.0;
          },
        );
      } catch {
        this.popScale = 1.0;
      }
    }
  }

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get displayApp(): string {
    if (this.win.appName.length > 0) {
      return this.win.appName;
    }
    if (this.win.title.length > 0) {
      return this.win.title;
    }
    return this.strings.isEn ? 'Window' : '窗口';
  }

  @Computed
  get subtitle(): string {
    return cleanWindowSubtitle(this.win, this.strings);
  }

  private resolveThumb(): image.PixelMap | undefined {
    const rev: number = this.assetsRevision;
    if (rev < 0) {
      return undefined;
    }
    return this.store.windowThumbs.get(this.win.id) ?? this.store.windowThumbs.get(String(this.win.hwnd));
  }

  private resolveAppIcon(): image.PixelMap | undefined {
    const rev: number = this.assetsRevision;
    if (rev < 0) {
      return undefined;
    }
    return this.store.appIcons.get(this.win.appKey);
  }

  private setPressed(next: boolean): void {
    if (this.pressed === next) {
      return;
    }
    animateScale(this.getUIContext(), next, (): void => {
      this.pressed = next;
    });
  }

  @Builder
  private buildCardBody(): void {
    Stack({ alignContent: Alignment.Center }) {
      // Outer 3vp soft selection halo drawn behind the card without shifting layout
      if (this.isActive) {
        Column()
          .width('100%')
          .height(this.cardHeight + 6)
          .margin({ left: -3, right: -3 })
          .borderRadius(19)
          .backgroundColor(this.palette.accentTint)
          .hitTestBehavior(HitTestMode.None)
      }

      Stack({ alignContent: Alignment.BottomStart }) {
        // Preview thumbnail or clean app fallback
        if (this.resolveThumb() !== undefined) {
          Image(this.resolveThumb()!)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .opacity(this.win.minimized ? 0.60 : 1.0)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Column()
              .width('100%')
              .height('100%')
              .linearGradient({
                angle: 180,
                colors: this.env.isDark
                  ? [['#FF1B1E28', 0.0], ['#FF11131A', 1.0]]
                  : [['#FFE9EBEF', 0.0], ['#FFDFE4EE', 1.0]],
              })

            if (isRemoteControlApp(this.win.appKey)) {
              Image($r('app.media.app_icon'))
                .width(36)
                .height(36)
                .borderRadius(10)
                .objectFit(ImageFit.Cover)
                .opacity(0.90)
                .margin({ bottom: 14 })
            } else if (this.resolveAppIcon() !== undefined) {
              Image(this.resolveAppIcon()!)
                .width(36)
                .height(36)
                .borderRadius(10)
                .objectFit(ImageFit.Contain)
                .opacity(0.90)
                .margin({ bottom: 14 })
            } else {
              Stack({ alignContent: Alignment.Center }) {
                Text(appVisualFor(this.win.appKey, this.win.appName).monogram)
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(appVisualFor(this.win.appKey, this.win.appName).fg)
              }
              .width(36)
              .height(36)
              .borderRadius(10)
              .backgroundColor(appVisualFor(this.win.appKey, this.win.appName).bg)
              .opacity(0.90)
              .margin({ bottom: 14 })
            }
          }
          .width('100%')
          .height('100%')
        }

        // Top-right "已最小化" badge when minimized
        if (this.win.minimized) {
          Stack({ alignContent: Alignment.TopEnd }) {
            Row() {
              Text(this.strings.hubMinimized)
                .fontSize(10)
                .fontWeight(600)
                .fontColor('#FFFFFFFF')
                .maxLines(1)
            }
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(999)
            .backgroundColor('#85000000')
            .margin({ top: 7, right: 7 })
          }
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
        }

        // Bottom progressive scrim (42% height, #94000000)
        Column()
          .width('100%')
          .height('42%')
          .linearGradient({
            angle: 180,
            colors: [['#00000000', 0.0], ['#94000000', 1.0]],
          })
          .hitTestBehavior(HitTestMode.None)

        // Centered spring-animated "再点全屏" cue pill on active non-minimized cards
        if (this.isActive && !this.win.minimized) {
          Stack({ alignContent: Alignment.Center }) {
            Row({ space: 5 }) {
              OpenInFullIcon({ iconSize: 12.5, tint: '#FFFFFFFF' })
              Text(this.strings.hubTapFullscreen)
                .fontSize(11.5)
                .fontWeight(600)
                .fontColor('#FFFFFFFF')
                .maxLines(1)
            }
            .height(28)
            .padding({ left: 11, right: 11 })
            .borderRadius(999)
            .backgroundColor('#B814161C')
            .border({ width: 0.75, color: '#47FFFFFF', radius: 999 })
            .shadow({
              radius: 8,
              color: '#6B000000',
              offsetX: 0,
              offsetY: 3,
            })
            .margin({ bottom: 12 })
          }
          .width('100%')
          .height('100%')
          .transition(
            TransitionEffect.OPACITY
              .combine(TransitionEffect.scale({ x: 0.82, y: 0.82 }))
              .animation({ curve: curves.interpolatingSpring(0, 1, 460, 26.6) }),
          )
          .hitTestBehavior(HitTestMode.None)
        }

        // Bottom-left 22vp floating glass pill: [13vp icon] AppName · cleanSubtitle
        Row({ space: 4 }) {
          if (isRemoteControlApp(this.win.appKey)) {
            Image($r('app.media.app_icon'))
              .width(13)
              .height(13)
              .borderRadius(3.5)
              .objectFit(ImageFit.Cover)
          } else if (this.resolveAppIcon() !== undefined) {
            Image(this.resolveAppIcon()!)
              .width(13)
              .height(13)
              .borderRadius(3.5)
              .objectFit(ImageFit.Contain)
          } else {
            Stack({ alignContent: Alignment.Center }) {
              Text(appVisualFor(this.win.appKey, this.win.appName).monogram)
                .fontSize(8)
                .fontWeight(FontWeight.Bold)
                .fontColor(appVisualFor(this.win.appKey, this.win.appName).fg)
            }
            .width(13)
            .height(13)
            .borderRadius(3.5)
            .backgroundColor(appVisualFor(this.win.appKey, this.win.appName).bg)
          }

          Text() {
            Span(this.displayApp)
              .fontColor('#FFFFFFFF')
              .fontWeight(600)
            if (this.subtitle.length > 0) {
              Span(` · ${this.subtitle}`)
                .fontColor('#B8FFFFFF')
                .fontWeight(FontWeight.Normal)
            }
          }
          .fontSize(10.5)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '88%' })
        }
        .height(22)
        .padding({ left: 5, right: 8 })
        .margin({ left: 6, right: 6, bottom: 6 })
        .borderRadius(999)
        .backgroundColor('#A816181E')
        .border({ width: 0.75, color: '#2EFFFFFF', radius: 999 })
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .height(this.cardHeight)
      .borderRadius(16)
      .clip(true)
      .backgroundColor(this.env.isDark ? '#FF15161B' : '#FFE9EBEF')
      .border({
        width: this.isActive ? 2.0 : 0.75,
        color: this.isActive
          ? this.palette.accent
          : (this.env.isDark ? '#1FFFFFFF' : '#14000000'),
        radius: 16,
      })
      .shadow({
        radius: this.isActive ? 11 : 7,
        color: this.isActive ? '#73000000' : '#5E000000',
        offsetX: 0,
        offsetY: this.isActive ? 4 : 2.5,
      })
    }
    .width('100%')
    .height(this.cardHeight)
    .clip(false)
    .opacity(this.isDraggingThis ? 0.55 : 1.0)
    .scale({
      x: this.popScale * (this.isDraggingThis ? 0.96 : 1.0) * (this.pressed ? SCALE_PRESS_PILL : 1.0),
      y: this.popScale * (this.isDraggingThis ? 0.96 : 1.0) * (this.pressed ? SCALE_PRESS_PILL : 1.0),
    })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.setPressed(true);
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.setPressed(false);
      }
    })
    .onClick(() => {
      if (!this.isDraggingThis) {
        this.onTapCard(this.win);
      }
    })
  }

  build() {
    if (this.flingEnabled) {
      Column() {
        this.buildCardBody()
      }
      .width('100%')
      .priorityGesture(
        GestureGroup(
          GestureMode.Sequence,
          LongPressGesture({ repeat: false, duration: 240 })
            .onAction((event: GestureEvent) => {
              const pos: [number, number] | null = extractFingerWindowPos(event);
              if (pos !== null) {
                this.onFlingStart(this.win, pos[0], pos[1]);
              }
            })
            .onActionCancel(() => {
              this.onFlingCancel();
            }),
          PanGesture({ fingers: 1, distance: 1, direction: PanDirection.All })
            .onActionUpdate((event: GestureEvent) => {
              const pos: [number, number] | null = extractFingerWindowPos(event);
              if (pos !== null) {
                this.onFlingMove(pos[0], pos[1]);
              }
            })
            .onActionEnd(() => {
              this.onFlingEnd();
            })
            .onActionCancel(() => {
              this.onFlingCancel();
            }),
        )
          .onCancel(() => {
            this.onFlingCancel();
          }),
      )
    } else {
      Column() {
        this.buildCardBody()
      }
      .width('100%')
    }
  }
}

const HUB_TRAY_RIM_DARK: Array<[number, string]> = [
  [0.0, '#66FFFFFF'],
  [0.30, '#14FFFFFF'],
  [0.68, '#08FFFFFF'],
  [1.0, '#38FFFFFF'],
];

const HUB_TRAY_RIM_LIGHT: Array<[number, string]> = [
  [0.0, '#D9FFFFFF'],
  [0.30, '#38FFFFFF'],
  [0.68, '#1AFFFFFF'],
  [1.0, '#8CFFFFFF'],
];

/**
 * Non-interactive Liquid Glass tray refraction & chroma-gated dominant color ambient wash
 * overlay for portrait/ultrawide monitors inside HubLiveDesktop.
 */
@ComponentV2
struct HubTrayPrismOverlay {
  @Param stageW: number = 0;
  @Param stageH: number = 0;
  @Param cornerRadius: number = HUB_TV_CORNER_RADIUS;
  @Param isDark: boolean = true;
  @Param active: boolean = false;
  @Param domR: number = 0;
  @Param domG: number = 0;
  @Param domB: number = 0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private phaseAngle: number = 0;
  private timerId: number = -1;

  aboutToAppear(): void {
    this.syncTimer();
  }

  aboutToDisappear(): void {
    this.stopTimer();
  }

  @Monitor('active')
  onActiveChanged(): void {
    this.syncTimer();
  }

  @Monitor('stageW', 'stageH', 'isDark', 'domR', 'domG', 'domB')
  onVisualPropsChanged(): void {
    this.draw();
  }

  private stopTimer(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private syncTimer(): void {
    if (this.active) {
      if (this.timerId < 0) {
        this.timerId = setInterval(() => {
          this.phaseAngle = (this.phaseAngle + 0.035) % (Math.PI * 2);
          this.draw();
        }, 90);
      }
    } else {
      this.stopTimer();
    }
  }

  private draw(): void {
    if (!this.ready || this.stageW <= 1 || this.stageH <= 1) {
      return;
    }
    const w: number = this.stageW;
    const h: number = this.stageH;
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.clearRect(0, 0, w, h);

    // 1. Chroma-gated dominant color ambient radial wash
    const maxC: number = Math.max(this.domR, this.domG, this.domB);
    const minC: number = Math.min(this.domR, this.domG, this.domB);
    if (maxC - minC > 18) {
      const r: number = Math.round(this.domR);
      const g: number = Math.round(this.domG);
      const b: number = Math.round(this.domB);
      const cx: number = w * 0.5;
      const cy: number = h * 0.5;
      const rad: number = Math.max(w, h) * 0.62;
      const wash = ctx.createRadialGradient(cx, cy, rad * 0.08, cx, cy, rad);
      const peakA: number = this.isDark ? 0.16 : 0.11;
      wash.addColorStop(0.0, `rgba(${r},${g},${b},${peakA})`);
      wash.addColorStop(0.55, `rgba(${r},${g},${b},${peakA * 0.35})`);
      wash.addColorStop(1.0, `rgba(${r},${g},${b},0)`);
      traceCanvasRoundedRect(ctx, 0, 0, w, h, this.cornerRadius);
      ctx.fillStyle = wash;
      ctx.fill();
    }

    // 2. Rotating subtle prismatic edge refraction
    const cx: number = w * 0.5;
    const cy: number = h * 0.5;
    const span: number = Math.max(w, h) * 0.55;
    const dx: number = Math.cos(this.phaseAngle) * span;
    const dy: number = Math.sin(this.phaseAngle) * span;
    const prism = ctx.createLinearGradient(cx - dx, cy - dy, cx + dx, cy + dy);
    const edgeA: number = this.isDark ? 0.24 : 0.20;
    prism.addColorStop(0.0, `rgba(120,205,255,${edgeA})`);
    prism.addColorStop(0.35, `rgba(255,255,255,${edgeA * 0.35})`);
    prism.addColorStop(0.7, `rgba(182,148,255,${edgeA * 0.85})`);
    prism.addColorStop(1.0, `rgba(120,235,210,${edgeA * 0.65})`);
    traceCanvasRoundedRect(ctx, 1.0, 1.0, Math.max(0, w - 2.0), Math.max(0, h - 2.0), Math.max(0, this.cornerRadius - 1.0));
    ctx.strokeStyle = prism;
    ctx.lineWidth = 1.1;
    ctx.stroke();
  }

  build() {
    Canvas(this.ctx)
      .width(this.stageW)
      .height(this.stageH)
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)
      .onReady(() => {
        this.ready = true;
        this.draw();
      })
      .onAreaChange(() => {
        this.draw();
      })
  }
}

/**
 * Hub live desktop preview stage (TV frame + video surface + Liquid Glass tray + status/no-display overlays).
 */
@ComponentV2
struct HubLiveDesktop {
  @Param phase: SessionPhase = SessionPhase.Idle;
  @Param sessionMessage: string = '';
  @Param hasFirstFrame: boolean = false;
  @Param streamMeta: StreamMeta = new StreamMeta();
  @Param frameWidth: number = 320;
  @Param frameHeight: number = 180;
  @Param showNoDisplay: boolean = false;
  @Param hostMac: boolean = false;
  @Param vdriverStatus: number = 0;
  @Param vdriverError: string = '';
  @Param hintCode: number = 0;
  @Param hintMessage: string = '';
  @Param hotDropTarget: boolean = false;
  @Param occluded: boolean = false;
  @Param store: RcAppStore = rcAppStore;
  @Event onEnterFullscreen: () => void = () => {};
  @Event onReconnect: () => void = () => {};
  @Event onInstallDriver: () => void = () => {};
  @Event onCreateDisplay: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private trayAlpha: number = 0;
  @Local private domR: number = 0;
  @Local private domG: number = 0;
  @Local private domB: number = 0;
  @Local private dropScale: number = 1.0;

  private env: WindowEnvStore = windowEnv;

  aboutToAppear(): void {
    this.trayAlpha = this.inTrayMode ? 1.0 : 0.0;
    this.dropScale = this.hotDropTarget ? 1.02 : 1.0;
  }

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get compactStage(): boolean {
    return this.frameHeight < 220;
  }

  @Computed
  get stageSrcWidth(): number {
    if (this.hasFirstFrame && this.streamMeta.width > 0 && this.streamMeta.height > 0) {
      return this.streamMeta.width;
    }
    const monitors: MonitorInfo[] = this.store.monitors;
    let fallbackW: number = 0;
    for (let i = 0; i < monitors.length; i++) {
      const m: MonitorInfo = monitors[i];
      if (m.width > 0 && m.height > 0) {
        if (m.index === this.store.currentMonitorIndex) {
          return m.width;
        }
        if (fallbackW <= 0) {
          fallbackW = m.width;
        }
      }
    }
    if (fallbackW > 0) {
      return fallbackW;
    }
    return this.frameWidth;
  }

  @Computed
  get stageSrcHeight(): number {
    if (this.hasFirstFrame && this.streamMeta.width > 0 && this.streamMeta.height > 0) {
      return this.streamMeta.height;
    }
    const monitors: MonitorInfo[] = this.store.monitors;
    let fallbackH: number = 0;
    for (let i = 0; i < monitors.length; i++) {
      const m: MonitorInfo = monitors[i];
      if (m.width > 0 && m.height > 0) {
        if (m.index === this.store.currentMonitorIndex) {
          return m.height;
        }
        if (fallbackH <= 0) {
          fallbackH = m.height;
        }
      }
    }
    if (fallbackH > 0) {
      return fallbackH;
    }
    return this.frameHeight;
  }

  @Computed
  get inTrayMode(): boolean {
    const fit: HubStageFitResult = HubStageFit.compute(
      this.frameWidth,
      this.frameHeight,
      this.stageSrcWidth,
      this.stageSrcHeight,
      HUB_TV_CORNER_RADIUS,
    );
    return fit.tray;
  }

  @Monitor('inTrayMode')
  onTrayModeChanged(): void {
    const target: number = this.inTrayMode ? 1.0 : 0.0;
    try {
      this.getUIContext().animateTo(
        { duration: 200, curve: Curve.EaseOut },
        () => {
          this.trayAlpha = target;
        },
      );
    } catch {
      this.trayAlpha = target;
    }
  }

  @Monitor('hotDropTarget')
  onHotDropTargetChanged(): void {
    const target: number = this.hotDropTarget ? 1.02 : 1.0;
    try {
      this.getUIContext().animateTo(
        { curve: curves.interpolatingSpring(0, 1, 380, 26) },
        () => {
          this.dropScale = target;
        },
      );
    } catch {
      this.dropScale = target;
    }
  }

  @Computed
  get overBgColor(): string {
    return this.env.isDark ? '#CC0E1118' : '#D9EEF2FA';
  }

  @Computed
  get warningHintText(): string {
    if (this.hintMessage.length > 0) {
      return this.hintMessage;
    }
    if (this.hintCode === HINT_LOCKED) {
      return this.strings.isEn ? 'Screen is locked' : '电脑已锁屏';
    }
    if (this.hintCode === HINT_ELEVATED) {
      return this.strings.isEn ? 'Elevated window requires confirmation' : '管理员窗口需在电脑端确认';
    }
    return '';
  }

  @Computed
  get showTopWarningPill(): boolean {
    return (
      this.phase === SessionPhase.Connected &&
      !this.showNoDisplay &&
      (this.hintCode === HINT_LOCKED || this.hintCode === HINT_ELEVATED)
    );
  }

  @Computed
  get showBlockingOverlay(): boolean {
    return (
      this.phase === SessionPhase.Connected &&
      !this.showNoDisplay &&
      isBlockingHint(this.hintCode, this.hasFirstFrame)
    );
  }

  @Builder
  private buildReconnectPill(): void {
    Row({ space: 6 }) {
      SymbolGlyph(RcSymbols.REFRESH)
        .fontSize(13)
        .fontColor(['#FFFFFFFF'])
        .hitTestBehavior(HitTestMode.None)
      Text(this.strings.hubReconnect)
        .fontSize(12.5)
        .fontWeight(600)
        .fontColor('#FFFFFFFF')
        .maxLines(1)
    }
    .height(34)
    .padding({ left: 14, right: 14 })
    .borderRadius(999)
    .backgroundColor(this.palette.accent)
    .border({ width: 0.75, color: '#40FFFFFF', radius: 999 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onHaptic();
      this.onReconnect();
    })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Outer drop-target glow halo when dragging a card onto the TV stage
      if (this.hotDropTarget) {
        Column()
          .width(this.frameWidth + 12)
          .height(this.frameHeight + 12)
          .borderRadius(HUB_TV_CORNER_RADIUS + 6)
          .border({ width: 2.5, color: this.palette.green, radius: HUB_TV_CORNER_RADIUS + 6 })
          .shadow({
            radius: 18,
            color: '#8034C759',
            offsetX: 0,
            offsetY: 0,
          })
          .hitTestBehavior(HitTestMode.None)
      }

      Stack({ alignContent: Alignment.Center }) {
        // Liquid Glass frosted tray backdrop (portrait/ultrawide monitors)
        if (this.trayAlpha > 0.01) {
          Column()
            .width(this.frameWidth)
            .height(this.frameHeight)
            .backgroundEffect({
              radius: scaleGlassBlurRadius(16, this.env.glassBlur),
              saturation: 1.85,
              brightness: 1.0,
              color: this.env.isDark ? '#33121622' : '#59F2F5FC',
            })
            .opacity(this.trayAlpha)
            .hitTestBehavior(HitTestMode.None)

          HubTrayPrismOverlay({
            stageW: this.frameWidth,
            stageH: this.frameHeight,
            cornerRadius: HUB_TV_CORNER_RADIUS,
            isDark: this.env.isDark,
            active: this.inTrayMode && !this.occluded && this.env.pageVisible,
            domR: this.domR,
            domG: this.domG,
            domB: this.domB,
          })
            .opacity(this.trayAlpha)
        }

        // Live video surface when connected and display is available
        if (this.phase === SessionPhase.Connected && !this.showNoDisplay) {
          HubStageVideoSurface({
            streamWidth: this.stageSrcWidth,
            streamHeight: this.stageSrcHeight,
            frameWidth: this.frameWidth,
            frameHeight: this.frameHeight,
            outerCornerRadius: HUB_TV_CORNER_RADIUS,
            darkTheme: this.env.isDark,
            layer: AppLayer.Hub,
            surfaceKey: 'rc_hub_stage_surface',
            sampleColor: this.inTrayMode,
            onDominantColor: (r: number, g: number, b: number) => {
              this.domR = r;
              this.domG = g;
              this.domB = b;
            },
            onAttachSurface: (layer: AppLayer, surfaceId: string): boolean => {
              return this.store.attachSurface(layer, surfaceId);
            },
            onDetachSurface: (layer: AppLayer, surfaceId: string): void => {
              this.store.detachSurface(layer, surfaceId);
            },
            occluded: this.occluded,
          })
        }

        // 4-stop specular rim in Liquid Glass tray mode
        if (this.trayAlpha > 0.01) {
          GlassRimStroke({
            strokeW: this.frameWidth,
            strokeH: this.frameHeight,
            cornerRadius: HUB_TV_CORNER_RADIUS,
            strokeWidth: 0.95,
            stops: this.env.isDark ? HUB_TRAY_RIM_DARK : HUB_TRAY_RIM_LIGHT,
          })
            .opacity(this.trayAlpha)
        }

        // Overlay states
        if (this.showNoDisplay) {
          Stack({ alignContent: Alignment.Center }) {
            Scroll() {
              Column({ space: 12 }) {
                if (this.hostMac && this.vdriverStatus !== VDRIVER_INSTALLED) {
                  MacNoDisplayHintContent({ compact: this.compactStage })
                } else {
                  NoDisplayHintContent({
                    vdriverStatus: this.vdriverStatus,
                    vdriverError: this.vdriverError,
                    hostMac: this.hostMac,
                    compact: this.compactStage,
                    onInstallDriver: () => this.onInstallDriver(),
                    onCreateDisplay: () => this.onCreateDisplay(),
                    onHaptic: () => this.onHaptic(),
                  })
                }
                this.buildReconnectPill()
              }
              .width('100%')
              .padding(14)
              .alignItems(HorizontalAlign.Center)
            }
            .width('100%')
            .height('100%')
            .scrollBar(BarState.Off)
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.overBgColor)
          .backgroundEffect({
            radius: scaleGlassBlurRadius(14, this.env.glassBlur),
            saturation: 1.4,
            brightness: 1.0,
            color: this.overBgColor,
          })
        } else if (this.phase === SessionPhase.Paused) {
          Stack({ alignContent: Alignment.Center }) {
            Column({ space: 10 }) {
              SubtleGlassRing({
                ringSize: this.compactStage ? 46 : 56,
                lightSurface: !this.env.isDark,
              }) {
                LoadingProgress()
                  .width(this.compactStage ? 22 : 26)
                  .height(this.compactStage ? 22 : 26)
                  .color(this.palette.label)
              }

              Text(this.strings.hubWaitingDirect)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.label2)
                .maxLines(2)
                .textAlign(TextAlign.Center)
            }
            .padding(16)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.overBgColor)
          .backgroundEffect({
            radius: scaleGlassBlurRadius(14, this.env.glassBlur),
            saturation: 1.4,
            brightness: 1.0,
            color: this.overBgColor,
          })
          .hitTestBehavior(HitTestMode.None)
        } else if (this.showBlockingOverlay) {
          Stack({ alignContent: Alignment.Center }) {
            Column({ space: 10 }) {
              SubtleGlassRing({
                ringSize: this.compactStage ? 46 : 54,
                lightSurface: !this.env.isDark,
              }) {
                SymbolGlyph(this.hintCode === HINT_LOCKED ? RcSymbols.LOCK : RcSymbols.SHIELD)
                  .fontSize(this.compactStage ? 20 : 24)
                  .fontColor([this.palette.warn])
              }

              Text(this.warningHintText)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.label)
                .maxLines(3)
                .textAlign(TextAlign.Center)
            }
            .padding(16)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.overBgColor)
          .backgroundEffect({
            radius: scaleGlassBlurRadius(14, this.env.glassBlur),
            saturation: 1.4,
            brightness: 1.0,
            color: this.overBgColor,
          })
          .hitTestBehavior(HitTestMode.None)
        } else if (
          this.phase === SessionPhase.Connecting ||
          this.phase === SessionPhase.WaitingConsent ||
          (this.phase === SessionPhase.Connected && !this.hasFirstFrame)
        ) {
          Stack({ alignContent: Alignment.Center }) {
            Column({ space: 10 }) {
              SubtleGlassRing({
                ringSize: this.compactStage ? 46 : 56,
                lightSurface: !this.env.isDark,
              }) {
                LoadingProgress()
                  .width(this.compactStage ? 22 : 26)
                  .height(this.compactStage ? 22 : 26)
                  .color(this.palette.label)
              }

              Text(
                this.phase === SessionPhase.WaitingConsent
                  ? this.strings.hubWaitingConsent
                  : (this.phase === SessionPhase.Connected ? this.strings.hubLoadingFrame : this.strings.hubConnecting),
              )
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.label2)
                .maxLines(2)
                .textAlign(TextAlign.Center)
            }
            .padding(16)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.overBgColor)
          .backgroundEffect({
            radius: scaleGlassBlurRadius(14, this.env.glassBlur),
            saturation: 1.4,
            brightness: 1.0,
            color: this.overBgColor,
          })
          .hitTestBehavior(HitTestMode.None)
        } else if (this.phase === SessionPhase.Disconnected || this.phase === SessionPhase.Error) {
          Stack({ alignContent: Alignment.Center }) {
            Column({ space: 10 }) {
              Text(
                this.sessionMessage.length > 0
                  ? this.sessionMessage
                  : (this.phase === SessionPhase.Error ? this.strings.hubConnFailed : this.strings.hubDisconnected),
              )
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.label2)
                .maxLines(2)
                .textAlign(TextAlign.Center)

              this.buildReconnectPill()
            }
            .padding(16)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.overBgColor)
          .backgroundEffect({
            radius: scaleGlassBlurRadius(14, this.env.glassBlur),
            saturation: 1.4,
            brightness: 1.0,
            color: this.overBgColor,
          })
        } else if (this.phase === SessionPhase.Connected && this.hasFirstFrame) {
          // Subtle bottom-right enter-fullscreen pill with OpenInFull icon
          Stack({ alignContent: Alignment.BottomEnd }) {
            Row({ space: 5 }) {
              OpenInFullIcon({ iconSize: 11.5, tint: '#E6FFFFFF' })
              Text(this.strings.hubEnterFullscreen)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#E6FFFFFF')
            }
            .padding({ left: 9, right: 10, top: 4.5, bottom: 4.5 })
            .borderRadius(999)
            .backgroundColor('#7A0D0E14')
            .border({ width: 0.6, color: '#2EFFFFFF', radius: 999 })
            .margin({ right: 10, bottom: 10 })
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
        }

        // Top-center amber warning pill for HINT_LOCKED / HINT_ELEVATED
        if (this.showTopWarningPill && !this.showBlockingOverlay && this.warningHintText.length > 0) {
          Row({ space: 5 }) {
            SymbolGlyph(this.hintCode === HINT_LOCKED ? RcSymbols.LOCK : RcSymbols.SHIELD)
              .fontSize(12)
              .fontColor(['#FFFFC466'])
              .hitTestBehavior(HitTestMode.None)
            Text(this.warningHintText)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFE2B3')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: Math.max(120, this.frameWidth - 48) })
          }
          .padding({ left: 10, right: 11, top: 4.5, bottom: 4.5 })
          .borderRadius(999)
          .backgroundColor('#D92A1E08')
          .border({ width: 0.8, color: '#80FFB340', radius: 999 })
          .alignItems(VerticalAlign.Center)
          .position({ x: '50%', y: 10 })
          .markAnchor({ x: '50%', y: 0 })
          .hitTestBehavior(HitTestMode.None)
        }
      }
      .id(HUB_TV_STAGE_ID)
      .width(this.frameWidth)
      .height(this.frameHeight)
      .borderRadius(HUB_TV_CORNER_RADIUS)
      .clip(true)
      .backgroundColor(this.env.isDark ? '#FF0A0B0F' : '#FFDCE3EE')
      .border({
        width: this.hotDropTarget ? 2.0 : 0.9,
        color: this.hotDropTarget ? this.palette.green : this.palette.rimLo,
        radius: HUB_TV_CORNER_RADIUS,
      })
      .onClick(() => {
        if (this.phase === SessionPhase.Connected && !this.showNoDisplay) {
          this.onHaptic();
          this.onEnterFullscreen();
        }
      })
    }
    .width(this.frameWidth)
    .height(this.frameHeight)
    .clip(false)
    .scale({ x: this.dropScale, y: this.dropScale })
  }
}

/**
 * Hub screen: live desktop stage, monitor spaces switcher, Mission Control window grid
 * with multi-monitor drag-to-move fling, and floating macOS-style app filter dock.
 */
@ComponentV2
export struct HubScreen {
  @Param store: RcAppStore = rcAppStore;
  @Param stats: LiveStatsStore = liveStatsStore;
  @Param env: WindowEnvStore = windowEnv;
  @Param occluded: boolean = false;
  @Event onBack: () => void = () => {
    rcAppStore.backToDevices();
  };
  @Event onEnterFullscreen: (win?: RunningWindowItem | null) => void = (win?: RunningWindowItem | null) => {
    rcAppStore.enterFullscreen(win);
  };
  @Event onToggleOrientation: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private selectedAppKey: string | null = null;
  @Local private orderedBaseWindows: RunningWindowItem[] = [];
  @Local private dockPulseToken: number = 0;
  @Local private bodyWidth: number = 0;
  @Local private bodyHeight: number = 0;
  @Local private bodyPosX: number = 0;
  @Local private bodyPosY: number = 0;
  @Local private rootOffsetX: number = 0;
  @Local private rootOffsetY: number = 0;
  @Local private portraitTopBarH: number = 96;

  // Card fling state
  @Local private draggingWin: RunningWindowItem | null = null;
  @Local private ghostWindowX: number = 0;
  @Local private ghostWindowY: number = 0;
  @Local private ghostWidth: number = 176;
  @Local private ghostHeight: number = 38;
  @Local private hotTargetMonitorIndex: number | null = null;
  @Local private hotTargetIsTv: boolean = false;
  @Local private flingToastText: string = '';
  @Local private flingToastVisible: boolean = false;

  // Fling onboarding overlay state
  @Local private showFlingTutorial: boolean = false;
  @Local private canScrollWindowsUp: boolean = false;
  @Local private canScrollWindowsDown: boolean = false;

  // Stable card ordering memory across Hub session
  private readonly windowListScroller: ListScroller = new ListScroller();
  private shownHwndOrder: number[] = [];
  private lastTapWindowId: string = '';
  private lastTapMs: number = 0;
  private flingTutorialChecked: boolean = false;
  private flingToastTimerId: number = -1;

  aboutToAppear(): void {
    if (this.env.windowWidthVp > 0 && this.env.windowHeightVp > 0) {
      this.bodyWidth = Math.max(0, this.env.windowWidthVp - this.env.safeLeft - this.env.safeRight);
      this.bodyHeight = Math.max(0, this.env.windowHeightVp - this.env.safeTop);
      this.bodyPosX = this.env.safeLeft;
      this.bodyPosY = this.env.safeTop;
    }
    this.syncOrderedBaseWindows();
  }

  aboutToDisappear(): void {
    if (this.flingToastTimerId >= 0) {
      clearTimeout(this.flingToastTimerId);
      this.flingToastTimerId = -1;
    }
  }

  private syncOrderedBaseWindows(): void {
    const ordered: RunningWindowItem[] = keepCardOrder(this.shownHwndOrder, this.store.windows);
    const nextOrder: number[] = [];
    for (let i = 0; i < ordered.length; i++) {
      nextOrder.push(ordered[i].hwnd);
    }
    this.shownHwndOrder = nextOrder;
    this.orderedBaseWindows = ordered;
  }

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get deviceDisplayName(): string {
    if (this.store.activeDevice !== null && this.store.activeDevice.name.trim().length > 0) {
      return this.store.activeDevice.name;
    }
    return this.store.hostMac ? 'Mac' : 'Windows';
  }

  @Computed
  get pcAspectRatio(): number {
    const monitors: MonitorInfo[] = this.store.monitors;
    let fallbackMonitor: MonitorInfo | null = null;
    for (let i = 0; i < monitors.length; i++) {
      const m: MonitorInfo = monitors[i];
      if (m.width > 0 && m.height > 0) {
        if (m.primary) {
          return m.width / m.height;
        }
        if (fallbackMonitor === null) {
          fallbackMonitor = m;
        }
      }
    }
    if (fallbackMonitor !== null) {
      return fallbackMonitor.width / fallbackMonitor.height;
    }
    if (this.store.streamMeta.width > 0 && this.store.streamMeta.height > 0) {
      return this.store.streamMeta.width / this.store.streamMeta.height;
    }
    return 16 / 9;
  }

  @Computed
  get showNoDisplay(): boolean {
    return showHubNoDisplay(
      this.store.sessionPhase,
      this.store.hasFirstFrame,
      this.store.hintCode,
      this.store.monitors.length,
      this.store.noDisplayDismissed,
    );
  }

  @Computed
  get showHalo(): boolean {
    return (
      this.store.sessionPhase === SessionPhase.Connected &&
      this.store.hasFirstFrame &&
      !this.showNoDisplay
    );
  }

  @Computed
  get flingEnabled(): boolean {
    return (
      this.store.sessionPhase === SessionPhase.Connected &&
      this.store.monitors.length >= 2
    );
  }

  @Computed
  get showFloatingDock(): boolean {
    return this.dockApps.length >= 2;
  }

  @Computed
  get compactDock(): boolean {
    return this.bodyHeight < 520;
  }

  @Computed
  get dockTrayHeight(): number {
    return MobileUiTokens.dock.trayHeight;
  }

  @Computed
  get dockGap(): number {
    return this.compactDock ? 14 : 20;
  }

  @Computed
  get dockBottomMargin(): number {
    return this.compactDock ? 14 : 18;
  }

  @Computed
  get fixedDockRoom(): number {
    return this.dockTrayHeight + this.dockGap + this.dockBottomMargin + this.env.safeBottom;
  }

  @Computed
  get wideTopBarH(): number {
    return this.bodyHeight < 520 ? HUB_WIDE_TOP_BAR_COMPACT_H : HUB_WIDE_TOP_BAR_H;
  }

  @Computed
  get wideContentTopOffset(): number {
    return this.wideTopBarH + HUB_TOP_BAR_GAP;
  }

  @Computed
  get layout(): HubLayoutResult {
    const aw: number = Math.max(1, this.bodyWidth - HUB_PAD_H * 2);
    const wideAh: number = Math.max(1, this.bodyHeight - this.wideContentTopOffset);
    const stackedTopH: number = this.store.monitors.length > 0
      ? Math.max(96, this.portraitTopBarH)
      : this.portraitTopBarH;
    const stackedAh: number = Math.max(1, this.bodyHeight - stackedTopH);
    // Keep the arrangement stable as the app count crosses the Dock visibility threshold.
    const layout: HubLayoutResult = HubLayout.compute(aw, wideAh, this.pcAspectRatio, this.fixedDockRoom, null, stackedAh);
    if (!layout.sideBySide && !this.showFloatingDock) {
      return HubLayout.compute(aw, stackedAh, this.pcAspectRatio, this.env.safeBottom, false);
    }
    return layout;
  }

  @Computed
  get topBarOffset(): number {
    return this.layout.sideBySide ? this.wideContentTopOffset : this.portraitTopBarH;
  }

  @Computed
  get monitorWindows(): RunningWindowItem[] {
    return this.store.windows;
  }

  @Computed
  get dockApps(): DockAppEntry[] {
    const source: RunningWindowItem[] = this.monitorWindows;
    const map: Map<string, DockAppEntry> = new Map<string, DockAppEntry>();
    const ordered: DockAppEntry[] = [];
    for (let i = 0; i < source.length; i++) {
      const w: RunningWindowItem = source[i];
      const key: string = w.appKey.length > 0 ? w.appKey : w.appName;
      if (key.length === 0) {
        continue;
      }
      const existing: DockAppEntry | undefined = map.get(key);
      if (existing !== undefined) {
        existing.count += 1;
      } else {
        const entry: DockAppEntry = {
          appKey: key,
          appName: w.appName.length > 0 ? w.appName : key,
          count: 1,
        };
        map.set(key, entry);
        ordered.push(entry);
      }
    }
    return ordered;
  }

  @Computed
  get visibleWindows(): RunningWindowItem[] {
    const base: RunningWindowItem[] = (this.orderedBaseWindows.length > 0 || this.store.windows.length === 0)
      ? this.orderedBaseWindows
      : this.store.windows;
    if (this.selectedAppKey === null) {
      return base;
    }
    const targetKey: string = this.selectedAppKey;
    const matching: RunningWindowItem[] = [];
    const rest: RunningWindowItem[] = [];
    for (let i = 0; i < base.length; i++) {
      const key: string = base[i].appKey.length > 0 ? base[i].appKey : base[i].appName;
      if (key === targetKey) {
        matching.push(base[i]);
      } else {
        rest.push(base[i]);
      }
    }
    return [...matching, ...rest];
  }

  @Computed
  get statusSubtitle(): string {
    return formatConnectionStatus(
      this.store.sessionPhase,
      this.store.sessionMessage,
      this.stats.pathKind,
      this.stats.rttMs,
      this.stats.fps,
      this.strings,
    );
  }

  @Computed
  get statusDotColor(): string {
    if (this.store.sessionPhase === SessionPhase.Connected) {
      return this.palette.green;
    }
    if (
      this.store.sessionPhase === SessionPhase.Connecting ||
      this.store.sessionPhase === SessionPhase.WaitingConsent
    ) {
      return this.palette.warn;
    }
    return this.palette.red;
  }

  @Computed
  get gridColumnsTemplate(): string {
    const cols: number = Math.max(1, this.layout.columns);
    const parts: string[] = [];
    for (let i = 0; i < cols; i++) {
      parts.push('1fr');
    }
    return parts.join(' ');
  }

  @Computed
  get gridCardHeight(): number {
    const cols: number = Math.max(1, this.layout.columns);
    const cardW: number = Math.max(
      1,
      (this.layout.list.w - (cols - 1) * HubLayout.CARD_GAP) / cols,
    );
    return HubLayout.cardHeight(cardW);
  }

  @Monitor('store.sessionPhase', 'store.monitors')
  onConnectionOrMonitorsChanged(): void {
    if (!this.flingEnabled && this.draggingWin !== null) {
      this.clearFlingState();
    }
    this.maybeTriggerFlingTutorial();
  }

  @Monitor('store.windows')
  onWindowsChanged(): void {
    this.syncOrderedBaseWindows();
    if (this.selectedAppKey !== null) {
      let exists: boolean = false;
      for (let i = 0; i < this.dockApps.length; i++) {
        if (this.dockApps[i].appKey === this.selectedAppKey) {
          exists = true;
          break;
        }
      }
      if (!exists) {
        this.selectedAppKey = null;
      }
    }
    this.maybeTriggerFlingTutorial();
  }

  @Monitor('store.currentMonitorIndex')
  onMonitorSwitched(): void {
    this.selectedAppKey = null;
  }

  private handleDockSelectApp(appKey: string | null): void {
    this.selectedAppKey = appKey;
    this.dockPulseToken += 1;
    try {
      this.windowListScroller.scrollToIndex(0, true);
    } catch {
      // ignore if list is empty
    }
  }

  private showFlingToast(message: string): void {
    if (this.flingToastTimerId >= 0) {
      clearTimeout(this.flingToastTimerId);
      this.flingToastTimerId = -1;
    }
    this.flingToastText = message;
    this.flingToastVisible = true;
    this.flingToastTimerId = setTimeout(() => {
      this.flingToastTimerId = -1;
      this.flingToastVisible = false;
    }, 2600);
  }

  private maybeTriggerFlingTutorial(): void {
    if (this.flingTutorialChecked || this.showFlingTutorial) {
      return;
    }
    if (this.flingEnabled && this.store.windows.length > 0) {
      this.flingTutorialChecked = true;
      if (OnboardingStore.shouldShow(getActiveAbilityContext(), OnboardingModule.HubFling)) {
        this.showFlingTutorial = true;
      }
    }
  }

  private clearFlingState(): void {
    this.draggingWin = null;
    this.hotTargetMonitorIndex = null;
    this.hotTargetIsTv = false;
  }

  private resolveDropTarget(gx: number, gy: number): [number | null, boolean] {
    const uiContext: UIContext = this.getUIContext();
    const viewport: WindowRectVp | null = queryWindowRectVp(uiContext, HUB_MONITOR_PILL_VIEWPORT_ID);
    const monitors: MonitorInfo[] = this.store.monitors;

    if (viewport !== null) {
      for (let i = 0; i < monitors.length; i++) {
        const m: MonitorInfo = monitors[i];
        const tabRect: WindowRectVp | null = queryWindowRectVp(uiContext, monitorTabElementId(m.index));
        if (tabRect === null) {
          continue;
        }
        const clipped: WindowRectVp | null = intersectRect(tabRect, viewport);
        if (clipped === null) {
          continue;
        }
        const expanded: WindowRectVp = expandRect(clipped, HUB_FLING_TAB_EXPAND_VP);
        if (pointInRect(gx, gy, expanded)) {
          return [m.index, false];
        }
      }
    }

    // TV rect is NOT expanded
    const tvRect: WindowRectVp | null = queryWindowRectVp(uiContext, HUB_TV_STAGE_ID);
    if (tvRect !== null && pointInRect(gx, gy, tvRect)) {
      return [this.store.currentMonitorIndex, true];
    }
    return [null, false];
  }

  private handleFlingStart(win: RunningWindowItem, gx: number, gy: number): void {
    if (!this.flingEnabled) {
      return;
    }
    this.onHaptic();
    this.draggingWin = win;
    this.ghostWindowX = gx;
    this.ghostWindowY = gy;
    const hit: [number | null, boolean] = this.resolveDropTarget(gx, gy);
    this.hotTargetMonitorIndex = hit[0];
    this.hotTargetIsTv = hit[1];
  }

  private handleFlingMove(gx: number, gy: number): void {
    if (this.draggingWin === null) {
      return;
    }
    if (!this.flingEnabled) {
      this.clearFlingState();
      return;
    }
    this.ghostWindowX = gx;
    this.ghostWindowY = gy;
    const prevTarget: number | null = this.hotTargetMonitorIndex;
    const hit: [number | null, boolean] = this.resolveDropTarget(gx, gy);
    this.hotTargetMonitorIndex = hit[0];
    this.hotTargetIsTv = hit[1];
    if (hit[0] !== null && hit[0] !== prevTarget) {
      this.onHaptic();
    }
  }

  private handleFlingEnd(): void {
    const win: RunningWindowItem | null = this.draggingWin;
    const targetIndex: number | null = this.hotTargetMonitorIndex;
    this.clearFlingState();
    if (win === null || targetIndex === null || !this.flingEnabled) {
      return;
    }
    let targetPos: number = -1;
    const monitors: MonitorInfo[] = this.store.monitors;
    for (let i = 0; i < monitors.length; i++) {
      if (monitors[i].index === targetIndex) {
        targetPos = i;
        break;
      }
    }
    if (targetPos < 0) {
      return;
    }
    const monTitle: string = this.strings.monitorTitleAt(monitors, targetPos);
    this.onHaptic();
    if (targetIndex === win.monitor) {
      if (this.store.currentMonitorIndex !== targetIndex) {
        this.store.selectMonitor(targetIndex);
      }
      if (this.store.activeWindow === null || this.store.activeWindow.id !== win.id) {
        this.store.focusWindowForPreview(win.id);
      }
      this.showFlingToast(
        this.strings.isEn ? `Focused on ${monTitle}` : `已聚焦于 ${monTitle}`,
      );
    } else {
      this.store.moveWindowToMonitor(win.id, targetIndex);
      this.showFlingToast(
        this.strings.isEn ? `Moved to ${monTitle}` : `已移至 ${monTitle}`,
      );
    }
  }

  private handleFlingCancel(): void {
    if (this.draggingWin !== null) {
      this.clearFlingState();
    }
  }

  private handleWindowCardTap(win: RunningWindowItem): void {
    this.onHaptic();
    const now: number = Date.now();
    const isDoubleTap: boolean = this.lastTapWindowId === win.id && (now - this.lastTapMs) < 420;
    this.lastTapWindowId = win.id;
    this.lastTapMs = now;
    if (isDoubleTap || (this.store.activeWindow !== null && this.store.activeWindow.id === win.id)) {
      this.onEnterFullscreen(win);
    } else {
      this.store.focusWindowForPreview(win.id);
    }
  }

  private handleReconnect(): void {
    const dev: DeviceItem | null = this.store.activeDevice;
    if (dev !== null) {
      this.store.connectDevice(dev);
    }
  }

  @Builder
  private buildTopBar(): void {
    if (this.layout.sideBySide) {
      // Wide / split top bar: left interactive group and right rotate button positioned independently
      // so empty middle/right space stays completely unobstructed for underlying WindowThumbCards.
      Row({ space: 8 }) {
        NavBackButton({
          compact: true,
          accessibilityLabel: this.strings.back,
          onAction: () => this.onBack(),
          onHaptic: () => this.onHaptic(),
        })

        Row({ space: 5 }) {
          if (this.store.sessionPhase === SessionPhase.Connected) {
            StatusDot({
              color: this.palette.green,
              breathing: false,
              dotSize: 6.5,
            })
          }
          Text(this.deviceDisplayName)
            .fontSize(14)
            .fontWeight(600)
            .fontColor(this.palette.label)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 140 })

          if (this.statusSubtitle.length > 0) {
            Text('·')
              .fontSize(11.5)
              .fontColor(this.palette.label3)
            Text(this.statusSubtitle)
              .fontSize(11.5)
              .fontColor(this.palette.label2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 130 })
          }
        }
        .alignItems(VerticalAlign.Center)

        if (this.store.monitors.length > 0) {
          MonitorSpacesPill({
            monitors: this.store.monitors,
            currentIndex: this.store.currentMonitorIndex,
            hostMac: this.store.hostMac,
            vdriverStatus: this.store.vdriverStatus,
            sessionPhase: this.store.sessionPhase,
            compact: true,
            hotTargetMonitorIndex: this.hotTargetIsTv ? null : this.hotTargetMonitorIndex,
            onSelectMonitor: (index: number) => this.store.selectMonitor(index),
            onCreateDisplay: () => this.store.openCreateDisplay(false),
            onCloseVirtualDisplay: (id: string) => this.store.closeVirtualDisplay(id),
            onHaptic: () => this.onHaptic(),
          })
        }
      }
      .height(this.wideTopBarH)
      .constraintSize({ maxWidth: Math.max(120, this.bodyWidth - HUB_PAD_H * 2 - 42) })
      .alignItems(VerticalAlign.Center)
      .position({ x: HUB_PAD_H, y: 0 })

      Column() {
        LiquidNavCircleButton({
          btnSize: 32,
          accessibilityLabel: this.strings.rotateScreen,
          onAction: () => this.onToggleOrientation(),
          onHaptic: () => this.onHaptic(),
        }) {
          Image(RcMediaIcons.ROTATE_SCREEN)
            .width(15)
            .height(15)
            .objectFit(ImageFit.Contain)
            .fillColor(this.palette.label)
            .draggable(false)
        }
      }
      .position({
        x: Math.max(HUB_PAD_H, this.bodyWidth - HUB_PAD_H - 32),
        y: Math.max(0, (this.wideTopBarH - 32) / 2),
      })
    } else {
      // Portrait / stacked two-row top bar with centered single-line title + status row
      Column({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          NavBackButton({
            compact: false,
            accessibilityLabel: this.strings.back,
            onAction: () => this.onBack(),
            onHaptic: () => this.onHaptic(),
          })
            .position({ x: 0, y: 0 })

          Row({ space: 5 }) {
            if (this.store.sessionPhase === SessionPhase.Connected) {
              StatusDot({
                color: this.palette.green,
                breathing: false,
                dotSize: 6.5,
              })
            }
            Text(this.deviceDisplayName)
              .fontSize(15)
              .fontWeight(600)
              .fontColor(this.palette.label)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: Math.max(80, this.bodyWidth - 224) })

            if (this.statusSubtitle.length > 0) {
              Text('·')
                .fontSize(12)
                .fontColor(this.palette.label3)
              Text(this.statusSubtitle)
                .fontSize(12)
                .fontColor(this.palette.label2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 112 })
            }
          }
          .alignItems(VerticalAlign.Center)
          .constraintSize({ maxWidth: Math.max(100, this.bodyWidth - HUB_PAD_H * 2 - 96) })

          Column() {
            LiquidNavCircleButton({
              btnSize: 36,
              accessibilityLabel: this.strings.rotateScreen,
              onAction: () => this.onToggleOrientation(),
              onHaptic: () => this.onHaptic(),
            }) {
              Image(RcMediaIcons.ROTATE_SCREEN)
                .width(17)
                .height(17)
                .objectFit(ImageFit.Contain)
                .fillColor(this.palette.label)
                .draggable(false)
            }
          }
          .position({ x: '100%', y: 0 })
          .markAnchor({ x: '100%', y: 0 })
        }
        .width('100%')
        .height(36)

        if (this.store.monitors.length > 0) {
          Row() {
            MonitorSpacesPill({
              monitors: this.store.monitors,
              currentIndex: this.store.currentMonitorIndex,
              hostMac: this.store.hostMac,
              vdriverStatus: this.store.vdriverStatus,
              sessionPhase: this.store.sessionPhase,
              compact: false,
              hotTargetMonitorIndex: this.hotTargetIsTv ? null : this.hotTargetMonitorIndex,
              onSelectMonitor: (index: number) => this.store.selectMonitor(index),
              onCreateDisplay: () => this.store.openCreateDisplay(false),
              onCloseVirtualDisplay: (id: string) => this.store.closeVirtualDisplay(id),
              onHaptic: () => this.onHaptic(),
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .padding({ left: HUB_PAD_H, right: HUB_PAD_H, top: 8, bottom: 10 })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
        if (h > 40 && Math.abs(h - this.portraitTopBarH) > 0.5) {
          this.portraitTopBarH = h;
        }
      })
    }
  }

  private updateWindowListEdgeFades(): void {
    const hasItems: boolean = this.visibleWindows.length > 0;
    const offset = hasItems ? this.windowListScroller.currentOffset() : undefined;
    const canScrollUp: boolean = hasItems && offset !== undefined && offset.yOffset > 2;
    const canScrollDown: boolean = hasItems && !this.windowListScroller.isAtEnd();
    if (canScrollUp !== this.canScrollWindowsUp) {
      this.canScrollWindowsUp = canScrollUp;
    }
    if (canScrollDown !== this.canScrollWindowsDown) {
      this.canScrollWindowsDown = canScrollDown;
    }
  }

  @Builder
  private buildWindowsGrid(): void {
    if (this.visibleWindows.length === 0) {
      Stack({ alignContent: Alignment.Center }) {
        Text(this.strings.hubWaitingWindows)
          .fontSize(12.5)
          .fontColor(this.palette.label3)
          .textAlign(TextAlign.Center)
          .padding({
            left: 20,
            right: 20,
            bottom: this.layout.sideBySide
              ? this.env.safeBottom
              : (this.showFloatingDock ? (this.dockTrayHeight + 22 + this.env.safeBottom) : this.env.safeBottom),
          })
      }
      .width('100%')
      .height('100%')
    } else {
      Stack({ alignContent: Alignment.TopStart }) {
        List({ space: HubLayout.CARD_GAP, scroller: this.windowListScroller }) {
          ForEach(this.visibleWindows, (win: RunningWindowItem) => {
            ListItem() {
              WindowThumbCard({
                win: win,
                cardHeight: this.gridCardHeight,
                isActive: this.store.activeWindow !== null && this.store.activeWindow.id === win.id,
                isPinned: this.selectedAppKey !== null &&
                  (win.appKey.length > 0 ? win.appKey : win.appName) === this.selectedAppKey,
                pulseToken: this.dockPulseToken,
                isDraggingThis: this.draggingWin !== null && this.draggingWin.id === win.id,
                flingEnabled: this.flingEnabled,
                assetsRevision: this.store.hubAssetsRevision,
                store: this.store,
                onTapCard: (item: RunningWindowItem) => this.handleWindowCardTap(item),
                onFlingStart: (item: RunningWindowItem, gx: number, gy: number) => {
                  this.handleFlingStart(item, gx, gy);
                },
                onFlingMove: (gx: number, gy: number) => this.handleFlingMove(gx, gy),
                onFlingEnd: () => this.handleFlingEnd(),
                onFlingCancel: () => this.handleFlingCancel(),
              })
            }
          }, (win: RunningWindowItem) => win.id)
        }
        .lanes(this.layout.columns, HubLayout.CARD_GAP)
        .contentStartOffset(this.layout.sideBySide ? this.wideContentTopOffset : 0)
        .contentEndOffset(
          this.layout.sideBySide
            ? (24 + this.env.safeBottom)
            : (this.showFloatingDock
              ? (this.dockTrayHeight + 22 + 24 + this.env.safeBottom)
              : (20 + this.env.safeBottom)),
        )
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .enableScrollInteraction(this.draggingWin === null)
        .onDidScroll(() => {
          this.updateWindowListEdgeFades();
        })
        .onScrollIndex(() => {
          this.updateWindowListEdgeFades();
        })
        .onReachStart(() => {
          this.canScrollWindowsUp = false;
        })
        .onReachEnd(() => {
          this.canScrollWindowsDown = false;
        })
        .onAreaChange(() => {
          this.updateWindowListEdgeFades();
        })

        // Top feather fade: always active in landscape (28vp under floating top bar), and active in
        // portrait (20vp) while scrolled so cards dissolve cleanly below the TV without a hard clip.
        Column()
          .width('100%')
          .height(this.layout.sideBySide ? 28 : 20)
          .linearGradient({
            angle: 180,
            colors: [
              ['#FF000000', 0.0],
              ['#66000000', 0.5],
              ['#00000000', 1.0],
            ],
          })
          .opacity((this.layout.sideBySide || this.canScrollWindowsUp) ? 1.0 : 0.0)
          .animation({ duration: 150, curve: Curve.EaseOut })
          .blendMode(BlendMode.DST_OUT, BlendApplyType.FAST)
          .hitTestBehavior(HitTestMode.None)

        // Symmetrical bottom 28vp feather fade, visible only while more scrollable content exists below.
        Column()
          .width('100%')
          .height(28)
          .linearGradient({
            angle: 180,
            colors: [
              ['#00000000', 0.0],
              ['#66000000', 0.5],
              ['#FF000000', 1.0],
            ],
          })
          .opacity(this.canScrollWindowsDown ? 1.0 : 0.0)
          .animation({ duration: 180, curve: Curve.EaseOut })
          .blendMode(BlendMode.DST_OUT, BlendApplyType.FAST)
          .position({ x: 0, y: '100%' })
          .markAnchor({ x: 0, y: '100%' })
          .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .height('100%')
      .clip(true)
      .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
    }
  }

  @Builder
  private buildFlingGhost(): void {
    if (this.draggingWin !== null) {
      Row({ space: 8 }) {
        if (isRemoteControlApp(this.draggingWin.appKey)) {
          Image($r('app.media.app_icon'))
            .width(20)
            .height(20)
            .borderRadius(5)
            .objectFit(ImageFit.Cover)
        } else if (this.store.hubAssetsRevision >= 0 && this.store.appIcons.get(this.draggingWin.appKey) !== undefined) {
          Image(this.store.appIcons.get(this.draggingWin.appKey)!)
            .width(20)
            .height(20)
            .borderRadius(5)
            .objectFit(ImageFit.Contain)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Text(appVisualFor(this.draggingWin.appKey, this.draggingWin.appName).monogram)
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(appVisualFor(this.draggingWin.appKey, this.draggingWin.appName).fg)
          }
          .width(20)
          .height(20)
          .borderRadius(5)
          .backgroundColor(appVisualFor(this.draggingWin.appKey, this.draggingWin.appName).bg)
        }

        Text(this.draggingWin.title.length > 0 ? this.draggingWin.title : this.draggingWin.appName)
          .fontSize(12.5)
          .fontWeight(600)
          .fontColor('#FFF5F5F7')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 160 })
      }
      .padding({ left: 12, right: 14, top: 8, bottom: 8 })
      .borderRadius(999)
      .backgroundColor('#E61C1E26')
      .border({
        width: 1.2,
        color: this.hotTargetMonitorIndex !== null ? this.palette.green : '#52FFFFFF',
        radius: 999,
      })
      .shadow({
        radius: 18,
        color: '#80000000',
        offsetX: 0,
        offsetY: 8,
      })
      .scale({ x: SCALE_PRESS_BUTTON + 0.14, y: SCALE_PRESS_BUTTON + 0.14 })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const gw: number = typeof newArea.width === 'number' ? newArea.width : 0;
        const gh: number = typeof newArea.height === 'number' ? newArea.height : 0;
        if (gw > 10 && Math.abs(gw - this.ghostWidth) > 0.5) {
          this.ghostWidth = gw;
        }
        if (gh > 10 && Math.abs(gh - this.ghostHeight) > 0.5) {
          this.ghostHeight = gh;
        }
      })
      .position({
        x: Math.max(
          8,
          Math.min(
            Math.max(8, this.env.windowWidthVp - this.ghostWidth - 8),
            this.ghostWindowX - this.rootOffsetX - this.ghostWidth * 0.5,
          ),
        ),
        y: Math.max(8, this.ghostWindowY - this.rootOffsetY - this.ghostHeight * 0.5 - 34),
      })
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  private buildFlingToast(): void {
    if (this.flingToastVisible && this.flingToastText.length > 0) {
      Row({ space: 6 }) {
        SymbolGlyph(RcSymbols.CHECK)
          .fontSize(12.5)
          .fontColor([this.palette.green])
          .hitTestBehavior(HitTestMode.None)
        Text(this.flingToastText)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFF5F5F7')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .padding({ left: 13, right: 14, top: 8, bottom: 8 })
      .borderRadius(999)
      .backgroundColor('#E6181A22')
      .border({ width: 0.85, color: '#38FFFFFF', radius: 999 })
      .shadow({
        radius: 16,
        color: '#66000000',
        offsetX: 0,
        offsetY: 6,
      })
      .alignItems(VerticalAlign.Center)
      .position({
        x: '50%',
        y: Math.max(0, this.env.windowHeightVp - (this.showFloatingDock ? (this.dockTrayHeight + 28) : 28) - this.env.safeBottom),
      })
      .markAnchor({ x: '50%', y: '100%' })
      .transition(
        TransitionEffect.OPACITY
          .combine(TransitionEffect.translate({ y: 12 }))
          .animation({ duration: 220, curve: Curve.EaseOut }),
      )
      .hitTestBehavior(HitTestMode.None)
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 1. Edge-to-edge ambient wallpaper
      AmbientWallpaperBackground()

      // 1b. Edge-to-edge AmbientHalo mounted at root level so top glow above the TV
      //     (where layout.tv.y === 0 in stacked mode) is never clipped by the body Stack.
      if (this.bodyWidth > 0 && this.bodyHeight > 0) {
        AmbientHalo({
          targetX: this.bodyPosX + HUB_PAD_H + this.layout.tv.x,
          targetY: this.bodyPosY + this.topBarOffset + this.layout.tv.y,
          targetW: this.layout.tv.w,
          targetH: this.layout.tv.h,
          cornerRadius: HUB_TV_CORNER_RADIUS,
          haloReach: 105,
          isDark: this.env.isDark,
          active: this.showHalo && this.env.pageVisible,
        })
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
      }

      // 2. Outer safe-area padding container (edge-to-edge at bottom; safeBottom applied in List & Dock)
      Stack({ alignContent: Alignment.TopStart }) {
        Stack({ alignContent: Alignment.TopStart }) {
          if (this.bodyWidth > 0 && this.bodyHeight > 0) {
            // Live desktop preview stage
            Column() {
              HubLiveDesktop({
                phase: this.store.sessionPhase,
                sessionMessage: this.store.sessionMessage,
                hasFirstFrame: this.store.hasFirstFrame,
                streamMeta: this.store.streamMeta,
                frameWidth: this.layout.tv.w,
                frameHeight: this.layout.tv.h,
                showNoDisplay: this.showNoDisplay,
                hostMac: this.store.hostMac,
                vdriverStatus: this.store.vdriverStatus,
                vdriverError: this.store.vdriverError,
                hintCode: this.store.hintCode,
                hintMessage: this.store.hintMessage,
                hotDropTarget: this.hotTargetIsTv && this.hotTargetMonitorIndex !== null,
                occluded: this.occluded,
                store: this.store,
                onEnterFullscreen: () => this.onEnterFullscreen(null),
                onReconnect: () => this.handleReconnect(),
                onInstallDriver: () => this.store.installVirtualDisplayDriver(),
                onCreateDisplay: () => this.store.openCreateDisplay(true),
                onHaptic: () => this.onHaptic(),
              })
            }
            .position({
              x: HUB_PAD_H + this.layout.tv.x,
              y: this.topBarOffset + this.layout.tv.y,
            })

            // Mission Control running windows list (full height in landscape, below TV in portrait)
            Column() {
              this.buildWindowsGrid()
            }
            .width(this.layout.list.w)
            .height(this.layout.sideBySide ? this.bodyHeight : this.layout.list.h)
            .position({
              x: HUB_PAD_H + this.layout.list.x,
              y: this.layout.sideBySide ? 0 : (this.topBarOffset + this.layout.list.y),
            })

            // Floating HarmonyOS Liquid Glass Dock positioned directly at its intrinsic width/height
            if (this.showFloatingDock) {
              if (this.layout.sideBySide) {
                MacOsFloatingDock({
                  apps: this.dockApps,
                  selectedAppKey: this.selectedAppKey,
                  availableWidth: this.layout.tv.w,
                  sideBySide: true,
                  compact: this.compactDock,
                  assetsRevision: this.store.hubAssetsRevision,
                  store: this.store,
                  onSelectApp: (appKey: string | null) => this.handleDockSelectApp(appKey),
                  onHaptic: () => this.onHaptic(),
                })
                  .position({
                    x: HUB_PAD_H + this.layout.tv.x + this.layout.tv.w * 0.5,
                    y: Math.min(
                      Math.max(0, this.bodyHeight - this.dockBottomMargin - this.env.safeBottom),
                      this.topBarOffset + this.layout.tv.y + this.layout.tv.h + this.dockGap + this.dockTrayHeight,
                    ),
                  })
                  .markAnchor({ x: '50%', y: '100%' })
              } else {
                MacOsFloatingDock({
                  apps: this.dockApps,
                  selectedAppKey: this.selectedAppKey,
                  availableWidth: Math.max(120, this.bodyWidth - HUB_PAD_H * 2),
                  sideBySide: false,
                  compact: this.compactDock,
                  assetsRevision: this.store.hubAssetsRevision,
                  store: this.store,
                  onSelectApp: (appKey: string | null) => this.handleDockSelectApp(appKey),
                  onHaptic: () => this.onHaptic(),
                })
                  .position({
                    x: this.bodyWidth * 0.5,
                    y: Math.max(0, this.bodyHeight - 22 - this.env.safeBottom),
                  })
                  .markAnchor({ x: '50%', y: '100%' })
              }
            }
          }

          // Top bar floats over y=0 in landscape with independent positioned left/right groups
          this.buildTopBar()
        }
        .width('100%')
        .height('100%')
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
          const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
          const px: number = typeof newArea.globalPosition.x === 'number'
            ? (newArea.globalPosition.x - this.rootOffsetX)
            : this.env.safeLeft;
          const py: number = typeof newArea.globalPosition.y === 'number'
            ? (newArea.globalPosition.y - this.rootOffsetY)
            : this.env.safeTop;
          if (
            Math.abs(w - this.bodyWidth) > 0.5 ||
            Math.abs(h - this.bodyHeight) > 0.5 ||
            Math.abs(px - this.bodyPosX) > 0.5 ||
            Math.abs(py - this.bodyPosY) > 0.5
          ) {
            this.bodyWidth = w;
            this.bodyHeight = h;
            this.bodyPosX = px;
            this.bodyPosY = py;
          }
        })
      }
      .width('100%')
      .height('100%')
      .padding({
        top: this.env.safeTop,
        left: this.env.safeLeft,
        right: this.env.safeRight,
      })

      // 3. Root-level fling ghost pill (non-interactive)
      this.buildFlingGhost()

      // 3b. Root-level fling drop feedback toast pill (non-interactive)
      this.buildFlingToast()

      // 4. First-time fling gesture onboarding overlay
      HubFlingTutorialOverlay({
        visible: this.showFlingTutorial,
        onDismiss: () => {
          this.showFlingTutorial = false;
          OnboardingStore.markSeen(getActiveAbilityContext(), OnboardingModule.HubFling);
        },
        onHaptic: () => this.onHaptic(),
      })
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const gx: number = typeof newArea.globalPosition.x === 'number' ? newArea.globalPosition.x : 0;
      const gy: number = typeof newArea.globalPosition.y === 'number' ? newArea.globalPosition.y : 0;
      if (Math.abs(gx - this.rootOffsetX) > 0.5 || Math.abs(gy - this.rootOffsetY) > 0.5) {
        this.rootOffsetX = gx;
        this.rootOffsetY = gy;
      }
    })
  }
}
