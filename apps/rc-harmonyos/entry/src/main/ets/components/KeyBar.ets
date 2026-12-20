import * as core from 'libentry.so';
import {
  fKeyScan,
  SCAN_ALT,
  SCAN_BACKSPACE,
  SCAN_CTRL,
  SCAN_DELETE,
  SCAN_DOWN,
  SCAN_ENTER,
  SCAN_ESC,
  SCAN_LEFT,
  SCAN_RIGHT,
  SCAN_SHIFT,
  SCAN_TAB,
  SCAN_UP,
  SCAN_WIN,
} from '../Remote';
import { RcStrings, stringsFor } from '../Strings';
import { DarkRcPalette } from '../Theme';

interface ModDef {
  scan: number;
  label: string;
}

@Component
export struct KeyBar {
  @Prop isEn: boolean = false;
  @Prop hostMac: boolean = false;
  @Prop connected: boolean = false;
  @Prop hasPicture: boolean = false;
  @Prop showIme: boolean = false;
  onToggleIme: () => void = () => {};
  onHaptic: () => void = () => {};

  @State private stickyMods: number[] = [];
  @State private lockedMods: number[] = [];
  @State private showFnRow: boolean = false;
  @State private draft: string = '';

  aboutToDisappear(): void {
    this.releaseAllMods();
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private modDefs(): ModDef[] {
    if (this.hostMac) {
      return [
        { scan: SCAN_CTRL, label: '⌘' },
        { scan: SCAN_SHIFT, label: '⇧' },
        { scan: SCAN_ALT, label: '⌥' },
        { scan: SCAN_WIN, label: '⌃' },
      ];
    }
    return [
      { scan: SCAN_CTRL, label: 'Ctrl' },
      { scan: SCAN_ALT, label: 'Alt' },
      { scan: SCAN_SHIFT, label: 'Shift' },
      { scan: SCAN_WIN, label: 'Win' },
    ];
  }

  private modState(scan: number): number {
    if (this.lockedMods.includes(scan)) return 2;
    if (this.stickyMods.includes(scan)) return 1;
    return 0;
  }

  private toggleMod(scan: number): void {
    this.onHaptic();
    const state = this.modState(scan);
    if (state === 0) {
      this.stickyMods = this.stickyMods.concat([scan]);
      core.key(scan, true);
    } else if (state === 1) {
      this.stickyMods = this.stickyMods.filter((m: number) => m !== scan);
      this.lockedMods = this.lockedMods.concat([scan]);
    } else {
      this.lockedMods = this.lockedMods.filter((m: number) => m !== scan);
      core.key(scan, false);
    }
  }

  private releaseStickyMods(): void {
    if (this.stickyMods.length === 0) return;
    for (let i = 0; i < this.stickyMods.length; i++) {
      core.key(this.stickyMods[i], false);
    }
    this.stickyMods = [];
  }

  private releaseAllMods(): void {
    for (let i = 0; i < this.stickyMods.length; i++) {
      core.key(this.stickyMods[i], false);
    }
    for (let i = 0; i < this.lockedMods.length; i++) {
      core.key(this.lockedMods[i], false);
    }
    this.stickyMods = [];
    this.lockedMods = [];
  }

  private tapKey(scan: number): void {
    this.onHaptic();
    core.key(scan, true);
    core.key(scan, false);
    this.releaseStickyMods();
  }

  private tapCombo(mods: number[], scan: number): void {
    this.onHaptic();
    for (let i = 0; i < mods.length; i++) {
      core.key(mods[i], true);
    }
    core.key(scan, true);
    core.key(scan, false);
    for (let i = mods.length - 1; i >= 0; i--) {
      core.key(mods[i], false);
    }
    this.releaseStickyMods();
  }

  private sendDraft(toClipboard: boolean): void {
    if (!this.connected || !this.hasPicture || !this.draft) return;
    this.onHaptic();
    if (toClipboard) core.clipboard(this.draft);
    else core.text(this.draft);
    this.draft = '';
  }

  @Builder
  keyChip(label: string, onTap: () => void) {
    Button(label)
      .height(30)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(DarkRcPalette.label)
      .backgroundColor('#1FFFFFFF')
      .borderRadius(10)
      .border({ width: 0.5, color: '#2EFFFFFF' })
      .padding({ left: 10, right: 10 })
      .onClick(() => { onTap(); })
  }

  build() {
    Column({ space: 6 }) {
      if (this.showIme) {
        Row({ space: 6 }) {
          TextInput({ text: this.draft, placeholder: this.s().sessionTypePlaceholder })
            .layoutWeight(1)
            .height(36)
            .maxLength(4096)
            .fontSize(14)
            .fontColor('#F5F5F7')
            .placeholderColor('#70EBEBF5')
            .caretColor('#F5F5F7')
            .backgroundColor('#1EFFFFFF')
            .borderRadius(12)
            .padding({ left: 12, right: 12 })
            .onChange((val: string) => { this.draft = val; })
            .onSubmit(() => { this.sendDraft(false); })

          Button(this.s().sessionTypeBtn)
            .height(36)
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor('#141519')
            .backgroundColor('#F5F5F7')
            .borderRadius(12)
            .padding({ left: 12, right: 12 })
            .enabled(this.connected && this.draft.length > 0)
            .onClick(() => { this.sendDraft(false); })

          Button(this.s().sessionCopyToPcBtn)
            .height(36)
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor('#F5F5F7')
            .backgroundColor('#24FFFFFF')
            .borderRadius(12)
            .padding({ left: 10, right: 10 })
            .enabled(this.connected && this.draft.length > 0)
            .onClick(() => { this.sendDraft(true); })
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 6 })
      }

      if (this.showFnRow) {
        Scroll() {
          Row({ space: 5 }) {
            ForEach([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], (n: number) => {
              this.keyChip(`F${n}`, () => { this.tapKey(fKeyScan(n)); })
            }, (n: number) => `fn:${n}`)
          }
          .padding({ left: 8, right: 8 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      Scroll() {
        Row({ space: 5 }) {
          Button(this.showIme ? this.s().sessionHideInput : this.s().sessionKeyboard)
            .height(30)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.showIme ? '#141519' : '#F5F5F7')
            .backgroundColor(this.showIme ? '#F5F5F7' : '#1FFFFFFF')
            .borderRadius(10)
            .border({ width: 0.5, color: '#2EFFFFFF' })
            .padding({ left: 10, right: 10 })
            .onClick(() => { this.onToggleIme(); })

          ForEach(this.modDefs(), (m: ModDef) => {
            Button(this.modState(m.scan) === 2 ? `${m.label}🔒` : m.label)
              .height(30)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.modState(m.scan) > 0 ? '#141519' : '#F5F5F7')
              .backgroundColor(this.modState(m.scan) === 2
                ? '#30D158'
                : (this.modState(m.scan) === 1 ? '#F5F5F7' : '#1FFFFFFF'))
              .borderRadius(10)
              .border({ width: 0.5, color: '#2EFFFFFF' })
              .padding({ left: 10, right: 10 })
              .onClick(() => { this.toggleMod(m.scan); })
          }, (m: ModDef) => `${m.scan}:${this.modState(m.scan)}`)

          Button('Fn')
            .height(30)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.showFnRow ? '#141519' : '#F5F5F7')
            .backgroundColor(this.showFnRow ? '#F5F5F7' : '#1FFFFFFF')
            .borderRadius(10)
            .padding({ left: 10, right: 10 })
            .onClick(() => { this.showFnRow = !this.showFnRow; })

          this.keyChip(this.hostMac ? '⌘C' : 'Copy', () => { this.tapCombo([SCAN_CTRL], 0x2e); })
          this.keyChip(this.hostMac ? '⌘V' : 'Paste', () => { this.tapCombo([SCAN_CTRL], 0x2f); })
          this.keyChip(this.hostMac ? '⌘Z' : 'Undo', () => { this.tapCombo([SCAN_CTRL], 0x2c); })
          this.keyChip(this.hostMac ? '⌘A' : 'All', () => { this.tapCombo([SCAN_CTRL], 0x1e); })
          this.keyChip('Esc', () => { this.tapKey(SCAN_ESC); })
          this.keyChip('Tab', () => { this.tapKey(SCAN_TAB); })
          this.keyChip('Enter', () => { this.tapKey(SCAN_ENTER); })
          this.keyChip('⌫', () => { this.tapKey(SCAN_BACKSPACE); })
          this.keyChip('Del', () => { this.tapKey(SCAN_DELETE); })
          this.keyChip('←', () => { this.tapKey(SCAN_LEFT); })
          this.keyChip('↑', () => { this.tapKey(SCAN_UP); })
          this.keyChip('↓', () => { this.tapKey(SCAN_DOWN); })
          this.keyChip('→', () => { this.tapKey(SCAN_RIGHT); })
        }
        .padding({ left: 8, right: 8, top: 4, bottom: 8 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
    }
    .width('100%')
    .backgroundColor('#E012141C')
    .border({ width: { top: 0.5 }, color: '#24FFFFFF' })
    .enabled(this.connected && this.hasPicture)
  }
}
