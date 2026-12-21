import { deviceInfo } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { inputDevice } from '@kit.InputKit';
import * as core from 'libentry.so';
import { GamepadAxes, NativeContacts, PenInput, PhysicalGamepads, RelativeMouse, WindowCursorLock } from '../HardwareInput';
import { InputWindow, RelativeCursor } from '../InputWindow';
import {
  computePanClamp,
  CursorShapeMeta,
  defaultFeedbackPrefs,
  FeedbackPrefs,
  scanCode,
  screenToRemoteNorm,
  TouchMode,
} from '../Remote';
import { triggerHaptic } from '../Services';
import { RcStrings, stringsFor } from '../Strings';

const TOUCH_PHASE_DOWN = 1;
const TOUCH_PHASE_MOVE = 2;
const TOUCH_PHASE_UP = 3;

export class VideoSurface extends XComponentController {
  onSurfaceCreated(id: string): void { core.surface(id); }
  onSurfaceDestroyed(id: string): void { core.detachSurface(id); }
}

@Component
export struct Desktop {
  @Prop @Watch('onAspectChange') aspect: number = 16 / 9;
  @Prop cursorX: number = -1;
  @Prop cursorY: number = -1;
  @Prop cursorHidden: boolean = false;
  @Prop cursorUseId: number = 0;
  @Prop cursorRevision: number = 0;
  cursorBitmaps: Map<number, image.PixelMap> = new Map<number, image.PixelMap>();
  cursorMetas: Map<number, CursorShapeMeta> = new Map<number, CursorShapeMeta>();
  @Prop @Watch('onInteractiveChange') interactive: boolean = false;
  @Prop @Watch('onTouchModeChange') touchMode: TouchMode = 'trackpad';
  @Prop @Watch('onTouchModeChange') nativeMultiTouch: boolean = false;
  @Prop @Watch('onMouseModeChange') relativeMouse: boolean = false;
  @Prop feedbackPrefs: FeedbackPrefs = defaultFeedbackPrefs();
  @Prop isEn: boolean = false;
  onToggleIme: () => void = () => {};
  onTapUp: () => void = () => { core.button(0, false); };
  @Prop @Watch('onImeVisibilityChange') imeOpen: boolean = false;
  onInputReleased: () => void = () => {};
  onCancelImeTap: () => void = () => {};

  @State private availableWidth: number = 1;
  @State private availableHeight: number = 1;
  @State private zoom: number = 1;
  @State private panX: number = 0;
  @State private panY: number = 0;
  @State private rippleX: number = -100;
  @State private rippleY: number = -100;
  @State private rippleVisible: boolean = false;
  @State private holdRingX: number = -100;
  @State private holdRingY: number = -100;
  @State private holdRingVisible: boolean = false;

  controller: VideoSurface = new VideoSurface();
  private inputWindow: InputWindow = new InputWindow();
  private relative: RelativeMouse = new RelativeMouse();
  private localCursor: RelativeCursor = new RelativeCursor();
  private cursorLock: WindowCursorLock = new WindowCursorLock(core.setCursorLocked);
  private escapeDown: boolean = false;
  private rawMouse: number = -1;
  @State private lockAvailable: boolean = false;
  @State private lockArmed: boolean = false;
  @State private locked: boolean = false;
  @State private lockFailed: boolean = false;
  private mouseDevice: number = -1;
  private keyboardDevice: number = -1;
  private pressedButtons: number = 0;
  private gamepads: PhysicalGamepads = new PhysicalGamepads(core.sendGamepadState);
  private pen: PenInput = new PenInput(core.sendPen);
  private penDevice: number = -1;
  private penEpoch: number = 0;
  private stopPenGestures?: () => void;
  private screenFocused: boolean = false;
  private watchingDevices: boolean = false;
  @State private penSeen: boolean = false;
  @State private eraser: boolean = false;
  @State private penHoverX: number = -1;
  @State private penHoverY: number = -1;

  // Touch state machine
  private activeTouchId: number = -1;
  private downX: number = 0;
  private downY: number = 0;
  private lastX: number = 0;
  private lastY: number = 0;
  private downTimeMs: number = 0;
  private movedFar: boolean = false;
  private maxFingers: number = 0;
  private dragButtonDown: boolean = false;
  private rightClickFired: boolean = false;
  private lastTapTimeMs: number = 0;
  private virtualX: number = 32768;
  private virtualY: number = 32768;

  // Two-finger pinch/scroll state
  private twoFingerStartDist: number = 0;
  private twoFingerStartZoom: number = 1;
  private twoFingerLastMidX: number = 0;
  private twoFingerLastMidY: number = 0;
  private twoFingerPinching: boolean = false;
  private scrollAccumY: number = 0;
  private scrollAccumX: number = 0;

  // Scroll wheel & pan wheel
  private wheelLastY: number = 0;
  private panPadLastX: number = 0;
  private panPadLastY: number = 0;

  private contacts: NativeContacts = new NativeContacts();
  private lastSentMoveX: number = -1;
  private lastSentMoveY: number = -1;

