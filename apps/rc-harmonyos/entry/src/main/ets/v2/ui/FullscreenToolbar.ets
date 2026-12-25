import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { curves } from '@kit.ArkUI';
import { TouchMode } from '../model/Models';
import { getPrefsStoreSync } from '../state/AppPrefs';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { RcStrings, stringsFor } from './AppStrings';
import { BackArrowIcon, RcMediaIcons, RcSymbols } from './DesignSystem';
import { GlassBackdrop, GlassRimStroke } from './GlassBackdrop';
import { MotionParams, SCALE_PRESS_BUTTON } from './Motion';
import {
  argbToCssRgba,
  DarkRcPalette,
  RcRadii,
  scaleGlassBlurRadius,
  scaleGlassGradientStops,
} from './Theme';

export enum CapsuleShape {
  Horizontal = 'Horizontal',
  Vertical = 'Vertical',
}

export enum CapsuleEdge {
  Free = 'Free',
  Top = 'Top',
  Bottom = 'Bottom',
  Left = 'Left',
  Right = 'Right',
}

export interface CapsuleLayoutState {
  readonly shape: CapsuleShape;
  readonly edge: CapsuleEdge;
  readonly fracX: number;
  readonly fracY: number;
}

interface EdgeTabRect {
  readonly x: number;
  readonly y: number;
  readonly w: number;
  readonly h: number;
}

const CAPSULE_PREF_NAME: string = 'rc_fullscreen_capsule_v2';
const KEY_PORTRAIT: string = 'capsule_portrait';
const KEY_LANDSCAPE: string = 'capsule_landscape';
const KEY_EDGE_AUTO_HIDE: string = 'capsule_edge_auto_hide';

const DRAG_SLOP_VP: number = 8;
const LONG_PRESS_DRAG_MS: number = 350;
const SIDE_EDGE_PAD_VP: number = 2;
const TOP_EDGE_MIN_VP: number = 3;
const BOTTOM_EDGE_MIN_VP: number = 4;
const DOCK_PREVIEW_THICKNESS_VP: number = 3.5;
const DOCK_PREVIEW_LENGTH_VP: number = 128;
const DOCK_PREVIEW_INSET_VP: number = 3;
const TOP_BOTTOM_BAND_VP: number = 22;
const TOP_BOTTOM_CAP_PROXIMITY_VP: number = 10;
const SIDE_VERTICAL_GUARD_VP: number = 36;
const SIDE_FINGER_THRESHOLD_VP: number = 48;
const SIDE_CAP_PROXIMITY_VP: number = 14;
const IDLE_DIM_DELAY_MS: number = 3500;
const EDGE_TAB_DIM_DELAY_MS: number = 1400;

// Android capsule's dark obsidian frosted glass (Air live-backdrop vs Fallback).
const CAPSULE_AIR_FILL: Array<[string, number]> = [
  ['#8F1A1E2A', 0.0],
  ['#9E121620', 0.48],
  ['#AB0C1018', 1.0],
];
const CAPSULE_FALLBACK_FILL: Array<[string, number]> = [
  ['#B81A1E2A', 0.0],
  ['#C4121620', 0.48],
  ['#CC0C1018', 1.0],
];
const CAPSULE_TOP_SHEEN_STOPS: Array<[string, number]> = [
  ['#1FFFFFFF', 0.0],
  ['#08FFFFFF', 0.34],
  ['#00FFFFFF', 0.56],
  ['#10FFFFFF', 1.0],
];
const CAPSULE_SPECULAR_RIM_STOPS: Array<[number, string]> = [
  [0.0, '#66FFFFFF'],
  [0.34, '#20FFFFFF'],
  [0.64, '#0FFFFFFF'],
  [1.0, '#3DFFFFFF'],
];
const CAPSULE_DRAG_RIM_STOPS: Array<[number, string]> = [
  [0.0, '#7AFFFFFF'],
  [1.0, '#2EFFFFFF'],
];
const CAPSULE_INNER_MENISCUS_STOPS: Array<[number, string]> = [
  [0.0, '#33FFFFFF'],
  [0.22, '#00FFFFFF'],
  [0.78, '#00FFFFFF'],
  [1.0, '#14FFFFFF'],
];
const CAPSULE_LENS_FILL: Array<[string, number]> = [
  ['#47FFFFFF', 0.0],
  ['#26FFFFFF', 0.55],
  ['#1CFFFFFF', 1.0],
];
const CAPSULE_LENS_ACCENT_GLOW: Array<[string, number]> = [
  ['#384DA3FF', 0.0],
  ['#2B0A84FF', 1.0],
];
const CAPSULE_LENS_RIM_STOPS: Array<[number, string]> = [
  [0.0, '#C2FFFFFF'],
  [0.42, '#5278BCFF'],
  [1.0, '#3BFFFFFF'],
];
const DOCK_PREVIEW_GRADIENT: Array<[string, number]> = [
  ['#28FFFFFF', 0.0],
  ['#70FFFFFF', 0.5],
  ['#28FFFFFF', 1.0],
];
const DOCK_PREVIEW_BACKING: string = '#3D1C1C1E';
const DOCK_PREVIEW_RIM: string = '#80FFFFFF';
const CAPSULE_IDLE_INK: string = '#E8FFFFFF';
const CAPSULE_ACTIVE_INK: string = '#FF66B5FF';
const CAPSULE_ZOOM_TEXT_INK: string = '#FFFFFFFF';
const CAPSULE_SEP_COLOR: string = '#3DFFFFFF';
const CAPSULE_DIMMED_RIM: string = '#22FFFFFF';
const CAPSULE_DIMMED_ALPHA: number = 0.78;
const EDGE_GRABBER_BG: string = '#99161922';
const EDGE_GRABBER_RIM: string = '#38FFFFFF';
const EDGE_GRABBER_CORE: string = '#D9F2F2F7';

function clampNumber(value: number, min: number, max: number): number {
  if (value < min) {
    return min;
  }
  if (value > max) {
    return max;
  }
  return value;
}

