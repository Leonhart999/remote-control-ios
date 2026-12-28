import { displaySync } from '@kit.ArkGraphics2D';
import { ColorMetrics, LengthMetrics, UIContext } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { ExternalMouseController } from '../input/ExternalMouseController';
import { GameMouseCapture } from '../input/GameMouseCapture';
import {
  kbmHapticFromNativeCue,
  KbmControlHaptic,
  KbmHapticCue,
  KbmOverlaySnapshot,
  kbmOverlaySnapshotFromRust,
  KbmProfile,
  kbmProfileToRust,
  SurfaceView,
} from '../input/VirtualKbmModels';
import { encodeTouchContact, TOUCH_WIRE_MAX_WORDS } from '../input/TouchWire';

import { StreamMeta, TouchMode } from '../model/Models';
import { RC_LOCAL_SURFACE_PHASE, RcAppStore } from '../state/RcAppStore';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import {
  clampPanOffset,
  computePinchPanStep,
  computeVideoRect,
  IntSize,
  mapScreenToStream,
  NativeTapTracker,
  Offset,
} from './CoordinateMapping';

const TOUCH_SLOP_VP: number = 8;
const EDGE_MARGIN_VP: number = 48;
const EDGE_MAX_STEP_VP: number = 14;
const DEFAULT_WHEEL_STEP_VP: number = 15;
const WINDOWS_WHEEL_DELTA: number = 120;
const API_LEVEL_AXIS_EVENT: number = 17;
const API_LEVEL_AXIS_PINCH: number = 21;

export const DEFAULT_GESTURES_FOCUS_ID: string = 'rc_fullscreen_gestures';


function clampNumber(value: number, min: number, max: number): number {
  if (value < min) {
    return min;
  }
  if (value > max) {
    return max;
  }
  return value;
}

function nsToMs(timestampNs: number): number {
  return Math.floor(timestampNs / 1_000_000);
}

function touchPhaseCode(type: TouchType): number {
  if (type === TouchType.Down) return 1;
  if (type === TouchType.Move) return 2;
  if (type === TouchType.Up) return 3;
  return 4;
}

/** Request the focus target after its desktop owner has been checked. */
function requestDesktopFocus(uiContext: UIContext, focusId: string): boolean {
  try {
    uiContext.getFocusController().requestFocus(focusId);
    return true;
  } catch (_err) {
    return false;
  }
}

interface RelativeCursorAction { relative: boolean; }

interface GestureControllerBinding {
  requestDesktopFocus: () => boolean;
  cancelActiveGestures: () => void;
  cancelPendingTap: () => void;
  cancelInertia: () => boolean;
  releaseExternalMouseButtons: () => void;
  handleMouseBackKey: (isDown: boolean, isRepeat: boolean, nowMs: number) => boolean;
  handleMouseForwardKey: (isDown: boolean, isRepeat: boolean, nowMs: number) => boolean;
  toggleKbmCursor: () => void;
  setKbmRemoteRelative: (relative: boolean) => void;
}

/**
 * Imperative handle allowing parent screens to request desktop keyboard focus,
 * cancel active gestures, toggle KBM cursor unlock, or forward mouse side-button keys.
 */
export class FullscreenGesturesController {
  private binding: GestureControllerBinding | null = null;

  attach(binding: GestureControllerBinding): void {
    this.binding = binding;
  }

  detach(binding: GestureControllerBinding): void {
    if (this.binding === binding) {
      this.binding = null;
    }
  }

  requestDesktopFocus(): boolean {
    return this.binding !== null ? this.binding.requestDesktopFocus() : false;
  }

  cancelActiveGestures(): void {
    if (this.binding !== null) {
      this.binding.cancelActiveGestures();
    }
  }

  cancelPendingTap(): void {
    if (this.binding !== null) {
      this.binding.cancelPendingTap();
    }
  }

  cancelInertia(): boolean {
    return this.binding !== null ? this.binding.cancelInertia() : false;
  }

  releaseExternalMouseButtons(): void {
    if (this.binding !== null) {
      this.binding.releaseExternalMouseButtons();
    }
  }

  handleMouseBackKey(isDown: boolean, isRepeat: boolean, nowMs: number = Date.now()): boolean {
    return this.binding !== null ? this.binding.handleMouseBackKey(isDown, isRepeat, nowMs) : false;
  }

  handleMouseForwardKey(isDown: boolean, isRepeat: boolean, nowMs: number = Date.now()): boolean {
    return this.binding !== null ? this.binding.handleMouseForwardKey(isDown, isRepeat, nowMs) : false;
  }

  toggleKbmCursor(): void {
    if (this.binding !== null) {
      this.binding.toggleKbmCursor();
    }
  }

  setKbmRemoteRelative(relative: boolean): void {
    if (this.binding !== null) {
      this.binding.setKbmRemoteRelative(relative);
    }
  }
}

class AxisEventModifier implements AttributeModifier<StackAttribute> {
  private readonly handler: (event: AxisEvent) => void;

  constructor(handler: (event: AxisEvent) => void) {
    this.handler = handler;
  }

  applyNormalAttribute(instance: StackAttribute): void {
    if (deviceInfo.sdkApiVersion >= API_LEVEL_AXIS_EVENT) {
      instance.onAxisEvent(this.handler);
    }
  }
}

export class GestureBlockedRect {
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly height: number;

  constructor(x: number, y: number, width: number, height: number) {
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
  }
}

const EMPTY_VOID: () => void = (): void => {};
const EMPTY_IS_TOUCH_CLAIMED: (id: number) => boolean = (_id: number): boolean => false;

