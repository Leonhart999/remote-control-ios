import { MobileUiStrings as Texts } from './MobileUiSpec';
import {
  baseDiameterDp,
  clampControlPercent,
  kbmHapticFromNativeCue,
  kbmButtonLabelFontSizeSp,
  KbmCameraMode,
  KbmControl,
  KbmControlHaptic,
  KbmControlType,
  kbmEditorControlLabel,
  KbmHapticCue,
  KbmOverlaySnapshot,
  kbmOverlaySnapshotFromRust,
  KbmProfile,
  kbmProfileToRust,
  KbmTriggerMode,
  KbmWheelSector,
} from '../input/VirtualKbmModels';
import type { KbmPillPos } from '../input/VirtualKbmModels';
import { VirtualKbmTemplates } from '../input/VirtualKbmStore';
import { VirtualKbmHapticsPlayer } from '../input/VirtualKbmHaptics';
import { RC_LOCAL_SURFACE_PHASE, RcAppStore } from '../state/RcAppStore';
import { encodeTouchContact, TOUCH_WIRE_MAX_WORDS } from '../input/TouchWire';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { GlassBackdrop } from './GlassBackdrop';
import { MotionParams } from './Motion';
import { RcRadii } from './Theme';

const KBM_GLASS: string = '#6B16181E';
const KBM_PILL_GLASS: string = '#B816181E';
const KBM_PRESSED_FILL: string = '#AA606675';
const KBM_HIGHLIGHT: string = '#38FFFFFF';
const KBM_TURBO_AMBER: string = '#FFFFB340';
const KBM_TOGGLE_GREEN: string = '#FF30D158';
const KBM_WHEEL_HIGHLIGHT: string = '#EE0A84FF';
const KBM_WHEEL_SLICE: string = '#DB16181E';

const PILL_HEIGHT_VP: number = 30;
const PILL_SNAP_THRESHOLD_VP: number = 14;
const PILL_PORTRAIT_DEFAULT_TOP_Y_VP: number = 60;
const PILL_LONG_PRESS_MS: number = 350;
const PILL_IDLE_FADE_MS: number = 3500;
const PILL_TAP_SLOP_VP: number = 8;
const WHEEL_RING_RADIUS_VP: number = 90;
const WHEEL_CANCEL_RADIUS_VP: number = 14;
const STICK_CARDINALS: ReadonlyArray<string> = ['W', 'D', 'S', 'A'];

function clampVal(v: number, lo: number, hi: number): number {
  if (v < lo) {
    return lo;
  }
  if (v > hi) {
    return hi;
  }
  return v;
}

function resolveOverlayPillOffset(
  pillPos: KbmPillPos | null,
  viewportW: number,
  viewportH: number,
  pillW: number,
  pillH: number,
  isPortrait: boolean,
): [number, number] {
  const maxX: number = Math.max(0, viewportW - pillW);
  const maxY: number = Math.max(0, viewportH - pillH);
  if (pillPos !== null) {
    const nx: number = Number.isFinite(pillPos.x) ? clampVal(pillPos.x, 0, 1) : 0.5;
    const ny: number = Number.isFinite(pillPos.y) ? clampVal(pillPos.y, 0, 1) : 0;
    return [clampVal(nx * maxX, 0, maxX), clampVal(ny * maxY, 0, maxY)];
  }
  if (!isPortrait) {
    return [
      clampVal(viewportW - pillW - 12, 0, maxX),
      clampVal(4, 0, maxY),
    ];
  }
  return [
    clampVal((viewportW - pillW) / 2, 0, maxX),
    clampVal(PILL_PORTRAIT_DEFAULT_TOP_Y_VP, 0, maxY),
  ];
}

function snapOverlayPillPos(
  rawX: number,
  rawY: number,
  viewportW: number,
  viewportH: number,
  pillW: number,
  pillH: number,
): KbmPillPos {
  const maxX: number = Math.max(0, viewportW - pillW);
  const maxY: number = Math.max(0, viewportH - pillH);
  const clampedX: number = clampVal(rawX, 0, maxX);
  const clampedY: number = clampVal(rawY, 0, maxY);
  let snappedX: number = clampedX;
  if (clampedX <= PILL_SNAP_THRESHOLD_VP) {
    snappedX = 0;
  } else if (maxX - clampedX <= PILL_SNAP_THRESHOLD_VP) {
    snappedX = maxX;
  }
  let snappedY: number = clampedY;
  if (clampedY <= PILL_SNAP_THRESHOLD_VP) {
    snappedY = 0;
  } else if (maxY - clampedY <= PILL_SNAP_THRESHOLD_VP) {
    snappedY = maxY;
  }
  return {
    x: maxX > 0 ? clampVal(snappedX / maxX, 0, 1) : 0,
    y: maxY > 0 ? clampVal(snappedY / maxY, 0, 1) : 0,
  };
}

@ComponentV2
struct KbmOverlayButton {
  @Param control: KbmControl = new KbmControl({ id: 'k', type: KbmControlType.KEY, x: 50, y: 50 });
  @Param pressed: boolean = false;
  @Param toggled: boolean = false;