function traceCapsuleRoundedRect(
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

export class CapsuleLayoutStore {
  static defaultState(landscape: boolean = false): CapsuleLayoutState {
    if (landscape) {
      return {
        shape: CapsuleShape.Vertical,
        edge: CapsuleEdge.Left,
        fracX: 0.0,
        fracY: 0.5,
      };
    }
    return {
      shape: CapsuleShape.Horizontal,
      edge: CapsuleEdge.Bottom,
      fracX: 0.5,
      fracY: 1.0,
    };
  }

  private static getPrefs(context: common.Context | undefined): preferences.Preferences | null {
    if (context === undefined) {
      return null;
    }
    try {
      return getPrefsStoreSync(context, CAPSULE_PREF_NAME);
    } catch {
      return null;
    }
  }

  static load(context: common.Context | undefined, landscape: boolean): CapsuleLayoutState {
    const fallback: CapsuleLayoutState = CapsuleLayoutStore.defaultState(landscape);
    const prefs = CapsuleLayoutStore.getPrefs(context);
    if (prefs === null) {
      return fallback;
    }
    try {
      const raw: string = prefs.getSync(landscape ? KEY_LANDSCAPE : KEY_PORTRAIT, '') as string;
      if (raw.length === 0) {
        return fallback;
      }
      const parts: string[] = raw.split(',');
      if (parts.length < 4) {
        return fallback;
      }
      const shape: CapsuleShape = parts[0] === CapsuleShape.Vertical ? CapsuleShape.Vertical : CapsuleShape.Horizontal;
      let edge: CapsuleEdge = CapsuleEdge.Top;
      if (parts[1] === CapsuleEdge.Free) {
        edge = CapsuleEdge.Free;
      } else if (parts[1] === CapsuleEdge.Bottom) {
        edge = CapsuleEdge.Bottom;
      } else if (parts[1] === CapsuleEdge.Left) {
        edge = CapsuleEdge.Left;
      } else if (parts[1] === CapsuleEdge.Right) {
        edge = CapsuleEdge.Right;
      }
      const fx: number = Number(parts[2]);
      const fy: number = Number(parts[3]);
      return {
        shape: shape,
        edge: edge,
        fracX: Number.isFinite(fx) ? clampNumber(fx, 0, 1) : 0.5,
        fracY: Number.isFinite(fy) ? clampNumber(fy, 0, 1) : 0.0,
      };
    } catch {
      return fallback;
    }
  }

  static save(context: common.Context | undefined, landscape: boolean, state: CapsuleLayoutState): void {
    const prefs = CapsuleLayoutStore.getPrefs(context);
    if (prefs === null) {
      return;
    }
    try {
      const encoded: string =
        `${state.shape},${state.edge},${state.fracX.toFixed(4)},${state.fracY.toFixed(4)}`;
      prefs.putSync(landscape ? KEY_LANDSCAPE : KEY_PORTRAIT, encoded);
      prefs.flush();
    } catch {
      // Ignore persistence failures.
    }
  }

  static loadEdgeAutoHide(context: common.Context | undefined): boolean {
    const prefs = CapsuleLayoutStore.getPrefs(context);
    if (prefs === null) {
      return false;
    }
    try {
      return prefs.getSync(KEY_EDGE_AUTO_HIDE, false) as boolean;
    } catch {
      return false;
    }
  }

  static saveEdgeAutoHide(context: common.Context | undefined, enabled: boolean): void {
    const prefs = CapsuleLayoutStore.getPrefs(context);
    if (prefs === null) {
      return;
    }
    try {
      prefs.putSync(KEY_EDGE_AUTO_HIDE, enabled);
      prefs.flush();
    } catch {
      // Ignore persistence failures.
    }
  }
}

/**
 * Non-interactive Canvas layer for the capsule's 4-stop diagonal specular rim,
 * brighter vertical dragging rim, 1vp inset inner meniscus, and dimmed 0.65vp rim.
 * Matches Android FullscreenToolbar.kt:844-895.
 */
@ComponentV2
struct CapsuleRimCanvas {
  @Param rimW: number = 0;
  @Param rimH: number = 0;
  @Param dimmed: boolean = false;
  @Param dragging: boolean = false;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  @Monitor('rimW', 'rimH', 'dimmed', 'dragging')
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
    ctx.clearRect(0, 0, w, h);
    const minDim: number = Math.min(w, h);

    if (this.dimmed && !this.dragging) {
      const quietW: number = 0.65;
      const halfW: number = quietW * 0.5;
      const r: number = Math.max(0, minDim * 0.5 - halfW);
      traceCapsuleRoundedRect(ctx, halfW, halfW, Math.max(0, w - quietW), Math.max(0, h - quietW), r);
      ctx.strokeStyle = argbToCssRgba(CAPSULE_DIMMED_RIM);
      ctx.lineWidth = quietW;
      ctx.stroke();
      return;
    }

    // 1. 1vp inset inner meniscus highlight
    const inset: number = 1.0;
    const innerR: number = Math.max(0, minDim * 0.5 - inset);
    const meniscusGrad: CanvasGradient = ctx.createLinearGradient(0, 0, 0, h);
    for (let i = 0; i < CAPSULE_INNER_MENISCUS_STOPS.length; i++) {
      meniscusGrad.addColorStop(
        CAPSULE_INNER_MENISCUS_STOPS[i][0],
        argbToCssRgba(CAPSULE_INNER_MENISCUS_STOPS[i][1]),
      );
    }
    traceCapsuleRoundedRect(ctx, inset, inset, Math.max(0, w - inset * 2), Math.max(0, h - inset * 2), innerR);
    ctx.strokeStyle = meniscusGrad;
    ctx.lineWidth = 1.0;
    ctx.stroke();

    // 2. Outer 1vp specular rim (brighter vertical drag rim when dragging, 4-stop diagonal otherwise)
    const activeW: number = 1.0;
    const halfW: number = activeW * 0.5;
    const outerR: number = Math.max(0, minDim * 0.5 - halfW);
    const rimGrad: CanvasGradient = this.dragging
      ? ctx.createLinearGradient(0, 0, 0, h)
      : ctx.createLinearGradient(0, 0, w, h);
    const rimStops: Array<[number, string]> = this.dragging ? CAPSULE_DRAG_RIM_STOPS : CAPSULE_SPECULAR_RIM_STOPS;
    for (let i = 0; i < rimStops.length; i++) {
      rimGrad.addColorStop(rimStops[i][0], argbToCssRgba(rimStops[i][1]));
    }
    traceCapsuleRoundedRect(ctx, halfW, halfW, Math.max(0, w - activeW), Math.max(0, h - activeW), outerR);
    ctx.strokeStyle = rimGrad;
    ctx.lineWidth = activeW;
    ctx.stroke();
  }

  build() {
    Canvas(this.ctx)
      .width(this.rimW)
      .height(this.rimH)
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

@ComponentV2
struct VirtualKbmIconGlyph {
  @Param iconSize: number = 15;
  @Param color: string = CAPSULE_IDLE_INK;

  build() {
    SymbolGlyph($r('sys.symbol.keymouse_sharing'))
      .fontSize(this.iconSize)
      .fontColor([this.color])
      .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)
  }
}

/**
 * Translucent Liquid Lens zoom reset pill matching Android `FullscreenToolbar.kt:968-1001`.
 */
@ComponentV2
struct CapsuleZoomResetPill {
  @Param label: string = '1.0×';
  @Param pillHeight: number = 24;
  @Param hPad: number = 7;
  @Param fontSize: number = 10.5;
  @Param accessibilityLabel: string = '';
  @Param suppressClick: () => boolean = (): boolean => false;
  @Event onAction: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private pressed: boolean = false;
  @Local private pillW: number = 0;
  @Local private pillH: number = 0;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.pillW > 0 && this.pillH > 0) {
        Column()
          .width(this.pillW)
          .height(this.pillH)
          .borderRadius(RcRadii.pill)
          .linearGradient({
            angle: 180,
            colors: CAPSULE_LENS_ACCENT_GLOW,
          })
          .hitTestBehavior(HitTestMode.None)
          .focusable(false)
      }

      Text(this.label)
        .fontSize(this.fontSize)
        .fontWeight(FontWeight.Bold)
        .fontColor(CAPSULE_ZOOM_TEXT_INK)
        .maxLines(1)
        .padding({ left: this.hPad, right: this.hPad })

      if (this.pillW > 0 && this.pillH > 0) {
        GlassRimStroke({
          strokeW: this.pillW,
          strokeH: this.pillH,
          cornerRadius: this.pillH * 0.5,
          strokeWidth: 0.9,
          stops: CAPSULE_LENS_RIM_STOPS,
        })
      }
    }
    .height(this.pillHeight)
    .borderRadius(RcRadii.pill)
    .clip(true)
    .linearGradient({
      angle: 180,
      colors: CAPSULE_LENS_FILL,
    })
    .scale({
      x: this.pressed ? SCALE_PRESS_BUTTON : 1.0,
      y: this.pressed ? SCALE_PRESS_BUTTON : 1.0,
    })
    .animation(MotionParams.liquidPress(this.pressed))
    .accessibilityText(this.accessibilityLabel)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
      const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
      if (w > 0 && h > 0 && (Math.abs(w - this.pillW) > 0.5 || Math.abs(h - this.pillH) > 0.5)) {
        this.pillW = w;
        this.pillH = h;
      }
    })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      if (this.suppressClick()) {
        return;
      }
      this.onHaptic();
      this.onAction();
    })
  }
}

