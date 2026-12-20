import * as core from 'libentry.so';
import { DEFAULT_KBM_PROFILES, VirtualKbmButton, VirtualKbmProfile } from '../Remote';

const SCAN_W = 0x11;
const SCAN_A = 0x1e;
const SCAN_S = 0x1f;
const SCAN_D = 0x20;

@Component
struct KbmProfileChip {
  idx: number = 0;
  nameEn: string = '';
  nameZh: string = '';
  onSelect: (idx: number) => void = () => {};

  @Consume('kbmProfileIndex') profileIndex: number;
  @Consume('kbmIsEn') isEn: boolean;

  build() {
    Button(this.isEn ? this.nameEn : this.nameZh)
      .height(28)
      .fontSize(11.5)
      .fontColor(this.profileIndex === this.idx ? '#141519' : '#F5F5F7')
      .backgroundColor(this.profileIndex === this.idx ? '#F5F5F7' : '#80181A24')
      .borderRadius(14)
      .padding({ left: 10, right: 10 })
      .onClick(() => { this.onSelect(this.idx); })
  }
}

@Component
struct KbmWasdPad {
  sizeVp: number = 100;
  xPct: number = 0;
  yPct: number = 0;

  @Consume('kbmAreaW') areaW: number;
  @Consume('kbmAreaH') areaH: number;
  @State private wasdMask: number = 0;

  aboutToDisappear(): void {
    this.releaseWasd();
  }

  private releaseWasd(): void {
    if ((this.wasdMask & 1) !== 0) core.key(SCAN_W, false);
    if ((this.wasdMask & 2) !== 0) core.key(SCAN_S, false);
    if ((this.wasdMask & 4) !== 0) core.key(SCAN_A, false);
    if ((this.wasdMask & 8) !== 0) core.key(SCAN_D, false);
    if (this.wasdMask !== 0) {
      this.wasdMask = 0;
    }
  }

  private updateWasd(event: TouchEvent): void {
    if (event.type === TouchType.Up || event.type === TouchType.Cancel || event.touches.length === 0) {
      this.releaseWasd();
      return;
    }
    const p = event.touches[0];
    const half = this.sizeVp / 2;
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

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Circle()
        .width(this.sizeVp)
        .height(this.sizeVp)
        .fill('#55181A24')
        .stroke('#55FFFFFF')
        .strokeWidth(1.5)
      Text('WASD')
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.wasdMask > 0 ? '#30D158' : '#CCF5F5F7')
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .position({
      x: Math.max(8, this.areaW * this.xPct - this.sizeVp / 2),
      y: Math.max(88, this.areaH * this.yPct - this.sizeVp / 2),
    })
    .onTouch((e: TouchEvent) => { this.updateWasd(e); })
  }
}

@Component
struct KbmKeyButton {
  label: string = '';
  sizeVp: number = 48;
  xPct: number = 0;
  yPct: number = 0;
  mouseButton: number = -1;
  scan: number = 0;

  @Consume('kbmAreaW') areaW: number;
  @Consume('kbmAreaH') areaH: number;
  @State private pressed: boolean = false;

  aboutToDisappear(): void {
    if (this.pressed) {
      this.pressed = false;
      if (this.mouseButton >= 0) core.button(this.mouseButton, false);
      else if (this.scan > 0) core.key(this.scan, false);
    }
  }

  private handleTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      if (!this.pressed) {
        this.pressed = true;
        if (this.mouseButton >= 0) core.button(this.mouseButton, true);
        else if (this.scan > 0) core.key(this.scan, true);
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.pressed) {
        this.pressed = false;
        if (this.mouseButton >= 0) core.button(this.mouseButton, false);
        else if (this.scan > 0) core.key(this.scan, false);
      }
    }
  }

  build() {
    Text(this.label)
      .width(this.sizeVp)
      .height(this.sizeVp)
      .textAlign(TextAlign.Center)
      .fontSize(12.5)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.pressed ? '#141519' : '#F5F5F7')
      .backgroundColor(this.pressed ? '#E6F5F5F7' : '#66181A24')
      .borderRadius(this.sizeVp / 2)
      .border({ width: 1, color: '#55FFFFFF' })
      .position({
        x: Math.max(8, this.areaW * this.xPct - this.sizeVp / 2),
        y: Math.max(88, this.areaH * this.yPct - this.sizeVp / 2),
      })
      .onTouch((e: TouchEvent) => { this.handleTouch(e); })
  }
}

@Component
export struct VirtualKbmOverlay {
  @Prop @Watch('onIsEnChange') isEn: boolean = false;
  onClose: () => void = () => {};

  @Provide('kbmIsEn') kbmIsEn: boolean = false;
  @Provide('kbmProfileIndex') profileIndex: number = 0;
  @Provide('kbmAreaW') areaW: number = 1;
  @Provide('kbmAreaH') areaH: number = 1;

  aboutToAppear(): void {
    this.kbmIsEn = this.isEn;
  }

  aboutToDisappear(): void {
    core.release();
  }

  private onIsEnChange(): void {
    this.kbmIsEn = this.isEn;
  }

  private profile(): VirtualKbmProfile {
    return DEFAULT_KBM_PROFILES[this.profileIndex % DEFAULT_KBM_PROFILES.length];
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // Profile switcher & close pill
      Row({ space: 6 }) {
        ForEach(DEFAULT_KBM_PROFILES, (p: VirtualKbmProfile, idx: number) => {
          KbmProfileChip({
            idx: idx,
            nameEn: p.name,
            nameZh: p.nameZh,
            onSelect: (nextIdx: number) => {
              if (this.profileIndex !== nextIdx) {
                this.profileIndex = nextIdx;
              }
            },
          })
        }, (p: VirtualKbmProfile) => p.id)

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
          KbmWasdPad({
            sizeVp: btn.sizeVp,
            xPct: btn.xPct,
            yPct: btn.yPct,
          })
        } else {
          KbmKeyButton({
            label: btn.label,
            sizeVp: btn.sizeVp,
            xPct: btn.xPct,
            yPct: btn.yPct,
            mouseButton: btn.mouseButton,
            scan: btn.scan,
          })
        }
      }, (btn: VirtualKbmButton) => `${this.profile().id}:${btn.id}`)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const nextW = Math.max(1, Number(newVal.width));
      const nextH = Math.max(1, Number(newVal.height));
      if (this.areaW !== nextW) this.areaW = nextW;
      if (this.areaH !== nextH) this.areaH = nextH;
    })
  }
}