  // Timers
  private holdTimer: number = -1;
  private rippleTimer: number = -1;

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private safeAspect(): number {
    return (Number.isFinite(this.aspect) && this.aspect > 0) ? this.aspect : (16 / 9);
  }

  private videoWidth(): number {
    return Math.min(this.availableWidth, this.availableHeight * this.safeAspect());
  }

  private videoHeight(): number {
    return this.videoWidth() / this.safeAspect();
  }

  private clearTimers(): void {
    clearTimeout(this.holdTimer);
    this.holdTimer = -1;
    this.holdRingVisible = false;
  }

  private showRipple(x: number, y: number): void {
    this.rippleX = x;
    this.rippleY = y;
    this.rippleVisible = true;
    clearTimeout(this.rippleTimer);
    this.rippleTimer = setTimeout(() => { this.rippleVisible = false; }, 220);
  }

  private resetZoom(): void {
    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
  }

  private applyPan(dx: number, dy: number): void {
    const clamped = computePanClamp(this.zoom, this.videoWidth(), this.videoHeight(), this.panX + dx, this.panY + dy);
    this.panX = clamped[0];
    this.panY = clamped[1];
  }

  private syncVirtualCursor(): void {
    this.lastSentMoveX = -1;
    this.lastSentMoveY = -1;
    if (this.cursorX >= 0 && this.cursorY >= 0) {
      this.virtualX = this.cursorX;
      this.virtualY = this.cursorY;
    }
  }

  private sendMoveIfChanged(x: number, y: number): void {
    if (x === this.lastSentMoveX && y === this.lastSentMoveY) return;
    this.lastSentMoveX = x;
    this.lastSentMoveY = y;
    core.move(x, y);
  }

  private moveScreen(x: number, y: number): void {
    const norm = screenToRemoteNorm(x, y, this.videoWidth(), this.videoHeight(), this.zoom, this.panX, this.panY);
    this.virtualX = norm[0];
    this.virtualY = norm[1];
    this.sendMoveIfChanged(norm[0], norm[1]);
  }

  private acceptsInput(): boolean {
    return this.interactive && this.inputWindow.active;
  }

  private unlockCursor(): void {
    this.lockArmed = false;
    this.locked = !this.cursorLock.release(!this.inputWindow.active);
    this.localCursor.restore();
    this.relative.reset();
  }

  private toggleCursorLock(): void {
    if (this.locked || this.lockArmed) {
      this.resetMouse();
    } else if (this.acceptsInput() && this.relativeMouse && !this.imeOpen) {
      try { this.getUIContext().getFocusController().requestFocus('remote-screen'); } catch { return; }
      this.lockFailed = false;
      this.lockArmed = true;
    }
  }

  private lockLabel(): string {
    if (this.locked) return this.isEn ? 'Unlock · Esc' : '解除锁定 · Esc';
    if (this.lockArmed) return this.isEn ? 'Click video to lock · Esc cancels' : '点击画面锁定 · Esc 取消';
    if (this.lockFailed) return this.isEn ? 'Not locked · Retry' : '未锁定 · 重试';
    return this.isEn ? 'Lock mouse' : '锁定鼠标';
  }

  private resetMouse(): void {
    this.unlockCursor();
    this.mouseDevice = -1;
    for (let i = 0; i < 5; i++) {
      if ((this.pressedButtons & (1 << i)) !== 0) core.button(i, false);
    }
    this.pressedButtons = 0;
  }

  private onAspectChange(): void {
    if (this.zoom > 1.01) {
      const clamped = computePanClamp(this.zoom, this.videoWidth(), this.videoHeight(), this.panX, this.panY);
      if (this.panX !== clamped[0]) this.panX = clamped[0];
      if (this.panY !== clamped[1]) this.panY = clamped[1];
    }
  }

  private onMouseModeChange(): void {
    this.resetMouse();
    this.lockFailed = false;
    this.syncVirtualCursor();
    if (this.activeTouchId >= 0) this.release();
  }

  private onImeVisibilityChange(): void {
    if (this.imeOpen) {
      this.resetMouse();
    } else if (this.acceptsInput()) {
      try { this.getUIContext().getFocusController().requestFocus('remote-screen'); } catch { /* Leaving fullscreen. */ }
    }
  }

  private onTouchModeChange(): void {
    if (this.interactive) this.release();
  }

  private onInteractiveChange(): void {
    if (!this.interactive) this.release();
    this.syncPenGestures();
  }

  private release(): void {
    this.clearTimers();
    this.escapeDown = false;
    this.resetMouse();
    this.gamepads.release();
    this.contacts.reset();
    this.pen.cancel();
    this.penDevice = -1;
    this.penHoverX = -1;
    this.lastTapTimeMs = 0;
    this.activeTouchId = -1;
    this.dragButtonDown = false;
    this.rightClickFired = false;
    this.maxFingers = 0;
    this.twoFingerPinching = false;
    this.lastSentMoveX = -1;
    this.lastSentMoveY = -1;
    core.release();
    this.onInputReleased();
  }

