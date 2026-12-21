import { fullKeyHeight } from '../Keyboard';
import { fullKeyboardRows, keyLegend, SCAN_CAPS, SCAN_SHIFT, ScreenKey } from '../Remote';

@Component
struct FullKey {
  keyDef: ScreenKey = { label: '', shifted: '', scan: 0, weight: 1, modifier: false, repeat: false };
  onPress: (key: ScreenKey) => void = () => {};
  @Consume('keyBarStickyMods') sticky: number[];
  @Consume('keyBarLockedMods') locked: number[];
  @Consume('keyBarCaps') caps: boolean;
  @Consume('fullKeyHeight') keyHeight: number;

  private shifted(): boolean {
    return this.sticky.includes(SCAN_SHIFT) || this.sticky.includes(0x36) ||
      this.locked.includes(SCAN_SHIFT) || this.locked.includes(0x36);
  }

  private active(): boolean {
    return this.sticky.includes(this.keyDef.scan) || this.locked.includes(this.keyDef.scan) ||
      (this.keyDef.scan === SCAN_CAPS && this.caps);
  }

  build() {
    if (this.keyDef.repeat) {
      Button(keyLegend(this.keyDef, this.shifted(), this.caps), { type: ButtonType.Normal })
        .id(`screen-key-${this.keyDef.scan}`)
        .width('100%').height(this.keyHeight).padding({ left: 1, right: 1 }).borderRadius(6)
        .labelStyle({ maxLines: 1, minFontSize: 8, maxFontSize: this.keyDef.label.length > 1 ? 13 : 16 })
        .fontColor(this.active() ? '#141519' : '#F5F5F7')
        .backgroundColor(this.locked.includes(this.keyDef.scan) ? '#30D158' :
          (this.active() ? '#F5F5F7' : (this.keyDef.shifted ? '#42FFFFFF' : '#24FFFFFF')))
        .focusOnTouch(false)
        .onClick(() => { this.onPress(this.keyDef); })
        .priorityGesture(LongPressGesture({ duration: 400, repeat: true })
          .onAction(() => { this.onPress(this.keyDef); }))
    } else {
      Button(keyLegend(this.keyDef, this.shifted(), this.caps), { type: ButtonType.Normal })
        .id(`screen-key-${this.keyDef.scan}`)
        .width('100%').height(this.keyHeight).padding({ left: 1, right: 1 }).borderRadius(6)
        .labelStyle({ maxLines: 1, minFontSize: 8, maxFontSize: this.keyDef.label.length > 1 ? 13 : 16 })
        .fontColor(this.active() ? '#141519' : '#F5F5F7')
        .backgroundColor(this.locked.includes(this.keyDef.scan) ? '#30D158' :
          (this.active() ? '#F5F5F7' : (this.keyDef.shifted ? '#42FFFFFF' : '#24FFFFFF')))
        .focusOnTouch(false)
        .onClick(() => { this.onPress(this.keyDef); })
    }
  }
}

@Component
export struct FullKeyboard {
  @Prop hostMac: boolean = false;
  @Prop keypad: boolean = false;
  @Prop @Watch('updateHeight') panelHeight: number = 0;
  @Prop @Watch('updateHeight') tabletop: boolean = false;
  onPress: (key: ScreenKey) => void = () => {};
  @Provide('fullKeyHeight') keyHeight: number = 32;
  private areaWidth: number = 0;

  private updateHeight(): void {
    this.keyHeight = fullKeyHeight(this.areaWidth, this.panelHeight, this.tabletop);
  }

  build() {
    Column({ space: 3 }) {
      ForEach(fullKeyboardRows(this.hostMac, this.keypad), (row: ScreenKey[]) => {
        Row({ space: 3 }) {
          ForEach(row, (key: ScreenKey) => {
            FullKey({ keyDef: key, onPress: this.onPress }).layoutWeight(key.weight)
          }, (key: ScreenKey) => `${key.scan}`)
        }
        .width('100%')
      }, (row: ScreenKey[]) => `${this.hostMac}:${this.keypad}:${row[0].scan}`)
    }
    .width('100%')
    .padding({ left: 5, right: 5, top: 6 })
    .onAreaChange((_old: Area, newArea: Area) => {
      this.areaWidth = Number(newArea.width);
      this.updateHeight();
    })
  }
}