  private readonly settings: RenderingContextSettings = new RenderingContextSettings(true);
  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private canvasReady: boolean = false;

  @Computed
  get diameterVp(): number {
    return baseDiameterDp(this.control) * this.control.scale;
  }

  @Computed
  get label(): string {
    return kbmEditorControlLabel(this.control);
  }

  @Computed
  get isTurbo(): boolean {
    return (
      (this.control.type === KbmControlType.KEY || this.control.type === KbmControlType.FIRE_AIM) &&
      this.control.triggerMode === KbmTriggerMode.TURBO
    );
  }

  @Monitor('control', 'pressed')
  onRedrawNeeded(): void {
    if (this.control.type === KbmControlType.FIRE_AIM) {
      this.drawCrosshair();
    }
  }

  private drawCrosshair(): void {
    if (!this.canvasReady) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);
    const cx: number = w / 2;
    const cy: number = h / 2;
    const radius: number = Math.min(w, h) / 2;
    const line: number = 1.5;

    this.ctx.strokeStyle = '#FFFFFFFF';
    this.ctx.fillStyle = '#FFFFFFFF';
    this.ctx.lineWidth = line;
    this.ctx.lineCap = 'round';

    this.ctx.beginPath();
    this.ctx.arc(cx, cy, Math.max(1, radius - line / 2), 0, Math.PI * 2);
    this.ctx.stroke();

    this.ctx.beginPath();
    this.ctx.arc(cx, cy, radius * 0.37, 0, Math.PI * 2);
    this.ctx.stroke();

    this.ctx.beginPath();
    this.ctx.arc(cx, cy, line, 0, Math.PI * 2);
    this.ctx.fill();

    for (let i = 0; i < 4; i++) {
      const rad: number = (i * Math.PI) / 2;
      const cosA: number = Math.cos(rad);
      const sinA: number = Math.sin(rad);
      const rOuter: number = radius * 0.65;
      const rInner: number = radius * 0.23;
      this.ctx.beginPath();
      this.ctx.moveTo(cx + sinA * rOuter, cy - cosA * rOuter);
      this.ctx.lineTo(cx + sinA * rInner, cy - cosA * rInner);
      this.ctx.stroke();
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.control.type === KbmControlType.FIRE_AIM) {
        Canvas(this.ctx)
          .width(this.diameterVp)
          .height(this.diameterVp)
          .onReady((): void => {
            this.canvasReady = true;
            this.drawCrosshair();
          })
          .hitTestBehavior(HitTestMode.None)
      } else {
        Text(this.label)
          .fontSize(kbmButtonLabelFontSizeSp(this.label, this.control.scale))
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFFFF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
          .padding({ left: 3, right: 3 })
          .hitTestBehavior(HitTestMode.None)
      }

      if (this.toggled) {
        Circle({ width: 6, height: 6 })
          .fill(KBM_TOGGLE_GREEN)
          .position({ x: this.diameterVp / 2, y: 6 })
          .markAnchor({ x: '50%', y: '50%' })
          .hitTestBehavior(HitTestMode.None)
      } else if (this.isTurbo) {
        Circle({ width: 5, height: 5 })
          .fill(KBM_TURBO_AMBER)
          .position({ x: this.diameterVp / 2, y: 5.5 })
          .markAnchor({ x: '50%', y: '50%' })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width(this.diameterVp)
    .height(this.diameterVp)
    .borderRadius(this.diameterVp / 2)
    .backgroundColor(this.pressed ? KBM_PRESSED_FILL : KBM_GLASS)
    .border({
      width: this.toggled ? 1.5 : 0.75,
      color: this.toggled
        ? '#FFFFFFFF'
        : this.isTurbo
          ? (this.pressed ? '#E6FFB340' : '#80FFB340')
          : KBM_HIGHLIGHT,
    })
    .scale({ x: this.pressed ? 0.94 : 1, y: this.pressed ? 0.94 : 1 })
    .hitTestBehavior(HitTestMode.None)
  }
}

@ComponentV2
struct KbmOverlayLookOrb {
  @Param control: KbmControl = new KbmControl({ id: 'look', type: KbmControlType.LOOK_ORB, x: 75, y: 50 });
  @Param active: boolean = false;

  private readonly settings: RenderingContextSettings = new RenderingContextSettings(true);
  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private canvasReady: boolean = false;

  @Computed
  get diameterVp(): number {
    return baseDiameterDp(this.control) * this.control.scale;
  }

  @Monitor('control', 'active')
  onRedrawNeeded(): void {
    this.drawOrbitArrows();
  }

  private drawOrbitArrows(): void {
    if (!this.canvasReady) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);
    const cx: number = w / 2;
    const cy: number = h / 2;
    const r: number = Math.min(w, h) * 0.24;
    const line: number = 2;

    this.ctx.strokeStyle = '#FFFFFFFF';
    this.ctx.lineWidth = line;
    this.ctx.lineCap = 'round';

