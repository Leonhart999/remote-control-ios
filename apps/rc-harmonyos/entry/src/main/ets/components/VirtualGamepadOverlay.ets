import * as core from 'libentry.so';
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
export struct VirtualGamepadOverlay {
  onClose: () => void = () => {};

  @State private buttons: number = 0;
  @State private lt: number = 0;
  @State private rt: number = 0;
  @State private lx: number = 0;
  @State private ly: number = 0;
  @State private rx: number = 0;
  @State private ry: number = 0;

  aboutToDisappear(): void {
    core.sendGamepadState(0, 0, 0, 0, 0, 0, 0, 0, 0);
  }

  private emit(): void {
    core.sendGamepadState(0, 1, this.buttons, this.lt, this.rt, this.lx, this.ly, this.rx, this.ry);
  }

  private setBit(mask: number, down: boolean): void {
    const next = down ? (this.buttons | mask) : (this.buttons & ~mask);
    if (next !== this.buttons) {
      this.buttons = next;
      this.emit();
    }
  }

  private handleStick(isLeft: boolean, event: TouchEvent, size: number): void {
    if (event.type === TouchType.Up || event.type === TouchType.Cancel || event.touches.length === 0) {
      if (isLeft) { this.lx = 0; this.ly = 0; }
      else { this.rx = 0; this.ry = 0; }
      this.emit();
      return;
    }
    const p = event.touches[0];
    const half = size / 2;
    const dx = Math.max(-1, Math.min(1, (p.x - half) / half));
    const dy = Math.max(-1, Math.min(1, -(p.y - half) / half));
    const ix = Math.round(dx * 32767);
    const iy = Math.round(dy * 32767);
    if (isLeft) { this.lx = ix; this.ly = iy; }
    else { this.rx = ix; this.ry = iy; }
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
      .onTouch((e: TouchEvent) => {
        if (e.type === TouchType.Down) this.setBit(mask, true);
        else if (e.type === TouchType.Up || e.type === TouchType.Cancel) this.setBit(mask, false);
      })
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
      .onTouch((e: TouchEvent) => {
        const val = e.type === TouchType.Down ? 255 : (e.type === TouchType.Up || e.type === TouchType.Cancel ? 0 : -1);
        if (val < 0) return;
        if (isLeft) this.lt = val;
        else this.rt = val;
        this.emit();
      })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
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
          Stack({ alignContent: Alignment.Center }) {
            Circle()
              .width(108)
              .height(108)
              .fill('#55181A24')
              .stroke('#55FFFFFF')
              .strokeWidth(1.5)
            Circle()
              .width(42)
              .height(42)
              .fill('#CCF5F5F7')
              .translate({ x: (this.lx / 32767) * 32, y: -(this.ly / 32767) * 32 })
          }
          .width(108)
          .height(108)
          .onTouch((e: TouchEvent) => { this.handleStick(true, e, 108); })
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
          Stack({ alignContent: Alignment.Center }) {
            Circle()
              .width(108)
              .height(108)
              .fill('#55181A24')
              .stroke('#55FFFFFF')
              .strokeWidth(1.5)
            Circle()
              .width(42)
              .height(42)
              .fill('#CCF5F5F7')
              .translate({ x: (this.rx / 32767) * 32, y: -(this.ry / 32767) * 32 })
          }
          .width(108)
          .height(108)
          .onTouch((e: TouchEvent) => { this.handleStick(false, e, 108); })
        }
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .padding({ left: 22, right: 22, bottom: 26 })
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
