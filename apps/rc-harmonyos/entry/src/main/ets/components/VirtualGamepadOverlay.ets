import * as core from 'libentry.so';
import { InputWindow } from '../InputWindow';
import {
  GP_A,
  GP_B,
  GP_BACK,
  GP_DPAD_DOWN,
  GP_DPAD_LEFT,
  GP_DPAD_RIGHT,
  GP_DPAD_UP,
  GP_GUIDE,
  GP_LB,
  GP_RB,
  GP_START,
  GP_X,
  GP_Y,
} from '../Remote';

@Component
struct VirtualStick {
  stickSize: number = 108;
  onStickMove: (ix: number, iy: number) => void = () => {};

  @State private knobX: number = 0;
  @State private knobY: number = 0;
  private lastIx: number = 0;
  private lastIy: number = 0;
  private finger: number = -1;

  private handleTouch(event: TouchEvent): void {
    if (event.type === TouchType.Cancel || event.type === TouchType.Up) {
      if (event.type === TouchType.Up && event.changedTouches.length > 0 &&
        !event.changedTouches.some((p: TouchObject) => p.id === this.finger)) return;
      this.finger = -1;
      if (this.lastIx !== 0 || this.lastIy !== 0) {
        this.lastIx = 0;
        this.lastIy = 0;
        this.knobX = 0;
        this.knobY = 0;
        this.onStickMove(0, 0);
      }
      return;
    }
    if (event.type === TouchType.Down && this.finger < 0 && event.changedTouches.length > 0) {
      this.finger = event.changedTouches[0].id;
    }
    if (this.finger < 0) return;
    const p = event.touches.find((point: TouchObject) => point.id === this.finger);
    if (!p) return;
    const half = this.stickSize / 2;
    let dx = (p.x - half) / half;
    let dy = -(p.y - half) / half;
    const mag = Math.hypot(dx, dy);
    if (mag > 1) {
      dx /= mag;
      dy /= mag;
    }
    const rawX = Math.round(dx * 32767);
    const rawY = Math.round(dy * 32767);
    const ix = Math.abs(rawX) >= 32512 ? (rawX > 0 ? 32767 : -32767) : (Math.round(rawX / 256) * 256);
    const iy = Math.abs(rawY) >= 32512 ? (rawY > 0 ? 32767 : -32767) : (Math.round(rawY / 256) * 256);
    if (ix === this.lastIx && iy === this.lastIy) return;
    this.lastIx = ix;
    this.lastIy = iy;
    this.knobX = (ix / 32767) * 32;
    this.knobY = -(iy / 32767) * 32;
    this.onStickMove(ix, iy);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Circle()
        .width(this.stickSize)
        .height(this.stickSize)
        .fill('#55181A24')
        .stroke('#55FFFFFF')
        .strokeWidth(1.5)
      Circle()
        .width(42)
        .height(42)
        .fill('#CCF5F5F7')
        .translate({ x: this.knobX, y: this.knobY })
    }
    .width(this.stickSize)
    .height(this.stickSize)
    .onTouch((e: TouchEvent) => { this.handleTouch(e); })
  }
}

@Component
export struct VirtualGamepadOverlay {
  onClose: () => void = () => {};

  @State private buttons: number = 0;
  @State private lt: number = 0;
  @State private rt: number = 0;
  private lx: number = 0;
  private ly: number = 0;
  private rx: number = 0;
  private ry: number = 0;
  private inputWindow: InputWindow = new InputWindow();
  private attached: boolean = false;
  private btnTouches: Map<number, Set<number>> = new Map<number, Set<number>>();
  private ltTouches: Set<number> = new Set<number>();
  private rtTouches: Set<number> = new Set<number>();
  @State private active: boolean = true;

  aboutToAppear(): void {
    this.inputWindow.watch(this.getUIContext().getWindowName(), (active: boolean) => {
      this.active = active;
      if (active) return;
      this.btnTouches.clear();
      this.ltTouches.clear();
      this.rtTouches.clear();
      this.detach();
      this.buttons = 0;
      this.lt = 0;
      this.rt = 0;
      this.lx = 0;
      this.ly = 0;
      this.rx = 0;
      this.ry = 0;
    });
  }

  aboutToDisappear(): void {
    this.inputWindow.close();
    this.detach();
  }

  private detach(): void {
    // An unused overlay must not unplug a newly active physical controller.
    if (!this.attached) return;
    this.attached = false;
    core.sendGamepadState(0, 0, 0, 0, 0, 0, 0, 0, 0);
  }

  private emit(): void {
    if (!this.inputWindow.active) return;
    this.attached = true;
    core.sendGamepadState(0, 1, this.buttons, this.lt, this.rt, this.lx, this.ly, this.rx, this.ry);
  }

  private setBit(mask: number, down: boolean): void {
    if (!this.inputWindow.active) return;
    const next = down ? (this.buttons | mask) : (this.buttons & ~mask);
    if (next !== this.buttons) {
      this.buttons = next;
      this.emit();
    }
  }

  private onLeftStickMove(ix: number, iy: number): void {
    if (!this.inputWindow.active || (this.lx === ix && this.ly === iy)) return;
    this.lx = ix;
    this.ly = iy;
    this.emit();
  }