  private syncPenGestures(): void {
    const epoch = ++this.penEpoch;
    this.stopPenGestures?.();
    this.stopPenGestures = undefined;
    if (!this.acceptsInput() || !this.screenFocused || deviceInfo.sdkApiVersion < 19 ||
      !canIUse('SystemCapability.Stylus.StylusService')) return;
    import('../PenGestures').then((gestures) => {
      if (this.penEpoch !== epoch) return;
      this.stopPenGestures = gestures.watchPenGestures(() => {
        if (this.penEpoch === epoch && this.acceptsInput() && this.screenFocused) this.toggleEraser();
      });
    }).catch(() => { /* The manual tool switch does not depend on Pen Kit. */ });
  }

  private toggleEraser(): void {
    if (!this.acceptsInput()) return;
    this.penSeen = true;
    this.eraser = !this.eraser;
    triggerHaptic(this.feedbackPrefs.uiHaptic, false);
  }

  private hoverPen(event: HoverEvent): void {
    if (event.sourceTool !== SourceTool.Pen || !this.acceptsInput() || this.pen.writing) return;
    let x: number | undefined = undefined;
    let y: number | undefined = undefined;
    if (deviceInfo.sdkApiVersion >= 15) {
      x = event.x;
      y = event.y;
    }
    if (x === undefined || y === undefined || !Number.isFinite(x) || !Number.isFinite(y) ||
      x < 0 || y < 0 || x >= this.videoWidth() || y >= this.videoHeight()) {
      this.penHoverX = -1;
      return;
    }
    this.penDevice = event.deviceId ?? -1;
    this.penSeen = true;
    this.penHoverX = x;
    this.penHoverY = y;
    const norm = screenToRemoteNorm(x, y, this.videoWidth(), this.videoHeight(), this.zoom, this.panX, this.panY);
    this.pen.sample(0, -1, norm[0], norm[1], 0, event.tiltX, event.tiltY, this.eraser);
  }

  private handleStylus(event: TouchEvent): boolean {
    if (event.sourceTool !== SourceTool.Pen) return false;
    this.penHoverX = -1;
    if (event.type === TouchType.Cancel || event.changedTouches.length === 0) {
      if (event.type === TouchType.Cancel || event.type === TouchType.Up) this.pen.cancel();
      return true;
    }
    const p = event.changedTouches[0];
    if (event.type === TouchType.Down) {
      // End an outstanding finger gesture before the pen takes over the canvas.
      if (this.maxFingers > 0 || this.contacts.active) this.release();
      this.penDevice = event.deviceId ?? -1;
      this.penSeen = true;
    }
    const norm = screenToRemoteNorm(p.x, p.y, this.videoWidth(), this.videoHeight(), this.zoom, this.panX, this.panY);
    const phase = event.type === TouchType.Down ? TOUCH_PHASE_DOWN :
      (event.type === TouchType.Up ? TOUCH_PHASE_UP : TOUCH_PHASE_MOVE);
    this.pen.sample(phase, p.id, norm[0], norm[1], event.pressure, event.tiltX, event.tiltY, this.eraser);
    return true;
  }

  private handleNativeMultiTouch(event: TouchEvent): void {
    const changed = event.changedTouches;
    const cancel = event.type === TouchType.Cancel || (event.type === TouchType.Up && !changed.length);
    if (!cancel) {
      const phase = event.type === TouchType.Down ? TOUCH_PHASE_DOWN :
        (event.type === TouchType.Up ? TOUCH_PHASE_UP : TOUCH_PHASE_MOVE);
      for (const p of event.touches) {
        const n = screenToRemoteNorm(p.x, p.y, this.videoWidth(), this.videoHeight(), this.zoom, this.panX, this.panY);
        this.contacts.point(p.id, TOUCH_PHASE_MOVE, n[0], n[1]);
      }
      for (const p of changed) {
        const n = screenToRemoteNorm(p.x, p.y, this.videoWidth(), this.videoHeight(), this.zoom, this.panX, this.panY);
        this.contacts.point(p.id, phase, n[0], n[1]);
      }
    }
    const words = this.contacts.finish(cancel);
    if (!words) return;
    if (event.type === TouchType.Down) triggerHaptic(this.feedbackPrefs.nativeTouchHaptic, false);
    core.sendTouchFrame(words);
  }

  private startHoldTimer(x: number, y: number): void {
    this.clearTimers();
    const isDirect = this.touchMode === 'direct';
    const showRing = isDirect ? this.feedbackPrefs.directHoldRing : this.feedbackPrefs.trackpadHoldRing;
    const hapticLevel = isDirect ? this.feedbackPrefs.directHaptic : this.feedbackPrefs.trackpadHaptic;
    this.holdTimer = setTimeout(() => {
      if (!this.acceptsInput() || this.movedFar || this.maxFingers !== 1 || this.dragButtonDown) return;
      this.rightClickFired = true;
      if (showRing) {
        this.holdRingX = x;
        this.holdRingY = y;
        this.holdRingVisible = true;
      }
      triggerHaptic(hapticLevel, true);
      if (isDirect) {
        this.moveScreen(x, y);
      }
      core.button(1, true);
      core.button(1, false);
    }, 420);
  }

