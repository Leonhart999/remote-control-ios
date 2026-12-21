import * as core from 'libentry.so';
import { easeMicro, MOTION_FAST_MS } from '../Motion';
import { normalized } from '../Remote';
import { PenInput } from '../HardwareInput';

const FOLD_SCROLL_STEP_Y = 10;
const FOLD_SCROLL_STEP_X = 14;
const FOLD_SCROLL_WHEEL_UNIT = 48;

@Component
export struct FoldPad {
  @Prop en: boolean = false;
  onDown: () => void = () => {};
  onTapUp: () => void = () => { core.button(0, false); };
  @Prop relativeMouse: boolean = false;
  @State private drawing: boolean = false;
  @State private pressing: boolean = false;
  private padWidth: number = 1;
  private padHeight: number = 1;
  private lastX: number = 0;
  private lastY: number = 0;
  private x: number = 32768;
  private y: number = 32768;
  private finger: number = -1;
  private pressedAt: number = 0;
  private moved: number = 0;
  private maxFingers: number = 0;
  private twoFingerLastMidX: number = 0;
  private twoFingerLastMidY: number = 0;
  private twoFingerMoved: number = 0;
  private scrollAccumX: number = 0;
  private scrollAccumY: number = 0;
  private pen: PenInput = new PenInput(core.sendPen);
  @State private eraser: boolean = false;

  private cancel(): void {
    this.pen.cancel();
    this.finger = -1;
    this.maxFingers = 0;
    this.moved = 0;
    this.twoFingerMoved = 0;
    this.scrollAccumX = 0;
    this.scrollAccumY = 0;
    this.pressing = false;
  }

  aboutToDisappear(): void { this.cancel(); }

