import {
  GDRIVER_FAILED,
  GDRIVER_INSTALLING,
  GDRIVER_NOT_INSTALLED,
  GDRIVER_UNKNOWN,
  GP_A,
  GP_B,
  GP_BACK,
  GP_DPAD_DOWN,
  GP_DPAD_LEFT,
  GP_DPAD_RIGHT,
  GP_DPAD_UP,
  GP_LB,
  GP_LTHUMB,
  GP_RB,
  GP_RTHUMB,
  GP_START,
  GP_X,
  GP_Y,
  HapticLevel,
} from '../model/Models';
import { GamepadNormalizer } from '../input/GamepadMap';
import {
  ControlPlacement,
  GAMEPAD_CONTROL_IDS,
  GamepadControlId,
  gamepadControlLabel,
  HAPTIC_LEVEL_ENTRIES,
  VirtualGamepadLayoutConfig,
} from '../input/VirtualGamepadLayout';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { RcStrings, stringsFor } from './AppStrings';
import { FloatingGlass, LiquidRowPillButton } from './DesignSystem';
import { GlassBackdrop } from './GlassBackdrop';
import { MotionParams } from './Motion';
import { DarkRcPalette, RcRadii } from './Theme';

const ALL_GAMEPAD_BUTTONS_MASK: number =
  GP_A |
  GP_B |
  GP_X |
  GP_Y |
  GP_LB |
  GP_RB |
  GP_BACK |
  GP_START |
  GP_LTHUMB |
  GP_RTHUMB |
  GP_DPAD_UP |
  GP_DPAD_DOWN |
  GP_DPAD_LEFT |
  GP_DPAD_RIGHT;

function clampNum(value: number, min: number, max: number): number {
  if (value < min) {
    return min;
  }
  if (value > max) {
    return max;
  }
  return value;
}

function withArgbAlpha(argbHex: string, alphaHex: string): string {
  if (argbHex.length === 9 && argbHex.startsWith('#')) {
    return `#${alphaHex}${argbHex.substring(3)}`;
  }
  return argbHex;
}

function hapticTierLabel(isZh: boolean, level: HapticLevel): string {
  switch (level) {
    case HapticLevel.OFF:
      return isZh ? '无' : 'Off';
    case HapticLevel.LIGHT:
      return isZh ? '轻' : 'Light';
    case HapticLevel.MEDIUM:
      return isZh ? '中' : 'Med';
    case HapticLevel.STRONG:
      return isZh ? '强' : 'Strong';
  }
}

function claimChangedTouches(
  event: TouchEvent,
  onClaimTouch: (id: number, claimed: boolean) => void,
): void {
  for (let i = 0; i < event.changedTouches.length; i++) {
    const ch = event.changedTouches[i];
    if (ch.type === TouchType.Down) {
      onClaimTouch(ch.id, true);
    } else if (ch.type === TouchType.Up || ch.type === TouchType.Cancel) {
      onClaimTouch(ch.id, false);
    }
  }
}

function updateButtonPressed(
  event: TouchEvent,
  activePointerIds: Set<number>,
): boolean {
  for (let i = 0; i < event.changedTouches.length; i++) {
    const ch = event.changedTouches[i];
    if (ch.type === TouchType.Down) {
      activePointerIds.add(ch.id);
    } else if (ch.type === TouchType.Up || ch.type === TouchType.Cancel) {
      activePointerIds.delete(ch.id);
    }
  }
  return activePointerIds.size > 0;
}

@ComponentV2
export struct GamepadDriverBanner {
  @Param status: number = GDRIVER_UNKNOWN;
  @Param errorMsg: string = '';
  @Param backdrop: GlassBackdrop | null = null;
  @Event onInstall: () => void = () => {};
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};
  @Event onClaimTouch: (id: number, claimed: boolean) => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get isZh(): boolean {
    return this.env.effectiveLang === 'zh';
  }

  private statusText(): string {
    if (this.status === GDRIVER_INSTALLING) {
      return this.isZh ? '正在安装虚拟手柄驱动…' : 'Installing virtual gamepad driver…';
    }
    if (this.status === GDRIVER_FAILED) {
      if (this.errorMsg.length > 0) {
        return this.isZh ? `手柄驱动安装失败：${this.errorMsg}` : `Gamepad driver failed: ${this.errorMsg}`;
      }
      return this.isZh ? '虚拟手柄驱动安装失败' : 'Virtual gamepad driver install failed';
    }
    return this.isZh ? '被控端尚未安装 ViGEm 手柄驱动' : 'Host needs ViGEm virtual gamepad driver';
  }

  build() {
    if (
      this.status === GDRIVER_NOT_INSTALLED ||
      this.status === GDRIVER_INSTALLING ||
      this.status === GDRIVER_FAILED
    ) {
      Column() {
        FloatingGlass({
          cornerRadius: RcRadii.pill,
          darkOverlay: true,
          backdrop: this.backdrop ?? undefined,
        }) {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
              .fontSize(15)
              .fontColor([this.status === GDRIVER_FAILED ? DarkRcPalette.red : DarkRcPalette.warn])
              .accessibilityLevel('no')

            Text(this.statusText())
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(DarkRcPalette.label)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.status !== GDRIVER_INSTALLING) {
              LiquidRowPillButton({
                text: this.isZh ? '一键安装' : 'Install',
                primary: true,
                darkOverlay: true,
                onAction: () => this.onInstall(),
                onHaptic: () => this.onHaptic(),
              })
            }

            Button('✕', { type: ButtonType.Circle })
              .stateEffect(false)
              .focusable(false)
              .width(30)
              .height(30)
              .padding(0)
              .fontSize(14)
              .fontColor(DarkRcPalette.label2)
              .backgroundColor(DarkRcPalette.bgField)
              .accessibilityText(this.strings.close)
              .onClick((): void => this.onDismiss())
          }
          .padding({ left: 14, right: 10, top: 8, bottom: 8 })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('86%')
      .constraintSize({ maxWidth: 460 })
      .hitTestBehavior(HitTestMode.Default)
      .onTouch((event: TouchEvent): void => {
        event.stopPropagation();
        claimChangedTouches(event, this.onClaimTouch);
      })
    }
  }
}

