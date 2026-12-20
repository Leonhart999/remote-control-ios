import * as core from 'libentry.so';
import { DEFAULT_KBM_PROFILES, VirtualKbmButton, VirtualKbmProfile } from '../Remote';

const SCAN_W = 0x11;
const SCAN_A = 0x1e;
const SCAN_S = 0x1f;
const SCAN_D = 0x20;

@Component
export struct VirtualKbmOverlay {
  @Prop isEn: boolean = false;
  onClose: () => void = () => {};

  @State private profileIndex: number = 0;
  @State private areaW: number = 1;
  @State private areaH: number = 1;
  @State private wasdMask: number = 0;
  @State private pressedIds: string[] = [];

  aboutToDisappear(): void {
    this.releaseWasd();
    core.release();
  }

  private profile(): VirtualKbmProfile {
    return DEFAULT_KBM_PROFILES[this.profileIndex % DEFAULT_KBM_PROFILES.length];
  }

  private releaseWasd(): void {
    if ((this.wasdMask & 1) !== 0) core.key(SCAN_W, false);
    if ((this.wasdMask & 2) !== 0) core.key(SCAN_S, false);
    if ((this.wasdMask & 4) !== 0) core.key(SCAN_A, false);
    if ((this.wasdMask & 8) !== 0) core.key(SCAN_D, false);
    this.wasdMask = 0;
  }

  private updateWasd(event: TouchEvent, size: number): void {
    if (event.type === TouchType.Up || event.type === TouchType.Cancel || event.touches.length === 0) {
      this.releaseWasd();
      return;
    }
    const p = event.touches[0];
    const half = size / 2;
    const dx = (p.x - half) / half;
    const dy = (p.y - half) / half;
    let next = 0;
    if (dy < -0.25) next |= 1;
    if (dy > 0.25) next |= 2;
    if (dx < -0.25) next |= 4;
    if (dx > 0.25) next |= 8;
    if (next === this.wasdMask) return;
    if (((next ^ this.wasdMask) & 1) !== 0) core.key(SCAN_W, (next & 1) !== 0);
    if (((next ^ this.wasdMask) & 2) !== 0) core.key(SCAN_S, (next & 2) !== 0);
    if (((next ^ this.wasdMask) & 4) !== 0) core.key(SCAN_A, (next & 4) !== 0);
    if (((next ^ this.wasdMask) & 8) !== 0) core.key(SCAN_D, (next & 8) !== 0);
    this.wasdMask = next;
  }

  private handleButtonTouch(btn: VirtualKbmButton, event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      if (!this.pressedIds.includes(btn.id)) {
        this.pressedIds = this.pressedIds.concat([btn.id]);
      }
      if (btn.mouseButton >= 0) core.button(btn.mouseButton, true);
      else if (btn.scan > 0) core.key(btn.scan, true);
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.pressedIds = this.pressedIds.filter((id: string) => id !== btn.id);
      if (btn.mouseButton >= 0) core.button(btn.mouseButton, false);
      else if (btn.scan > 0) core.key(btn.scan, false);
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // Profile switcher & close pill
      Row({ space: 6 }) {
        ForEach(DEFAULT_KBM_PROFILES, (p: VirtualKbmProfile, idx: number) => {
          Button(this.isEn ? p.name : p.nameZh)
            .height(28)
            .fontSize(11.5)
            .fontColor(this.profileIndex === idx ? '#141519' : '#F5F5F7')
            .backgroundColor(this.profileIndex === idx ? '#F5F5F7' : '#80181A24')
            .borderRadius(14)
            .padding({ left: 10, right: 10 })
            .onClick(() => {
              this.releaseWasd();
              this.profileIndex = idx;
            })
        }, (p: VirtualKbmProfile, idx: number) => `${p.id}:${this.profileIndex === idx}`)

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(11)
            .fontColor(['#F5F5F7'])
        }
        .width(28)
        .height(28)
        .backgroundColor('#99FF453A')
        .onClick(() => { this.onClose(); })
      }
      .padding({ left: 14, top: 52 })

      ForEach(this.profile().buttons, (btn: VirtualKbmButton) => {
        if (btn.isWasd) {
          Stack({ alignContent: Alignment.Center }) {
            Circle()
              .width(btn.sizeVp)
              .height(btn.sizeVp)
              .fill('#55181A24')
              .stroke('#55FFFFFF')
              .strokeWidth(1.5)
            Text('WASD')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.wasdMask > 0 ? '#30D158' : '#CCF5F5F7')
          }
          .width(btn.sizeVp)
          .height(btn.sizeVp)
          .position({
            x: Math.max(8, this.areaW * btn.xPct - btn.sizeVp / 2),
            y: Math.max(88, this.areaH * btn.yPct - btn.sizeVp / 2),
          })
          .onTouch((e: TouchEvent) => { this.updateWasd(e, btn.sizeVp); })
        } else {
          Text(btn.label)
            .width(btn.sizeVp)
            .height(btn.sizeVp)
            .textAlign(TextAlign.Center)
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pressedIds.includes(btn.id) ? '#141519' : '#F5F5F7')
            .backgroundColor(this.pressedIds.includes(btn.id) ? '#E6F5F5F7' : '#66181A24')
            .borderRadius(btn.sizeVp / 2)
            .border({ width: 1, color: '#55FFFFFF' })
            .position({
              x: Math.max(8, this.areaW * btn.xPct - btn.sizeVp / 2),
              y: Math.max(88, this.areaH * btn.yPct - btn.sizeVp / 2),
            })
            .onTouch((e: TouchEvent) => { this.handleButtonTouch(btn, e); })
        }
      }, (btn: VirtualKbmButton) => `${this.profile().id}:${btn.id}:${this.pressedIds.includes(btn.id)}:${this.wasdMask}`)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      this.areaW = Math.max(1, Number(newVal.width));
      this.areaH = Math.max(1, Number(newVal.height));
    })
  }
}