    for (let i = 0; i < 2; i++) {
      this.ctx.save();
      this.ctx.translate(cx, cy);
      if (i === 1) {
        this.ctx.rotate(Math.PI);
      }
      this.ctx.beginPath();
      this.ctx.arc(0, 0, r, (-135 * Math.PI) / 180, 0, false);
      this.ctx.stroke();

      this.ctx.beginPath();
      this.ctx.moveTo(r, 0);
      this.ctx.lineTo(r - r * 0.36, -r * 0.32);
      this.ctx.moveTo(r, 0);
      this.ctx.lineTo(r + r * 0.32, -r * 0.36);
      this.ctx.stroke();
      this.ctx.restore();
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Canvas(this.ctx)
        .width(this.diameterVp)
        .height(this.diameterVp)
        .onReady((): void => {
          this.canvasReady = true;
          this.drawOrbitArrows();
        })
        .hitTestBehavior(HitTestMode.None)
    }
    .width(this.diameterVp)
    .height(this.diameterVp)
    .borderRadius(this.diameterVp / 2)
    .backgroundColor(this.active ? KBM_PRESSED_FILL : KBM_GLASS)
    .border({ width: 0.75, color: KBM_HIGHLIGHT })
    .scale({ x: this.active ? 0.94 : 1, y: this.active ? 0.94 : 1 })
    .hitTestBehavior(HitTestMode.None)
  }
}

@ComponentV2
struct KbmOverlayStick {
  @Param control: KbmControl = new KbmControl({ id: 'stick', type: KbmControlType.STICK, x: 18, y: 72 });
  @Param active: boolean = false;
  @Param offsetX: number = 0;
  @Param offsetY: number = 0;

  private readonly settings: RenderingContextSettings = new RenderingContextSettings(true);
  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private canvasReady: boolean = false;

  @Computed
  get diameterVp(): number {
    return baseDiameterDp(this.control) * this.control.scale;
  }

  @Monitor('control', 'active', 'offsetX', 'offsetY')
  onRedrawNeeded(): void {
    this.drawStick();
  }

  private drawStick(): void {
    if (!this.canvasReady) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);
    const cx: number = w / 2;
    const cy: number = h / 2;
    const scale: number = this.control.scale;
    const travelR: number = 37 * scale;
    const thumbR: number = 22 * scale;
    const tx: number = this.active ? cx + this.offsetX : cx;
    const ty: number = this.active ? cy + this.offsetY : cy;

    this.ctx.beginPath();
    this.ctx.arc(cx, cy, travelR, 0, Math.PI * 2);
    this.ctx.strokeStyle = KBM_HIGHLIGHT;
    this.ctx.lineWidth = 0.75;
    this.ctx.stroke();

    this.ctx.beginPath();
    this.ctx.arc(tx, ty, thumbR, 0, Math.PI * 2);
    this.ctx.fillStyle = this.active ? '#DEFFFFFF' : '#94FFFFFF';
    this.ctx.fill();
    this.ctx.strokeStyle = '#FFFFFFFF';
    this.ctx.lineWidth = 0.75;
    this.ctx.stroke();
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      ForEach(
        STICK_CARDINALS as string[],
        (key: string, index: number): void => {
          Text(key)
            .fontSize(11 * this.control.scale)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFFFF')
            .translate({
              x: Math.sin((index * Math.PI) / 2) * 44 * this.control.scale,
              y: -Math.cos((index * Math.PI) / 2) * 44 * this.control.scale,
            })
            .hitTestBehavior(HitTestMode.None)
        },
        (key: string): string => key,
      )

      Canvas(this.ctx)
        .width(this.diameterVp)
        .height(this.diameterVp)
        .onReady((): void => {
          this.canvasReady = true;
          this.drawStick();
        })
        .hitTestBehavior(HitTestMode.None)
    }
    .width(this.diameterVp)
    .height(this.diameterVp)
    .borderRadius(this.diameterVp / 2)
    .backgroundColor(this.active ? KBM_PRESSED_FILL : KBM_GLASS)
    .border({ width: 0.75, color: KBM_HIGHLIGHT })
    .scale({ x: this.active ? 0.94 : 1, y: this.active ? 0.94 : 1 })
    .hitTestBehavior(HitTestMode.None)
  }
}

@ComponentV2
struct KbmOverlayWheel {
  @Param control: KbmControl = new KbmControl({ id: 'wheel', type: KbmControlType.WHEEL, x: 50, y: 50 });
  @Param isOpen: boolean = false;
  @Param highlightedSector: number | null = null;

  private readonly settings: RenderingContextSettings = new RenderingContextSettings(true);
  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private canvasReady: boolean = false;

  @Computed
  get diameterVp(): number {
    return baseDiameterDp(this.control) * this.control.scale;
  }

  @Computed
  get wheelRadiusVp(): number {
    return WHEEL_RING_RADIUS_VP * this.control.scale;
  }

  @Computed
  get sectors(): KbmWheelSector[] {
    return this.control.normalizedSectors();
  }

  @Monitor('isOpen', 'highlightedSector', 'control')
  onRedrawNeeded(): void {
    if (this.isOpen) {
      this.drawWheel();
    }
  }

