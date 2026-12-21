import * as core from 'libentry.so';
import {
  fKeyScan,
  SCAN_CAPS,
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
  ScreenKey,
} from '../Remote';
import { RcStrings, stringsFor } from '../Strings';
import { DarkRcPalette } from '../Theme';
import { ModifierLatch } from '../Keyboard';
import { FullKeyboard } from './FullKeyboard';

interface ModDef {
  scan: number;
  winLabel: string;
  macLabel: string;
}

const WIN_MOD_DEFS: ModDef[] = [
  { scan: SCAN_CTRL, winLabel: 'Ctrl', macLabel: '⌘' },
  { scan: SCAN_ALT, winLabel: 'Alt', macLabel: '⌥' },
  { scan: SCAN_SHIFT, winLabel: 'Shift', macLabel: '⇧' },
  { scan: SCAN_WIN, winLabel: 'Win', macLabel: '⌃' },
];

const MAC_MOD_DEFS: ModDef[] = [
  { scan: SCAN_CTRL, winLabel: 'Ctrl', macLabel: '⌘' },
  { scan: SCAN_SHIFT, winLabel: 'Shift', macLabel: '⇧' },
  { scan: SCAN_ALT, winLabel: 'Alt', macLabel: '⌥' },
  { scan: SCAN_WIN, winLabel: 'Win', macLabel: '⌃' },
];

@Component
struct KeyBarModChip {
  scan: number = 0;
  winLabel: string = '';
  macLabel: string = '';
  onToggle: (scan: number) => void = () => {};

  @Consume('keyBarStickyMods') stickyMods: number[];
  @Consume('keyBarLockedMods') lockedMods: number[];
  @Consume('keyBarHostMac') hostMac: boolean;

  private modState(): number {
    if (this.lockedMods.includes(this.scan)) return 2;
    if (this.stickyMods.includes(this.scan)) return 1;
    return 0;
  }

  private chipLabel(): string {
    const base = this.hostMac ? this.macLabel : this.winLabel;
    return this.modState() === 2 ? `${base}🔒` : base;
  }

  build() {
    Button(this.chipLabel())
      .height(30)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.modState() > 0 ? '#141519' : '#F5F5F7')
      .backgroundColor(this.modState() === 2
        ? '#30D158'
        : (this.modState() === 1 ? '#F5F5F7' : '#1FFFFFFF'))
      .borderRadius(10)
      .border({ width: 0.5, color: '#2EFFFFFF' })
      .padding({ left: 10, right: 10 })
      .focusOnTouch(false)
      .onClick(() => { this.onToggle(this.scan); })
  }
}

@Component
export struct KeyBar {
  @Prop isEn: boolean = false;
  @Prop @Watch('onHostMacChange') hostMac: boolean = false;
  @Prop @Watch('onAvailability') connected: boolean = false;
  @Prop @Watch('onAvailability') hasPicture: boolean = false;
  @Prop @Watch('onImeChanged') showIme: boolean = false;
  @Prop startExpanded: boolean = false;
  @Prop panelHeight: number = 0;
  @Prop imeSupported: boolean = false;
  @Prop autoImeOnTap: boolean = true;
  @Prop @Watch('onReleased') releaseRevision: number = 0;
  onToggleIme: () => void = () => {};
  onToggleAutoIme: () => void = () => {};
  onDismissIme: () => void = () => {};
  onFullKeyboard: (open: boolean) => void = () => {};
  onModifiers: (held: boolean) => void = () => {};
  onManual: () => void = () => {};
  onHaptic: () => void = () => {};

  @Provide('keyBarStickyMods') stickyMods: number[] = [];
  @Provide('keyBarLockedMods') lockedMods: number[] = [];
  @Provide('keyBarHostMac') keyBarHostMac: boolean = false;
  @Provide('keyBarCaps') caps: boolean = false;
  @State private showFnRow: boolean = false;
  @State private expanded: boolean = false;
  @State private keypad: boolean = false;
  @State private draft: string = '';
  private latch: ModifierLatch = new ModifierLatch((scan: number, down: boolean) => { core.key(scan, down); });
  private focusTimer: number = -1;
  private editing: boolean = false;