@ComponentV2
export struct FullscreenGestures {
  @Param store: RcAppStore | null = null;
  @Param gesturesEnabled: boolean = true;
  @Param connected: boolean = false;
  @Param desktopOwnsKeys: boolean = false;
  @Param touchMode: TouchMode = TouchMode.Trackpad;
  @Param hostSupportsNativeTouch: boolean = false;
  @Param nativeMultiTouchEnabled: boolean = false;
  @Param allowDirectMultiTouch: boolean = true;
  @Param menuExpanded: boolean = false;
  @Param virtualKbmOpen: boolean = false;
  @Param activeKbmProfile: KbmProfile | null = null;
  @Param imeActive: boolean = false;
  @Param sheetCoveringDesktop: boolean = false;
  @Param hasActiveModifiers: boolean = false;
  @Param externalMouseActive: boolean = false;
  @Param streamMeta: StreamMeta = new StreamMeta();
  @Param zoomScale: number = 1;
  @Param panX: number = 0;
  @Param panY: number = 0;
  @Param imeLiftY: number = 0;
  @Param cursorNormX: number = 0.5;
  @Param cursorNormY: number = 0.5;
  @Param cursorMetaKind: number = 0;
  @Param focusId: string = DEFAULT_GESTURES_FOCUS_ID;
  @Param gameMouse: GameMouseCapture | null = null;
  @Param controller: FullscreenGesturesController | null = null;
  @Param blockedRect: GestureBlockedRect | null = null;
  @Param isTouchClaimed: (id: number) => boolean = EMPTY_IS_TOUCH_CLAIMED;

  @Event onViewportChange: (zoom: number, panX: number, panY: number) => void =
    (_zoom: number, _panX: number, _panY: number): void => {};
  @Event onCursorNormChange: (nx: number, ny: number) => void =
    (_nx: number, _ny: number): void => {};
  @Event onLastTapNormChange: (nx: number, ny: number) => void =
    (_nx: number, _ny: number): void => {};
  @Event onMouseMove: (nx: number, ny: number) => void =
    (_nx: number, _ny: number): void => {};
  @Event onMouseButton: (button: number, down: boolean) => void =
    (_button: number, _down: boolean): void => {};
  @Event onPen: (
    kind: number,
    nx: number,
    ny: number,
    pressure: number,
    tiltX: number,
    tiltY: number,
    flags: number,
  ) => void = (
    _kind: number,
    _nx: number,
    _ny: number,
    _pressure: number,
    _tiltX: number,
    _tiltY: number,
    _flags: number,
  ): void => {};
  @Event onWheel: (delta: number, horizontal: boolean) => void =
    (_delta: number, _horizontal: boolean): void => {};
  @Event onSendTouchFrame: (words: Int32Array) => void = (_words: Int32Array): void => {};
  @Event onNativeTapConfirmed: (anchor: Offset) => void = (_anchor: Offset): void => {};
  @Event onReleaseModifiers: () => void = EMPTY_VOID;
  @Event onMenuExpandedChange: (expanded: boolean) => void = (_expanded: boolean): void => {};
  @Event onExternalMouseActiveChange: (active: boolean) => void = (_active: boolean): void => {};
  @Event onCapsuleDimmed: () => void = EMPTY_VOID;
  @Event onUserAdjustedViewport: () => void = EMPTY_VOID;
  @Event onHaptic: (heavy: boolean, isDirect: boolean) => void =
    (_heavy: boolean, _isDirect: boolean): void => {};
  @Event onKbmHaptic: (level: KbmControlHaptic, cue?: KbmHapticCue) => void =
    (_level: KbmControlHaptic, _cue?: KbmHapticCue): void => {};
  @Event onKbmSnapshotChange: (snapshot: KbmOverlaySnapshot) => void =
    (_snapshot: KbmOverlaySnapshot): void => {};
  @Event onDirectHoldArmedPos: (pos: Offset | null) => void = (_pos: Offset | null): void => {};
  @Event onReleaseAllKeys: () => void = EMPTY_VOID;
  @Event onContainerSizeChange: (size: IntSize) => void = (_size: IntSize): void => {};

  @Local private env: WindowEnvStore = windowEnv;

  private containerW: number = 0;
  private containerH: number = 0;
  private localZoom: number = 1;
  private localPanX: number = 0;
  private localPanY: number = 0;
  private localCursorNormX: number = 0.5;
  private localCursorNormY: number = 0.5;

  private surfaceBound: boolean = false;
  private surfaceClockMs: number = 0;
  private tickTimerId: number = -1;
  private vsyncDriver: displaySync.DisplaySync | null = null;
  private swallowUntilUp: boolean = false;
  private readonly suppressedTouchIds: Set<number> = new Set<number>();
  private readonly suppressedNativeTouchIds: Set<number> = new Set<number>();

  // Pen tracking state
  private activePenId: number | null = null;
  private lastPenNorm: [number, number] | null = null;
  private lastPenTiltX: number = 0;
  private lastPenTiltY: number = 0;
  private activePenFlags: number = 0;

  // Touchpad axis pinch isolation state
  private axisPinchActive: boolean = false;
  private lastAxisPinchScale: number = 1;
  private lastAxisPinchPos: Offset = Offset.Zero;

  private readonly nativeTapTracker: NativeTapTracker = new NativeTapTracker(TOUCH_SLOP_VP);
  private externalMouseCtrl!: ExternalMouseController;
  private axisModifier!: AxisEventModifier;

  private readonly controllerBinding: GestureControllerBinding = {
    requestDesktopFocus: (): boolean => this.requestFocusIfAllowed(),
    cancelActiveGestures: (): void => this.cancelAllActiveInteractions(),
    cancelPendingTap: (): void => this.cancelLocalSurfaceTouch(),
    cancelInertia: (): boolean => this.stopTickLoop(),
    releaseExternalMouseButtons: (): void => this.externalMouseCtrl.releaseAll(),
    handleMouseBackKey: (isDown: boolean, isRepeat: boolean, nowMs: number): boolean =>
      this.externalMouseCtrl.handleMouseBackKey(isDown, isRepeat, nowMs),
    handleMouseForwardKey: (isDown: boolean, isRepeat: boolean, nowMs: number): boolean =>
      this.externalMouseCtrl.handleMouseForwardKey(isDown, isRepeat, nowMs),
    toggleKbmCursor: (): void => this.dispatchCursorAction('toggle'),
    setKbmRemoteRelative: (relative: boolean): void => this.dispatchCursorAction({ relative: relative }),
  };

