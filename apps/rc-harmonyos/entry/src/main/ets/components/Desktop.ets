import { image } from '@kit.ImageKit';
import * as core from 'libentry.so';
import {
  computePanClamp,
  CursorShapeMeta,
  defaultFeedbackPrefs,
  FeedbackPrefs,
  normalized,
  scanCode,
  screenToRemoteNorm,
  TouchMode,
} from '../Remote';
import { triggerHaptic } from '../Services';
import { RcStrings, stringsFor } from '../Strings';

const TOUCH_PHASE_DOWN = 1;
const TOUCH_PHASE_MOVE = 2;
const TOUCH_PHASE_UP = 3;
const TOUCH_PHASE_CANCEL = 4;

class VideoSurface extends XComponentController {
  onSurfaceCreated(id: string): void { core.surface(id); }
  onSurfaceDestroyed(id: string): void { core.detachSurface(id); }
}

@Component
export struct Desktop {
  @Prop aspect: number = 16 / 9;
  @Prop cursorX: number = -1;
  @Prop cursorY: number = -1;
  @Prop cursorHidden: boolean = false;
  @Prop cursorUseId: number = 0;
  @Prop cursorRevision: number = 0;
  cursorBitmaps: Map<number, image.PixelMap> = new Map<number, image.PixelMap>();
  cursorMetas: Map<number, CursorShapeMeta> = new Map<number, CursorShapeMeta>();
  @Prop interactive: boolean = false;
  @Prop touchMode: TouchMode = 'trackpad';
  @Prop nativeMultiTouch: boolean = false;
  @Prop relativeMouse: boolean = false;
  @Prop feedbackPrefs: FeedbackPrefs = defaultFeedbackPrefs();
  @Prop isEn: boolean = false;
  onToggleIme: () => void = () => {};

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

  private controller: VideoSurface = new VideoSurface();
  private pressedButtons: number = 0;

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

  // Reusable native multi-touch buffer (max 10 touches * 4 ints) & move deduplication
  private touchFrameBuf: Int32Array = new Int32Array(40);
  private touchFrameViews: Int32Array[] = [];
  private lastSentMoveX: number = -1;
  private lastSentMoveY: number = -1;

  // Timers
  private holdTimer: number = -1;
  private rippleTimer: number = -1;

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private get videoWidth(): number {
    return Math.min(this.availableWidth, this.availableHeight * this.aspect);
  }

  private get videoHeight(): number {
    return this.videoWidth / this.aspect;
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
    const clamped = computePanClamp(this.zoom, this.videoWidth, this.videoHeight, this.panX + dx, this.panY + dy);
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
    const norm = screenToRemoteNorm(x, y, this.videoWidth, this.videoHeight, this.zoom, this.panX, this.panY);
    this.virtualX = norm[0];
    this.virtualY = norm[1];
    this.sendMoveIfChanged(norm[0], norm[1]);
  }

  private release(): void {
    this.clearTimers();
    this.activeTouchId = -1;
    this.pressedButtons = 0;
    this.dragButtonDown = false;
    this.rightClickFired = false;
    this.maxFingers = 0;
    this.twoFingerPinching = false;
    this.lastSentMoveX = -1;
    this.lastSentMoveY = -1;
    core.release();
  }

  private handleStylus(event: TouchEvent): boolean {
    if (event.sourceTool !== SourceTool.Pen) return false;
    if (event.changedTouches.length === 0) return true;
    const p = event.changedTouches[0];
    const norm = screenToRemoteNorm(p.x, p.y, this.videoWidth, this.videoHeight, this.zoom, this.panX, this.panY);
    let phase = 0; // hover/move
    let flags = 0;
    if (event.type === TouchType.Down) {
      phase = TOUCH_PHASE_DOWN;
      flags = 1; // barrel/tip contact
    } else if (event.type === TouchType.Move) {
      phase = TOUCH_PHASE_MOVE;
      flags = 1;
    } else if (event.type === TouchType.Up) {
      phase = TOUCH_PHASE_UP;
    } else if (event.type === TouchType.Cancel) {
      phase = TOUCH_PHASE_CANCEL;
    }
    const pressure = Math.round(Math.min(1, Math.max(0, event.pressure || (flags ? 0.5 : 0))) * 1024);
    const tiltX = Math.round(event.tiltX || 0);
    const tiltY = Math.round(event.tiltY || 0);
    core.sendPen(phase, norm[0], norm[1], pressure, tiltX, tiltY, flags);
    return true;
  }

  private getTouchFrameView(count: number): Int32Array {
    const idx = count - 1;
    let view = this.touchFrameViews[idx];
    if (!view) {
      view = this.touchFrameBuf.subarray(0, count * 4);
      this.touchFrameViews[idx] = view;
    }
    return view;
  }

  private isChangedTouch(event: TouchEvent, id: number): boolean {
    const changed = event.changedTouches;
    for (let i = 0; i < changed.length; i++) {
      if (changed[i].id === id) return true;
    }
    return false;
  }

  private handleNativeMultiTouch(event: TouchEvent): void {
    const src = event.touches.length > 0 ? event.touches : event.changedTouches;
    const count = Math.min(10, src.length);
    if (count === 0) return;

    const words = this.getTouchFrameView(count);
    const vw = this.videoWidth;
    const vh = this.videoHeight;
    for (let i = 0; i < count; i++) {
      const pt = src[i];
      const norm = screenToRemoteNorm(pt.x, pt.y, vw, vh, this.zoom, this.panX, this.panY);
      let phase = TOUCH_PHASE_MOVE;
      if (this.isChangedTouch(event, pt.id)) {
        if (event.type === TouchType.Down) phase = TOUCH_PHASE_DOWN;
        else if (event.type === TouchType.Up) phase = TOUCH_PHASE_UP;
        else if (event.type === TouchType.Cancel) phase = TOUCH_PHASE_CANCEL;
      }
      const base = i * 4;
      words[base] = pt.id & 0xff;
      words[base + 1] = phase;
      words[base + 2] = norm[0];
      words[base + 3] = norm[1];
    }
    if (event.type === TouchType.Down) {
      triggerHaptic(this.feedbackPrefs.nativeTouchHaptic, false);
    }
    core.sendTouchFrame(words);
  }