@ComponentV2
struct EditorCenterGuides {
  @Param guideW: number = 0;
  @Param guideH: number = 0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  @Monitor('guideW', 'guideH')
  onGuideSizeChange(): void {
    this.drawGuides();
  }

  private drawGuides(): void {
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
    ctx.save();
    ctx.setLineDash([10, 10]);

    ctx.beginPath();
    ctx.strokeStyle = 'rgba(90, 200, 250, 0.267)';
    ctx.lineWidth = 1.5;
    ctx.moveTo(w / 2, 0);
    ctx.lineTo(w / 2, h);
    ctx.stroke();

    ctx.beginPath();
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.20)';
    ctx.lineWidth = 1;
    ctx.moveTo(0, h / 2);
    ctx.lineTo(w, h / 2);
    ctx.stroke();

    ctx.restore();
  }

  build() {
    Canvas(this.ctx)
      .width(this.guideW)
      .height(this.guideH)
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)
      .onReady((): void => {
        this.ready = true;
        this.drawGuides();
      })
      .onAreaChange((): void => {
        this.drawGuides();
      })
  }
}

@ComponentV2
struct GamepadEditorChip {
  @Param label: string = '';
  @Param active: boolean = false;
  @Event onAction: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(this.label)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFFFF')
        .maxLines(1)
    }
    .padding({ left: 9, right: 9, top: 5, bottom: 5 })
    .borderRadius(999)
    .backgroundColor(this.active ? '#4434C759' : '#22FFFFFF')
    .border({
      width: 1,
      color: this.active ? '#AA34C759' : '#38FFFFFF',
    })
    .onClick((): void => {
      this.onAction();
    })
  }
}

@ComponentV2
struct VirtualShoulderButton {
  @Param label: string = '';
  @Param widthVp: number = 62;
  @Param heightVp: number = 34;
  @Param disabled: boolean = false;
  @Event onPressChange: (pressed: boolean) => void = () => {};
  @Event onClaimTouch: (id: number, claimed: boolean) => void = () => {};

  @Local private pressed: boolean = false;
  private readonly activePointerIds: Set<number> = new Set<number>();

  @Monitor('disabled')
  onDisabledChange(): void {
    if (this.disabled) {
      this.releaseAllTouches();
    }
  }

  aboutToDisappear(): void {
    this.releaseAllTouches();
  }

  private releaseAllTouches(): void {
    this.activePointerIds.forEach((id: number): void => {
      this.onClaimTouch(id, false);
    });
    this.activePointerIds.clear();
    if (this.pressed) {
      this.pressed = false;
      this.onPressChange(false);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(this.label)
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFFFF')
        .hitTestBehavior(HitTestMode.None)
    }
    .width(this.widthVp)
    .height(this.heightVp)
    .borderRadius(10)
    .backgroundColor(this.pressed ? '#AA0A84FF' : '#66141418')
    .border({
      width: 1,
      color: this.pressed ? '#CC5AC8FA' : '#44FFFFFF',
    })
    .scale({ x: this.pressed ? 0.94 : 1, y: this.pressed ? 0.94 : 1 })
    .hitTestBehavior(this.disabled ? HitTestMode.None : HitTestMode.Block)
    .onTouch((event: TouchEvent): void => {
      if (this.disabled) {
        return;
      }
      event.stopPropagation();
      claimChangedTouches(event, this.onClaimTouch);
      const nextPressed: boolean = updateButtonPressed(event, this.activePointerIds);
      if (nextPressed !== this.pressed) {
        this.pressed = nextPressed;
        this.onPressChange(nextPressed);
      }
    })
  }
}

@ComponentV2
struct VirtualThumbButton {
  @Param label: string = '';
  @Param sizeVp: number = 44;
  @Param disabled: boolean = false;
  @Event onPressChange: (pressed: boolean) => void = () => {};
  @Event onClaimTouch: (id: number, claimed: boolean) => void = () => {};

  @Local private pressed: boolean = false;
  private readonly activePointerIds: Set<number> = new Set<number>();

  @Monitor('disabled')
  onDisabledChange(): void {
    if (this.disabled) {
      this.releaseAllTouches();
    }
  }

  aboutToDisappear(): void {
    this.releaseAllTouches();
  }

  private releaseAllTouches(): void {
    this.activePointerIds.forEach((id: number): void => {
      this.onClaimTouch(id, false);
    });
    this.activePointerIds.clear();
    if (this.pressed) {
      this.pressed = false;
      this.onPressChange(false);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(this.label)
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFFFF')
        .hitTestBehavior(HitTestMode.None)
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .borderRadius(this.sizeVp / 2)
    .backgroundColor(this.pressed ? '#AA0A84FF' : '#66141418')
    .border({
      width: 1,
      color: this.pressed ? '#CC5AC8FA' : '#44FFFFFF',
    })
    .scale({ x: this.pressed ? 0.92 : 1, y: this.pressed ? 0.92 : 1 })
    .hitTestBehavior(this.disabled ? HitTestMode.None : HitTestMode.Block)
    .onTouch((event: TouchEvent): void => {
      if (this.disabled) {
        return;
      }
      event.stopPropagation();
      claimChangedTouches(event, this.onClaimTouch);
      const nextPressed: boolean = updateButtonPressed(event, this.activePointerIds);
      if (nextPressed !== this.pressed) {
        this.pressed = nextPressed;
        this.onPressChange(nextPressed);
      }
    })
  }
}

@ComponentV2
struct VirtualPillButton {
  @Param label: string = '';
  @Param disabled: boolean = false;
  @Event onPressChange: (pressed: boolean) => void = () => {};
  @Event onClaimTouch: (id: number, claimed: boolean) => void = () => {};