  private drawWheel(): void {
    if (!this.canvasReady) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);
    const cx: number = w / 2;
    const cy: number = h / 2;
    const r: number = Math.min(w, h) / 2;
    const cancel: number = WHEEL_CANCEL_RADIUS_VP;
    const ringWidth: number = Math.max(1, r - cancel);
    const midR: number = (r + cancel) / 2;

    for (let index = 0; index < 6; index++) {
      const startDeg: number = -119 + index * 60;
      const endDeg: number = startDeg + 58;
      this.ctx.beginPath();
      this.ctx.arc(cx, cy, midR, (startDeg * Math.PI) / 180, (endDeg * Math.PI) / 180, false);
      this.ctx.strokeStyle = this.highlightedSector === index ? KBM_WHEEL_HIGHLIGHT : KBM_WHEEL_SLICE;
      this.ctx.lineWidth = ringWidth;
      this.ctx.lineCap = 'butt';
      this.ctx.stroke();
    }

    this.ctx.beginPath();
    this.ctx.arc(cx, cy, Math.max(1, r - 0.5), 0, Math.PI * 2);
    this.ctx.strokeStyle = KBM_HIGHLIGHT;
    this.ctx.lineWidth = 0.75;
    this.ctx.stroke();

    this.ctx.beginPath();
    this.ctx.arc(cx, cy, cancel, 0, Math.PI * 2);
    this.ctx.fillStyle = KBM_GLASS;
    this.ctx.fill();
    this.ctx.strokeStyle = '#99FFFFFF';
    this.ctx.lineWidth = 0.75;
    this.ctx.stroke();

    const d: number = 4;
    this.ctx.beginPath();
    this.ctx.moveTo(cx - d, cy - d);
    this.ctx.lineTo(cx + d, cy + d);
    this.ctx.moveTo(cx - d, cy + d);
    this.ctx.lineTo(cx + d, cy - d);
    this.ctx.strokeStyle = '#FFFFFFFF';
    this.ctx.lineWidth = 1.5;
    this.ctx.lineCap = 'round';
    this.ctx.stroke();
  }

  private sectorLabel(sector: KbmWheelSector): string {
    if (sector.binding !== null && !sector.binding.isEmpty()) {
      const text: string = sector.binding.compactDisplayText();
      if (text.trim().length > 0) {
        return text;
      }
    }
    return '·';
  }

  private sectorFontSize(label: string): number {
    const base: number = label.length <= 3 ? 11 : label.length <= 6 ? 9.5 : 8;
    return base * this.control.scale;
  }

  private sectorOffsetX(index: number): number {
    const angle: number = (Math.PI * index) / 3;
    const distance: number = (this.wheelRadiusVp + WHEEL_CANCEL_RADIUS_VP) / 2;
    return distance * Math.sin(angle);
  }

  private sectorOffsetY(index: number): number {
    const angle: number = (Math.PI * index) / 3;
    const distance: number = (this.wheelRadiusVp + WHEEL_CANCEL_RADIUS_VP) / 2;
    return distance * -Math.cos(angle);
  }

  build() {
    if (this.isOpen) {
      Stack({ alignContent: Alignment.Center }) {
        Canvas(this.ctx)
          .width(this.wheelRadiusVp * 2)
          .height(this.wheelRadiusVp * 2)
          .onReady((): void => {
            this.canvasReady = true;
            this.drawWheel();
          })
          .hitTestBehavior(HitTestMode.None)

        ForEach(
          this.sectors,
          (sector: KbmWheelSector): void => {
            Text(this.sectorLabel(sector))
              .fontSize(this.sectorFontSize(this.sectorLabel(sector)))
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.Center)
              .width(this.wheelRadiusVp * 0.53)
              .height(this.wheelRadiusVp * 0.32)
              .translate({
                x: this.sectorOffsetX(sector.index),
                y: this.sectorOffsetY(sector.index),
              })
              .hitTestBehavior(HitTestMode.None)
          },
          (sector: KbmWheelSector): string => `${this.control.id}_s_${sector.index}`,
        )
      }
      .width(this.wheelRadiusVp * 2)
      .height(this.wheelRadiusVp * 2)
      .hitTestBehavior(HitTestMode.None)
    } else {
      Stack({ alignContent: Alignment.Center }) {
        Text('★')
          .fontSize(23 * this.control.scale)
          .fontColor('#FFFFFFFF')
          .hitTestBehavior(HitTestMode.None)
      }
      .width(this.diameterVp)
      .height(this.diameterVp)
      .borderRadius(this.diameterVp / 2)
      .backgroundColor(KBM_GLASS)
      .border({ width: 0.75, color: KBM_HIGHLIGHT })
      .hitTestBehavior(HitTestMode.None)
    }
  }
}


/**
 * Live Virtual Keyboard & Mouse (KBM) overlay.
 * Renders Rust `input_surface` KBM snapshots (or binds a `testing: true` preview surface in Test Mode)
 * and provides the magnetic-snapping cursor-unlock pill.
 */