  private startHoldTimer(x: number, y: number): void {
    this.clearTimers();
    const isDirect = this.touchMode === 'direct';
    const showRing = isDirect ? this.feedbackPrefs.directHoldRing : this.feedbackPrefs.trackpadHoldRing;
    const hapticLevel = isDirect ? this.feedbackPrefs.directHaptic : this.feedbackPrefs.trackpadHaptic;
    this.holdTimer = setTimeout(() => {
      if (this.movedFar || this.maxFingers > 1 || this.dragButtonDown) return;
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
    if (event.source === SourceType.Mouse || !this.interactive) return;
    if (this.handleStylus(event)) return;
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
      }
      return;
    }

    if (event.type === TouchType.Move) {
      if (fingerCount >= 2) {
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
          const gainX = (65535 / Math.max(240, this.videoWidth)) * 1.25 / this.zoom;
          const gainY = (65535 / Math.max(180, this.videoHeight)) * 1.25 / this.zoom;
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
          core.button(0, false);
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
    if (!this.interactive) return;
    if (event.action !== MouseAction.Press && event.action !== MouseAction.Release && event.action !== MouseAction.Move) {
      if (this.pressedButtons !== 0) this.release();
      return;
    }
    this.moveScreen(event.x, event.y);
    if (event.action === MouseAction.Move) return;
    let button = -1;
    if (event.button === MouseButton.Left) button = 0;
    if (event.button === MouseButton.Right) button = 1;
    if (event.button === MouseButton.Middle) button = 2;
    if (button >= 0) {
      const pressed = event.action === MouseAction.Press;
      if (pressed) this.pressedButtons |= (1 << button);
      else this.pressedButtons &= ~(1 << button);
      core.button(button, pressed);
    }
  }

  private handleKey(event: KeyEvent): boolean {
    if (!this.interactive) return false;
    const scan = scanCode(event.keyCode);
    if (!scan || (event.type !== KeyType.Down && event.type !== KeyType.Up)) return false;
    core.key(scan, event.type === KeyType.Down);
    return true;
  }

  private hasCustomCursor(): boolean {
    return this.cursorRevision >= 0 &&
      this.cursorUseId > 0 &&
      this.cursorBitmaps.has(this.cursorUseId) &&
      this.cursorMetas.has(this.cursorUseId);
  }

  private cursorDisplayX(): number {
    const base = (this.cursorX * this.videoWidth) / 65535;
    if (!this.hasCustomCursor()) return base - 6;
    const meta = this.cursorMetas.get(this.cursorUseId) as CursorShapeMeta;
    const scale = meta.width > 0 ? (meta.dispW / meta.width) : 1;
    return base - meta.hotX * scale;
  }

  private cursorDisplayY(): number {
    const base = (this.cursorY * this.videoHeight) / 65535;
    if (!this.hasCustomCursor()) return base - 6;
    const meta = this.cursorMetas.get(this.cursorUseId) as CursorShapeMeta;
    const scale = meta.height > 0 ? (meta.dispH / meta.height) : 1;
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

  aboutToDisappear(): void {
    clearTimeout(this.rippleTimer);
    this.release();
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Video surface + remote cursor with zoom/pan transform
      Stack({ alignContent: Alignment.TopStart }) {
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
      }
      .width(this.videoWidth)
      .height(this.videoHeight)
      .clip(true)
      .id('remote-screen')
      .focusable(true)
      .defaultFocus(true)
      .focusOnTouch(true)
      .accessibilityText('Remote desktop')
      .onBlur(() => { this.release(); })
      .onHover((isHover: boolean) => { if (!isHover && this.pressedButtons !== 0) this.release(); })
      .onTouch((event: TouchEvent) => { this.touch(event); })
      .onMouse((event: MouseEvent) => { this.mouse(event); })
      .onKeyEvent((event: KeyEvent) => {
        if (this.handleKey(event)) event.stopPropagation();
      })
      .parallelGesture(PanGesture({ distance: 1 }).onActionUpdate((event: GestureEvent) => {
        if (!this.interactive || event.source !== SourceType.Mouse) return;
        const vertical = event.axisVertical ?? 0;
        const horizontal = event.axisHorizontal ?? 0;
        if (vertical !== 0) core.wheel(-Math.sign(vertical) * 120, false);
        if (horizontal !== 0) core.wheel(Math.sign(horizontal) * 120, true);
      }))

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
          if (e.touches.length === 0) return;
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
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
    .onAreaChange((_before: Area, after: Area) => {
      const nextW = Math.max(1, Number(after.width));
      const nextH = Math.max(1, Number(after.height));
      if (this.availableWidth !== nextW) this.availableWidth = nextW;
      if (this.availableHeight !== nextH) this.availableHeight = nextH;
      if (this.zoom > 1.01) {
        const clamped = computePanClamp(this.zoom, this.videoWidth, this.videoHeight, this.panX, this.panY);
        if (this.panX !== clamped[0]) this.panX = clamped[0];
        if (this.panY !== clamped[1]) this.panY = clamped[1];
      }
    })
  }
}