  aboutToAppear(): void {
    this.keyBarHostMac = this.hostMac;
    this.expanded = this.startExpanded && !this.showIme;
    this.onFullKeyboard(this.expanded);
  }

  aboutToDisappear(): void {
    clearTimeout(this.focusTimer);
    this.latch.release();
    this.onModifiers(false);
    this.onFullKeyboard(false);
  }

  private onAvailability(): void {
    if (!this.connected || !this.hasPicture) {
      clearTimeout(this.focusTimer);
      this.releaseAllMods();
    }
  }

  private onReleased(): void {
    this.latch.release(true);
    this.syncMods();
  }

  private onHostMacChange(): void {
    this.releaseAllMods();
    this.caps = false;
    this.keyBarHostMac = this.hostMac;
  }

  private onImeChanged(): void {
    clearTimeout(this.focusTimer);
    this.editing = false;
    if (this.showIme) {
      this.releaseAllMods();
      this.expanded = false;
      this.onFullKeyboard(false);
    }
  }

  private focusDraft(): void {
    clearTimeout(this.focusTimer);
    this.focusTimer = setTimeout(() => {
      if (this.showIme && this.connected && this.hasPicture) {
        try {
          this.getUIContext().getFocusController().requestFocus('remote-ime-draft');
        } catch {
          // The window or input may have disappeared during the frame transition.
        }
      }
    }, 0);
  }

  private toggleFullKeyboard(): void {
    this.onManual();
    this.onHaptic();
    this.expanded = !this.expanded;
    this.keypad = false;
    this.showFnRow = false;
    this.onFullKeyboard(this.expanded);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private modDefs(): ModDef[] {
    return this.hostMac ? MAC_MOD_DEFS : WIN_MOD_DEFS;
  }

  private syncMods(): void {
    this.stickyMods = this.latch.sticky;
    this.lockedMods = this.latch.locked;
    this.onModifiers(this.stickyMods.length + this.lockedMods.length > 0);
  }

  private toggleMod(scan: number): void {
    if (!this.connected || !this.hasPicture) return;
    this.onManual();
    this.onHaptic();
    this.latch.toggle(scan, Date.now());
    this.syncMods();
  }

  private releaseAllMods(): void {
    this.latch.release();
    this.syncMods();
  }

  private tapKey(scan: number): void {
    this.tapCombo([], scan);
  }

  private tapCombo(mods: number[], scan: number): void {
    if (!this.connected || !this.hasPicture) return;
    this.onManual();
    this.onHaptic();
    if (scan === SCAN_CAPS) this.caps = !this.caps;
    this.latch.tap(scan, mods);
    this.syncMods();
  }

  private pressFullKey(k: ScreenKey): void {
    if (k.modifier) this.toggleMod(k.scan);
    else this.tapKey(k.scan);
  }

  private sendDraft(toClipboard: boolean): void {
    if (!this.connected || !this.hasPicture || !this.draft) return;
    this.onHaptic();
    this.releaseAllMods();
    if (toClipboard) core.clipboard(this.draft);
    else core.text(this.draft);
    this.draft = '';
  }

  @Builder
  keyChip(label: () => string, onTap: () => void) {
    Button(label())
      .height(30)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(DarkRcPalette.label)
      .backgroundColor('#1FFFFFFF')
      .borderRadius(10)
      .border({ width: 0.5, color: '#2EFFFFFF' })
      .padding({ left: 10, right: 10 })
      .focusOnTouch(false)
      .onClick(() => { onTap(); })
  }

  @Builder
  draftButton(clipboard: boolean) {
    Button(clipboard ? this.s().sessionCopyToPcBtn : this.s().sessionTypeBtn)
      .height(36)
      .fontSize(12.5)
      .fontWeight(FontWeight.Medium)
      .fontColor(clipboard ? '#F5F5F7' : '#141519')
      .backgroundColor(clipboard ? '#24FFFFFF' : '#F5F5F7')
      .borderRadius(12)
      .padding({ left: 10, right: 10 })
      .enabled(this.connected && this.draft.length > 0)
      .focusOnTouch(false)
      .onClick(() => { this.sendDraft(clipboard); })
  }

  @Builder
  draftRow() {
    Row({ space: 6 }) {
      TextInput({ text: this.draft, placeholder: this.s().sessionTypePlaceholder })
        .id('remote-ime-draft')
        .enableKeyboardOnFocus(true)
        .onAppear(() => { this.focusDraft(); })
        .onEditChange((active: boolean) => {
          if (this.editing && !active && this.showIme) this.onDismissIme();
          this.editing = active;
        })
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
        .onChange((val: string) => {
          this.draft = val;
          // A late focus receipt must never destroy unsent text.
          if (val.length) this.onManual();
        })
        .onSubmit((_key: EnterKeyType, event: SubmitEvent) => {
          event.keepEditableState();
          this.sendDraft(false);
        })
      this.draftButton(false)
      this.draftButton(true)
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 6 })
  }