@ComponentV2
export struct VirtualKbmOverlay {
  @Param profile: KbmProfile = VirtualKbmTemplates.defaultProfile();
  @Param isPortrait: boolean = false;
  @Param pillPos: KbmPillPos | null = null;
  @Param gyroActive: boolean = false;
  @Param store: RcAppStore | null = null;
  @Param liveSnapshot: KbmOverlaySnapshot | null = null;
  @Param haptics: VirtualKbmHapticsPlayer | null = null;
  @Param backdrop: GlassBackdrop | null = null;
  @Param isTesting: boolean = false;
  @Event onPillPosChange: (pos: KbmPillPos) => void = () => {};
  @Event onToggleManualCursorUnlock: () => void = () => {};
  @Event onCursorUnlockedChange: (unlocked: boolean) => void = () => {};
  @Event onOpenEditor: () => void = () => {};
  @Event onHaptic: (level: KbmControlHaptic, cue?: KbmHapticCue) => void = () => {};

  @Local private innerW: number = 0;
  @Local private innerH: number = 0;
  @Local private localSnapshot: KbmOverlaySnapshot = new KbmOverlaySnapshot();
  @Local private pillW: number = 0;
  @Local private pillH: number = PILL_HEIGHT_VP;
  @Local private pillDragging: boolean = false;
  @Local private pillDragX: number = 0;
  @Local private pillDragY: number = 0;
  @Local private pillIdleFaded: boolean = false;
  private pillStartX: number = 0;
  private pillStartY: number = 0;
  private pillTouchId: number | null = null;
  private pillDownWindowX: number = 0;
  private pillDownWindowY: number = 0;
  private pillMovedPastSlop: boolean = false;
  private pillDragArmed: boolean = false;
  private pillLongPressTimer: number | null = null;
  private pillIdleTimer: number | null = null;
  private testingTickTimer: number | null = null;
  private lastTestingClockMs: number = 0;
  private lastCursorUnlocked: boolean = false;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get snapshot(): KbmOverlaySnapshot {
    return !this.isTesting && this.liveSnapshot !== null ? this.liveSnapshot : this.localSnapshot;
  }

  @Computed
  get activeControls(): KbmControl[] {
    return this.profile.layouts.forOrientation(this.isPortrait);
  }

  @Computed
  get showCursorPill(): boolean {
    return this.profile.cameraMode !== KbmCameraMode.PASSTHROUGH;
  }

  @Monitor('profile', 'isPortrait', 'isTesting')
  onConfigChanged(): void {
    this.syncTestingSurface();
  }

  @Monitor('liveSnapshot')
  onLiveSnapshotChanged(): void {
    if (!this.isTesting) {
      this.syncUnlockedState();
    }
  }

  aboutToAppear(): void {
    this.syncTestingSurface();
    this.schedulePillIdleFade();
  }

  aboutToDisappear(): void {
    this.clearPillTimers();
    this.clearTestingTimer();
    if (this.isTesting && this.store !== null && this.store.getActiveSessionToken() > 0) {
      this.store.bindInputSurface(null);
    }
  }

  private clearPillTimers(): void {
    if (this.pillLongPressTimer !== null) {
      clearTimeout(this.pillLongPressTimer);
      this.pillLongPressTimer = null;
    }
    if (this.pillIdleTimer !== null) {
      clearTimeout(this.pillIdleTimer);
      this.pillIdleTimer = null;
    }
  }

  private clearTestingTimer(): void {
    if (this.testingTickTimer !== null) {
      clearTimeout(this.testingTickTimer);
      this.testingTickTimer = null;
    }
  }

  private nextTestingClockMs(rawMs: number): number {
    const candidate = Math.max(0, Math.trunc(rawMs));
    this.lastTestingClockMs = candidate >= this.lastTestingClockMs ? candidate : this.lastTestingClockMs;
    return this.lastTestingClockMs;
  }

  private schedulePillIdleFade(): void {
    if (this.pillIdleTimer !== null) {
      clearTimeout(this.pillIdleTimer);
      this.pillIdleTimer = null;
    }
    this.pillIdleFaded = false;
    if (!this.snapshot.effectiveCursorUnlocked && !this.pillDragging) {
      this.pillIdleTimer = setTimeout((): void => {
        this.pillIdleTimer = null;
        if (!this.snapshot.effectiveCursorUnlocked && !this.pillDragging) {
          this.pillIdleFaded = true;
        }
      }, PILL_IDLE_FADE_MS);
    }
  }

  private playLightHaptic(): void {
    if (this.haptics !== null) {
      this.haptics.play(KbmControlHaptic.LIGHT, KbmHapticCue.KEY_CLICK);
    } else {
      this.onHaptic(KbmControlHaptic.LIGHT, KbmHapticCue.KEY_CLICK);
    }
  }

  private syncUnlockedState(): void {
    const unlocked: boolean = this.snapshot.effectiveCursorUnlocked;
    if (unlocked !== this.lastCursorUnlocked) {
      this.lastCursorUnlocked = unlocked;
      this.onCursorUnlockedChange(unlocked);
      this.schedulePillIdleFade();
    }
  }

