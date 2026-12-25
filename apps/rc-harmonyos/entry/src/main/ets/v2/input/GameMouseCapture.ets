import { deviceInfo } from '@kit.BasicServicesKit';
import { inputDevice } from '@kit.InputKit';
import { AppLayer, SessionPhase } from '../model/Models';
import {
  AutoGameMouseAction,
  AutoGameMousePolicy,
  CaptureNotice,
  captureNotice,
  ExternalMouseState,
  GameMouseCursor,
  gameMouseCursor,
  MouseDeltas,
} from './MouseMath';

const API_LEVEL_IS_VIRTUAL: number = 23;
const CAPTURE_DENY_TIMEOUT_MS: number = 1000;

export interface GameMouseCaptureCallbacks {
  getLayer: () => AppLayer;
  getSessionPhase: () => SessionPhase;
  isRemoteRelativeMouse: () => boolean;
  sendMouseDelta: (dx: number, dy: number) => void;
  sendMouseButton: (button: number, down: boolean) => void;
  sendWheel: (delta: number, horizontal: boolean) => void;
  hideHostCursor: () => void;
  onStateChanged?: (armed: boolean, granted: boolean, manual: boolean, absoluteFallback: boolean) => void;
  requestPointerLock?: () => boolean;
  releasePointerLock?: () => void;
  hasPointerLock?: () => boolean;
}

/**
 * Window-scoped relative game-mouse capture state machine.
 *
 * Supports both host-driven auto-capture (external mouse) and manual opt-in when
 * a platform/native pointer-lock hook is wired via [GameMouseCaptureCallbacks.requestPointerLock].
 * When no pointer-lock hook is available, cleanly denies and keeps absolute fallback usable.
 */
export class GameMouseCapture {
  private readonly callbacks: GameMouseCaptureCallbacks;
  private readonly externalMouseState: ExternalMouseState;
  private readonly motion: MouseDeltas;
  private readonly autoPolicy: AutoGameMousePolicy = new AutoGameMousePolicy();

  private hostAttached: boolean = true;
  private _armed: boolean = false;
  private _granted: boolean = false;
  private onDenied: (() => void) | null = null;
  private denyTimerId: number | null = null;

  constructor(callbacks: GameMouseCaptureCallbacks, externalMouseState?: ExternalMouseState) {
    this.callbacks = callbacks;
    this.externalMouseState = externalMouseState !== undefined ? externalMouseState : new ExternalMouseState();
    this.motion = new MouseDeltas((dx: number, dy: number): void => {
      this.callbacks.sendMouseDelta(dx, dy);
    });
  }

  /** True when a platform/native pointer-lock binding is wired. */
  get supported(): boolean {
    return this.callbacks.requestPointerLock !== undefined;
  }

  get armed(): boolean {
    return this._armed;
  }

  get granted(): boolean {
    return this._granted;
  }

  get isManualCapture(): boolean {
    return this._armed && this.autoPolicy.manual;
  }

  get absoluteFallback(): boolean {
    return this.autoPolicy.suppressed;
  }

  attachHost(): void {
    if (this.hostAttached) {
      return;
    }
    this.releaseTransient();
    this.hostAttached = true;
  }

  detachHost(): void {
    if (!this.hostAttached) {
      return;
    }
    this.releaseTransient();
    this.hostAttached = false;
  }

  /**
   * Requests pointer capture. When a pointer-lock hook is provided, arms capture
   * and starts a 1000ms denial timeout; otherwise cleanly invokes `unavailable`.
   */
  requestCapture(manual: boolean = true, unavailable?: () => void): boolean {
    if (
      this.callbacks.getLayer() !== AppLayer.Fullscreen ||
      this.callbacks.getSessionPhase() !== SessionPhase.Connected
    ) {
      if (unavailable !== undefined) {
        unavailable();
      }
      return false;
    }
    if (this._armed) {
      return true;
    }
    if (!this.hostAttached || this.callbacks.requestPointerLock === undefined) {
      if (unavailable !== undefined) {
        unavailable();
      }
      return false;
    }
    const requested: boolean = this.callbacks.requestPointerLock();
    if (!requested) {
      if (unavailable !== undefined) {
        unavailable();
      }
      return false;
    }
    if (manual) {
      this.autoPolicy.onManualStart(this.callbacks.isRemoteRelativeMouse());
    }
    this._armed = true;
    this._granted = false;
    this.onDenied = unavailable !== undefined ? unavailable : null;
    this.clearDenyTimer();
    this.denyTimerId = setTimeout((): void => {
      this.denyTimerId = null;
      if (!this._armed) {
        return;
      }
      if (this.callbacks.hasPointerLock !== undefined && this.callbacks.hasPointerLock()) {
        this.onCaptureChanged(true, this.hostAttached);
        return;
      }
      const notify: (() => void) | null = this.onDenied;
      this.finishCapture(!this._granted, false);
      if (notify !== null) {
        notify();
      }
    }, CAPTURE_DENY_TIMEOUT_MS);
    this.notifyState();
    return true;
  }

  start(unavailable: () => void): void {
    this.requestCapture(true, (): void => {
      this.autoPolicy.onManualRelease(this.callbacks.isRemoteRelativeMouse());
      this.notifyState();
      unavailable();
    });
  }