  @Local private pressed: boolean = false;
  private readonly activePointerIds: Set<number> = new Set<number>();

  @Monitor('disabled')
  onDisabledChange(): void {
    if (this.disabled) {
      this.releaseAllTouches();
    }
  }

  aboutToDisappear(): void {
    this.releaseAllTouches();
  }

  private releaseAllTouches(): void {
    this.activePointerIds.forEach((id: number): void => {
      this.onClaimTouch(id, false);
    });
    this.activePointerIds.clear();
    if (this.pressed) {
      this.pressed = false;
      this.onPressChange(false);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(this.label)
        .fontSize(10)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFFFF')
        .maxLines(1)
        .hitTestBehavior(HitTestMode.None)
    }
    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
    .borderRadius(999)
    .backgroundColor(this.pressed ? '#AA0A84FF' : '#66141418')
    .border({
      width: 1,
      color: this.pressed ? '#CC5AC8FA' : '#40FFFFFF',
    })
    .scale({ x: this.pressed ? 0.94 : 1, y: this.pressed ? 0.94 : 1 })
    .hitTestBehavior(this.disabled ? HitTestMode.None : HitTestMode.Block)
    .onTouch((event: TouchEvent): void => {
      if (this.disabled) {
        return;
      }
      event.stopPropagation();
      claimChangedTouches(event, this.onClaimTouch);
      const nextPressed: boolean = updateButtonPressed(event, this.activePointerIds);
      if (nextPressed !== this.pressed) {
        this.pressed = nextPressed;
        this.onPressChange(nextPressed);
      }
    })
  }
}

@ComponentV2
struct VirtualAnalogStick {
  @Param label: string = 'L';
  @Param sizeVp: number = 112;
  @Param disabled: boolean = false;
  @Event onAxisChange: (x: number, y: number) => void = () => {};
  @Event onEdgeHit: () => void = () => {};
  @Event onClaimTouch: (id: number, claimed: boolean) => void = () => {};

  @Local private active: boolean = false;
  @Local private knobX: number = 0;
  @Local private knobY: number = 0;
  private activePointerId: number = -1;
  private hitEdge: boolean = false;

  @Monitor('disabled')
  onDisabledChange(): void {
    if (this.disabled) {
      this.forceResetImmediate();
    }
  }

  aboutToDisappear(): void {
    this.forceResetImmediate();
  }

  private forceResetImmediate(): void {
    const hadActive: boolean = this.active || this.activePointerId >= 0 || this.knobX !== 0 || this.knobY !== 0;
    if (this.activePointerId >= 0) {
      this.onClaimTouch(this.activePointerId, false);
    }
    this.activePointerId = -1;
    this.hitEdge = false;
    this.active = false;
    this.knobX = 0;
    this.knobY = 0;
    if (hadActive) {
      this.onAxisChange(0, 0);
    }
  }

  private updateFromLocal(localX: number, localY: number): void {
    const radius: number = this.sizeVp / 2;
    const knobRadius: number = radius * 0.38;
    const maxTravel: number = Math.max(1, radius - knobRadius);
    let dx: number = localX - radius;
    let dy: number = localY - radius;
    const dist: number = Math.hypot(dx, dy);
    const ratio: number = clampNum(dist / maxTravel, 0, 1.5);
    if (ratio >= 0.95 && !this.hitEdge) {
      this.hitEdge = true;
      this.onEdgeHit();
    } else if (ratio < 0.80 && this.hitEdge) {
      this.hitEdge = false;
    }
    if (dist > maxTravel && dist > 0) {
      const scale: number = maxTravel / dist;
      dx *= scale;
      dy *= scale;
    }
    this.knobX = dx;
    this.knobY = dy;
    const normX: number = clampNum(dx / maxTravel, -1, 1);
    const normY: number = clampNum(dy / maxTravel, -1, 1);
    this.onAxisChange(
      GamepadNormalizer.normalizeStickAxis(normX, false),
      GamepadNormalizer.normalizeStickAxis(normY, true),
    );
  }

  private resetStick(): void {
    this.active = false;
    this.activePointerId = -1;
    this.hitEdge = false;
    this.getUIContext().animateTo(
      MotionParams.capsuleSnap(),
      (): void => {
        this.knobX = 0;
        this.knobY = 0;
      },
    );
    this.onAxisChange(0, 0);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Circle({ width: this.sizeVp, height: this.sizeVp })
        .fill('#55141418')
        .stroke(this.active ? '#995AC8FA' : '#44FFFFFF')
        .strokeWidth(1.5)
        .hitTestBehavior(HitTestMode.None)

      Circle({ width: this.sizeVp * 0.38, height: this.sizeVp * 0.38 })
        .fill(this.active ? '#CC0A84FF' : '#88FFFFFF')
        .translate({ x: this.knobX, y: this.knobY })
        .hitTestBehavior(HitTestMode.None)

      Text(this.label)
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.active ? '#FFFFFFFF' : '#99141418')
        .hitTestBehavior(HitTestMode.None)
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .hitTestBehavior(this.disabled ? HitTestMode.None : HitTestMode.Block)
    .onTouch((event: TouchEvent): void => {
      if (this.disabled) {
        return;
      }
      event.stopPropagation();
      claimChangedTouches(event, this.onClaimTouch);
      for (let i = 0; i < event.changedTouches.length; i++) {
        const touch = event.changedTouches[i];
        if (touch.type === TouchType.Down && this.activePointerId < 0) {
          this.activePointerId = touch.id;
          this.active = true;
          this.hitEdge = false;
          this.updateFromLocal(touch.x, touch.y);
        } else if (touch.id === this.activePointerId) {
          if (touch.type === TouchType.Move) {
            this.updateFromLocal(touch.x, touch.y);
          } else if (touch.type === TouchType.Up || touch.type === TouchType.Cancel) {
            this.resetStick();
          }
        }
      }
    })
  }
}