  private syncTestingSurface(): void {
    if (!this.isTesting || this.store === null || this.store.getActiveSessionToken() <= 0 || this.innerW <= 0 || this.innerH <= 0) {
      return;
    }
    this.clearTestingTimer();
    this.lastTestingClockMs = 0;
    this.store.bindInputSurface({
      view: {
        size: { x: this.innerW, y: this.innerH },
        video: { x: this.innerW, y: this.innerH },
        zoom: 1,
        pan: { x: 0, y: 0 },
        ime_lift_y: 0,
        cursor: { x: 0.5, y: 0.5 },
        precision_hover: false,
      },
      mode: 'direct',
      density: 1,
      slop: 8,
      pinch_slop: 8,
      profile: kbmProfileToRust(this.profile),
      testing: true,
    });
    this.refreshTestingSnapshot();
  }

  private refreshTestingSnapshot(): void {
    if (!this.isTesting || this.store === null || this.store.getActiveSessionToken() <= 0) {
      return;
    }
    const snapshot = this.store.inputSurfaceSnapshot();
    if (snapshot) {
      this.localSnapshot = kbmOverlaySnapshotFromRust(snapshot);
      this.syncUnlockedState();
    }
  }

  private tickTestingSurface(nowMs: number): void {
    if (!this.isTesting || this.store === null || this.store.getActiveSessionToken() <= 0) {
      return;
    }
    this.clearTestingTimer();
    const effects = this.store.tickFrame(nowMs);
    if (effects.status === 0) {
      const level = kbmHapticFromNativeCue(effects.hapticsCue);
      if (level !== KbmControlHaptic.OFF) {
        if (this.haptics !== null) {
          this.haptics.playPreview(level, KbmHapticCue.KEY_CLICK);
        } else {
          this.onHaptic(level, KbmHapticCue.KEY_CLICK);
        }
      }
      if (effects.nextDeadlineMs > 0) {
        const delayMs = Math.max(1, effects.nextDeadlineMs - nowMs);
        this.testingTickTimer = setTimeout((): void => {
          this.testingTickTimer = null;
          this.tickTestingSurface(this.nextTestingClockMs(Date.now()));
        }, delayMs);
      }
    }
    this.refreshTestingSnapshot();
  }

  private handleTestingTouch(event: TouchEvent): void {
    if (!this.isTesting || this.store === null || this.store.getActiveSessionToken() <= 0 || this.innerW <= 0 || this.innerH <= 0) {
      return;
    }
    const nowMs = this.nextTestingClockMs(Date.now());
    const words: number[] = [];
    const seenIds: Set<number> = new Set<number>();
    const appendTouch = (touch: TouchObject, phase: number): void => {
      if (words.length >= TOUCH_WIRE_MAX_WORDS || seenIds.has(touch.id)) {
        return;
      }
      seenIds.add(touch.id);
      const nx = Math.round(clampVal(touch.x / this.innerW, 0, 1) * 65535);
      const ny = Math.round(clampVal(touch.y / this.innerH, 0, 1) * 65535);
      words.push(...encodeTouchContact(touch.id, phase | RC_LOCAL_SURFACE_PHASE, nx, ny));
    };
    const phaseOf = (t: TouchType): number => {
      if (t === TouchType.Down) return 1;
      if (t === TouchType.Move) return 2;
      if (t === TouchType.Up) return 3;
      return 4;
    };
    for (let i = 0; i < event.changedTouches.length; i++) {
      const ch = event.changedTouches[i];
      appendTouch(ch, phaseOf(ch.type));
    }
    for (let i = 0; i < event.touches.length; i++) {
      const t = event.touches[i];
      if (t.type !== TouchType.Up && t.type !== TouchType.Cancel) {
        appendTouch(t, 2);
      }
    }
    if (words.length > 0) {
      this.store.feedLocalTouch(words, nowMs);
      this.tickTestingSurface(nowMs);
    }
  }

  private resolveControlCenter(control: KbmControl): [number, number] {
    if (
      control.type === KbmControlType.STICK &&
      this.snapshot.pressedControlIds.has(control.id) &&
      this.snapshot.stickCenterPx !== null
    ) {
      return this.snapshot.stickCenterPx;
    }
    if (
      control.type === KbmControlType.WHEEL &&
      this.snapshot.expandedWheelControlId === control.id &&
      this.snapshot.wheelCenterPx !== null
    ) {
      return this.snapshot.wheelCenterPx;
    }
    const radius: number = (baseDiameterDp(control) * control.scale) / 2;
    const clamped: [number, number] = clampControlPercent(control.x, control.y, radius, this.innerW, this.innerH);
    return [(clamped[0] / 100) * this.innerW, (clamped[1] / 100) * this.innerH];
  }

  private pillOffset(): [number, number] {
    if (this.pillDragging) {
      return [this.pillDragX, this.pillDragY];
    }
    return resolveOverlayPillOffset(
      this.pillPos,
      this.innerW,
      this.innerH,
      this.pillW,
      this.pillH,
      this.isPortrait,
    );
  }