@ComponentV2
struct CapsuleIconButton {
  @Param symbol: Resource = RcSymbols.MORE;
  @Param mediaIcon: Resource | undefined = undefined;
  @Param useVirtualKbmIcon: boolean = false;
  @Param useBackArrow: boolean = false;
  @Param buttonSize: number = 26;
  @Param iconSize: number = 15;
  @Param active: boolean = false;
  @Param showDotBadge: boolean = false;
  @Param accessibilityLabel: string = '';
  @Param suppressClick: () => boolean = (): boolean => false;
  @Event onAction: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private pressed: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Dual-layer circular Liquid Lens highlight + 0.9vp gradient rim (no dark drop shadow)
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width(this.buttonSize)
          .height(this.buttonSize)
          .borderRadius(RcRadii.pill)
          .linearGradient({
            angle: 180,
            colors: CAPSULE_LENS_FILL,
          })
          .hitTestBehavior(HitTestMode.None)
          .focusable(false)

        Column()
          .width(this.buttonSize)
          .height(this.buttonSize)
          .borderRadius(RcRadii.pill)
          .linearGradient({
            angle: 180,
            colors: CAPSULE_LENS_ACCENT_GLOW,
          })
          .hitTestBehavior(HitTestMode.None)
          .focusable(false)

        GlassRimStroke({
          strokeW: this.buttonSize,
          strokeH: this.buttonSize,
          cornerRadius: this.buttonSize * 0.5,
          strokeWidth: 0.9,
          stops: CAPSULE_LENS_RIM_STOPS,
        })
      }
      .width(this.buttonSize)
      .height(this.buttonSize)
      .borderRadius(RcRadii.pill)
      .clip(true)
      .opacity(this.active ? 1.0 : 0.0)
      .scale({
        x: this.active ? 1.0 : 0.84,
        y: this.active ? 1.0 : 0.84,
      })
      .animation(MotionParams.fade(180))
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)

      if (this.useVirtualKbmIcon) {
        VirtualKbmIconGlyph({
          iconSize: this.iconSize,
          color: this.active ? CAPSULE_ACTIVE_INK : CAPSULE_IDLE_INK,
        })
      } else if (this.useBackArrow) {
        BackArrowIcon({ iconSize: this.iconSize, tint: CAPSULE_IDLE_INK })
      } else if (this.mediaIcon !== undefined) {
        Image(this.mediaIcon)
          .width(this.iconSize)
          .height(this.iconSize)
          .objectFit(ImageFit.Contain)
          .fillColor(this.active ? CAPSULE_ACTIVE_INK : CAPSULE_IDLE_INK)
          .draggable(false)
      } else {
        SymbolGlyph(this.symbol)
          .fontSize(this.iconSize)
          .fontWeight(this.active ? FontWeight.Medium : FontWeight.Regular)
          .fontColor([this.active ? CAPSULE_ACTIVE_INK : CAPSULE_IDLE_INK])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }

      if (this.showDotBadge) {
        Circle({
          width: Math.max(4, Math.round(5 * (this.buttonSize / 26))),
          height: Math.max(4, Math.round(5 * (this.buttonSize / 26))),
        })
          .fill(DarkRcPalette.warn)
          .position({
            x: Math.round(this.buttonSize * 0.69),
            y: Math.round(this.buttonSize * 0.12),
          })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
    .borderRadius(RcRadii.pill)
    .clip(true)
    .scale({
      x: this.pressed ? SCALE_PRESS_BUTTON : 1.0,
      y: this.pressed ? SCALE_PRESS_BUTTON : 1.0,
    })
    .animation(MotionParams.liquidPress(this.pressed))
    .accessibilityText(this.accessibilityLabel)
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      if (this.suppressClick()) {
        return;
      }
      this.onHaptic();
      this.onAction();
    })
  }
}

/**
 * Floating Liquid Glass capsule toolbar for Fullscreen mode.
 *
 * - Keeps a standalone top-level Rotate Screen button directly on the capsule.
 * - Outer container uses `HitTestMode.None` so empty areas pass through while the capsule consumes touches.
 * - Long-press (350ms stationary hold) initiates zero-lag drag; sloppy taps on buttons never trigger drag.
 * - Snaps to the nearest bezel on release with `this.getUIContext().animateTo(MotionParams.capsuleSnap())`.
 */
@ComponentV2
export struct FullscreenToolbar {
  @Param touchMode: TouchMode = TouchMode.Trackpad;
  @Param zoomScale: number = 1;
  @Param inputBarOpen: boolean = false;
  @Param hasUnsentDraft: boolean = false;
  @Param virtualGamepadOpen: boolean = false;
  @Param virtualKbmOpen: boolean = false;
  @Param hostMac: boolean = false;
  @Param menuExpanded: boolean = false;
  @Param gamepadPageActive: boolean = false;
  @Param kbmPageActive: boolean = false;
  @Param edgeAutoHide: boolean = false;
  @Param capsuleScale: number = 1.0;
  @Param glassBlur: number | undefined = undefined;
  @Param glassTranslucency: number | undefined = undefined;
  @Param dimTrigger: number = 0;
  @Param backdrop: GlassBackdrop | undefined = undefined;

  @Event onBack: () => void = () => {};
  @Event onToggleTouchMode: () => void = () => {};
  @Event onResetZoom: () => void = () => {};
  @Event onToggleKeyboard: () => void = () => {};
  @Event onToggleGamepad: () => void = () => {};
  @Event onToggleKbm: () => void = () => {};
  @Event onRotateScreen: () => void = () => {};
  @Event onToggleMenu: () => void = () => {};
  @Event onCapsuleRectChange: (x: number, y: number, w: number, h: number) => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private posX: number = 0;
  @Local private posY: number = 0;
  @Local private shape: CapsuleShape = CapsuleShape.Horizontal;
  @Local private dockedEdge: CapsuleEdge = CapsuleEdge.Top;
  @Local private lastDockedEdge: CapsuleEdge = CapsuleEdge.Top;
  @Local private dragging: boolean = false;
  @Local private previewEdge: CapsuleEdge | null = null;
  @Local private dimmed: boolean = false;
  @Local private edgeTabDimmed: boolean = false;
  @Local private animScale: number = 1.0;
  @Local private sheenW: number = 0;
  @Local private sheenH: number = 0;

  private readonly env: WindowEnvStore = windowEnv;
  private containerW: number = 0;
  private containerH: number = 0;
  private capsuleW: number = 190;
  private capsuleH: number = 34;
  private positionedOnce: boolean = false;
  private lastLandscape: boolean = false;

  // Pointer-ID tracked 350ms long-press drag state
  private activePointerId: number = -1;
  private downWindowX: number = 0;
  private downWindowY: number = 0;
  private lastWindowX: number = 0;
  private lastWindowY: number = 0;
  private startPosX: number = 0;
  private startPosY: number = 0;
  private wasDraggingThisGesture: boolean = false;
  private longPressAborted: boolean = false;
  private longPressTimerId: number = -1;
  private dimTimerId: number = -1;
  private edgeTabDimTimerId: number = -1;

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get showZoomPill(): boolean {
    return this.zoomScale > 1.02;
  }

  @Computed
  get isVertical(): boolean {
    return this.shape === CapsuleShape.Vertical;
  }

  @Computed
  get activeEdge(): CapsuleEdge {
    return this.dockedEdge !== CapsuleEdge.Free ? this.dockedEdge : this.lastDockedEdge;
  }

  @Computed
  get isCollapsedEdgeTab(): boolean {
    return this.edgeAutoHide &&
      this.dockedEdge !== CapsuleEdge.Free &&
      this.dimmed &&
      !this.dragging &&
      !this.menuExpanded &&
      !this.inputBarOpen;
  }

  @Computed
  get hasLiveBackdrop(): boolean {
    return this.backdrop === undefined || this.backdrop.active;
  }

  @Computed
  get effectiveGlassTranslucency(): number {
    return this.glassTranslucency !== undefined ? this.glassTranslucency : this.env.glassTranslucency;
  }