@ComponentV2
struct VirtualDpadCluster {
  @Param sizeVp: number = 112;
  @Param disabled: boolean = false;
  @Event onDirectionChange: (mask: number, prevMask: number) => void = () => {};
  @Event onClaimTouch: (id: number, claimed: boolean) => void = () => {};

  @Local private activeMask: number = 0;
  private activePointerId: number = -1;

  @Monitor('disabled')
  onDisabledChange(): void {
    if (this.disabled) {
      this.releaseAllTouches();
    }
  }

  aboutToDisappear(): void {
    this.releaseAllTouches();
  }

  private releaseAllTouches(): void {
    if (this.activePointerId >= 0) {
      this.onClaimTouch(this.activePointerId, false);
      this.activePointerId = -1;
    }
    if (this.activeMask !== 0) {
      this.setMask(0);
    }
  }

  private maskForPoint(localX: number, localY: number): number {
    const center: number = this.sizeVp / 2;
    const dx: number = localX - center;
    const dy: number = localY - center;
    const deadZone: number = this.sizeVp * 0.14;
    if (Math.hypot(dx, dy) < deadZone) {
      return 0;
    }
    const angle: number = (Math.atan2(dy, dx) * 180) / Math.PI;
    let mask: number = 0;
    if (angle >= -157.5 && angle <= -22.5) {
      mask |= GP_DPAD_UP;
    }
    if (angle >= 22.5 && angle <= 157.5) {
      mask |= GP_DPAD_DOWN;
    }
    if (angle >= -67.5 && angle <= 67.5) {
      mask |= GP_DPAD_RIGHT;
    }
    if (angle >= 112.5 || angle <= -112.5) {
      mask |= GP_DPAD_LEFT;
    }
    return mask;
  }

  private setMask(next: number): void {
    if (next === this.activeMask) {
      return;
    }
    const prev: number = this.activeMask;
    this.activeMask = next;
    this.onDirectionChange(next, prev);
  }

  @Builder
  private dpadArm(symbol: string, bit: number) {
    Stack({ alignContent: Alignment.Center }) {
      Text(symbol)
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFFFF')
        .hitTestBehavior(HitTestMode.None)
    }
    .width(36)
    .height(36)
    .borderRadius(8)
    .backgroundColor((this.activeMask & bit) !== 0 ? '#AA0A84FF' : '#66141418')
    .border({
      width: 1,
      color: (this.activeMask & bit) !== 0 ? '#CC5AC8FA' : '#40FFFFFF',
    })
    .hitTestBehavior(HitTestMode.None)
  }

  build() {
    Column({ space: 2 }) {
      this.dpadArm('▲', GP_DPAD_UP)
      Row({ space: 2 }) {
        this.dpadArm('◀', GP_DPAD_LEFT)
        Blank().width(36).height(36).hitTestBehavior(HitTestMode.None)
        this.dpadArm('▶', GP_DPAD_RIGHT)
      }
      this.dpadArm('▼', GP_DPAD_DOWN)
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .hitTestBehavior(this.disabled ? HitTestMode.None : HitTestMode.Block)
    .onTouch((event: TouchEvent): void => {
      if (this.disabled) {
        return;
      }
      event.stopPropagation();
      claimChangedTouches(event, this.onClaimTouch);
      for (let i = 0; i < event.changedTouches.length; i++) {
        const touch = event.changedTouches[i];
        if (touch.type === TouchType.Down && this.activePointerId < 0) {
          this.activePointerId = touch.id;
          this.setMask(this.maskForPoint(touch.x, touch.y));
        } else if (touch.id === this.activePointerId) {
          if (touch.type === TouchType.Move) {
            this.setMask(this.maskForPoint(touch.x, touch.y));
          } else if (touch.type === TouchType.Up || touch.type === TouchType.Cancel) {
            this.activePointerId = -1;
            this.setMask(0);
          }
        }
      }
    })
  }
}

@ComponentV2
struct VirtualFaceButton {
  @Param label: string = 'A';
  @Param accentColor: string = '#FF34C759';
  @Param sizeVp: number = 44;
  @Param disabled: boolean = false;
  @Event onPressChange: (pressed: boolean) => void = () => {};
  @Event onClaimTouch: (id: number, claimed: boolean) => void = () => {};

  @Local private pressed: boolean = false;
  private readonly activePointerIds: Set<number> = new Set<number>();

  @Monitor('disabled')
  onDisabledChange(): void {
    if (this.disabled) {
      this.releaseAllTouches();
    }
  }

  aboutToDisappear(): void {
    this.releaseAllTouches();
  }

  private releaseAllTouches(): void {
    this.activePointerIds.forEach((id: number): void => {
      this.onClaimTouch(id, false);
    });
    this.activePointerIds.clear();
    if (this.pressed) {
      this.pressed = false;
      this.onPressChange(false);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(this.label)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pressed ? '#FFFFFFFF' : this.accentColor)
        .hitTestBehavior(HitTestMode.None)
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .borderRadius(this.sizeVp / 2)
    .backgroundColor(this.pressed ? withArgbAlpha(this.accentColor, 'D1') : '#66141418')
    .border({
      width: 1.5,
      color: this.pressed ? this.accentColor : withArgbAlpha(this.accentColor, 'A6'),
    })
    .scale({ x: this.pressed ? 0.91 : 1, y: this.pressed ? 0.91 : 1 })
    .hitTestBehavior(this.disabled ? HitTestMode.None : HitTestMode.Block)
    .onTouch((event: TouchEvent): void => {
      if (this.disabled) {
        return;
      }
      event.stopPropagation();
      claimChangedTouches(event, this.onClaimTouch);
      const nextPressed: boolean = updateButtonPressed(event, this.activePointerIds);
      if (nextPressed !== this.pressed) {
        this.pressed = nextPressed;
        this.onPressChange(nextPressed);
      }
    })
  }
}

@ComponentV2
struct VirtualAbxyCluster {
  @Param sizeVp: number = 138;
  @Param disabled: boolean = false;
  @Event onFaceButton: (mask: number, pressed: boolean) => void = () => {};
  @Event onClaimTouch: (id: number, claimed: boolean) => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      VirtualFaceButton({
        label: 'Y',
        accentColor: '#FFFFC107',
        sizeVp: 44,
        disabled: this.disabled,
        onPressChange: (pressed: boolean): void => this.onFaceButton(GP_Y, pressed),
        onClaimTouch: (id: number, claimed: boolean): void => this.onClaimTouch(id, claimed),
      })
        .align(Alignment.Top)