  private handlePillTouch(event: TouchEvent): void {
    event.stopPropagation();
    if (event.changedTouches.length === 0) {
      return;
    }
    for (let i = 0; i < event.changedTouches.length; i++) {
      const touch: TouchObject = event.changedTouches[i];
      if (touch.type === TouchType.Down) {
        if (this.pillTouchId !== null) {
          continue;
        }
        this.pillTouchId = touch.id;
        this.pillDownWindowX = touch.windowX;
        this.pillDownWindowY = touch.windowY;
        this.pillMovedPastSlop = false;
        this.pillDragArmed = false;
        this.schedulePillIdleFade();
        if (this.pillLongPressTimer !== null) {
          clearTimeout(this.pillLongPressTimer);
        }
        const activeTouchId: number = touch.id;
        this.pillLongPressTimer = setTimeout((): void => {
          this.pillLongPressTimer = null;
          if (this.pillTouchId === activeTouchId && !this.pillMovedPastSlop) {
            const cur: [number, number] = resolveOverlayPillOffset(
              this.pillPos,
              this.innerW,
              this.innerH,
              this.pillW,
              this.pillH,
              this.isPortrait,
            );
            this.pillStartX = cur[0];
            this.pillStartY = cur[1];
            this.pillDragX = cur[0];
            this.pillDragY = cur[1];
            this.pillDragArmed = true;
            this.pillDragging = true;
            this.pillIdleFaded = false;
            this.playLightHaptic();
          }
        }, PILL_LONG_PRESS_MS);
      } else if (touch.type === TouchType.Move && touch.id === this.pillTouchId) {
        const dx: number = touch.windowX - this.pillDownWindowX;
        const dy: number = touch.windowY - this.pillDownWindowY;
        if (!this.pillDragArmed) {
          if (Math.hypot(dx, dy) >= PILL_TAP_SLOP_VP) {
            this.pillMovedPastSlop = true;
            if (this.pillLongPressTimer !== null) {
              clearTimeout(this.pillLongPressTimer);
              this.pillLongPressTimer = null;
            }
          }
        } else {
          const maxX: number = Math.max(0, this.innerW - this.pillW);
          const maxY: number = Math.max(0, this.innerH - this.pillH);
          this.pillDragX = clampVal(this.pillStartX + dx, 0, maxX);
          this.pillDragY = clampVal(this.pillStartY + dy, 0, maxY);
        }
      } else if (touch.type === TouchType.Up && touch.id === this.pillTouchId) {
        if (this.pillLongPressTimer !== null) {
          clearTimeout(this.pillLongPressTimer);
          this.pillLongPressTimer = null;
        }
        const wasDragging: boolean = this.pillDragArmed;
        const movedPastSlop: boolean = this.pillMovedPastSlop;
        this.pillTouchId = null;
        this.pillDragArmed = false;
        this.pillMovedPastSlop = false;
        if (wasDragging) {
          const snapped: KbmPillPos = snapOverlayPillPos(
            this.pillDragX,
            this.pillDragY,
            this.innerW,
            this.innerH,
            this.pillW,
            this.pillH,
          );
          this.getUIContext().animateTo(
            MotionParams.capsuleSnap(),
            (): void => {
              this.pillDragging = false;
            },
          );
          this.onPillPosChange(snapped);
        } else if (!movedPastSlop) {
          if (this.isTesting && this.store !== null && this.store.getActiveSessionToken() > 0) {
            const nowMs = this.nextTestingClockMs(Date.now());
            this.store.dispatchJson(JSON.stringify({
              op: 'input_surface_cursor',
              token: this.store.getActiveSessionToken(),
              now_ms: nowMs,
              action: 'toggle',
            }));
            this.refreshTestingSnapshot();
          }
          this.playLightHaptic();
          this.onToggleManualCursorUnlock();
        }
        this.schedulePillIdleFade();
      } else if (touch.type === TouchType.Cancel && touch.id === this.pillTouchId) {
        if (this.pillLongPressTimer !== null) {
          clearTimeout(this.pillLongPressTimer);
          this.pillLongPressTimer = null;
        }
        this.pillTouchId = null;
        this.pillDragArmed = false;
        this.pillMovedPastSlop = false;
        this.pillDragging = false;
        this.schedulePillIdleFade();
      }
    }
  }

  @Builder
  private renderControl(control: KbmControl) {
    if (control.type === KbmControlType.KEY || control.type === KbmControlType.FIRE_AIM) {
      KbmOverlayButton({
        control: control,
        pressed: this.snapshot.pressedControlIds.has(control.id),
        toggled: this.snapshot.activeToggleIds.has(control.id),
      })
        .position({
          x: this.resolveControlCenter(control)[0],
          y: this.resolveControlCenter(control)[1],
        })
        .markAnchor({ x: '50%', y: '50%' })
    } else if (control.type === KbmControlType.LOOK_ORB) {
      KbmOverlayLookOrb({
        control: control,
        active: this.snapshot.pressedControlIds.has(control.id),
      })
        .position({
          x: this.resolveControlCenter(control)[0],
          y: this.resolveControlCenter(control)[1],
        })
        .markAnchor({ x: '50%', y: '50%' })
    } else if (control.type === KbmControlType.STICK) {
      KbmOverlayStick({
        control: control,
        active: this.snapshot.pressedControlIds.has(control.id),
        offsetX: this.snapshot.pressedControlIds.has(control.id) ? this.snapshot.stickKnobOffsetPx[0] : 0,
        offsetY: this.snapshot.pressedControlIds.has(control.id) ? this.snapshot.stickKnobOffsetPx[1] : 0,
      })
        .position({
          x: this.resolveControlCenter(control)[0],
          y: this.resolveControlCenter(control)[1],
        })
        .markAnchor({ x: '50%', y: '50%' })
    } else if (control.type === KbmControlType.WHEEL) {
      KbmOverlayWheel({
        control: control,
        isOpen: this.snapshot.expandedWheelControlId === control.id,
        highlightedSector:
          this.snapshot.expandedWheelControlId === control.id
            ? this.snapshot.wheelHighlightSector
            : null,
      })
        .position({
          x: this.resolveControlCenter(control)[0],
          y: this.resolveControlCenter(control)[1],
        })
        .markAnchor({ x: '50%', y: '50%' })
    }
  }