  private touch(event: TouchEvent): void {
    if (event.type === TouchType.Down) this.onCancelImeTap();
    if (!this.acceptsInput() || this.handleStylus(event) || event.source === SourceType.Mouse) return;
    if (this.pen.writing) {
      if (event.type === TouchType.Cancel && !event.changedTouches.length) this.pen.cancel();
      return;
    }
    if (event.type !== TouchType.Down && !this.contacts.active && this.maxFingers === 0) return;
    if (this.nativeMultiTouch) {
      this.handleNativeMultiTouch(event);
      return;
    }

    const fingerCount = event.touches.length;
    if (event.type === TouchType.Cancel) {
      this.release();
      return;
    }

    if (event.type === TouchType.Down) {
      if (fingerCount > this.maxFingers) this.maxFingers = fingerCount;
      if (fingerCount === 1 && event.changedTouches.length > 0) {
        const pt = event.changedTouches[0];
        const now = Date.now();
        this.activeTouchId = pt.id;
        this.downX = pt.x;
        this.downY = pt.y;
        this.lastX = pt.x;
        this.lastY = pt.y;
        this.downTimeMs = now;
        this.movedFar = false;
        this.rightClickFired = false;
        this.twoFingerPinching = false;
        this.syncVirtualCursor();

        if (!this.relativeMouse && this.touchMode === 'trackpad' && (now - this.lastTapTimeMs) < 280) {
          this.dragButtonDown = true;
          core.button(0, true);
          triggerHaptic(this.feedbackPrefs.trackpadHaptic, false);
        } else if (!this.relativeMouse) {
          if (this.touchMode === 'direct') {
            this.moveScreen(pt.x, pt.y);
          }
          this.startHoldTimer(pt.x, pt.y);
        }
      } else if (fingerCount === 2) {
        this.clearTimers();
        if (this.dragButtonDown) {
          core.button(0, false);
          this.dragButtonDown = false;
        }
        const a = event.touches[0];
        const b = event.touches[1];
        this.twoFingerStartDist = Math.max(1, Math.hypot(b.x - a.x, b.y - a.y));
        this.twoFingerStartZoom = this.zoom;
        this.twoFingerLastMidX = (a.x + b.x) / 2;
        this.twoFingerLastMidY = (a.y + b.y) / 2;
        this.twoFingerPinching = false;
        this.scrollAccumX = 0;
        this.scrollAccumY = 0;
      } else if (fingerCount >= 3) {
        this.clearTimers();
        if (this.dragButtonDown) {
          core.button(0, false);
          this.dragButtonDown = false;
        }
      }
      return;
    }

    if (event.type === TouchType.Move) {
      if (fingerCount >= 3 || this.maxFingers >= 3) {
        return;
      }
      if (fingerCount === 2) {
        const a = event.touches[0];
        const b = event.touches[1];
        const dist = Math.max(1, Math.hypot(b.x - a.x, b.y - a.y));
        const midX = (a.x + b.x) / 2;
        const midY = (a.y + b.y) / 2;
        const dMidX = midX - this.twoFingerLastMidX;
        const dMidY = midY - this.twoFingerLastMidY;
        this.twoFingerLastMidX = midX;
        this.twoFingerLastMidY = midY;

        if (Math.hypot(dMidX, dMidY) > 3) {
          this.movedFar = true;
        }

        const ratio = dist / Math.max(1, this.twoFingerStartDist);
        if (!this.twoFingerPinching && Math.abs(ratio - 1) > 0.09) {
          this.twoFingerPinching = true;
        }

        if (this.twoFingerPinching) {
          const nextZoom = Math.min(6, Math.max(1, this.twoFingerStartZoom * ratio));
          this.zoom = nextZoom;
          this.applyPan(dMidX, dMidY);
        } else if (this.zoom > 1.05 && this.touchMode === 'direct') {
          this.applyPan(dMidX, dMidY);
        } else {
          this.scrollAccumY += dMidY;
          this.scrollAccumX += dMidX;
          if (Math.abs(this.scrollAccumY) >= 18) {
            const ticks = Math.trunc(this.scrollAccumY / 18);
            this.scrollAccumY -= ticks * 18;
            core.wheel(ticks * 90, false);
          }
          if (Math.abs(this.scrollAccumX) >= 24) {
            const ticks = Math.trunc(this.scrollAccumX / 24);
            this.scrollAccumX -= ticks * 24;
            core.wheel(-ticks * 90, true);
          }
        }
        return;
      }

      if (fingerCount === 1 && event.touches[0].id === this.activeTouchId && this.maxFingers === 1) {
        const pt = event.touches[0];
        const dx = pt.x - this.lastX;
        const dy = pt.y - this.lastY;
        this.lastX = pt.x;
        this.lastY = pt.y;

        if (!this.movedFar && Math.hypot(pt.x - this.downX, pt.y - this.downY) > 8) {
          this.movedFar = true;
          this.clearTimers();
          if (!this.relativeMouse && this.touchMode === 'direct' && !this.rightClickFired) {
            this.dragButtonDown = true;
            core.button(0, true);
          }
        }

        if (this.relativeMouse) {
          const rdx = Math.round(dx * 1.6);
          const rdy = Math.round(dy * 1.6);
          if (rdx !== 0 || rdy !== 0) core.mouseDelta(rdx, rdy);
        } else if (this.touchMode === 'trackpad') {
          const gainX = (65535 / Math.max(240, this.videoWidth())) * 1.25 / this.zoom;
          const gainY = (65535 / Math.max(180, this.videoHeight())) * 1.25 / this.zoom;
          this.virtualX = Math.min(65535, Math.max(0, Math.round(this.virtualX + dx * gainX)));
          this.virtualY = Math.min(65535, Math.max(0, Math.round(this.virtualY + dy * gainY)));
          this.sendMoveIfChanged(this.virtualX, this.virtualY);
        } else if (!this.rightClickFired) {
          this.moveScreen(pt.x, pt.y);
        }
      }
      return;
    }

    if (event.type === TouchType.Up) {
      const remaining = fingerCount - event.changedTouches.length;
      if (remaining > 0) return;

      this.clearTimers();
      const elapsed = Date.now() - this.downTimeMs;
      if (this.dragButtonDown) {
        core.button(0, false);
        this.dragButtonDown = false;
      } else if (!this.movedFar && !this.rightClickFired) {
        if (this.maxFingers === 1 && elapsed < 320) {
          const isDirect = this.touchMode === 'direct';
          if (isDirect && !this.relativeMouse) {
            this.moveScreen(this.downX, this.downY);
          }
          core.button(0, true);
          this.onTapUp();
          this.lastTapTimeMs = Date.now();
          if (isDirect ? this.feedbackPrefs.directRipple : this.feedbackPrefs.trackpadRipple) {
            this.showRipple(this.downX, this.downY);
          }
          triggerHaptic(isDirect ? this.feedbackPrefs.directHaptic : this.feedbackPrefs.trackpadHaptic, false);
        } else if (this.maxFingers === 2 && elapsed < 320) {
          core.button(1, true);
          core.button(1, false);
          triggerHaptic(this.feedbackPrefs.trackpadHaptic, true);
        } else if (this.maxFingers >= 3 && elapsed < 360 && this.feedbackPrefs.threeFingerAutoIme) {
          triggerHaptic(this.feedbackPrefs.uiHaptic, false);
          this.onToggleIme();
        }
      }

      this.activeTouchId = -1;
      this.maxFingers = 0;
      this.rightClickFired = false;
      this.twoFingerPinching = false;
    }
  }