  private touch(evt: TouchEvent): void {
    if (evt.type === TouchType.Cancel) {
      this.cancel();
      return;
    }
    if (this.drawing && evt.touches.length > 1) {
      this.cancel();
      return;
    }
    if (evt.changedTouches.length === 0) return;

    const fingerCount = evt.touches.length;
    const p = evt.changedTouches[0];

    if (evt.type === TouchType.Down) {
      this.pressing = true;
      if (fingerCount > this.maxFingers) this.maxFingers = fingerCount;
      if (fingerCount === 1) {
        this.onDown();
        this.finger = p.id;
        this.lastX = p.x;
        this.lastY = p.y;
        this.pressedAt = Date.now();
        this.moved = 0;
        this.twoFingerMoved = 0;
        this.scrollAccumX = 0;
        this.scrollAccumY = 0;
        if (!this.relativeMouse) {
          const storedX = AppStorage.get<number>('rcCursorX');
          const storedY = AppStorage.get<number>('rcCursorY');
          if (storedX !== undefined && storedX >= 0) this.x = storedX;
          if (storedY !== undefined && storedY >= 0) this.y = storedY;
        }
      } else if (fingerCount === 2 && !this.drawing) {
        const a = evt.touches[0];
        const b = evt.touches[1];
        this.twoFingerLastMidX = (a.x + b.x) / 2;
        this.twoFingerLastMidY = (a.y + b.y) / 2;
        this.twoFingerMoved = 0;
        this.scrollAccumX = 0;
        this.scrollAccumY = 0;
        return;
      } else if (!this.drawing) {
        return;
      }
    }

    if (this.drawing) {
      if (this.finger !== p.id) return;
      const up = evt.type === TouchType.Up;
      this.x = normalized(p.x, this.padWidth);
      this.y = normalized(p.y, this.padHeight);
      this.pen.sample(up ? 3 : (evt.type === TouchType.Down ? 1 : 2), p.id, this.x, this.y,
        evt.sourceTool === SourceTool.Pen ? evt.pressure : 0.5, evt.tiltX || 0, evt.tiltY || 0, this.eraser);
      if (up) {
        this.finger = -1;
        this.maxFingers = 0;
        this.pressing = false;
      }
      return;
    }

    if (evt.type === TouchType.Move) {
      if (fingerCount === 2 && this.maxFingers === 2) {
        const a = evt.touches[0];
        const b = evt.touches[1];
        const midX = (a.x + b.x) / 2;
        const midY = (a.y + b.y) / 2;
        const dMidX = midX - this.twoFingerLastMidX;
        const dMidY = midY - this.twoFingerLastMidY;
        this.twoFingerLastMidX = midX;
        this.twoFingerLastMidY = midY;
        this.twoFingerMoved += Math.abs(dMidX) + Math.abs(dMidY);
        this.scrollAccumY += dMidY;
        this.scrollAccumX += dMidX;
        if (Math.abs(this.scrollAccumY) >= FOLD_SCROLL_STEP_Y) {
          const ticks = Math.trunc(this.scrollAccumY / FOLD_SCROLL_STEP_Y);
          this.scrollAccumY -= ticks * FOLD_SCROLL_STEP_Y;
          core.wheel(ticks * FOLD_SCROLL_WHEEL_UNIT, false);
        }
        if (Math.abs(this.scrollAccumX) >= FOLD_SCROLL_STEP_X) {
          const ticks = Math.trunc(this.scrollAccumX / FOLD_SCROLL_STEP_X);
          this.scrollAccumX -= ticks * FOLD_SCROLL_STEP_X;
          core.wheel(-ticks * FOLD_SCROLL_WHEEL_UNIT, true);
        }
        return;
      }

      if (fingerCount === 1 && this.maxFingers === 1 && this.finger === p.id) {
        const dx = p.x - this.lastX;
        const dy = p.y - this.lastY;
        this.lastX = p.x;
        this.lastY = p.y;
        this.moved += Math.abs(dx) + Math.abs(dy);
        if (this.relativeMouse) {
          const rdx = Math.round(dx * 1.6);
          const rdy = Math.round(dy * 1.6);
          if (rdx !== 0 || rdy !== 0) core.mouseDelta(rdx, rdy);
        } else {
          this.x = Math.max(0, Math.min(65535, this.x + Math.round(dx * 65535 / this.padWidth)));
          this.y = Math.max(0, Math.min(65535, this.y + Math.round(dy * 65535 / this.padHeight)));
          core.move(this.x, this.y);
        }
      }
      return;
    }

    if (evt.type === TouchType.Up) {
      const remaining = fingerCount - evt.changedTouches.length;
      if (remaining > 0) return;

      const elapsed = Date.now() - this.pressedAt;
      if (this.maxFingers === 1 && this.moved < 8 && elapsed < 360) {
        core.button(0, true);
        this.onTapUp();
      } else if (this.maxFingers === 2 && this.twoFingerMoved < 16 && elapsed < 340) {
        core.button(1, true);
        core.button(1, false);
      }

      this.finger = -1;
      this.maxFingers = 0;
      this.moved = 0;
      this.twoFingerMoved = 0;
      this.scrollAccumX = 0;
      this.scrollAccumY = 0;
      this.pressing = false;
    }
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 12 }) {
        Text(this.drawing ? (this.en ? 'Pen tablet' : '手写板') : (this.en ? 'Touchpad' : '触控板'))
          .fontColor('#D6DCE8').layoutWeight(1)
        if (this.drawing) {
          Button(this.eraser ? (this.en ? 'Eraser' : '橡皮擦') : (this.en ? 'Pen' : '画笔'))
            .fontSize(14).backgroundColor('#2C313E').onClick(() => { this.eraser = !this.eraser; })
        }
        Button(this.drawing ? (this.en ? 'Touchpad' : '切换触控板') : (this.en ? 'Pen tablet' : '切换手写板'))
          .fontSize(14).backgroundColor('#2C313E').onClick(() => { this.cancel(); this.drawing = !this.drawing; })
      }.width('100%')
      Column().id('fold-pad').width('100%').layoutWeight(1).borderRadius(18)
        .backgroundColor(this.pressing ? '#2B3244' : '#222735')
        .border({ color: this.pressing ? '#75FFFFFF' : '#45FFFFFF', width: this.pressing ? 1.5 : 1 })
        .animation({ duration: MOTION_FAST_MS, curve: easeMicro() })
        .onAreaChange((_old: Area, a: Area) => { this.padWidth = Math.max(1, Number(a.width)); this.padHeight = Math.max(1, Number(a.height)); })
        .onTouch((event: TouchEvent) => this.touch(event))
    }.width('100%').height('100%').padding(12)
  }
}