  private readonly onVsyncFrame: (_frameInfo: displaySync.IntervalInfo) => void = (
    _frameInfo: displaySync.IntervalInfo,
  ): void => {
    this.tickSurface(this.nextClockMs(Date.now()));
  };

  @Computed
  get nativeInteractive(): boolean {
    return (
      this.connected &&
      this.hostSupportsNativeTouch &&
      this.nativeMultiTouchEnabled &&
      this.touchMode === TouchMode.Direct &&
      !this.menuExpanded &&
      !this.virtualKbmOpen &&
      !this.sheetCoveringDesktop
    );
  }

  @Monitor('zoomScale', 'panX', 'panY', 'cursorNormX', 'cursorNormY', 'imeLiftY', 'cursorMetaKind')
  onViewportParamsChanged(): void {
    this.localZoom = this.zoomScale;
    this.localPanX = this.panX;
    this.localPanY = this.panY;
    this.localCursorNormX = this.cursorNormX;
    this.localCursorNormY = this.cursorNormY;
    if (!this.surfaceBound || this.store === null) return;
    const view = this.surfaceView();
    if (view !== null) {
      this.store.dispatchJson(JSON.stringify({ op: 'input_surface_view', token: this.store.getActiveSessionToken(), view }));
    }
  }

  @Monitor(
    'connected',
    'gesturesEnabled',
    'hostSupportsNativeTouch',
    'nativeMultiTouchEnabled',
    'touchMode',
    'menuExpanded',
    'virtualKbmOpen',
    'activeKbmProfile',
    'sheetCoveringDesktop',
    'streamMeta',
  )
  onSurfaceConfigChanged(): void {
    if (!this.gesturesEnabled || !this.nativeInteractive) {
      this.suppressedNativeTouchIds.clear();
      this.nativeTapTracker.cancel();
    }
    if (this.sheetCoveringDesktop) {
      this.externalMouseCtrl.releaseAll();
    }
    this.syncInputSurface();
  }

  @Monitor('desktopOwnsKeys')
  onDesktopOwnerChanged(): void {
    if (!this.desktopOwnsKeys) {
      this.onReleaseAllKeys();
    }
  }

  @Monitor('env.pageVisible')
  onPageVisibilityChanged(): void {
    if (!this.env.pageVisible) {
      this.handlePageHidden();
    }
  }

  aboutToAppear(): void {
    this.localZoom = this.zoomScale;
    this.localPanX = this.panX;
    this.localPanY = this.panY;
    this.localCursorNormX = this.cursorNormX;
    this.localCursorNormY = this.cursorNormY;

    this.externalMouseCtrl = new ExternalMouseController({
      sendMouseButton: (button: number, down: boolean): void => this.onMouseButton(button, down),
    });
    this.axisModifier = new AxisEventModifier((event: AxisEvent): void => {
      this.handleAxisEvent(event);
    });
    if (this.controller !== null) {
      this.controller.attach(this.controllerBinding);
    }
    this.syncInputSurface();
  }

  aboutToDisappear(): void {
    if (this.controller !== null) {
      this.controller.detach(this.controllerBinding);
    }
    this.unbindInputSurface();
    this.finishActivePenWithLastCoords();
    this.externalMouseCtrl.releaseAll();
    this.nativeTapTracker.cancel();
  }

  private nextClockMs(rawMs: number): number {
    const candidate = Math.max(0, Math.trunc(rawMs));
    this.surfaceClockMs = candidate >= this.surfaceClockMs ? candidate : this.surfaceClockMs;
    return this.surfaceClockMs;
  }

  private surfaceView(): SurfaceView | null {
    const video = computeVideoRect(this.containerW, this.containerH, this.streamMeta.width, this.streamMeta.height);
    if (video === null) return null;
    return {
      size: { x: this.containerW, y: this.containerH },
      video: { x: video[0], y: video[1] },
      zoom: clampNumber(this.localZoom, 1, 6),
      pan: { x: this.localPanX, y: this.localPanY },
      ime_lift_y: this.imeLiftY,
      cursor: { x: this.localCursorNormX, y: this.localCursorNormY },
      precision_hover: this.cursorMetaKind === 1 || this.cursorMetaKind === 2,
    };
  }

  private syncInputSurface(): void {
    const view = this.surfaceView();
    if (
      !this.connected ||
      !this.gesturesEnabled ||
      this.nativeInteractive ||
      this.sheetCoveringDesktop ||
      this.store === null ||
      this.store.getActiveSessionToken() <= 0 ||
      view === null
    ) {
      this.unbindInputSurface();
      return;
    }
    const useDirect = this.allowDirectMultiTouch && this.touchMode === TouchMode.Direct;
    this.stopTickLoop();
    this.surfaceClockMs = 0;
    this.surfaceBound = this.store.bindInputSurface({
      view: view,
      mode: useDirect ? 'direct' : 'trackpad',
      density: 1,
      slop: TOUCH_SLOP_VP,
      pinch_slop: TOUCH_SLOP_VP,
      profile: this.virtualKbmOpen && this.activeKbmProfile !== null
        ? kbmProfileToRust(this.activeKbmProfile)
        : null,
      testing: false,
    });
    if (this.surfaceBound && this.virtualKbmOpen) {
      this.pollSnapshot();
    }
  }

  private unbindInputSurface(): void {
    this.stopTickLoop();
    if (this.surfaceBound && this.store !== null && this.store.getActiveSessionToken() > 0) {
      this.store.bindInputSurface(null);
    }
    this.surfaceBound = false;
    this.onDirectHoldArmedPos(null);
  }

