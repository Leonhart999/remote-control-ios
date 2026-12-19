import * as core from 'libentry.so';
import { normalized, scanCode } from '../Remote';

class VideoSurface extends XComponentController {
  onSurfaceCreated(id: string): void { core.surface(id); }
  onSurfaceDestroyed(id: string): void { core.detachSurface(id); }
}

@Component
export struct Desktop {
  @Prop aspect: number = 16 / 9;
  @Prop cursorX: number = -1;
  @Prop cursorY: number = -1;
  @Prop interactive: boolean = false;
  @State private availableWidth: number = 1;
  @State private availableHeight: number = 1;
  private controller: VideoSurface = new VideoSurface();
  private touchId: number = -1;
  private pressedButtons: number = 0;

  private get videoWidth(): number {
    return Math.min(this.availableWidth, this.availableHeight * this.aspect);
  }

  private get videoHeight(): number {
    return this.videoWidth / this.aspect;
  }

  private move(x: number, y: number): void {
    core.move(normalized(x, this.videoWidth), normalized(y, this.videoHeight));
  }

  private release(): void {
    this.touchId = -1;
    this.pressedButtons = 0;
    core.release();
  }

  private touch(event: TouchEvent): void {
    if (event.source === SourceType.Mouse || !this.interactive) return;
    if (event.type === TouchType.Cancel || event.touches.length > 1) {
      this.release();
      return;
    }
    if (event.changedTouches.length === 0) {
      if (event.type === TouchType.Up) this.release();
      return;
    }
    const point = event.changedTouches[0];
    if (event.type === TouchType.Down) {
      this.touchId = point.id;
      this.move(point.x, point.y);
      core.button(0, true);
    } else if (this.touchId === point.id) {
      this.move(point.x, point.y);
      if (event.type === TouchType.Up) {
        core.button(0, false);
        this.touchId = -1;
      }
    }
  }

  private mouse(event: MouseEvent): void {
    if (!this.interactive) return;
    if (event.action !== MouseAction.Press && event.action !== MouseAction.Release && event.action !== MouseAction.Move) {
      if (this.pressedButtons !== 0) this.release();
      return;
    }
    this.move(event.x, event.y);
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

  aboutToDisappear(): void {
    this.release();
  }

  build() {
    Stack() {
      Stack({ alignContent: Alignment.TopStart }) {
        XComponent({ type: XComponentType.SURFACE, controller: this.controller })
          .width('100%').height('100%').hitTestBehavior(HitTestMode.None)
        if (this.cursorX >= 0 && this.cursorY >= 0) {
          Circle().width(12).height(12).fill(Color.White).stroke(Color.Black).strokeWidth(2)
            .position({ x: this.cursorX * this.videoWidth / 65535 - 6, y: this.cursorY * this.videoHeight / 65535 - 6 })
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width(this.videoWidth).height(this.videoHeight).clip(true)
      .id('remote-screen').focusable(true).defaultFocus(true).focusOnTouch(true)
      .accessibilityText('Remote desktop').onBlur(() => this.release())
      .onHover((isHover: boolean) => { if (!isHover && this.pressedButtons !== 0) this.release(); })
      .onTouch((event: TouchEvent) => this.touch(event))
      .onMouse((event: MouseEvent) => this.mouse(event))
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
    }
    .width('100%').height('100%').backgroundColor(Color.Black)
    .onAreaChange((before: Area, after: Area) => {
      this.availableWidth = Math.max(1, Number(after.width));
      this.availableHeight = Math.max(1, Number(after.height));
    })
  }
}