  @Builder
  modeButtons() {
    this.keyChip(() => this.showIme ? this.s().sessionHideInput : this.s().sessionKeyboard, () => { this.onToggleIme(); })
    this.keyChip(() => this.expanded ? this.s().sessionHideFullKeyboard : this.s().sessionFullKeyboard,
      () => { this.toggleFullKeyboard(); })
    if (this.expanded) {
      this.keyChip(() => this.keypad ? 'ABC' : '123', () => { this.keypad = !this.keypad; })
    }
    if (this.imeSupported) {
      this.keyChip(() => this.autoImeOnTap ? this.s().sessionAutoIme : this.s().sessionManualIme,
        () => { this.onToggleAutoIme(); })
    }
  }

  @Builder
  modifiers() {
    ForEach(this.modDefs(), (m: ModDef) => {
      KeyBarModChip({
        scan: m.scan,
        winLabel: m.winLabel,
        macLabel: m.macLabel,
        onToggle: (scan: number) => { this.toggleMod(scan); },
      })
    }, (m: ModDef) => String(m.scan))
    if (!this.expanded) {
      Button('Fn')
        .height(30)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.showFnRow ? '#141519' : '#F5F5F7')
        .backgroundColor(this.showFnRow ? '#F5F5F7' : '#1FFFFFFF')
        .borderRadius(10)
        .padding({ left: 10, right: 10 })
        .focusOnTouch(false)
        .onClick(() => {
          this.onManual();
          this.showFnRow = !this.showFnRow;
        })
    }
  }

  build() {
    Column({ space: 6 }) {
      if (this.showIme) {
        this.draftRow()
      }
      if (this.expanded) {
        FullKeyboard({
          hostMac: this.hostMac,
          keypad: this.keypad,
          panelHeight: this.panelHeight,
          tabletop: this.startExpanded,
          onPress: (k: ScreenKey) => { this.pressFullKey(k); },
        })
      } else if (this.showFnRow) {
        Scroll() {
          Row({ space: 5 }) {
            ForEach([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], (n: number) => {
              this.keyChip(() => `F${n}`, () => { this.tapKey(fKeyScan(n)); })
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
          this.modeButtons()
          this.modifiers()

          this.keyChip(() => this.hostMac ? '⌘C' : 'Copy', () => { this.tapCombo([SCAN_CTRL], 0x2e); })
          this.keyChip(() => this.hostMac ? '⌘V' : 'Paste', () => { this.tapCombo([SCAN_CTRL], 0x2f); })
          this.keyChip(() => this.hostMac ? '⌘Z' : 'Undo', () => { this.tapCombo([SCAN_CTRL], 0x2c); })
          this.keyChip(() => this.hostMac ? '⌘A' : 'All', () => { this.tapCombo([SCAN_CTRL], 0x1e); })
          this.keyChip(() => 'Esc', () => { this.tapKey(SCAN_ESC); })
          this.keyChip(() => 'Tab', () => { this.tapKey(SCAN_TAB); })
          this.keyChip(() => 'Enter', () => { this.tapKey(SCAN_ENTER); })
          this.keyChip(() => '⌫', () => { this.tapKey(SCAN_BACKSPACE); })
          this.keyChip(() => 'Del', () => { this.tapKey(SCAN_DELETE); })
          this.keyChip(() => '←', () => { this.tapKey(SCAN_LEFT); })
          this.keyChip(() => '↑', () => { this.tapKey(SCAN_UP); })
          this.keyChip(() => '↓', () => { this.tapKey(SCAN_DOWN); })
          this.keyChip(() => '→', () => { this.tapKey(SCAN_RIGHT); })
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