  private cancelLocalSurfaceTouch(): void {
    if (!this.surfaceBound || this.store === null || this.store.getActiveSessionToken() <= 0) {
      return;
    }
    const nowMs = this.nextClockMs(Date.now());
    this.store.feedLocalTouch(encodeTouchContact(0, 4 | RC_LOCAL_SURFACE_PHASE, 0, 0), nowMs);
    this.tickSurface(nowMs);
  }

  private dispatchCursorAction(action: string | RelativeCursorAction): void {
    if (!this.surfaceBound || this.store === null || this.store.getActiveSessionToken() <= 0) {
      return;
    }
    const nowMs = this.nextClockMs(Date.now());
    this.store.dispatchJson(JSON.stringify({
      op: 'input_surface_cursor',
      token: this.store.getActiveSessionToken(),
      now_ms: nowMs,
      action: action,
    }));
    this.pollSnapshot();
  }

  private clearTickTimer(): void {
    if (this.tickTimerId >= 0) {
      clearTimeout(this.tickTimerId);
      this.tickTimerId = -1;
    }
  }

  private startVsync(): void {
    if (this.vsyncDriver !== null) {
      return;
    }
    try {
      const ds = displaySync.create();
      ds.setExpectedFrameRateRange({ expected: 120, min: 60, max: 120 });
      ds.on('frame', this.onVsyncFrame);
      ds.start();
      this.vsyncDriver = ds;
    } catch (_err) {
      this.vsyncDriver = null;
    }
  }

  private stopVsync(): boolean {
    if (this.vsyncDriver === null) {
      return false;
    }
    try {
      this.vsyncDriver.off('frame', this.onVsyncFrame);
      this.vsyncDriver.stop();
    } catch (_err) {
      // Ignore stop errors.
    }
    this.vsyncDriver = null;
    return true;
  }

  private stopTickLoop(): boolean {
    this.clearTickTimer();
    return this.stopVsync();
  }

  private tickSurface(nowMs: number): void {
    if (!this.surfaceBound || this.store === null || this.store.getActiveSessionToken() <= 0) {
      this.stopTickLoop();
      return;
    }
    this.clearTickTimer();
    const effects = this.store.tickFrame(nowMs);
    if (effects.status === 0) {
      if (
        Math.abs(effects.viewportScale - this.localZoom) > 1e-4 ||
        Math.abs(effects.viewportPanX - this.localPanX) > 1e-4 ||
        Math.abs(effects.viewportPanY - this.localPanY) > 1e-4
      ) {
        this.localZoom = effects.viewportScale;
        this.localPanX = effects.viewportPanX;
        this.localPanY = effects.viewportPanY;
        this.onViewportChange(this.localZoom, this.localPanX, this.localPanY);
      }
      if (effects.hapticsCue > 0) {
        if (this.virtualKbmOpen) {
          this.onKbmHaptic(kbmHapticFromNativeCue(effects.hapticsCue), KbmHapticCue.KEY_CLICK);
        } else {
          const useDirect = this.allowDirectMultiTouch && this.touchMode === TouchMode.Direct;
          this.onHaptic(effects.hapticsCue >= 2, useDirect);
        }
      }
      if (effects.wantsVsync) {
        this.startVsync();
      } else {
        this.stopVsync();
        if (effects.nextDeadlineMs > 0) {
          const delayMs = Math.max(1, effects.nextDeadlineMs - nowMs);
          this.tickTimerId = setTimeout((): void => {
            this.tickTimerId = -1;
            this.tickSurface(this.nextClockMs(Date.now()));
          }, delayMs);
        }
      }
      this.pollSnapshot();
    } else {
      this.stopTickLoop();
      this.surfaceBound = false;
    }
  }

  private pollSnapshot(): void {
    if (!this.surfaceBound || this.store === null || this.store.getActiveSessionToken() <= 0) {
      return;
    }
    const snapshot = this.store.inputSurfaceSnapshot();
    if (!snapshot) return;
    if (snapshot.cursor.x !== this.localCursorNormX || snapshot.cursor.y !== this.localCursorNormY) {
      this.setLocalCursorNorm(snapshot.cursor.x, snapshot.cursor.y);
    }
    this.onDirectHoldArmedPos(snapshot.hold ? new Offset(snapshot.hold.x, snapshot.hold.y) : null);
    if (this.virtualKbmOpen) {
      this.onKbmSnapshotChange(kbmOverlaySnapshotFromRust(snapshot));
    }
  }

  private requestFocusIfAllowed(): boolean {
    if (!this.desktopOwnsKeys || this.imeActive || this.sheetCoveringDesktop) {
      return false;
    }
    return requestDesktopFocus(this.getUIContext(), this.focusId);
  }

  private liveMapToStream(pos: Offset, clamp: boolean): [number, number] | null {
    return mapScreenToStream(
      pos,
      this.containerW,
      this.containerH,
      this.streamMeta.width,
      this.streamMeta.height,
      this.localZoom,
      this.localPanX,
      this.localPanY + this.imeLiftY,
      clamp,
    );
  }

  private setLocalCursorNorm(nx: number, ny: number): void {
    const cx = clampNumber(nx, 0, 1);
    const cy = clampNumber(ny, 0, 1);
    this.localCursorNormX = cx;
    this.localCursorNormY = cy;
    this.onCursorNormChange(cx, cy);
  }

  private applyLocalPinchPan(
    centroid: Offset,
    prevCentroid: Offset,
    span: number,
    prevSpan: number,
  ): void {
    const step = computePinchPanStep(
      this.localZoom, this.localPanX, this.localPanY, prevCentroid, centroid, prevSpan, span,
      this.containerW, this.containerH, this.streamMeta.width, this.streamMeta.height, 1, this.imeLiftY,
    );
    this.localZoom = step.zoomScale;
    this.localPanX = step.panX;
    this.localPanY = step.panY;
    this.onViewportChange(step.zoomScale, step.panX, step.panY);
  }

