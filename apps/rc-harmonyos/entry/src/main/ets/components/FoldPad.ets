import * as core from 'libentry.so';
import { normalized } from '../Remote';
import { PenInput } from '../HardwareInput';

@Component
export struct FoldPad {
  @Prop en: boolean = false;
  onDown: () => void = () => {};
  onTapUp: () => void = () => { core.button(0, false); };
  @Prop cursorX: number = -1;
  @Prop cursorY: number = -1;
  @Prop relativeMouse: boolean = false;
  @State private drawing: boolean = false;
  private padWidth: number = 1;
  private padHeight: number = 1;
  private lastX: number = 0;
  private lastY: number = 0;
  private x: number = 0;
  private y: number = 0;
  private finger: number = -1;
  private pressedAt: number = 0;
  private moved: number = 0;
  private pen: PenInput = new PenInput(core.sendPen);
  @State private eraser: boolean = false;

  private cancel(): void {
    this.pen.cancel();
    this.finger = -1;
  }

  aboutToDisappear(): void { this.cancel(); }

  private touch(evt: TouchEvent): void {
    if (evt.type === TouchType.Cancel || evt.touches.length > 1) { this.cancel(); return; }
    if (evt.changedTouches.length === 0) return;
    const p = evt.changedTouches[0];
    if (evt.type === TouchType.Down) {
      this.onDown();
      this.finger = p.id;
      this.lastX = p.x;
      this.lastY = p.y;
      this.pressedAt = Date.now();
      this.moved = 0;
      this.x = this.cursorX >= 0 ? this.cursorX : 32768;
      this.y = this.cursorY >= 0 ? this.cursorY : 32768;
    }
    if (this.finger !== p.id) return;
    if (this.drawing) {
      const up = evt.type === TouchType.Up;
      this.x = normalized(p.x, this.padWidth);
      this.y = normalized(p.y, this.padHeight);
      this.pen.sample(up ? 3 : (evt.type === TouchType.Down ? 1 : 2), p.id, this.x, this.y,
        evt.sourceTool === SourceTool.Pen ? evt.pressure : 0.5, evt.tiltX || 0, evt.tiltY || 0, this.eraser);
    } else if (evt.type === TouchType.Move) {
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
    } else if (evt.type === TouchType.Up && this.moved < 6 && Date.now() - this.pressedAt < 400) {
      core.button(0, true);
      this.onTapUp();
    }
    if (evt.type === TouchType.Up) this.finger = -1;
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
      Column().id('fold-pad').width('100%').layoutWeight(1).borderRadius(18).backgroundColor('#222735')
        .border({ color: '#45FFFFFF', width: 1 })
        .onAreaChange((_old: Area, a: Area) => { this.padWidth = Math.max(1, Number(a.width)); this.padHeight = Math.max(1, Number(a.height)); })
        .onTouch((event: TouchEvent) => this.touch(event))
    }.width('100%').height('100%').padding(12)
  }
}