      VirtualFaceButton({
        label: 'X',
        accentColor: '#FF4DA3FF',
        sizeVp: 44,
        disabled: this.disabled,
        onPressChange: (pressed: boolean): void => this.onFaceButton(GP_X, pressed),
        onClaimTouch: (id: number, claimed: boolean): void => this.onClaimTouch(id, claimed),
      })
        .align(Alignment.Start)

      VirtualFaceButton({
        label: 'B',
        accentColor: '#FFFF5252',
        sizeVp: 44,
        disabled: this.disabled,
        onPressChange: (pressed: boolean): void => this.onFaceButton(GP_B, pressed),
        onClaimTouch: (id: number, claimed: boolean): void => this.onClaimTouch(id, claimed),
      })
        .align(Alignment.End)

      VirtualFaceButton({
        label: 'A',
        accentColor: '#FF34C759',
        sizeVp: 44,
        disabled: this.disabled,
        onPressChange: (pressed: boolean): void => this.onFaceButton(GP_A, pressed),
        onClaimTouch: (id: number, claimed: boolean): void => this.onClaimTouch(id, claimed),
      })
        .align(Alignment.Bottom)
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .hitTestBehavior(HitTestMode.None)
  }
}

/**
 * Full-screen virtual Xbox gamepad overlay with live multi-touch input and drag/scale/haptic layout editor.
 * Takes explicit @Param data and @Event callbacks (zero direct RcAppStore dependency).
 */
@ComponentV2
export struct VirtualGamepadOverlay {
  @Param layout: VirtualGamepadLayoutConfig = VirtualGamepadLayoutConfig.defaultFor(false);
  @Param editing: boolean = false;
  @Param backdrop: GlassBackdrop | null = null;
  @Event onButton: (mask: number, pressed: boolean) => void = () => {};
  @Event onLeftTrigger: (value: number) => void = () => {};
  @Event onRightTrigger: (value: number) => void = () => {};
  @Event onLeftStick: (x: number, y: number) => void = () => {};
  @Event onRightStick: (x: number, y: number) => void = () => {};
  @Event onLayoutChange: (next: VirtualGamepadLayoutConfig) => void = () => {};
  @Event onExitEdit: () => void = () => {};
  @Event onHaptic: (level: HapticLevel, preview?: boolean) => void = () => {};
  @Event onClaimTouch: (id: number, claimed: boolean) => void = () => {};

  @Local private innerW: number = 0;
  @Local private innerH: number = 0;
  @Local private selectedId: GamepadControlId = GamepadControlId.LEFT_STICK;
  @Local private testing: boolean = false;
  @Local private draggingId: GamepadControlId | null = null;
  @Local private draft: VirtualGamepadLayoutConfig = VirtualGamepadLayoutConfig.defaultFor(false);
  @Local private draftInitialized: boolean = false;
  private draftPending: boolean = false;
  private dragStartX: number = 0;
  private dragStartY: number = 0;
  private readonly claimedTouchIds: Set<number> = new Set<number>();
  private env: WindowEnvStore = windowEnv;
  private readonly controlIds: GamepadControlId[] = Array.from(GAMEPAD_CONTROL_IDS);
  private readonly hapticLevels: HapticLevel[] = Array.from(HAPTIC_LEVEL_ENTRIES);

  aboutToAppear(): void {
    this.draft = this.layout;
    this.draftPending = false;
    this.draftInitialized = true;
  }

  aboutToDisappear(): void {
    this.commitLayout();
    this.clearInputs();
  }

  @Monitor('layout')
  onLayoutParamChange(): void {
    if (this.draggingId === null) {
      this.draft = this.layout;
      this.draftPending = false;
      this.draftInitialized = true;
    }
  }

  @Monitor('editing')
  onEditingChange(): void {
    if (!this.editing) {
      this.testing = false;
      this.draggingId = null;
      this.commitLayout();
    }
    this.clearInputs();
  }

  @Monitor('testing')
  onTestingChange(): void {
    this.draggingId = null;
    this.clearInputs();
  }

  @Computed
  get activeLayout(): VirtualGamepadLayoutConfig {
    return this.draftInitialized ? this.draft : this.layout;
  }