  private edgeAutoPan(pos: Offset): void {
    if (this.localZoom <= 1.001) {
      return;
    }
    let dx = 0;
    let dy = 0;
    if (pos.x < EDGE_MARGIN_VP) {
      dx = ((EDGE_MARGIN_VP - pos.x) / EDGE_MARGIN_VP) * EDGE_MAX_STEP_VP;
    } else if (pos.x > this.containerW - EDGE_MARGIN_VP) {
      dx = -((pos.x - (this.containerW - EDGE_MARGIN_VP)) / EDGE_MARGIN_VP) * EDGE_MAX_STEP_VP;
    }
    if (pos.y < EDGE_MARGIN_VP) {
      dy = ((EDGE_MARGIN_VP - pos.y) / EDGE_MARGIN_VP) * EDGE_MAX_STEP_VP;
    } else if (pos.y > this.containerH - EDGE_MARGIN_VP) {
      dy = -((pos.y - (this.containerH - EDGE_MARGIN_VP)) / EDGE_MARGIN_VP) * EDGE_MAX_STEP_VP;
    }
    if (dx === 0 && dy === 0) {
      return;
    }
    const vr = computeVideoRect(
      this.containerW, this.containerH, this.streamMeta.width, this.streamMeta.height,
    );
    if (vr === null) {
      return;
    }
    const maxX = Math.max(0, (vr[0] * this.localZoom - this.containerW) * 0.5);
    const maxY = Math.max(0, (vr[1] * this.localZoom - this.containerH) * 0.5);
    const nx = Math.max(Math.min(-maxX, this.localPanX), Math.min(Math.max(maxX, this.localPanX), this.localPanX + dx));
    const ny = Math.max(Math.min(-maxY, this.localPanY), Math.min(Math.max(maxY, this.localPanY), this.localPanY + dy));
    if (nx === this.localPanX && ny === this.localPanY) {
      return;
    }
    this.localPanX = nx;
    this.localPanY = ny;
    this.onViewportChange(this.localZoom, nx, ny);
  }

  private finishActivePenWithLastCoords(): void {
    if (this.activePenId === null) {
      return;
    }
    const norm = this.lastPenNorm;
    const tiltX = this.lastPenTiltX;
    const tiltY = this.lastPenTiltY;
    const flags = this.activePenFlags;
    this.activePenId = null;
    this.lastPenNorm = null;
    if (norm !== null) {
      this.onPen(3, norm[0], norm[1], 0, tiltX, tiltY, flags);
    }
    this.onReleaseModifiers();
  }

  private cancelAllActiveInteractions(): void {
    this.stopTickLoop();
    this.finishActivePenWithLastCoords();
    this.suppressedTouchIds.clear();
    this.suppressedNativeTouchIds.clear();
    this.nativeTapTracker.cancel();
    this.cancelLocalSurfaceTouch();
    this.swallowUntilUp = false;
    this.axisPinchActive = false;
  }

  private handlePageHidden(): void {
    this.cancelAllActiveInteractions();
    this.externalMouseCtrl.releaseAll();
    this.onReleaseAllKeys();
  }

  // -------------------------------------------------------------------------
  // Stylus / Pen path (SourceTool.Pen)
  // -------------------------------------------------------------------------

  private resolvePenPressure(rawPressure: number | undefined): number {
    if (rawPressure === undefined || !Number.isFinite(rawPressure)) {
      return 0;
    }
    return clampNumber(rawPressure, 0, 1);
  }

  private resolvePenTilt(rawTilt: number | undefined): number {
    if (rawTilt === undefined || !Number.isFinite(rawTilt)) {
      return 0;
    }
    return Math.round(clampNumber(rawTilt, -90, 90));
  }

  private findPenTouch(event: TouchEvent): TouchObject | null {
    const changed = event.changedTouches;
    if (this.activePenId !== null) {
      for (let i = 0; i < changed.length; i++) {
        if (changed[i].id === this.activePenId) {
          return changed[i];
        }
      }
      const all = event.touches;
      for (let i = 0; i < all.length; i++) {
        if (all[i].id === this.activePenId) {
          return all[i];
        }
      }
      return null;
    }
    for (let i = 0; i < changed.length; i++) {
      if (changed[i].type === TouchType.Down) {
        return changed[i];
      }
    }
    return changed.length > 0 ? changed[0] : null;
  }