  private mouse(event: MouseEvent): void {
    if (!this.acceptsInput() || event.sourceTool === SourceTool.Pen) return;
    const move = event.action === MouseAction.Move || event.action === MouseAction.Hover;
    if (!move && event.action !== MouseAction.Press && event.action !== MouseAction.Release) {
      this.resetMouse(); // window leave, cancel or unknown action
      return;
    }
    const id = event.deviceId ?? -1;
    if (this.mouseDevice !== -1 && this.mouseDevice !== id) this.resetMouse();
    this.mouseDevice = id;
    if (this.relativeMouse) {
      if (this.lockArmed && event.action === MouseAction.Press && event.button === MouseButton.Left) {
        // A click inside the video fixes the pointer there, not over the local button.
        this.lockArmed = false;
        if (deviceInfo.sdkApiVersion >= 22 && this.lockAvailable && id === this.rawMouse && !this.imeOpen) {
          this.locked = this.cursorLock.acquire(this.inputWindow.focusedId());
          if (this.locked) {
            this.relative.reset();
            this.localCursor.hide();
          }
        }
        this.lockFailed = !this.locked;
        event.stopPropagation();
        return; // do not forward the local lock click
      }
      // Leave the pointer visible during bounded fallback so that users can
      // see the edge of the input area and reach the local controls.
      if (move) {
        let delta: [number, number];
        if (deviceInfo.sdkApiVersion >= 15) {
          const rawX = event.rawDeltaX;
          const rawY = event.rawDeltaY;
          if (deviceInfo.sdkApiVersion >= 22 && id >= 0 && rawX !== undefined && rawY !== undefined &&
            Number.isFinite(rawX) && Number.isFinite(rawY) && (rawX !== 0 || rawY !== 0)) {
            this.rawMouse = id;
            this.lockAvailable = true;
          }
          delta = this.relative.move(event.x, event.y, rawX, rawY);
        } else {
          delta = this.relative.move(event.x, event.y);
        }
        if (delta[0] || delta[1]) core.mouseDelta(delta[0], delta[1]);
      }
    } else {
      this.moveScreen(event.x, event.y);
    }
    if (move) return;
    let button = -1;
    if (event.button === MouseButton.Left) button = 0;
    if (event.button === MouseButton.Right) button = 1;
    if (event.button === MouseButton.Middle) button = 2;
    if (event.button === MouseButton.Back) button = 3;
    if (event.button === MouseButton.Forward) button = 4;
    if (button < 0) return;
    event.stopPropagation();
    const down = event.action === MouseAction.Press;
    if (down) this.onCancelImeTap();
    if (((this.pressedButtons & (1 << button)) !== 0) === down) return;
    if (down) this.pressedButtons |= 1 << button;
    else this.pressedButtons &= ~(1 << button);
    core.button(button, down);
  }