  @Computed
  get capsuleFillStops(): Array<[string, number]> {
    const base: Array<[string, number]> = this.hasLiveBackdrop ? CAPSULE_AIR_FILL : CAPSULE_FALLBACK_FILL;
    return scaleGlassGradientStops(base, this.effectiveGlassTranslucency, 0.45);
  }

  @Computed
  get isIdleDimmed(): boolean {
    return this.dimmed && !this.dragging && !this.menuExpanded && !this.inputBarOpen;
  }

  @Computed
  get effectiveBlurRadius(): number {
    if (!this.hasLiveBackdrop) {
      return 0;
    }
    const blur: number = this.glassBlur !== undefined ? this.glassBlur : this.env.glassBlur;
    return Math.max(0, scaleGlassBlurRadius(12, blur));
  }

  @Monitor('capsuleScale')
  onCapsuleScaleChanged(): void {
    try {
      this.getUIContext().animateTo({ curve: curves.interpolatingSpring(0, 1, 420, 33.6) }, () => {
        this.animScale = this.capsuleScale;
      });
    } catch {
      this.animScale = this.capsuleScale;
    }
  }

  @Monitor('dimTrigger')
  onExternalDimTrigger(): void {
    if (!this.menuExpanded && !this.inputBarOpen && !this.dragging) {
      this.dimmed = true;
      this.clearDimTimer();
      this.syncEdgeTabDimTimer();
      this.emitBlockedRect();
    }
  }

  @Monitor('menuExpanded')
  onMenuExpandedChanged(): void {
    if (this.menuExpanded) {
      this.dimmed = false;
      this.clearDimTimer();
      this.syncEdgeTabDimTimer();
      this.emitBlockedRect();
    } else {
      this.syncEdgeTabDimTimer();
      this.scheduleIdleDim();
    }
  }

  @Monitor('inputBarOpen')
  onInputBarOpenChanged(): void {
    if (this.inputBarOpen) {
      this.dimmed = false;
      this.clearDimTimer();
      this.syncEdgeTabDimTimer();
      this.emitBlockedRect();
    } else {
      this.syncEdgeTabDimTimer();
      this.scheduleIdleDim();
    }
  }

  @Monitor('edgeAutoHide')
  onEdgeAutoHideChanged(): void {
    this.syncEdgeTabDimTimer();
    this.emitBlockedRect();
  }

  aboutToAppear(): void {
    this.animScale = this.capsuleScale;
    this.scheduleIdleDim();
  }

  aboutToDisappear(): void {
    this.clearDimTimer();
    this.clearLongPressTimer();
    this.clearEdgeTabDimTimer();
  }

  private clearDimTimer(): void {
    if (this.dimTimerId >= 0) {
      clearTimeout(this.dimTimerId);
      this.dimTimerId = -1;
    }
  }

  private clearLongPressTimer(): void {
    if (this.longPressTimerId >= 0) {
      clearTimeout(this.longPressTimerId);
      this.longPressTimerId = -1;
    }
  }

  private clearEdgeTabDimTimer(): void {
    if (this.edgeTabDimTimerId >= 0) {
      clearTimeout(this.edgeTabDimTimerId);
      this.edgeTabDimTimerId = -1;
    }
  }

  private syncEdgeTabDimTimer(): void {
    if (this.isCollapsedEdgeTab) {
      if (!this.edgeTabDimmed && this.edgeTabDimTimerId < 0) {
        this.edgeTabDimTimerId = setTimeout(() => {
          this.edgeTabDimTimerId = -1;
          if (this.isCollapsedEdgeTab) {
            this.edgeTabDimmed = true;
          }
        }, EDGE_TAB_DIM_DELAY_MS);
      }
    } else {
      this.clearEdgeTabDimTimer();
      if (this.edgeTabDimmed) {
        this.edgeTabDimmed = false;
      }
    }
  }

  private scheduleIdleDim(): void {
    this.clearDimTimer();
    if (this.menuExpanded || this.inputBarOpen || this.dragging) {
      return;
    }
    this.dimTimerId = setTimeout(() => {
      this.dimTimerId = -1;
      if (!this.menuExpanded && !this.inputBarOpen && !this.dragging) {
        try {
          this.getUIContext().animateTo(MotionParams.fade(240), () => {
            this.dimmed = true;
          });
        } catch {
          this.dimmed = true;
        }
        this.syncEdgeTabDimTimer();
        this.emitBlockedRect();
      }
    }, IDLE_DIM_DELAY_MS);
  }

  private wakeCapsule(): void {
    if (this.dimmed) {
      this.dimmed = false;
      this.syncEdgeTabDimTimer();
      this.emitBlockedRect();
    }
    this.scheduleIdleDim();
  }

  private safeMinX(): number {
    return SIDE_EDGE_PAD_VP;
  }

  private safeMaxX(w: number): number {
    return Math.max(this.safeMinX(), this.containerW - SIDE_EDGE_PAD_VP - w);
  }

  private safeMinY(): number {
    return Math.max(this.env.safeTop, TOP_EDGE_MIN_VP);
  }

  private safeMaxY(h: number): number {
    return Math.max(this.safeMinY(), this.containerH - Math.max(this.env.safeBottom, BOTTOM_EDGE_MIN_VP) - h);
  }

  private getHostContext(): common.Context | undefined {
    try {
      return this.getUIContext().getHostContext();
    } catch {
      return undefined;
    }
  }

  private applyLoadedLayout(): void {
    if (this.containerW <= 0 || this.containerH <= 0) {
      return;
    }
    const landscape: boolean = this.containerW > this.containerH;
    this.lastLandscape = landscape;
    const saved: CapsuleLayoutState = CapsuleLayoutStore.load(this.getHostContext(), landscape);
    this.shape = saved.shape;
    this.dockedEdge = saved.edge;
    if (saved.edge !== CapsuleEdge.Free) {
      this.lastDockedEdge = saved.edge;
    }

    const wantVertical: boolean = saved.shape === CapsuleShape.Vertical;
    if ((wantVertical && this.capsuleW > this.capsuleH) || (!wantVertical && this.capsuleH > this.capsuleW)) {
      const prevW: number = this.capsuleW;
      this.capsuleW = this.capsuleH;
      this.capsuleH = prevW;
    }

    const minX: number = this.safeMinX();
    const maxX: number = this.safeMaxX(this.capsuleW);
    const minY: number = this.safeMinY();
    const maxY: number = this.safeMaxY(this.capsuleH);

    let x: number = minX + (maxX - minX) * saved.fracX;
    let y: number = minY + (maxY - minY) * saved.fracY;
    if (saved.edge === CapsuleEdge.Top) {
      y = minY;
    } else if (saved.edge === CapsuleEdge.Bottom) {
      y = maxY;
    } else if (saved.edge === CapsuleEdge.Left) {
      x = minX;
    } else if (saved.edge === CapsuleEdge.Right) {
      x = maxX;
    }
    this.posX = clampNumber(x, minX, maxX);
    this.posY = clampNumber(y, minY, maxY);
    this.positionedOnce = true;
    this.syncEdgeTabDimTimer();
    this.emitBlockedRect();
  }