  syncRemote(
    remoteActive: boolean,
    externalMouseActive: boolean,
    available: boolean,
    cursorVisible: boolean = true,
  ): void {
    const action = this.autoPolicy.sync(
      remoteActive,
      externalMouseActive,
      available,
      this._armed,
      cursorVisible,
    );
    switch (action) {
      case AutoGameMouseAction.START_AUTO:
        this.requestCapture(false, (): void => {
          // Cursor lock unavailable; keep absolute input usable until next host lock.
          this.autoPolicy.onManualRelease(this.callbacks.isRemoteRelativeMouse());
          this.notifyState();
        });
        break;
      case AutoGameMouseAction.STOP_AUTO:
        this.finishCapture(true, false);
        break;
      case AutoGameMouseAction.PAUSE_MANUAL:
        this.finishCapture(true, true);
        break;
      case AutoGameMouseAction.NONE:
        this.notifyState();
        break;
    }
  }

  onCaptureChanged(hasCapture: boolean, validTarget: boolean): void {
    switch (captureNotice(hasCapture, validTarget, this._granted)) {
      case CaptureNotice.GRANT:
        this._granted = true;
        this.onDenied = null;
        this.clearDenyTimer();
        this.notifyState();
        break;
      case CaptureNotice.REJECT:
        this.autoPolicy.onManualRelease(this.callbacks.isRemoteRelativeMouse());
        this.releaseTransient();
        break;
      case CaptureNotice.LOSS:
        this.releaseByUser();
        break;
      case CaptureNotice.IGNORE:
        break;
    }
  }

  onCapturedDelta(dx: number, dy: number): boolean {
    if (!this._armed) {
      return false;
    }
    if (
      this.callbacks.getLayer() !== AppLayer.Fullscreen ||
      this.callbacks.getSessionPhase() !== SessionPhase.Connected
    ) {
      this.releaseTransient();
      return true;
    }
    this.motion.add(dx, dy);
    return true;
  }

  onCapturedScroll(vscroll: number, hscroll: number): boolean {
    if (!this._armed) {
      return false;
    }
    const v = Math.trunc(vscroll * 120);
    const h = Math.trunc(hscroll * 120);
    if (v !== 0) {
      this.callbacks.sendWheel(v, false);
    }
    if (h !== 0) {
      this.callbacks.sendWheel(h, true);
    }
    return true;
  }

  onCapturedButtons(pressed: boolean, buttons: ReadonlySet<number>, nowMs: number = Date.now()): boolean {
    if (!this._armed) {
      return false;
    }
    if (pressed) {
      this.externalMouseState.onPress(buttons, nowMs, this.callbacks.sendMouseButton);
    } else {
      this.externalMouseState.onRelease(buttons.size > 0, buttons, nowMs, this.callbacks.sendMouseButton);
    }
    return true;
  }

  releaseByUser(): void {
    this.autoPolicy.onManualRelease(this.callbacks.isRemoteRelativeMouse());
    this.finishCapture(false, false);
  }

  resetSession(): void {
    this.autoPolicy.reset();
    this.finishCapture(false, false);
  }

  releaseTransient(): void {
    this.finishCapture(false, false);
  }

  resolveCursor(
    relative: boolean,
    shapeVisible: boolean,
    touchTrackpad: boolean = false,
    trackpadMoved: boolean = false,
  ): GameMouseCursor {
    return gameMouseCursor(
      this._armed,
      relative,
      this.absoluteFallback,
      shapeVisible,
      touchTrackpad,
      trackpadMoved,
    );
  }

  private finishCapture(keepButtons: boolean, keepManual: boolean): void {
    if (!keepManual) {
      this.autoPolicy.onSystemRelease();
    }
    const wasArmed = this._armed || this._granted;
    this._armed = false;
    this._granted = false;
    this.onDenied = null;
    this.clearDenyTimer();
    if (wasArmed) {
      if (this.callbacks.releasePointerLock !== undefined) {
        this.callbacks.releasePointerLock();
      }
      this.motion.reset();
      this.callbacks.hideHostCursor();
      if (!keepButtons) {
        this.externalMouseState.releaseAll(this.callbacks.sendMouseButton);
      }
    }
    this.notifyState();
  }

  private clearDenyTimer(): void {
    if (this.denyTimerId !== null) {
      clearTimeout(this.denyTimerId);
      this.denyTimerId = null;
    }
  }

  private notifyState(): void {
    if (this.callbacks.onStateChanged !== undefined) {
      this.callbacks.onStateChanged(this._armed, this._granted, this.isManualCapture, this.absoluteFallback);
    }
  }
}

export async function hasPhysicalExternalMouse(): Promise<boolean> {
  try {
    const ids: number[] = await inputDevice.getDeviceList();
    for (let i = 0; i < ids.length; i++) {
      try {
        const info: inputDevice.InputDeviceData = inputDevice.getDeviceInfoSync(ids[i]);
        const isVirtual: boolean = deviceInfo.sdkApiVersion >= API_LEVEL_IS_VIRTUAL && info.isVirtual === true;
        if (!isVirtual && info.sources.includes('mouse')) {
          return true;
        }
      } catch {
        // Ignore devices that disappeared during enumeration.
      }
    }
  } catch {
    // Input device enumeration unavailable.
  }
  return false;
}