  private handleKey(event: KeyEvent): boolean {
    if (!this.acceptsInput() || (event.type !== KeyType.Down && event.type !== KeyType.Up)) return false;
    if (event.keyCode === 2070 && (this.locked || this.lockArmed || this.escapeDown)) {
      this.escapeDown = event.type === KeyType.Down;
      if (this.escapeDown) this.resetMouse();
      return true;
    }
    let joystick = false;
    if (deviceInfo.sdkApiVersion >= 15) joystick = event.keySource === KeySource.JOYSTICK;
    if (!joystick && event.keyCode >= 2012 && event.keyCode <= 2015) {
      try { joystick = inputDevice.getDeviceInfoSync(event.deviceId).sources.includes('joystick'); } catch {}
    }
    if (this.gamepads.key(event.deviceId, event.keyCode, event.type === KeyType.Down, joystick)) return true;
    if (joystick) return false;
    const scan = scanCode(event.keyCode);
    if (!scan) return false;
    if (event.type === KeyType.Down) {
      this.keyboardDevice = event.deviceId ?? -1;
      this.onCancelImeTap();
    }
    core.key(scan, event.type === KeyType.Down);
    return true;
  }

  private handleAxes(event: FocusAxisEvent): void {
    if (!this.acceptsInput() || event.deviceId === undefined) return;
    if (deviceInfo.sdkApiVersion >= 15) {
      const map = event.axisMap;
      const axes: GamepadAxes = {
        x: map.get(AxisModel.ABS_X), y: map.get(AxisModel.ABS_Y),
        z: map.get(AxisModel.ABS_Z), rz: map.get(AxisModel.ABS_RZ),
        brake: map.get(AxisModel.ABS_BRAKE), gas: map.get(AxisModel.ABS_GAS),
        hatX: map.get(AxisModel.ABS_HAT0X), hatY: map.get(AxisModel.ABS_HAT0Y),
      };
      if (deviceInfo.sdkApiVersion >= 23) {
        axes.rx = map.get(AxisModel.ABS_RX);
        axes.ry = map.get(AxisModel.ABS_RY);
      }
      this.gamepads.axes(event.deviceId, axes);
      event.stopPropagation();
    }
  }

  private hasCustomCursor(): boolean {
    return this.cursorRevision >= 0 &&
      this.cursorUseId > 0 &&
      this.cursorBitmaps.has(this.cursorUseId) &&
      this.cursorMetas.has(this.cursorUseId);
  }

  private cursorDisplayX(): number {
    const base = (this.cursorX * this.videoWidth()) / 65535;
    if (!this.hasCustomCursor()) return base - 6;
    const meta = this.cursorMetas.get(this.cursorUseId) as CursorShapeMeta;
    const scale = meta.width > 0 ? (this.cursorDisplayW() / meta.width) : 1;
    return base - meta.hotX * scale;
  }

  private cursorDisplayY(): number {
    const base = (this.cursorY * this.videoHeight()) / 65535;
    if (!this.hasCustomCursor()) return base - 6;
    const meta = this.cursorMetas.get(this.cursorUseId) as CursorShapeMeta;
    const scale = meta.height > 0 ? (this.cursorDisplayH() / meta.height) : 1;
    return base - meta.hotY * scale;
  }

  private cursorDisplayW(): number {
    const meta = this.cursorMetas.get(this.cursorUseId);
    if (!meta) return 20;
    return Math.max(12, Math.min(48, meta.dispW || meta.width || 20));
  }

  private cursorDisplayH(): number {
    const meta = this.cursorMetas.get(this.cursorUseId);
    if (!meta) return 20;
    return Math.max(12, Math.min(48, meta.dispH || meta.height || 20));
  }

  private deviceChanged = (event: inputDevice.DeviceListener): void => {
    if (!this.watchingDevices || event.type !== 'remove') return;
    this.gamepads.remove(event.deviceId);
    if (event.deviceId === this.mouseDevice) this.resetMouse();
    if (event.deviceId === this.rawMouse) {
      this.rawMouse = -1;
      this.lockAvailable = false;
      this.lockArmed = false;
    }
    if (event.deviceId === this.penDevice) {
      this.pen.cancel();
      this.penHoverX = -1;
      this.penDevice = -1;
    }
    if (event.deviceId === this.keyboardDevice) {
      this.keyboardDevice = -1;
      core.release();
    }
  };

  aboutToAppear(): void {
    this.inputWindow.watch(this.getUIContext().getWindowName(), (active: boolean) => {
      if (!active && this.interactive) this.release();
      this.syncPenGestures();
    });
    try {
      inputDevice.on('change', this.deviceChanged);
      this.watchingDevices = true;
    } catch { /* Focus loss still releases all devices. */ }
  }