  private computeEdgeTabRect(): EdgeTabRect {
    const edge: CapsuleEdge = this.activeEdge;
    const isVertPill: boolean = edge === CapsuleEdge.Left || edge === CapsuleEdge.Right;
    const hitLen: number = Math.max(84, this.scaled(104));
    const hitW: number = isVertPill ? 36 : hitLen;
    const hitH: number = isVertPill ? hitLen : 36;
    let pillX: number = 0;
    let pillY: number = 0;
    if (edge === CapsuleEdge.Left) {
      pillX = 0;
      pillY = clampNumber(
        this.posY + this.capsuleH * 0.5 - hitH * 0.5,
        this.safeMinY(),
        this.safeMaxY(hitH),
      );
    } else if (edge === CapsuleEdge.Right) {
      pillX = Math.max(0, this.containerW - hitW);
      pillY = clampNumber(
        this.posY + this.capsuleH * 0.5 - hitH * 0.5,
        this.safeMinY(),
        this.safeMaxY(hitH),
      );
    } else if (edge === CapsuleEdge.Top) {
      pillX = clampNumber(
        this.posX + this.capsuleW * 0.5 - hitW * 0.5,
        this.safeMinX(),
        this.safeMaxX(hitW),
      );
      pillY = 0;
    } else {
      pillX = clampNumber(
        this.posX + this.capsuleW * 0.5 - hitW * 0.5,
        this.safeMinX(),
        this.safeMaxX(hitW),
      );
      pillY = Math.max(0, this.containerH - hitH);
    }
    return {
      x: pillX,
      y: pillY,
      w: hitW,
      h: hitH,
    };
  }

  private emitBlockedRect(): void {
    if (this.isCollapsedEdgeTab) {
      const rect: EdgeTabRect = this.computeEdgeTabRect();
      this.onCapsuleRectChange(rect.x, rect.y, rect.w, rect.h);
      return;
    }
    this.onCapsuleRectChange(this.posX, this.posY, this.capsuleW, this.capsuleH);
  }

  private persistCurrentLayout(): void {
    if (this.containerW <= 0 || this.containerH <= 0) {
      return;
    }
    const minX: number = this.safeMinX();
    const maxX: number = this.safeMaxX(this.capsuleW);
    const minY: number = this.safeMinY();
    const maxY: number = this.safeMaxY(this.capsuleH);
    const fracX: number = maxX > minX ? clampNumber((this.posX - minX) / (maxX - minX), 0, 1) : 0.5;
    const fracY: number = maxY > minY ? clampNumber((this.posY - minY) / (maxY - minY), 0, 1) : 0.0;
    const landscape: boolean = this.containerW > this.containerH;
    CapsuleLayoutStore.save(this.getHostContext(), landscape, {
      shape: this.shape,
      edge: this.dockedEdge,
      fracX: fracX,
      fracY: fracY,
    });
  }

  private detectSnapEdge(fingerX: number, fingerY: number, capX: number, capY: number): CapsuleEdge | null {
    const leftSafe: number = this.safeMinX();
    const rightSafe: number = SIDE_EDGE_PAD_VP;
    const topSafe: number = this.safeMinY();
    const bottomSafe: number = Math.max(this.env.safeBottom, BOTTOM_EDGE_MIN_VP);

    // Check Top & Bottom first when clearly at top/bottom bezel.
    if (fingerY <= topSafe + TOP_BOTTOM_BAND_VP || capY <= topSafe + TOP_BOTTOM_CAP_PROXIMITY_VP) {
      return CapsuleEdge.Top;
    }
    if (
      fingerY >= this.containerH - bottomSafe - TOP_BOTTOM_BAND_VP ||
      (capY + this.capsuleH) >= this.containerH - bottomSafe - TOP_BOTTOM_CAP_PROXIMITY_VP
    ) {
      return CapsuleEdge.Bottom;
    }
    // Guard Left/Right behind a 36vp vertical band from top/bottom safe edges.
    if (
      fingerY > topSafe + SIDE_VERTICAL_GUARD_VP &&
      fingerY < this.containerH - bottomSafe - SIDE_VERTICAL_GUARD_VP
    ) {
      if (capX <= leftSafe + SIDE_CAP_PROXIMITY_VP || fingerX <= leftSafe + SIDE_FINGER_THRESHOLD_VP) {
        return CapsuleEdge.Left;
      }
      if (
        (capX + this.capsuleW) >= this.containerW - rightSafe - SIDE_CAP_PROXIMITY_VP ||
        fingerX >= this.containerW - rightSafe - SIDE_FINGER_THRESHOLD_VP
      ) {
        return CapsuleEdge.Right;
      }
    }
    return null;
  }

  private hasChangedTouch(event: TouchEvent, pointerId: number): boolean {
    const changed: TouchObject[] = event.changedTouches;
    for (let i = 0; i < changed.length; i++) {
      if (changed[i].id === pointerId) {
        return true;
      }
    }
    return false;
  }

  private findTouchById(event: TouchEvent, pointerId: number): TouchObject | null {
    const changed: TouchObject[] = event.changedTouches;
    for (let i = 0; i < changed.length; i++) {
      if (changed[i].id === pointerId) {
        return changed[i];
      }
    }
    const all: TouchObject[] = event.touches;
    for (let i = 0; i < all.length; i++) {
      if (all[i].id === pointerId) {
        return all[i];
      }
    }
    return null;
  }