  private handleStylusTouch(event: TouchEvent): boolean {
    if (!this.allowDirectMultiTouch) {
      return false;
    }
    const isPenEvent = event.sourceTool === SourceTool.Pen;
    if (!isPenEvent && this.activePenId === null) {
      return false;
    }
    const penTouch = this.findPenTouch(event);
    if (!isPenEvent && penTouch === null) {
      return false;
    }
    const pressure = this.resolvePenPressure(event.pressure);
    const tiltX = this.resolvePenTilt(event.tiltX);
    const tiltY = this.resolvePenTilt(event.tiltY);
    const flags = 0;

    if (event.type === TouchType.Down) {
      if (penTouch === null || this.isTouchBlocked(penTouch.id, penTouch.x, penTouch.y)) {
        return true;
      }
      this.onCapsuleDimmed();
      this.onUserAdjustedViewport();
      if (this.menuExpanded) {
        this.onMenuExpandedChange(false);
        return true;
      }
      this.requestFocusIfAllowed();
      const mapped = this.liveMapToStream(new Offset(penTouch.x, penTouch.y), true);
      if (mapped === null) {
        return true;
      }
      this.activePenId = penTouch.id;
      this.lastPenNorm = mapped;
      this.lastPenTiltX = tiltX;
      this.lastPenTiltY = tiltY;
      this.activePenFlags = flags;
      this.onPen(1, mapped[0], mapped[1], pressure, tiltX, tiltY, flags);
      return true;
    }

    if (this.activePenId === null) {
      return isPenEvent;
    }

    if (event.type === TouchType.Move || event.type === TouchType.Up) {
      let historical: Array<HistoricalPoint> = [];
      try {
        historical = event.getHistoricalPoints();
      } catch (_err) {
        historical = [];
      }
      for (let i = 0; i < historical.length; i++) {
        const hp = historical[i];
        if (hp.touchObject.id !== this.activePenId) {
          continue;
        }
        const hMapped = this.liveMapToStream(new Offset(hp.touchObject.x, hp.touchObject.y), true);
        if (hMapped !== null) {
          this.lastPenNorm = hMapped;
          this.onPen(2, hMapped[0], hMapped[1], pressure, tiltX, tiltY, flags);
        }
      }
    }

    if (penTouch !== null) {
      const mapped = this.liveMapToStream(new Offset(penTouch.x, penTouch.y), true);
      if (mapped !== null) {
        this.lastPenNorm = mapped;
      }
    }
    this.lastPenTiltX = tiltX;
    this.lastPenTiltY = tiltY;
    this.activePenFlags = flags;

    if (event.type === TouchType.Move) {
      if (this.lastPenNorm !== null) {
        this.onPen(2, this.lastPenNorm[0], this.lastPenNorm[1], pressure, tiltX, tiltY, flags);
      }
      return true;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.finishActivePenWithLastCoords();
      return true;
    }
    return true;
  }

  // -------------------------------------------------------------------------
  // Native Multi-Touch path (direct pass-through to rc_feed_touch without 0x80)
  // -------------------------------------------------------------------------

  private hasHardwareModifiers(event: TouchEvent): boolean {
    try {
      if (typeof event.getModifierKeyState === 'function') {
        return (
          event.getModifierKeyState(['Ctrl']) ||
          event.getModifierKeyState(['Alt']) ||
          event.getModifierKeyState(['Shift'])
        );
      }
    } catch (_err) {
      return false;
    }
    return false;
  }

  private handleNativeMultiTouch(event: TouchEvent): void {
    const nowMs = nsToMs(event.timestamp);
    if (event.type === TouchType.Cancel) {
      this.suppressedNativeTouchIds.clear();
      this.nativeTapTracker.cancel();
      this.onSendTouchFrame(new Int32Array(0));
      return;
    }
    const changed = event.changedTouches;
    let confirmedTap: Offset | null = null;
    if (event.type === TouchType.Down) {
      let hasAllowedDown = false;
      let primary: TouchObject | null = null;
      for (let i = 0; i < changed.length; i++) {
        const ch = changed[i];
        if (ch.type !== TouchType.Down) continue;
        if (this.isTouchBlocked(ch.id, ch.x, ch.y) || this.liveMapToStream(new Offset(ch.x, ch.y), false) === null) {
          this.suppressedNativeTouchIds.add(ch.id);
        } else {
          hasAllowedDown = true;
          if (primary === null) primary = ch;
        }
      }
      if (!hasAllowedDown) return;
      this.onCapsuleDimmed();
      this.onUserAdjustedViewport();
      if (this.menuExpanded) {
        this.onMenuExpandedChange(false);
        this.nativeTapTracker.cancel();
        this.onSendTouchFrame(new Int32Array(0));
        return;
      }
      this.requestFocusIfAllowed();
      if (primary !== null) {
        const norm = this.liveMapToStream(new Offset(primary.x, primary.y), false);
        this.nativeTapTracker.onDown(
          primary.x,
          primary.y,
          nowMs,
          event.touches.length,
          event.sourceTool === SourceTool.Finger || event.sourceTool === SourceTool.Unknown,
          this.hasHardwareModifiers(event),
          norm,
          null,
        );
      }
    } else if (event.type === TouchType.Move) {
      if (event.touches.length === 1 && !this.suppressedNativeTouchIds.has(event.touches[0].id)) {
        this.nativeTapTracker.onMove(event.touches[0].x, event.touches[0].y, 1);
      } else {
        this.nativeTapTracker.cancel();
      }
    } else if (event.type === TouchType.Up) {
      let primary: TouchObject | null = null;
      for (let i = 0; i < changed.length; i++) {
        const ch = changed[i];
        if (ch.type !== TouchType.Up) continue;
        if (!this.suppressedNativeTouchIds.has(ch.id) && primary === null) {
          primary = ch;
        }
      }
      if (primary !== null) {
        const norm = this.liveMapToStream(new Offset(primary.x, primary.y), true);
        const tap = this.nativeTapTracker.onUp(primary.x, primary.y, nowMs, event.touches.length, norm);
        confirmedTap = tap?.norm ?? null;
      }
    }

    const words: number[] = [];
    const seenIds: Set<number> = new Set<number>();
    const appendNative = (touch: TouchObject, phase: number): void => {
      if (words.length >= TOUCH_WIRE_MAX_WORDS || seenIds.has(touch.id) || this.suppressedNativeTouchIds.has(touch.id)) {
        return;
      }
      const mapped = this.liveMapToStream(new Offset(touch.x, touch.y), phase !== 1);
      if (mapped === null) {
        return;
      }
      seenIds.add(touch.id);
      words.push(...encodeTouchContact(
        touch.id,
        phase,
        clampNumber(mapped[0], 0, 1) * 65535,
        clampNumber(mapped[1], 0, 1) * 65535,
      ));
    };
    for (let i = 0; i < changed.length; i++) {
      appendNative(changed[i], touchPhaseCode(changed[i].type));
      if (changed[i].type === TouchType.Up) {
        this.suppressedNativeTouchIds.delete(changed[i].id);
      }
    }
    for (let i = 0; i < event.touches.length; i++) {
      const t = event.touches[i];
      if (t.type !== TouchType.Up && t.type !== TouchType.Cancel) {
        appendNative(t, 2);
      }
    }
    if (words.length > 0) {
      this.onSendTouchFrame(new Int32Array(words));
      if (confirmedTap !== null) {
        this.onLastTapNormChange(confirmedTap.x, confirmedTap.y);
        this.onNativeTapConfirmed(confirmedTap);
      }
    }
  }