  aboutToDisappear(): void {
    this.inputWindow.close();
    this.syncPenGestures();
    if (this.watchingDevices) {
      this.watchingDevices = false;
      try { inputDevice.off('change', this.deviceChanged); } catch {}
    }
    clearTimeout(this.rippleTimer);
    this.release();
  }

  @Builder
  videoContent() {
    Stack({ alignContent: Alignment.TopStart }) {
      XComponent({ type: XComponentType.SURFACE, controller: this.controller })
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)

      if (!this.cursorHidden && this.cursorX >= 0 && this.cursorY >= 0) {
        if (this.hasCustomCursor()) {
          Image(this.cursorBitmaps.get(this.cursorUseId))
            .width(this.cursorDisplayW())
            .height(this.cursorDisplayH())
            .translate({ x: this.cursorDisplayX(), y: this.cursorDisplayY() })
            .hitTestBehavior(HitTestMode.None)
        } else {
          Circle()
            .width(12)
            .height(12)
            .fill(Color.White)
            .stroke(Color.Black)
            .strokeWidth(2)
            .translate({ x: this.cursorDisplayX(), y: this.cursorDisplayY() })
            .hitTestBehavior(HitTestMode.None)
        }
      }
    }
    .width('100%')
    .height('100%')
    .scale({ x: this.zoom, y: this.zoom })
    .translate({ x: this.panX, y: this.panY })
    .hitTestBehavior(HitTestMode.None)