  private handleCapsuleTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      if (this.activePointerId !== -1) {
        return;
      }
      const first: TouchObject | null =
        event.changedTouches.length > 0
          ? event.changedTouches[0]
          : (event.touches.length > 0 ? event.touches[0] : null);
      if (first === null) {
        return;
      }
      this.activePointerId = first.id;
      this.downWindowX = first.windowX;
      this.downWindowY = first.windowY;
      this.lastWindowX = first.windowX;
      this.lastWindowY = first.windowY;
      this.startPosX = this.posX;
      this.startPosY = this.posY;
      this.wasDraggingThisGesture = false;
      this.longPressAborted = false;
      this.wakeCapsule();
      this.clearLongPressTimer();
      const pointerId: number = first.id;
      this.longPressTimerId = setTimeout(() => {
        this.longPressTimerId = -1;
        if (this.activePointerId !== pointerId || this.longPressAborted || this.dragging) {
          return;
        }
        this.downWindowX = this.lastWindowX;
        this.downWindowY = this.lastWindowY;
        this.startPosX = clampNumber(this.posX, this.safeMinX(), this.safeMaxX(this.capsuleW));
        this.startPosY = clampNumber(this.posY, this.safeMinY(), this.safeMaxY(this.capsuleH));
        this.dragging = true;
        this.wasDraggingThisGesture = true;
        this.previewEdge = null;
        this.clearDimTimer();
        this.onHaptic();
      }, LONG_PRESS_DRAG_MS);
      return;
    }

    if (this.activePointerId === -1) {
      return;
    }

    const pt: TouchObject | null = this.findTouchById(event, this.activePointerId);
    if (event.type === TouchType.Move) {
      if (pt === null) {
        return;
      }
      this.lastWindowX = pt.windowX;
      this.lastWindowY = pt.windowY;
      if (!this.dragging) {
        if (!this.longPressAborted) {
          const dxPre: number = pt.windowX - this.downWindowX;
          const dyPre: number = pt.windowY - this.downWindowY;
          if (Math.hypot(dxPre, dyPre) > DRAG_SLOP_VP) {
            this.longPressAborted = true;
            this.clearLongPressTimer();
          }
        }
        return;
      }
      const dx: number = pt.windowX - this.downWindowX;
      const dy: number = pt.windowY - this.downWindowY;
      const rawX: number = this.startPosX + dx;
      const rawY: number = this.startPosY + dy;
      const minX: number = this.safeMinX();
      const maxX: number = this.safeMaxX(this.capsuleW);
      const minY: number = this.safeMinY();
      const maxY: number = this.safeMaxY(this.capsuleH);
      this.posX = clampNumber(rawX, minX, maxX);
      this.posY = clampNumber(rawY, minY, maxY);
      const nextPreview: CapsuleEdge | null = this.detectSnapEdge(pt.windowX, pt.windowY, this.posX, this.posY);
      if (nextPreview !== null && nextPreview !== this.previewEdge) {
        this.onHaptic();
      }
      this.previewEdge = nextPreview;
      return;
    }

    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (event.type === TouchType.Up && !this.hasChangedTouch(event, this.activePointerId)) {
        return;
      }
      this.clearLongPressTimer();
      this.longPressAborted = false;
      const wasDragging: boolean = this.dragging;
      const snapEdge: CapsuleEdge | null = this.previewEdge;
      this.activePointerId = -1;
      this.dragging = false;
      this.previewEdge = null;
      if (wasDragging) {
        this.snapToEdge(snapEdge);
      }
      this.scheduleIdleDim();
    }
  }

  private snapToEdge(edge: CapsuleEdge | null): void {
    const nextShape: CapsuleShape = edge === null
      ? this.shape
      : (edge === CapsuleEdge.Left || edge === CapsuleEdge.Right
        ? CapsuleShape.Vertical
        : CapsuleShape.Horizontal);

    const shapeChanged: boolean = nextShape !== this.shape;
    const targetW: number = shapeChanged ? this.capsuleH : this.capsuleW;
    const targetH: number = shapeChanged ? this.capsuleW : this.capsuleH;

    const minX: number = this.safeMinX();
    const maxX: number = this.safeMaxX(targetW);
    const minY: number = this.safeMinY();
    const maxY: number = this.safeMaxY(targetH);

    const cx: number = this.posX + this.capsuleW * 0.5;
    const cy: number = this.posY + this.capsuleH * 0.5;
    let targetX: number = clampNumber(shapeChanged ? cx - targetW * 0.5 : this.posX, minX, maxX);
    let targetY: number = clampNumber(shapeChanged ? cy - targetH * 0.5 : this.posY, minY, maxY);
    if (edge === CapsuleEdge.Top) {
      targetY = minY;
    } else if (edge === CapsuleEdge.Bottom) {
      targetY = maxY;
    } else if (edge === CapsuleEdge.Left) {
      targetX = minX;
    } else if (edge === CapsuleEdge.Right) {
      targetX = maxX;
    }

    this.dockedEdge = edge ?? CapsuleEdge.Free;
    if (edge !== null) {
      this.lastDockedEdge = edge;
      this.onHaptic();
    }
    try {
      this.getUIContext().animateTo(MotionParams.capsuleSnap(), () => {
        this.shape = nextShape;
        this.posX = targetX;
        this.posY = targetY;
      });
    } catch {
      this.shape = nextShape;
      this.posX = targetX;
      this.posY = targetY;
    }
    if (shapeChanged) {
      this.capsuleW = targetW;
      this.capsuleH = targetH;
    }
    this.syncEdgeTabDimTimer();
    this.emitBlockedRect();
    this.persistCurrentLayout();
  }

  private revealFromEdge(triggerHaptic: boolean = true): void {
    if (triggerHaptic) {
      this.onHaptic();
    }
    this.dimmed = false;
    this.syncEdgeTabDimTimer();
    this.emitBlockedRect();
    this.scheduleIdleDim();
  }

  private isClickSuppressed = (): boolean => {
    return this.wasDraggingThisGesture;
  };

  private scaled(base: number): number {
    return Math.max(1, Math.round(base * this.animScale));
  }

  private edgeTabBorderRadius(edge: CapsuleEdge): BorderRadiuses {
    if (edge === CapsuleEdge.Top) {
      return { topLeft: 0, topRight: 0, bottomLeft: 6, bottomRight: 6 };
    }
    if (edge === CapsuleEdge.Bottom) {
      return { topLeft: 6, topRight: 6, bottomLeft: 0, bottomRight: 0 };
    }
    if (edge === CapsuleEdge.Left) {
      return { topLeft: 0, topRight: 6, bottomLeft: 0, bottomRight: 6 };
    }
    return { topLeft: 6, topRight: 0, bottomLeft: 6, bottomRight: 0 };
  }

  private edgeTabAlignment(edge: CapsuleEdge): Alignment {
    if (edge === CapsuleEdge.Left) {
      return Alignment.Start;
    }
    if (edge === CapsuleEdge.Right) {
      return Alignment.End;
    }
    if (edge === CapsuleEdge.Top) {
      return Alignment.Top;
    }
    return Alignment.Bottom;
  }

  private capsuleTransition(): TransitionEffect {
    const edge: CapsuleEdge = this.activeEdge;
    let cx: string = '50%';
    let cy: string = '0%';
    let tx: number = 0;
    let ty: number = -48;
    if (edge === CapsuleEdge.Bottom) {
      cx = '50%';
      cy = '100%';
      tx = 0;
      ty = 48;
    } else if (edge === CapsuleEdge.Left) {
      cx = '0%';
      cy = '50%';
      tx = -48;
      ty = 0;
    } else if (edge === CapsuleEdge.Right) {
      cx = '100%';
      cy = '50%';
      tx = 48;
      ty = 0;
    }
    const enterSpring: AnimateParam = { curve: curves.interpolatingSpring(0, 1, 420, 31.2) };
    const exitSpring: AnimateParam = { curve: curves.interpolatingSpring(0, 1, 460, 39.5) };
    const enter: TransitionEffect = TransitionEffect.OPACITY
      .animation(MotionParams.fade(180))
      .combine(TransitionEffect.scale({ x: 0.72, y: 0.72, centerX: cx, centerY: cy }).animation(enterSpring))
      .combine(TransitionEffect.translate({ x: tx, y: ty }).animation(enterSpring));
    const exit: TransitionEffect = TransitionEffect.OPACITY
      .animation(MotionParams.fade(180))
      .combine(TransitionEffect.scale({ x: 0.72, y: 0.72, centerX: cx, centerY: cy }).animation(exitSpring))
      .combine(TransitionEffect.translate({ x: tx, y: ty }).animation(exitSpring));
    return TransitionEffect.asymmetric(enter, exit);
  }

  private edgeTabTransition(): TransitionEffect {
    const edge: CapsuleEdge = this.activeEdge;
    let cx: string = '50%';
    let cy: string = '0%';
    let tx: number = 0;
    let ty: number = -28;
    if (edge === CapsuleEdge.Bottom) {
      cx = '50%';
      cy = '100%';
      tx = 0;
      ty = 28;
    } else if (edge === CapsuleEdge.Left) {
      cx = '0%';
      cy = '50%';
      tx = -28;
      ty = 0;
    } else if (edge === CapsuleEdge.Right) {
      cx = '100%';
      cy = '50%';
      tx = 28;
      ty = 0;
    }
    const enterSpring: AnimateParam = { curve: curves.interpolatingSpring(0, 1, 480, 36.8) };
    const enter: TransitionEffect = TransitionEffect.OPACITY
      .animation({ duration: 220, delay: 90, curve: Curve.EaseInOut })
      .combine(TransitionEffect.scale({ x: 0.65, y: 0.65, centerX: cx, centerY: cy }).animation(enterSpring))
      .combine(TransitionEffect.translate({ x: tx, y: ty }).animation(enterSpring));
    const exit: TransitionEffect = TransitionEffect.OPACITY
      .animation(MotionParams.fade(100))
      .combine(TransitionEffect.scale({ x: 0.65, y: 0.65, centerX: cx, centerY: cy }).animation(MotionParams.fade(120)))
      .combine(TransitionEffect.translate({ x: tx, y: ty }).animation(MotionParams.fade(120)));
    return TransitionEffect.asymmetric(enter, exit);
  }

  @Builder
  private buildCapsuleSep(): void {
    Column()
      .width(this.isVertical ? this.scaled(15) : 0.5)
      .height(this.isVertical ? 0.5 : this.scaled(15))
      .backgroundColor(CAPSULE_SEP_COLOR)
      .margin(this.isVertical ? { top: 1, bottom: 1 } : { left: 1, right: 1 })
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)
  }

  @Builder
  private buildGamepadQuickButton(): void {
    CapsuleIconButton({
      symbol: RcSymbols.GAMEPAD,
      buttonSize: this.scaled(26),
      iconSize: this.scaled(15),
      active: this.gamepadPageActive,
      accessibilityLabel: this.strings.fsGamepad,
      suppressClick: this.isClickSuppressed,
      onAction: () => this.onToggleGamepad(),
      onHaptic: () => this.onHaptic(),
    })
  }

  @Builder
  private buildKbmQuickButton(): void {
    CapsuleIconButton({
      useVirtualKbmIcon: true,
      buttonSize: this.scaled(26),
      iconSize: this.scaled(15),
      active: this.kbmPageActive,
      accessibilityLabel: this.strings.kbmStrings.capsuleKbmDesc,
      suppressClick: this.isClickSuppressed,
      onAction: () => this.onToggleKbm(),
      onHaptic: () => this.onHaptic(),
    })
  }

  @Builder
  private buildCapsuleButtons(): void {
    // 1. Back to Hub
    CapsuleIconButton({
      useBackArrow: true,
      buttonSize: this.scaled(26),
      iconSize: this.scaled(15),
      active: false,
      accessibilityLabel: this.strings.fsReturnHub,
      suppressClick: this.isClickSuppressed,
      onAction: () => this.onBack(),
      onHaptic: () => this.onHaptic(),
    })

    this.buildCapsuleSep()

    // 2. Touch Mode toggle (Trackpad mouse icon <-> Direct Touch hand icon)
    CapsuleIconButton({
      symbol: RcSymbols.TOUCHPAD,
      mediaIcon: this.touchMode === TouchMode.Trackpad ? RcMediaIcons.MOUSE : undefined,
      buttonSize: this.scaled(26),
      iconSize: this.scaled(16),
      active: false,
      accessibilityLabel: this.touchMode === TouchMode.Direct ? this.strings.fsDirectTouch : this.strings.fsTrackpad,
      suppressClick: this.isClickSuppressed,
      onAction: () => this.onToggleTouchMode(),
      onHaptic: () => this.onHaptic(),
    })

    // 3. Optional Zoom Reset pill when zoomed in
    if (this.showZoomPill) {
      CapsuleZoomResetPill({
        label: `${this.zoomScale.toFixed(1)}×`,
        pillHeight: this.scaled(24),
        hPad: this.scaled(this.isVertical ? 4 : 7),
        fontSize: Math.max(8.5, Math.round(10.5 * this.animScale * 2) / 2),
        accessibilityLabel: this.strings.isEn ? 'Reset zoom' : '恢复全屏',
        suppressClick: this.isClickSuppressed,
        onAction: () => this.onResetZoom(),
        onHaptic: () => this.onHaptic(),
      })
    }

    this.buildCapsuleSep()

    // 4. Keyboard bar toggle (with unsent draft indicator)
    CapsuleIconButton({
      symbol: RcSymbols.KEYBOARD,
      buttonSize: this.scaled(26),
      iconSize: this.scaled(15),
      active: this.inputBarOpen,
      showDotBadge: this.hasUnsentDraft && !this.inputBarOpen,
      accessibilityLabel: this.strings.fsKeyboard,
      suppressClick: this.isClickSuppressed,
      onAction: () => this.onToggleKeyboard(),
      onHaptic: () => this.onHaptic(),
    })

    // 5. Standalone top-level Rotate Screen button (HARD PRODUCT RULE: never tucked into More)
    CapsuleIconButton({
      mediaIcon: RcMediaIcons.ROTATE_SCREEN,
      buttonSize: this.scaled(26),
      iconSize: this.scaled(15),
      active: false,
      accessibilityLabel: this.strings.rotateScreen,
      suppressClick: this.isClickSuppressed,
      onAction: () => this.onRotateScreen(),
      onHaptic: () => this.onHaptic(),
    })

    // 6. Control Center (More)
    CapsuleIconButton({
      mediaIcon: RcMediaIcons.MORE_HORIZ,
      buttonSize: this.scaled(26),
      iconSize: this.scaled(16),
      active: this.menuExpanded && !this.gamepadPageActive && !this.kbmPageActive,
      accessibilityLabel: this.strings.fsMenu,
      suppressClick: this.isClickSuppressed,
      onAction: () => this.onToggleMenu(),
      onHaptic: () => this.onHaptic(),
    })
  }

  @Builder
  private buildDockPreview(): void {
    if (this.dragging && this.previewEdge !== null) {
      if (this.previewEdge === CapsuleEdge.Top || this.previewEdge === CapsuleEdge.Bottom) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width(DOCK_PREVIEW_LENGTH_VP)
            .height(DOCK_PREVIEW_THICKNESS_VP)
            .linearGradient({
              angle: 90,
              colors: DOCK_PREVIEW_GRADIENT,
            })
            .hitTestBehavior(HitTestMode.None)
            .focusable(false)
        }
        .width(DOCK_PREVIEW_LENGTH_VP)
        .height(DOCK_PREVIEW_THICKNESS_VP)
        .borderRadius(RcRadii.pill)
        .clip(true)
        .backgroundColor(DOCK_PREVIEW_BACKING)
        .border({ width: 0.5, color: DOCK_PREVIEW_RIM, radius: RcRadii.pill })
        .hitTestBehavior(HitTestMode.None)
        .focusable(false)
        .position({
          x: clampNumber(
            this.posX + (this.capsuleW - DOCK_PREVIEW_LENGTH_VP) * 0.5,
            this.safeMinX(),
            this.safeMaxX(DOCK_PREVIEW_LENGTH_VP),
          ),
          y: this.previewEdge === CapsuleEdge.Top
            ? DOCK_PREVIEW_INSET_VP
            : Math.max(0, this.containerH - DOCK_PREVIEW_THICKNESS_VP - DOCK_PREVIEW_INSET_VP),
        })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width(DOCK_PREVIEW_THICKNESS_VP)
            .height(DOCK_PREVIEW_LENGTH_VP)
            .linearGradient({
              angle: 180,
              colors: DOCK_PREVIEW_GRADIENT,
            })
            .hitTestBehavior(HitTestMode.None)
            .focusable(false)
        }
        .width(DOCK_PREVIEW_THICKNESS_VP)
        .height(DOCK_PREVIEW_LENGTH_VP)
        .borderRadius(RcRadii.pill)
        .clip(true)
        .backgroundColor(DOCK_PREVIEW_BACKING)
        .border({ width: 0.5, color: DOCK_PREVIEW_RIM, radius: RcRadii.pill })
        .hitTestBehavior(HitTestMode.None)
        .focusable(false)
        .position({
          x: this.previewEdge === CapsuleEdge.Left
            ? DOCK_PREVIEW_INSET_VP
            : Math.max(0, this.containerW - DOCK_PREVIEW_THICKNESS_VP - DOCK_PREVIEW_INSET_VP),
          y: clampNumber(
            this.posY + (this.capsuleH - DOCK_PREVIEW_LENGTH_VP) * 0.5,
            this.safeMinY(),
            this.safeMaxY(DOCK_PREVIEW_LENGTH_VP),
          ),
        })
      }
    }
  }

  @Builder
  private buildEdgeHiddenTab(): void {
    Stack({ alignContent: this.edgeTabAlignment(this.activeEdge) }) {
      // Flush bezel half-pill housing with crisp core hairline and 1.4s delayed dim (0.94 -> 0.72)
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width(
            (this.activeEdge === CapsuleEdge.Left || this.activeEdge === CapsuleEdge.Right)
              ? Math.max(2, 2.5 * this.animScale)
              : this.scaled(44),
          )
          .height(
            (this.activeEdge === CapsuleEdge.Left || this.activeEdge === CapsuleEdge.Right)
              ? this.scaled(44)
              : Math.max(2, 2.5 * this.animScale),
          )
          .borderRadius(RcRadii.pill)
          .backgroundColor(EDGE_GRABBER_CORE)
          .hitTestBehavior(HitTestMode.None)
          .focusable(false)
      }
      .width(
        (this.activeEdge === CapsuleEdge.Left || this.activeEdge === CapsuleEdge.Right)
          ? this.scaled(6)
          : this.scaled(64),
      )
      .height(
        (this.activeEdge === CapsuleEdge.Left || this.activeEdge === CapsuleEdge.Right)
          ? this.scaled(64)
          : this.scaled(6),
      )
      .borderRadius(this.edgeTabBorderRadius(this.activeEdge))
      .clip(true)
      .backgroundColor(EDGE_GRABBER_BG)
      .border({
        width: 0.5,
        color: EDGE_GRABBER_RIM,
        radius: this.edgeTabBorderRadius(this.activeEdge),
      })
      .opacity(this.edgeTabDimmed ? 0.72 : 0.94)
      .animation(MotionParams.fade(420))
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)
    }
    .width(this.computeEdgeTabRect().w)
    .height(this.computeEdgeTabRect().h)
    .position({
      x: this.computeEdgeTabRect().x,
      y: this.computeEdgeTabRect().y,
    })
    .transition(this.edgeTabTransition())
    .accessibilityText(this.strings.isEn ? 'Expand toolbar' : '展开工具栏')
    .hitTestBehavior(HitTestMode.Block)
    .onTouch((event: TouchEvent) => {
      event.stopPropagation();
      if (event.type === TouchType.Down) {
        this.revealFromEdge();
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.buildDockPreview()

      if (this.isCollapsedEdgeTab) {
        this.buildEdgeHiddenTab()
      } else {
        Column() {
          Stack({ alignContent: Alignment.Center }) {
            // Subtle top specular sheen behind buttons (explicit size from button container, no .overlay() hit-test blocker)
            if (this.sheenW > 0 && this.sheenH > 0) {
              Column()
                .width(this.sheenW)
                .height(this.sheenH)
                .borderRadius(RcRadii.pill)
                .clip(true)
                .linearGradient({
                  angle: 180,
                  colors: CAPSULE_TOP_SHEEN_STOPS,
                })
                .opacity(this.isIdleDimmed ? 0.0 : 1.0)
                .animation(MotionParams.fade(280))
                .hitTestBehavior(HitTestMode.None)
                .focusable(false)
            }

            if (this.isVertical) {
              Column({ space: Math.max(2, this.scaled(3)) }) {
                if (this.virtualGamepadOpen && !this.hostMac) {
                  this.buildGamepadQuickButton()
                  this.buildCapsuleSep()
                } else if (this.virtualKbmOpen) {
                  this.buildKbmQuickButton()
                  this.buildCapsuleSep()
                }
                this.buildCapsuleButtons()
              }
              .width(this.scaled(34))
              .padding({
                top: this.scaled(5),
                bottom: this.scaled(5),
              })
              .alignItems(HorizontalAlign.Center)
              .onAreaChange((_oldArea: Area, newArea: Area) => {
                const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
                const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
                if (w > 0 && h > 0 && (Math.abs(w - this.sheenW) > 0.5 || Math.abs(h - this.sheenH) > 0.5)) {
                  this.sheenW = w;
                  this.sheenH = h;
                }
              })
            } else {
              Row({ space: Math.max(2, this.scaled(3)) }) {
                this.buildCapsuleButtons()
                if (this.virtualGamepadOpen && !this.hostMac) {
                  this.buildCapsuleSep()
                  this.buildGamepadQuickButton()
                } else if (this.virtualKbmOpen) {
                  this.buildCapsuleSep()
                  this.buildKbmQuickButton()
                }
              }
              .height(this.scaled(34))
              .padding({
                left: this.scaled(5),
                right: this.scaled(5),
              })
              .alignItems(VerticalAlign.Center)
              .onAreaChange((_oldArea: Area, newArea: Area) => {
                const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
                const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
                if (w > 0 && h > 0 && (Math.abs(w - this.sheenW) > 0.5 || Math.abs(h - this.sheenH) > 0.5)) {
                  this.sheenW = w;
                  this.sheenH = h;
                }
              })
            }

            // 4-stop diagonal specular rim, drag rim, and 1vp inset inner meniscus (non-hit-tested sibling)
            if (this.sheenW > 0 && this.sheenH > 0) {
              CapsuleRimCanvas({
                rimW: this.sheenW,
                rimH: this.sheenH,
                dimmed: this.isIdleDimmed,
                dragging: this.dragging,
              })
                .hitTestBehavior(HitTestMode.None)
            }
          }
          .borderRadius(RcRadii.pill)
          .clip(true)
          .backgroundEffect({
            radius: this.effectiveBlurRadius,
            saturation: this.hasLiveBackdrop ? 2.0 : 1.0,
            brightness: 1.0,
            color: '#00000000',
          })
          .linearGradient({
            angle: 180,
            colors: this.capsuleFillStops,
          })
          .shadow(
            this.isIdleDimmed
              ? {
                radius: 10,
                color: '#29000000',
                offsetX: 0,
                offsetY: 3,
              }
              : {
                radius: this.dragging ? 24 : 16,
                color: '#52000000',
                offsetX: 0,
                offsetY: this.dragging ? 8 : 5,
              },
          )
          .animation(MotionParams.fade(180))
        }
        .opacity(this.isIdleDimmed ? CAPSULE_DIMMED_ALPHA : 1.0)
        .scale({
          x: this.dragging ? 1.05 : 1.0,
          y: this.dragging ? 1.05 : 1.0,
        })
        .animation(MotionParams.fade(160))
        .transition(this.capsuleTransition())
        // Use .position() (NOT .translate()) so ArkUI child button hit-test rects stay aligned at any dragged coordinate.
        // Placed AFTER .animation so drag coordinates follow the finger with zero lag.
        .position({ x: this.posX, y: this.posY })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const w: number = typeof newArea.width === 'number' ? newArea.width : this.capsuleW;
          const h: number = typeof newArea.height === 'number' ? newArea.height : this.capsuleH;
          if (w > 0 && h > 0 && (Math.abs(w - this.capsuleW) > 0.5 || Math.abs(h - this.capsuleH) > 0.5)) {
            const prevW: number = this.capsuleW;
            const prevH: number = this.capsuleH;
            const wasPinnedRight: boolean = this.dockedEdge === CapsuleEdge.Right &&
              Math.abs(this.posX - this.safeMaxX(prevW)) <= 2;
            const wasPinnedBottom: boolean = this.dockedEdge === CapsuleEdge.Bottom &&
              Math.abs(this.posY - this.safeMaxY(prevH)) <= 2;
            this.capsuleW = w;
            this.capsuleH = h;
            if (!this.positionedOnce) {
              this.applyLoadedLayout();
            } else if (!this.dragging && this.containerW > 0 && this.containerH > 0) {
              this.posX = wasPinnedRight
                ? this.safeMaxX(w)
                : clampNumber(this.posX, this.safeMinX(), this.safeMaxX(w));
              this.posY = wasPinnedBottom
                ? this.safeMaxY(h)
                : clampNumber(this.posY, this.safeMinY(), this.safeMaxY(h));
              this.emitBlockedRect();
            }
          }
        })
        .hitTestBehavior(HitTestMode.Default)
        .onTouch((event: TouchEvent) => {
          event.stopPropagation();
          this.handleCapsuleTouch(event);
        })
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
      const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
      if (w > 0 && h > 0 && (Math.abs(w - this.containerW) > 0.5 || Math.abs(h - this.containerH) > 0.5)) {
        const landscape: boolean = w > h;
        const orientationChanged: boolean = this.positionedOnce && landscape !== this.lastLandscape;
        this.containerW = w;
        this.containerH = h;
        if (!this.positionedOnce || orientationChanged) {
          this.applyLoadedLayout();
        } else {
          this.posX = clampNumber(this.posX, this.safeMinX(), this.safeMaxX(this.capsuleW));
          this.posY = clampNumber(this.posY, this.safeMinY(), this.safeMaxY(this.capsuleH));
          this.emitBlockedRect();
        }
      }
    })
  }
}