  // -------------------------------------------------------------------------
  // Main Finger Touch path (Rust `input_surface` via RC_LOCAL_SURFACE_PHASE)
  // -------------------------------------------------------------------------

  private isPointInBlockedRect(x: number, y: number): boolean {
    const r = this.blockedRect;
    if (r === null || r.width <= 0 || r.height <= 0) {
      return false;
    }
    const pad: number = 4;
    return x >= r.x - pad && x <= r.x + r.width + pad && y >= r.y - pad && y <= r.y + r.height + pad;
  }

  private isTouchBlocked(id: number, x: number, y: number): boolean {
    return this.isTouchClaimed(id) || this.isPointInBlockedRect(x, y);
  }

  private handleTouchEvent(event: TouchEvent): void {
    if (!this.gesturesEnabled || event.source === SourceType.Mouse) {
      return;
    }
    if (this.handleStylusTouch(event)) {
      return;
    }
    if (this.externalMouseActive) {
      this.onExternalMouseActiveChange(false);
    }
    if (this.nativeInteractive) {
      this.handleNativeMultiTouch(event);
      return;
    }
    if (event.type === TouchType.Cancel) {
      this.suppressedTouchIds.clear();
      this.swallowUntilUp = false;
      this.cancelLocalSurfaceTouch();
      return;
    }

    const changed = event.changedTouches;
    if (event.type === TouchType.Down) {
      for (let i = 0; i < changed.length; i++) {
        const ch = changed[i];
        if (ch.type === TouchType.Down && this.isTouchBlocked(ch.id, ch.x, ch.y)) {
          this.suppressedTouchIds.add(ch.id);
        }
      }
    }

    if (this.swallowUntilUp) {
      let liveCount = 0;
      for (let i = 0; i < event.touches.length; i++) {
        const t = event.touches[i];
        if ((t.type === TouchType.Down || t.type === TouchType.Move) && !this.suppressedTouchIds.has(t.id)) {
          liveCount++;
        }
      }
      if (event.type === TouchType.Up) {
        for (let i = 0; i < changed.length; i++) {
          if (changed[i].type === TouchType.Up) {
            this.suppressedTouchIds.delete(changed[i].id);
          }
        }
      }
      if (liveCount === 0) {
        this.swallowUntilUp = false;
      }
      return;
    }

    if (event.type === TouchType.Down) {
      this.onCapsuleDimmed();
      this.onUserAdjustedViewport();
      if (this.menuExpanded) {
        this.onMenuExpandedChange(false);
        this.swallowUntilUp = true;
        return;
      }
      this.requestFocusIfAllowed();
    }

    if (!this.surfaceBound) {
      this.syncInputSurface();
    }
    if (!this.surfaceBound || this.store === null || this.store.getActiveSessionToken() <= 0 || this.containerW <= 0 || this.containerH <= 0) {
      return;
    }

    const words: number[] = [];
    const seenIds: Set<number> = new Set<number>();
    const appendLocal = (touch: TouchObject, phase: number): void => {
      if (words.length >= TOUCH_WIRE_MAX_WORDS || seenIds.has(touch.id) || this.suppressedTouchIds.has(touch.id)) {
        return;
      }
      seenIds.add(touch.id);
      const nx = Math.round(clampNumber(touch.x / this.containerW, 0, 1) * 65535);
      const ny = Math.round(clampNumber(touch.y / this.containerH, 0, 1) * 65535);
      words.push(...encodeTouchContact(touch.id, phase | RC_LOCAL_SURFACE_PHASE, nx, ny));
    };
    for (let i = 0; i < changed.length; i++) {
      const ch = changed[i];
      appendLocal(ch, touchPhaseCode(ch.type));
      if (ch.type === TouchType.Up) {
        this.suppressedTouchIds.delete(ch.id);
      }
    }
    for (let i = 0; i < event.touches.length; i++) {
      const t = event.touches[i];
      if (t.type !== TouchType.Up && t.type !== TouchType.Cancel) {
        appendLocal(t, 2);
      }
    }
    if (words.length > 0) {
      const nowMs = this.nextClockMs(Date.now());
      this.store.feedLocalTouch(words, nowMs);
      this.tickSurface(nowMs);
    }
  }

  // -------------------------------------------------------------------------
  // External Mouse & Hardware Axis Wheel (API 17+)
  // -------------------------------------------------------------------------

  private moveExternalMouseTo(x: number, y: number, updateLastTap: boolean): void {
    const mapped = this.liveMapToStream(new Offset(x, y), true);
    if (mapped !== null) {
      this.setLocalCursorNorm(mapped[0], mapped[1]);
      if (updateLastTap) {
        this.onLastTapNormChange(mapped[0], mapped[1]);
      }
      this.onMouseMove(mapped[0], mapped[1]);
    }
  }

