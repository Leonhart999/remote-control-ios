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
import { collapseTransition, keyBarTransition } from '../Motion';
import { RcStrings, stringsFor } from '../Strings';
import { DarkRcPalette, RcRadius } from '../Theme';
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

  private baseLabel(): string {
    return this.hostMac ? this.macLabel : this.winLabel;
  }

  private chipBg(): string {
    if (this.modState() === 2) return DarkRcPalette.green;
    if (this.modState() === 1) return DarkRcPalette.label;
    return DarkRcPalette.keyChipBg;
  }

  build() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 3 }) {
        Text(this.baseLabel())
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.modState() > 0 ? DarkRcPalette.onPrimary : DarkRcPalette.label)
        if (this.modState() === 2) {
          SymbolGlyph($r('sys.symbol.lock_fill'))
            .fontSize(10)
            .fontColor([DarkRcPalette.onPrimary])
        }
      }
      .alignItems(VerticalAlign.Center)
      .justifyContent(FlexAlign.Center)
      .padding({ left: 10, right: 10 })
    }
    .height(30)
    .constraintSize({ minWidth: 44 })
    .backgroundColor(this.chipBg())
    .borderRadius(RcRadius.keyChip)
    .border({ width: 0.5, color: DarkRcPalette.keyChipBorder })
    .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
    .hoverEffect(HoverEffect.Highlight)
    .stateStyles({
      normal: {
        .backgroundColor(this.chipBg())
      },
      pressed: {
        .backgroundColor(this.modState() > 0 ? this.chipBg() : DarkRcPalette.keyChipPressed)
      },
    })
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

  @StorageProp('liveGlass') private liveGlass: boolean = true;
  @StorageProp('rcSafeBottom') private safeBottom: number = 0;
  @StorageProp('rcSafeLeft') private safeLeft: number = 0;
  @StorageProp('rcSafeRight') private safeRight: number = 0;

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
  private focusAttempts: number = 0;
  private editing: boolean = false;
  private lastEmptyDeleteMs: number = 0;

  private clearFocusTimer(): void {
    if (this.focusTimer !== -1) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
    this.focusAttempts = 0;
  }

  aboutToAppear(): void {
    this.keyBarHostMac = this.hostMac;
    this.expanded = this.startExpanded && !this.showIme;
    this.onFullKeyboard(this.expanded);
  }

  aboutToDisappear(): void {
    this.clearFocusTimer();
    this.latch.release();
    this.onModifiers(false);
    this.onFullKeyboard(false);
  }

  private onAvailability(): void {
    if (!this.connected || !this.hasPicture) {
      this.clearFocusTimer();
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
    this.clearFocusTimer();
    this.editing = false;
    if (this.showIme) {
      this.releaseAllMods();
      this.expanded = false;
      this.onFullKeyboard(false);
      this.scheduleFocusDraft(60);
    }
  }

  private scheduleFocusDraft(delayMs: number): void {
    if (this.focusTimer !== -1) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
    this.focusTimer = setTimeout(() => {
      this.focusTimer = -1;
      if (!this.showIme || !this.connected || !this.hasPicture || this.editing) {
        this.focusAttempts = 0;
        return;
      }
      try {
        this.getUIContext().getFocusController().requestFocus('remote-ime-draft');
      } catch {
        // The input node may still be mounting during the panel transition.
      }
      if (!this.editing && this.focusAttempts < 2) {
        this.focusAttempts += 1;
        this.scheduleFocusDraft(120);
      }
    }, delayMs);
  }

  private forwardEmptyDelete(forward: boolean): void {
    const now = Date.now();
    if (now - this.lastEmptyDeleteMs < 80) return;
    this.lastEmptyDeleteMs = now;
    this.tapKey(forward ? SCAN_DELETE : SCAN_BACKSPACE);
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
      .constraintSize({ minWidth: 44 })
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(DarkRcPalette.label)
      .backgroundColor(DarkRcPalette.keyChipBg)
      .borderRadius(RcRadius.keyChip)
      .border({ width: 0.5, color: DarkRcPalette.keyChipBorder })
      .padding({ left: 10, right: 10 })
      .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
      .hoverEffect(HoverEffect.Highlight)
      .stateStyles({
        normal: {
          .backgroundColor(DarkRcPalette.keyChipBg)
        },
        pressed: {
          .backgroundColor(DarkRcPalette.keyChipPressed)
        },
      })
      .focusOnTouch(false)
      .onClick(() => { onTap(); })
  }

  @Builder
  draftButton(clipboard: boolean) {
    Button(clipboard ? this.s().sessionCopyToPcBtn : this.s().sessionTypeBtn)
      .height(36)
      .fontSize(12.5)
      .fontWeight(FontWeight.Medium)
      .fontColor(clipboard ? DarkRcPalette.label : DarkRcPalette.onPrimary)
      .backgroundColor(clipboard ? DarkRcPalette.keyCopyBg : DarkRcPalette.label)
      .borderRadius(RcRadius.input)
      .padding({ left: 10, right: 10 })
      .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
      .hoverEffect(HoverEffect.Highlight)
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
        .onAppear(() => {
          this.focusAttempts = 0;
          this.scheduleFocusDraft(60);
        })
        .onEditChange((active: boolean) => {
          if (active) {
            this.clearFocusTimer();
          } else if (this.editing && this.showIme && this.draft.length === 0) {
            // Preserve the draft row and unsent text if the soft keyboard unexpectedly blurs.
            this.onDismissIme();
          }
          this.editing = active;
        })
        .onKeyEvent((event: KeyEvent) => {
          if (event.type !== KeyType.Down || this.draft.length > 0 || !this.connected || !this.hasPicture) return;
          if (event.keyCode === 2055) {
            this.forwardEmptyDelete(false);
            event.stopPropagation();
          } else if (event.keyCode === 2071) {
            this.forwardEmptyDelete(true);
            event.stopPropagation();
          }
        })
        .onWillDelete((info: DeleteValue): boolean => {
          if (this.draft.length === 0 && this.connected && this.hasPicture) {
            this.forwardEmptyDelete(info.direction === TextDeleteDirection.FORWARD);
            return false;
          }
          return true;
        })
        .layoutWeight(1)
        .height(36)
        .maxLength(4096)
        .fontSize(14)
        .fontColor(DarkRcPalette.label)
        .placeholderColor(DarkRcPalette.keyDraftPlaceholder)
        .caretColor(DarkRcPalette.label)
        .backgroundColor(DarkRcPalette.keyDraftBg)
        .borderRadius(RcRadius.input)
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
    .transition(collapseTransition())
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
        .constraintSize({ minWidth: 44 })
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.showFnRow ? DarkRcPalette.onPrimary : DarkRcPalette.label)
        .backgroundColor(this.showFnRow ? DarkRcPalette.label : DarkRcPalette.keyChipBg)
        .borderRadius(RcRadius.keyChip)
        .border({ width: 0.5, color: DarkRcPalette.keyChipBorder })
        .padding({ left: 10, right: 10 })
        .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
        .hoverEffect(HoverEffect.Highlight)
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
        Column() {
          FullKeyboard({
            hostMac: this.hostMac,
            keypad: this.keypad,
            panelHeight: this.panelHeight,
            tabletop: this.startExpanded,
            onPress: (k: ScreenKey) => { this.pressFullKey(k); },
          })
        }
        .width('100%')
        .transition(collapseTransition())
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
        .transition(collapseTransition())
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
    .padding({ left: this.safeLeft, right: this.safeRight, bottom: this.safeBottom })
    .backgroundColor(this.liveGlass ? DarkRcPalette.keyBarBgGlass : DarkRcPalette.keyBarBgSolid)
    .backgroundBlurStyle(this.liveGlass ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE, {
      colorMode: ThemeColorMode.DARK,
    })
    .border({ width: { top: 0.5 }, color: DarkRcPalette.keyBarBorder })
    .enabled(this.connected && this.hasPicture)
    .transition(keyBarTransition())
  }
}