  private onRightStickMove(ix: number, iy: number): void {
    if (!this.inputWindow.active || (this.rx === ix && this.ry === iy)) return;
    this.rx = ix;
    this.ry = iy;
    this.emit();
  }

  private handlePadTouch(mask: number, e: TouchEvent): void {
    let set = this.btnTouches.get(mask);
    if (!set) {
      set = new Set<number>();
      this.btnTouches.set(mask, set);
    }
    if (e.type === TouchType.Down) {
      for (const p of e.changedTouches) set.add(p.id);
      this.setBit(mask, set.size > 0);
    } else if (e.type === TouchType.Up) {
      for (const p of e.changedTouches) set.delete(p.id);
      this.setBit(mask, set.size > 0);
    } else if (e.type === TouchType.Cancel) {
      set.clear();
      this.setBit(mask, false);
    }
  }

  private handleTriggerTouch(isLeft: boolean, e: TouchEvent): void {
    const set = isLeft ? this.ltTouches : this.rtTouches;
    if (e.type === TouchType.Down) {
      for (const p of e.changedTouches) set.add(p.id);
    } else if (e.type === TouchType.Up) {
      for (const p of e.changedTouches) set.delete(p.id);
    } else if (e.type === TouchType.Cancel) {
      set.clear();
    } else {
      return;
    }
    if (!this.inputWindow.active) return;
    const val = set.size > 0 ? 255 : 0;
    if (isLeft) {
      if (this.lt === val) return;
      this.lt = val;
    } else {
      if (this.rt === val) return;
      this.rt = val;
    }
    this.emit();
  }

  @Builder
  padBtn(label: string, mask: number, w: number, h: number) {
    Text(label)
      .width(w)
      .height(h)
      .textAlign(TextAlign.Center)
      .fontSize(13)
      .fontWeight(FontWeight.Bold)
      .fontColor((this.buttons & mask) !== 0 ? '#141519' : '#F5F5F7')
      .backgroundColor((this.buttons & mask) !== 0 ? '#E6F5F5F7' : '#66181A24')
      .borderRadius(h / 2)
      .border({ width: 1, color: '#55FFFFFF' })
      .onTouch((e: TouchEvent) => { this.handlePadTouch(mask, e); })
  }

  @Builder
  triggerBtn(label: string, isLeft: boolean) {
    Text(label)
      .width(56)
      .height(34)
      .textAlign(TextAlign.Center)
      .fontSize(12.5)
      .fontWeight(FontWeight.Bold)
      .fontColor((isLeft ? this.lt : this.rt) > 0 ? '#141519' : '#F5F5F7')
      .backgroundColor((isLeft ? this.lt : this.rt) > 0 ? '#E630D158' : '#66181A24')
      .borderRadius(17)
      .border({ width: 1, color: '#55FFFFFF' })
      .onTouch((e: TouchEvent) => { this.handleTriggerTouch(isLeft, e); })
  }

  @Builder
  shoulders() {
    // Top bumpers & triggers + close
    Row() {
      Row({ space: 8 }) {
        this.triggerBtn('LT', true)
        this.padBtn('LB', GP_LB, 54, 34)
      }
      Blank()
      Row({ space: 8 }) {
        this.padBtn('Back', GP_BACK, 48, 30)
        this.padBtn('◎', GP_GUIDE, 34, 30)
        this.padBtn('Start', GP_START, 48, 30)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor(['#F5F5F7'])
        }
        .width(30)
        .height(30)
        .backgroundColor('#99FF453A')
        .onClick(() => { this.onClose(); })
      }
      Blank()
      Row({ space: 8 }) {
        this.padBtn('RB', GP_RB, 54, 34)
        this.triggerBtn('RT', false)
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 54 })
    .position({ x: 0, y: 0 })
  }

  @Builder
  sticks() {
    // Bottom sticks, D-Pad & ABXY
    Row() {
      Column({ space: 12 }) {
        // D-Pad
        Column({ space: 4 }) {
          this.padBtn('▲', GP_DPAD_UP, 40, 34)
          Row({ space: 28 }) {
            this.padBtn('◀', GP_DPAD_LEFT, 40, 34)
            this.padBtn('▶', GP_DPAD_RIGHT, 40, 34)
          }
          this.padBtn('▼', GP_DPAD_DOWN, 40, 34)
        }
        .alignItems(HorizontalAlign.Center)

        // Left Stick
        VirtualStick({
          stickSize: 108,
          onStickMove: (ix: number, iy: number) => { this.onLeftStickMove(ix, iy); },
        })
      }
      .alignItems(HorizontalAlign.Center)

      Blank()

      Column({ space: 12 }) {
        // ABXY
        Column({ space: 4 }) {
          this.padBtn('Y', GP_Y, 44, 44)
          Row({ space: 36 }) {
            this.padBtn('X', GP_X, 44, 44)
            this.padBtn('B', GP_B, 44, 44)
          }
          this.padBtn('A', GP_A, 44, 44)
        }
        .alignItems(HorizontalAlign.Center)

        // Right Stick
        VirtualStick({
          stickSize: 108,
          onStickMove: (ix: number, iy: number) => { this.onRightStickMove(ix, iy); },
        })
      }
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .padding({ left: 22, right: 22, bottom: 26 })
    .alignItems(VerticalAlign.Bottom)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.active) {
        this.shoulders()
        this.sticks()
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