  @Builder
  private renderCursorUnlockPill() {
    Row({ space: 6 }) {
      Text(
        this.snapshot.effectiveCursorUnlocked
          ? Texts.kbmRestoreKbm(this.env.isChinese)
          : Texts.kbmUnlockCursor(this.env.isChinese),
      )
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.snapshot.effectiveCursorUnlocked ? '#FF16181E' : '#FFFFFFFF')
        .maxLines(1)

      if (this.gyroActive) {
        Text('G')
          .fontSize(9)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.snapshot.effectiveCursorUnlocked ? '#FF0A84FF' : '#FF5AC8FA')
      }
    }
    .height(PILL_HEIGHT_VP)
    .padding({ left: 12, right: 12 })
    .alignItems(VerticalAlign.Center)
    .borderRadius(RcRadii.pill)
    .backgroundColor(this.snapshot.effectiveCursorUnlocked ? '#FFFFFFFF' : KBM_PILL_GLASS)
    .border({
      width: 0.75,
      color: this.snapshot.effectiveCursorUnlocked ? '#FFFFFFFF' : KBM_HIGHLIGHT,
    })
    .opacity(
      this.pillW <= 0
        ? 0
        : (this.snapshot.effectiveCursorUnlocked || this.pillDragging || !this.pillIdleFaded ? 1 : 0.45),
    )
    .animation({ duration: 220, curve: Curve.EaseInOut })
    .scale({ x: this.pillDragging ? 1.06 : 1, y: this.pillDragging ? 1.06 : 1 })
    .animation({ duration: 140, curve: Curve.EaseInOut })
    .position({
      x: this.pillOffset()[0],
      y: this.pillOffset()[1],
    })
    .hitTestBehavior(HitTestMode.Block)
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      const w: number = Number(newArea.width);
      const h: number = Number(newArea.height);
      if (Number.isFinite(w) && w > 0 && w !== this.pillW) {
        this.pillW = w;
      }
      if (Number.isFinite(h) && h > 0 && h !== this.pillH) {
        this.pillH = h;
      }
    })
    .onTouch((event: TouchEvent): void => {
      this.handlePillTouch(event);
    })
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.innerW > 0 && this.innerH > 0) {
          Stack({ alignContent: Alignment.TopStart }) {
            ForEach(
              this.activeControls,
              (control: KbmControl): void => {
                if (this.snapshot.expandedWheelControlId !== control.id) {
                  this.renderControl(control)
                }
              },
              (control: KbmControl): string =>
                `${this.isPortrait ? 'p' : 'l'}|${Math.round(this.innerW)}x${Math.round(this.innerH)}|${control.id}|${control.x}|${control.y}|${control.scale}|${control.triggerMode}|${control.turboRateHz}|${kbmEditorControlLabel(control)}`,
            )

            ForEach(
              this.activeControls,
              (control: KbmControl): void => {
                if (this.snapshot.expandedWheelControlId === control.id) {
                  this.renderControl(control)
                }
              },
              (control: KbmControl): string => `open_wheel_${control.id}`,
            )
          }
          .width(this.innerW)
          .height(this.innerH)
          .opacity(this.snapshot.effectiveCursorUnlocked ? 0 : this.profile.opacity)
          .animation({ duration: 140, curve: Curve.EaseInOut })
          .hitTestBehavior(HitTestMode.None)

          if (this.showCursorPill) {
            this.renderCursorUnlockPill()
          }
        }
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(this.isTesting ? HitTestMode.Default : HitTestMode.None)
      .onAreaChange((_oldArea: Area, newArea: Area): void => {
        const w: number = Number(newArea.width);
        const h: number = Number(newArea.height);
        if (Number.isFinite(w) && Number.isFinite(h) && (w !== this.innerW || h !== this.innerH)) {
          this.innerW = w;
          this.innerH = h;
          this.syncTestingSurface();
        }
      })
      .onTouch((event: TouchEvent): void => {
        if (this.isTesting) {
          this.handleTestingTouch(event);
        }
      })
    }
    .width('100%')
    .height('100%')
    .padding({
      top: this.env.safeTop,
      bottom: this.env.safeBottom,
      left: this.env.safeLeft,
      right: this.env.safeRight,
    })
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