  private handleMouseEvent(event: MouseEvent): void {
    if (!this.gesturesEnabled || (this.gameMouse !== null && this.gameMouse.granted)) {
      return;
    }
    const nowMs = nsToMs(event.timestamp);
    if (event.action === MouseAction.Press) {
      if (this.isPointInBlockedRect(event.x, event.y)) {
        return;
      }
      this.stopTickLoop();
      this.onExternalMouseActiveChange(true);
      this.onCapsuleDimmed();
      this.onUserAdjustedViewport();
      if (this.menuExpanded) {
        this.onMenuExpandedChange(false);
        return;
      }
      this.requestFocusIfAllowed();
      this.moveExternalMouseTo(event.x, event.y, true);
      this.externalMouseCtrl.onMouseEvent(event, nowMs);
      return;
    }

    if (event.action === MouseAction.Move) {
      this.onExternalMouseActiveChange(true);
      this.moveExternalMouseTo(event.x, event.y, false);
      this.externalMouseCtrl.onMouseEvent(event, nowMs);
      if (this.externalMouseCtrl.currentHeldButtons().size > 0) {
        this.edgeAutoPan(new Offset(event.x, event.y));
      }
      return;
    }

    if (event.action === MouseAction.Release) {
      this.moveExternalMouseTo(event.x, event.y, false);
      this.externalMouseCtrl.onMouseEvent(event, nowMs);
      if (this.externalMouseCtrl.currentHeldButtons().size === 0) {
        this.onReleaseModifiers();
      }
    }
  }

  private handleAxisEvent(event: AxisEvent): void {
    if (!this.gesturesEnabled) {
      return;
    }
    const pinchScale = this.readAxisPinchScale(event);
    if (pinchScale > 0 || (this.axisPinchActive && (event.action === AxisAction.END || event.action === AxisAction.CANCEL))) {
      this.handleTouchpadPinchAxis(event, pinchScale);
      return;
    }

    const vAxis = event.getVerticalAxisValue();
    const hAxis = event.getHorizontalAxisValue();
    if (vAxis === 0 && hAxis === 0) {
      return;
    }
    this.stopTickLoop();
    this.onExternalMouseActiveChange(true);

    const stepVp = event.scrollStep !== undefined && event.scrollStep > 0 ? event.scrollStep : DEFAULT_WHEEL_STEP_VP;
    if (this.gameMouse !== null && this.gameMouse.granted) {
      this.gameMouse.onCapturedScroll(-vAxis / stepVp, hAxis / stepVp);
      return;
    }

    this.moveExternalMouseTo(event.x, event.y, false);
    if (vAxis !== 0) {
      let vDelta = Math.trunc((-vAxis / stepVp) * WINDOWS_WHEEL_DELTA);
      if (vDelta === 0) {
        vDelta = vAxis < 0 ? WINDOWS_WHEEL_DELTA : -WINDOWS_WHEEL_DELTA;
      }
      this.onWheel(vDelta, false);
    }
    if (hAxis !== 0) {
      let hDelta = Math.trunc((hAxis / stepVp) * WINDOWS_WHEEL_DELTA);
      if (hDelta === 0) {
        hDelta = hAxis > 0 ? WINDOWS_WHEEL_DELTA : -WINDOWS_WHEEL_DELTA;
      }
      this.onWheel(hDelta, true);
    }
  }

  private readAxisPinchScale(event: AxisEvent): number {
    if (deviceInfo.sdkApiVersion >= API_LEVEL_AXIS_PINCH) {
      try {
        const s = event.getPinchAxisScaleValue();
        if (Number.isFinite(s) && s > 0) {
          return s;
        }
      } catch (_err) {
        // Fall through to axisPinch property.
      }
    }
    if (event.axisPinch !== undefined && Number.isFinite(event.axisPinch) && event.axisPinch > 0) {
      return event.axisPinch;
    }
    return 0;
  }

  private handleTouchpadPinchAxis(event: AxisEvent, pinchScale: number): void {
    const pos = new Offset(event.x, event.y);
    if (event.action === AxisAction.BEGIN || !this.axisPinchActive) {
      this.stopTickLoop();
      this.axisPinchActive = true;
      this.lastAxisPinchScale = pinchScale > 0 ? pinchScale : 1;
      this.lastAxisPinchPos = pos;
      return;
    }
    if (event.action === AxisAction.UPDATE && pinchScale > 0 && this.lastAxisPinchScale > 0) {
      const prevSpan = 100 * this.lastAxisPinchScale;
      const nextSpan = 100 * pinchScale;
      this.applyLocalPinchPan(pos, this.lastAxisPinchPos, nextSpan, prevSpan);
      this.lastAxisPinchScale = pinchScale;
      this.lastAxisPinchPos = pos;
      return;
    }
    if (event.action === AxisAction.END || event.action === AxisAction.CANCEL) {
      this.axisPinchActive = false;
      this.lastAxisPinchScale = 1;
      if (this.localZoom < 1) {
        this.localZoom = 1;
        this.localPanX = 0;
        this.localPanY = 0;
        this.onViewportChange(1, 0, 0);
      }
    }
  }

  build(): void {
    Stack() {
      Text('')
        .width(1)
        .height(1)
        .focusable(true)
        .defaultFocus(true)
        .focusBox({ strokeWidth: LengthMetrics.px(0), strokeColor: ColorMetrics.rgba(0, 0, 0, 0) })
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')
    }
      .id(this.focusId)
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .focusable(true)
      .focusOnTouch(this.desktopOwnsKeys && this.gesturesEnabled)
      .hitTestBehavior(HitTestMode.Default)
      .onAreaChange((_oldArea: Area, newArea: Area): void => {
        const w = typeof newArea.width === 'number' ? newArea.width : 0;
        const h = typeof newArea.height === 'number' ? newArea.height : 0;
        if (Math.abs(w - this.containerW) > 0.5 || Math.abs(h - this.containerH) > 0.5) {
          this.containerW = w;
          this.containerH = h;
          this.onContainerSizeChange(new IntSize(w, h));
          this.syncInputSurface();
        }
      })
      .onTouch((event: TouchEvent): void => {
        this.handleTouchEvent(event);
      })
      .onMouse((event: MouseEvent): void => {
        this.handleMouseEvent(event);
      })
      .onHover((isHover: boolean): void => {
        if (!isHover && this.externalMouseActive) {
          this.onExternalMouseActiveChange(false);
        }
      })
      .attributeModifier(this.axisModifier)
      .onBlur((): void => {
        this.onReleaseAllKeys();
      })
  }
}