    this.pointerFeedback()
  }

  @Builder
  pointerFeedback() {
    if (this.rippleVisible) {
      Circle()
        .width(36)
        .height(36)
        .fill('#33FFFFFF')
        .stroke('#AAFFFFFF')
        .strokeWidth(1.5)
        .translate({ x: this.rippleX - 18, y: this.rippleY - 18 })
        .hitTestBehavior(HitTestMode.None)
    }

    if (this.holdRingVisible) {
      Circle()
        .width(52)
        .height(52)
        .fill('#2230D158')
        .stroke('#CC30D158')
        .strokeWidth(2)
        .translate({ x: this.holdRingX - 26, y: this.holdRingY - 26 })
        .hitTestBehavior(HitTestMode.None)
    }
    if (this.penHoverX >= 0) {
      Circle()
        .width(this.eraser ? 22 : 14)
        .height(this.eraser ? 22 : 14)
        .fill(this.eraser ? '#55FF9F0A' : '#3314161E')
        .stroke(this.eraser ? '#FFFF9F0A' : '#FFFFFFFF')
        .strokeWidth(1.5)
        .translate({ x: this.penHoverX - (this.eraser ? 11 : 7), y: this.penHoverY - (this.eraser ? 11 : 7) })
        .hitTestBehavior(HitTestMode.None)
    }
  }

  @Styles
  screenInput() {
    .clip(true)
    .id('remote-screen')
    .focusable(true)
    .defaultFocus(true)
    .accessibilityText('Remote desktop')
    .onFocus(() => {
      this.screenFocused = true;
      this.syncPenGestures();
    })
    .onBlur(() => {
      this.screenFocused = false;
      this.syncPenGestures();
      if (this.interactive) this.release();
    })
    .onHover((inside: boolean, event: HoverEvent) => {
      if (event.sourceTool === SourceTool.Pen) {
        if (inside) this.hoverPen(event);
        else this.penHoverX = -1;
      } else if (!inside) {
        this.resetMouse();
      }
    })
    .onTouch((event: TouchEvent) => { this.touch(event); })
    .onMouse((event: MouseEvent) => { this.mouse(event); })
    .onKeyEvent((event: KeyEvent) => {
      if (this.handleKey(event)) event.stopPropagation();
    })
    .parallelGesture(PanGesture({ distance: 1 }).onActionUpdate((event: GestureEvent) => {
      if (!this.acceptsInput() || event.source !== SourceType.Mouse) return;
      const vertical = event.axisVertical ?? 0;
      const horizontal = event.axisHorizontal ?? 0;
      if (vertical !== 0) core.wheel(-Math.sign(vertical) * 120, false);
      if (horizontal !== 0) core.wheel(Math.sign(horizontal) * 120, true);
    }))
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Avoid registering methods that do not exist on API 12–14.
      if (deviceInfo.sdkApiVersion >= 15) {
        Stack({ alignContent: Alignment.TopStart }) {
          this.videoContent()
        }
        .width(this.videoWidth())
        .height(this.videoHeight())
        .focusOnTouch(!this.imeOpen)
        .screenInput()
        .onHoverMove((event: HoverEvent) => { this.hoverPen(event); })
        .onFocusAxisEvent((event: FocusAxisEvent) => { this.handleAxes(event); })
      } else {
        Stack({ alignContent: Alignment.TopStart }) {
          this.videoContent()
        }
        .width(this.videoWidth())
        .height(this.videoHeight())
        .focusOnTouch(!this.imeOpen)
        .screenInput()
      }

      this.inputTools()
      this.scrollStrip()
      this.zoomTools()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
    .onAreaChange((_before: Area, after: Area) => {
      const nextW = Math.max(1, Number(after.width));
      const nextH = Math.max(1, Number(after.height));
      if (this.availableWidth !== nextW || this.availableHeight !== nextH) {
        this.relative.reset();
        this.penHoverX = -1;
      }
      if (this.availableWidth !== nextW) this.availableWidth = nextW;
      if (this.availableHeight !== nextH) this.availableHeight = nextH;
      if (this.zoom > 1.01) {
        const clamped = computePanClamp(this.zoom, this.videoWidth(), this.videoHeight(), this.panX, this.panY);
        if (this.panX !== clamped[0]) this.panX = clamped[0];
        if (this.panY !== clamped[1]) this.panY = clamped[1];
      }
    })
  }

  @Builder
  inputTools() {
    if (this.interactive && ((this.relativeMouse && this.lockAvailable && !this.imeOpen) || this.locked)) {
      Button(this.lockLabel())
        .height(36)
        .fontSize(13)
        .fontColor('#F5F5F7')
        .backgroundColor(this.locked ? '#CC146C40' : '#B314161E')
        .padding({ left: 14, right: 14 })
        .position({ x: 14, y: this.penSeen ? 96 : 52 })
        .focusOnTouch(false)
        .onClick(() => { this.toggleCursorLock(); })
    }

    if (this.interactive && this.penSeen) {
      Button(this.eraser ? (this.isEn ? 'Eraser' : '橡皮擦') : (this.isEn ? 'Pen' : '画笔'))
        .height(36)
        .fontSize(13)
        .fontColor(this.eraser ? '#141519' : '#F5F5F7')
        .backgroundColor(this.eraser ? '#E6FF9F0A' : '#B314161E')
        .padding({ left: 14, right: 14 })
        .position({ x: 14, y: 52 })
        .focusOnTouch(false)
        .accessibilityText(this.isEn ? 'Toggle pen and eraser' : '切换画笔和橡皮擦')
        .onClick(() => { this.toggleEraser(); })
    }
  }

  @Builder
  scrollStrip() {
    // Right-edge scroll wheel strip
    if (this.interactive && this.feedbackPrefs.showScrollWheel && !this.nativeMultiTouch) {
      Column({ space: 4 }) {
        Text('▲').fontSize(9).fontColor('#88FFFFFF')
        Column().width(3).height(56).backgroundColor('#66FFFFFF').borderRadius(2)
        Text('▼').fontSize(9).fontColor('#88FFFFFF')
      }
      .width(28)
      .height(104)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .backgroundColor('#5514161E')
      .borderRadius(14)
      .border({ width: 0.5, color: '#33FFFFFF' })
      .position({ x: Math.max(8, this.availableWidth - 36), y: Math.max(60, this.availableHeight / 2 - 52) })
      .onTouch((e: TouchEvent) => {
        if (!this.acceptsInput() || e.touches.length === 0) return;
        const y = e.touches[0].y;
        if (e.type === TouchType.Down) {
          this.wheelLastY = y;
          triggerHaptic(this.feedbackPrefs.keyboardWheelHaptic, false);
        } else if (e.type === TouchType.Move) {
          const dy = y - this.wheelLastY;
          if (Math.abs(dy) >= 8) {
            this.wheelLastY = y;
            core.wheel(Math.round(-dy * 10), false);
          }
        }
      })
    }
  }

  @Builder
  zoomTools() {
    // Zoom reset badge
    if (this.zoom > 1.02) {
      Button(`${this.zoom.toFixed(1)}× · ${this.s().zoomReset}`)
        .height(30)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor('#F5F5F7')
        .backgroundColor('#B314161E')
        .borderRadius(15)
        .border({ width: 0.5, color: '#44FFFFFF' })
        .padding({ left: 12, right: 12 })
        .position({ x: 14, y: Math.max(58, this.availableHeight - 46) })
        .focusOnTouch(false)
        .onClick(() => { this.resetZoom(); })
    }

    // Zoom pan wheel
    if (this.zoom > 1.02 && this.feedbackPrefs.showPanWheel && this.interactive) {
      Stack({ alignContent: Alignment.Center }) {
        Circle()
          .width(64)
          .height(64)
          .fill('#7714161E')
          .stroke('#55FFFFFF')
          .strokeWidth(1)
        Text('✥')
          .fontSize(18)
          .fontColor('#CCF5F5F7')
      }
      .width(64)
      .height(64)
      .position({ x: Math.max(8, this.availableWidth - 80), y: Math.max(60, this.availableHeight - 86) })
      .onTouch((e: TouchEvent) => {
        if (e.touches.length === 0) return;
        const p = e.touches[0];
        if (e.type === TouchType.Down) {
          this.panPadLastX = p.x;
          this.panPadLastY = p.y;
        } else if (e.type === TouchType.Move) {
          const dx = (p.x - this.panPadLastX) * 2.4;
          const dy = (p.y - this.panPadLastY) * 2.4;
          this.panPadLastX = p.x;
          this.panPadLastY = p.y;
          this.applyPan(-dx, -dy);
        }
      })
    }
  }
}