  @Computed
  get editDragMode(): boolean {
    return this.editing && !this.testing;
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get isZh(): boolean {
    return this.env.effectiveLang === 'zh';
  }

  @Computed
  get selectedPlacement(): ControlPlacement {
    return this.activeLayout.placement(this.selectedId);
  }

  private previewLayout(next: VirtualGamepadLayoutConfig): void {
    this.draft = next;
    this.draftInitialized = true;
    this.draftPending = true;
  }

  private commitLayout(): void {
    if (this.draftPending) {
      this.draftPending = false;
      this.onLayoutChange(this.draft);
    }
  }

  private updateLayoutImmediate(next: VirtualGamepadLayoutConfig): void {
    this.draft = next;
    this.draftInitialized = true;
    this.draftPending = false;
    this.onLayoutChange(next);
  }

  private handleClaimTouch(id: number, claimed: boolean): void {
    if (claimed) {
      this.claimedTouchIds.add(id);
    } else {
      this.claimedTouchIds.delete(id);
    }
    this.onClaimTouch(id, claimed);
  }

  private clearInputs(): void {
    this.claimedTouchIds.forEach((id: number): void => {
      this.onClaimTouch(id, false);
    });
    this.claimedTouchIds.clear();
    this.onButton(ALL_GAMEPAD_BUTTONS_MASK, false);
    this.onLeftTrigger(0);
    this.onRightTrigger(0);
    this.onLeftStick(0, 0);
    this.onRightStick(0, 0);
  }

  private fireControlHaptic(id: GamepadControlId): void {
    const level: HapticLevel = this.activeLayout.placement(id).hapticLevel;
    if (level !== HapticLevel.OFF) {
      this.onHaptic(level, false);
    }
  }

  private emitButtonWithHaptic(id: GamepadControlId, mask: number, pressed: boolean): void {
    if (pressed) {
      this.fireControlHaptic(id);
    }
    if (!this.editing) {
      this.onButton(mask, pressed);
    }
  }

  private handleDpadMaskChange(nextMask: number, prevMask: number): void {
    const dirs: number[] = [GP_DPAD_UP, GP_DPAD_DOWN, GP_DPAD_LEFT, GP_DPAD_RIGHT];
    let anyPressed: boolean = false;
    for (let i = 0; i < dirs.length; i++) {
      const bit: number = dirs[i];
      const wasOn: boolean = (prevMask & bit) !== 0;
      const isOn: boolean = (nextMask & bit) !== 0;
      if (!wasOn && isOn) {
        anyPressed = true;
        if (!this.editing) {
          this.onButton(bit, true);
        }
      } else if (wasOn && !isOn) {
        if (!this.editing) {
          this.onButton(bit, false);
        }
      }
    }
    if (anyPressed) {
      this.fireControlHaptic(GamepadControlId.DPAD);
    }
  }

  private effectiveAlphaFor(id: GamepadControlId): number {
    if (!this.editDragMode) {
      return this.activeLayout.alpha;
    }
    if (this.draggingId === id) {
      return 1.0;
    }
    if (!this.activeLayout.placement(id).visible) {
      return 0.28;
    }
    return Math.max(this.activeLayout.alpha, 0.65);
  }

  private visualScaleFor(id: GamepadControlId): number {
    const baseScale: number = this.activeLayout.placement(id).scale;
    if (this.editDragMode && this.draggingId === id) {
      return baseScale * 1.06;
    }
    return baseScale;
  }

  @Builder
  private renderControlBody(id: GamepadControlId) {
    if (id === GamepadControlId.LEFT_SHOULDERS) {
      Row({ space: 8 }) {
        VirtualShoulderButton({
          label: 'LT',
          widthVp: 62,
          heightVp: 34,
          disabled: this.editDragMode,
          onPressChange: (pressed: boolean): void => {
            if (pressed) {
              this.fireControlHaptic(GamepadControlId.LEFT_SHOULDERS);
            }
            if (!this.editing) {
              this.onLeftTrigger(pressed ? 255 : 0);
            }
          },
          onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
        })
        VirtualShoulderButton({
          label: 'LB',
          widthVp: 62,
          heightVp: 34,
          disabled: this.editDragMode,
          onPressChange: (pressed: boolean): void =>
            this.emitButtonWithHaptic(GamepadControlId.LEFT_SHOULDERS, GP_LB, pressed),
          onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
        })
      }
      .alignItems(VerticalAlign.Center)
    } else if (id === GamepadControlId.RIGHT_SHOULDERS) {
      Row({ space: 8 }) {
        VirtualShoulderButton({
          label: 'RB',
          widthVp: 62,
          heightVp: 34,
          disabled: this.editDragMode,
          onPressChange: (pressed: boolean): void =>
            this.emitButtonWithHaptic(GamepadControlId.RIGHT_SHOULDERS, GP_RB, pressed),
          onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
        })
        VirtualShoulderButton({
          label: 'RT',
          widthVp: 62,
          heightVp: 34,
          disabled: this.editDragMode,
          onPressChange: (pressed: boolean): void => {
            if (pressed) {
              this.fireControlHaptic(GamepadControlId.RIGHT_SHOULDERS);
            }
            if (!this.editing) {
              this.onRightTrigger(pressed ? 255 : 0);
            }
          },
          onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
        })
      }
      .alignItems(VerticalAlign.Center)
    } else if (id === GamepadControlId.L3) {
      VirtualThumbButton({
        label: 'L3',
        sizeVp: 44,
        disabled: this.editDragMode,
        onPressChange: (pressed: boolean): void => this.emitButtonWithHaptic(GamepadControlId.L3, GP_LTHUMB, pressed),
        onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
      })
    } else if (id === GamepadControlId.R3) {
      VirtualThumbButton({
        label: 'R3',
        sizeVp: 44,
        disabled: this.editDragMode,
        onPressChange: (pressed: boolean): void => this.emitButtonWithHaptic(GamepadControlId.R3, GP_RTHUMB, pressed),
        onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
      })
    } else if (id === GamepadControlId.MENU_KEYS) {
      Row({ space: 12 }) {
        VirtualPillButton({
          label: 'BACK',
          disabled: this.editDragMode,
          onPressChange: (pressed: boolean): void =>
            this.emitButtonWithHaptic(GamepadControlId.MENU_KEYS, GP_BACK, pressed),
          onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
        })
        VirtualPillButton({
          label: 'START',
          disabled: this.editDragMode,
          onPressChange: (pressed: boolean): void =>
            this.emitButtonWithHaptic(GamepadControlId.MENU_KEYS, GP_START, pressed),
          onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
        })
      }
      .alignItems(VerticalAlign.Center)
    } else if (id === GamepadControlId.LEFT_STICK) {
      VirtualAnalogStick({
        label: 'L',
        sizeVp: 112,
        disabled: this.editDragMode,
        onAxisChange: (x: number, y: number): void => {
          if (!this.editing) {
            this.onLeftStick(x, y);
          }
        },
        onEdgeHit: (): void => this.fireControlHaptic(GamepadControlId.LEFT_STICK),
        onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
      })
    } else if (id === GamepadControlId.RIGHT_STICK) {
      VirtualAnalogStick({
        label: 'R',
        sizeVp: 104,
        disabled: this.editDragMode,
        onAxisChange: (x: number, y: number): void => {
          if (!this.editing) {
            this.onRightStick(x, y);
          }
        },
        onEdgeHit: (): void => this.fireControlHaptic(GamepadControlId.RIGHT_STICK),
        onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
      })
    } else if (id === GamepadControlId.DPAD) {
      VirtualDpadCluster({
        sizeVp: 112,
        disabled: this.editDragMode,
        onDirectionChange: (nextMask: number, prevMask: number): void => this.handleDpadMaskChange(nextMask, prevMask),
        onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
      })
    } else if (id === GamepadControlId.ABXY) {
      VirtualAbxyCluster({
        sizeVp: 138,
        disabled: this.editDragMode,
        onFaceButton: (mask: number, pressed: boolean): void =>
          this.emitButtonWithHaptic(GamepadControlId.ABXY, mask, pressed),
        onClaimTouch: (touchId: number, claimed: boolean): void => this.handleClaimTouch(touchId, claimed),
      })
    }
  }

  @Builder
  private renderEditableAnchor(id: GamepadControlId) {
    if (this.editDragMode) {
      Stack({ alignContent: Alignment.Center }) {
        Stack({ alignContent: Alignment.Center }) {
          this.renderControlBody(id)
        }
        .opacity(this.effectiveAlphaFor(id))
        .hitTestBehavior(HitTestMode.None)

        if (!this.activeLayout.placement(id).visible) {
          Stack({ alignContent: Alignment.Center }) {
            Text(this.isZh ? '已隐藏' : 'Hidden')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFFFF')
              .hitTestBehavior(HitTestMode.None)
          }
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
          .backgroundColor('#CC141418')
          .hitTestBehavior(HitTestMode.None)
        }
      }
      .padding(4)
      .borderRadius(14)
      .backgroundColor(
        this.draggingId === id
          ? '#3C5AC8FA'
          : (this.selectedId === id ? '#280A84FF' : '#18000000'),
      )
      .border({
        width: this.draggingId === id ? 2.5 : (this.selectedId === id ? 2 : 1),
        color: this.draggingId === id
          ? '#FF5AC8FA'
          : (this.selectedId === id ? '#FF0A84FF' : '#55FFFFFF'),
      })
      .scale({
        x: this.visualScaleFor(id),
        y: this.visualScaleFor(id),
      })
      .position({
        x: this.activeLayout.placement(id).x * this.innerW,
        y: this.activeLayout.placement(id).y * this.innerH,
      })
      .markAnchor({ x: '50%', y: '50%' })
      .onClick((): void => {
        this.selectedId = id;
        this.onHaptic(HapticLevel.LIGHT, false);
      })
      .gesture(
        PanGesture({ fingers: 1, distance: 1 })
          .onActionStart((): void => {
            this.selectedId = id;
            this.draggingId = id;
            const p: ControlPlacement = this.activeLayout.placement(id);
            this.dragStartX = p.x;
            this.dragStartY = p.y;
            this.onHaptic(HapticLevel.LIGHT, false);
          })
          .onActionUpdate((event: GestureEvent): void => {
            if (this.innerW <= 0 || this.innerH <= 0) {
              return;
            }
            const p: ControlPlacement = this.activeLayout.placement(id);
            const scaledHalfW: number = Math.min(0.5, (Number(event.target.area.width) * p.scale) / (2 * this.innerW));
            const scaledHalfH: number = Math.min(0.5, (Number(event.target.area.height) * p.scale) / (2 * this.innerH));
            const nx: number = clampNum(this.dragStartX + event.offsetX / this.innerW, scaledHalfW, 1 - scaledHalfW);
            const ny: number = clampNum(this.dragStartY + event.offsetY / this.innerH, scaledHalfH, 1 - scaledHalfH);
            this.previewLayout(this.activeLayout.withControl(id, p.copy({ x: nx, y: ny })));
          })
          .onActionEnd((): void => {
            this.draggingId = null;
            this.commitLayout();
          })
          .onActionCancel((): void => {
            this.draggingId = null;
            this.commitLayout();
          }),
      )
    } else if (this.activeLayout.placement(id).visible) {
      Stack({ alignContent: Alignment.Center }) {
        this.renderControlBody(id)
      }
      .opacity(this.effectiveAlphaFor(id))
      .scale({
        x: this.visualScaleFor(id),
        y: this.visualScaleFor(id),
      })
      .position({
        x: this.activeLayout.placement(id).x * this.innerW,
        y: this.activeLayout.placement(id).y * this.innerH,
      })
      .markAnchor({ x: '50%', y: '50%' })
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  private renderEditToolbar() {
    Column() {
      FloatingGlass({
        cornerRadius: 18,
        darkOverlay: true,
        backdrop: this.backdrop ?? undefined,
      }) {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Text(
              this.testing
                ? (this.isZh ? '试用中 · 仅本地手感' : 'Testing · Local feel only')
                : gamepadControlLabel(this.selectedId, this.isZh),
            )
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.testing ? '#FFF5F5F7' : '#FF5AC8FA')
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            if (!this.testing) {
              GamepadEditorChip({
                label: this.selectedPlacement.visible
                  ? (this.isZh ? '显示中' : 'Shown')
                  : (this.isZh ? '已隐藏' : 'Hidden'),
                active: this.selectedPlacement.visible,
                onAction: (): void => {
                  this.updateLayoutImmediate(
                    this.activeLayout.withControl(
                      this.selectedId,
                      this.selectedPlacement.copy({ visible: !this.selectedPlacement.visible }),
                    ),
                  );
                  this.onHaptic(HapticLevel.LIGHT, false);
                },
              })

              GamepadEditorChip({
                label: this.isZh ? '重置' : 'Reset',
                active: false,
                onAction: (): void => {
                  this.updateLayoutImmediate(VirtualGamepadLayoutConfig.defaultFor(this.innerW < this.innerH));
                  this.onHaptic(HapticLevel.MEDIUM, false);
                },
              })
            }

            Stack({ alignContent: Alignment.Center }) {
              Text(
                this.testing
                  ? (this.isZh ? '返回编辑' : 'Edit')
                  : (this.isZh ? '试用' : 'Test'),
              )
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.testing ? '#FF141519' : '#FFFFFFFF')
                .maxLines(1)
            }
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(999)
            .backgroundColor(this.testing ? '#FFF5F5F7' : '#26FFFFFF')
            .border({
              width: 0.75,
              color: this.testing ? '#FFF5F5F7' : '#40FFFFFF',
            })
            .onClick((): void => {
              this.commitLayout();
              this.testing = !this.testing;
              this.onHaptic(HapticLevel.LIGHT, false);
            })

            Stack({ alignContent: Alignment.Center }) {
              Text(this.isZh ? '完成' : 'Done')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FF141519')
                .maxLines(1)
            }
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .borderRadius(999)
            .backgroundColor('#FFF5F5F7')
            .onClick((): void => {
              this.commitLayout();
              this.testing = false;
              this.onHaptic(HapticLevel.LIGHT, false);
              this.onExitEdit();
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (!this.testing) {
            Row({ space: 6 }) {
              Text(
                this.isZh
                  ? `大小 ${Math.round(this.selectedPlacement.scale * 100)}%`
                  : `Size ${Math.round(this.selectedPlacement.scale * 100)}%`,
              )
                .fontSize(11)
                .fontColor('#CCFFFFFF')
                .maxLines(1)

              Slider({
                value: this.selectedPlacement.scale,
                min: ControlPlacement.MIN_SCALE,
                max: ControlPlacement.MAX_SCALE,
                step: 0.05,
                style: SliderStyle.OutSet,
              })
                .layoutWeight(1)
                .trackColor('#38FFFFFF')
                .selectedColor('#FF0A84FF')
                .blockColor('#FFFFFFFF')
                .onChange((val: number, mode: SliderChangeMode): void => {
                  this.previewLayout(
                    this.activeLayout.withControl(
                      this.selectedId,
                      this.selectedPlacement.copy({ scale: val }),
                    ),
                  );
                  if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                    this.commitLayout();
                  }
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 5 }) {
              Text(this.isZh ? '震感' : 'Haptic')
                .fontSize(11)
                .fontColor('#BBFFFFFF')
                .maxLines(1)

              ForEach(
                this.hapticLevels,
                (level: HapticLevel): void => {
                  GamepadEditorChip({
                    label: hapticTierLabel(this.isZh, level),
                    active: this.selectedPlacement.hapticLevel === level,
                    onAction: (): void => {
                      this.updateLayoutImmediate(
                        this.activeLayout.withControl(
                          this.selectedId,
                          this.selectedPlacement.copy({ hapticLevel: level }),
                        ),
                      );
                      if (level !== HapticLevel.OFF) {
                        this.onHaptic(level, true);
                      }
                    },
                  })
                },
                (level: HapticLevel): string => level,
              )

              Blank().layoutWeight(1)

              GamepadEditorChip({
                label: this.isZh ? '全部应用' : 'Apply All',
                active: false,
                onAction: (): void => {
                  const level: HapticLevel = this.selectedPlacement.hapticLevel;
                  this.updateLayoutImmediate(this.activeLayout.withAllHaptics(level));
                  if (level !== HapticLevel.OFF) {
                    this.onHaptic(level, true);
                  }
                },
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(
              this.isZh
                ? '点按选中调大小与专属手感 · 拖动调位置 · 点「试用」实时测手感'
                : 'Tap to resize & customize feel · Drag to move · Tap Test to try feel live',
            )
              .fontSize(10.5)
              .fontColor('#99FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      }
    }
    .width('92%')
    .constraintSize({ maxWidth: 460 })
    .margin({ top: 56 })
    .hitTestBehavior(HitTestMode.Default)
    .onTouch((event: TouchEvent): void => {
      event.stopPropagation();
    })
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Top }) {
        if (this.editDragMode && this.innerW > 0 && this.innerH > 0) {
          EditorCenterGuides({
            guideW: this.innerW,
            guideH: this.innerH,
          })
        }

        if (this.innerW > 0 && this.innerH > 0) {
          ForEach(
            this.controlIds,
            (id: GamepadControlId): void => {
              this.renderEditableAnchor(id)
            },
            (id: GamepadControlId): string => id,
          )
        }

        if (this.editing) {
          Stack({ alignContent: Alignment.Top }) {
            this.renderEditToolbar()
          }
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.editDragMode ? '#5505060A' : Color.Transparent)
      .hitTestBehavior(
        this.editing || this.activeLayout.effectiveLockTouch ? HitTestMode.Default : HitTestMode.None,
      )
      .onTouch((event: TouchEvent): void => {
        if (this.editing || this.activeLayout.effectiveLockTouch) {
          event.stopPropagation();
        }
      })
      .onAreaChange((_oldArea: Area, newArea: Area): void => {
        const w: number = Number(newArea.width);
        const h: number = Number(newArea.height);
        if (Number.isFinite(w) && Number.isFinite(h) && (w !== this.innerW || h !== this.innerH)) {
          this.innerW = w;
          this.innerH = h;
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.activeLayout.pureGamepadMode ? Color.Black : Color.Transparent)
    .padding({
      top: this.env.safeTop,
      bottom: this.env.safeBottom,
      left: this.env.safeLeft,
      right: this.env.safeRight,
    })
    .hitTestBehavior(
      this.editing || this.activeLayout.effectiveLockTouch ? HitTestMode.Default : HitTestMode.None,
    )
  }
}
