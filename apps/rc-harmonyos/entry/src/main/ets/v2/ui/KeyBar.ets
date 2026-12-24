import { window } from '@kit.ArkUI';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { stringsFor } from './AppStrings';
import { MacPcRows } from './MacHostKeys';
import { MotionParams } from './Motion';
import { RemoteDirectImeSink } from './RemoteKeyboard';
import {
  KbTab,
  KEY_REPEAT_INITIAL_DELAY_MS,
  KeyBarModState,
  keyRepeatIntervalMs,
  PC_ROWS,
  PcKeyDef,
  Scan,
} from './RemoteKeyboardLogic';

function resolveKeyFontSize(heightVp: number, label: string): number {
  if (heightVp < 30) {
    return label.length >= 3 ? 8.5 : 10;
  }
  if (label.length >= 3) {
    return 9.5;
  }
  if (label.length === 2) {
    return 10.5;
  }
  return 12;
}

/**
 * Modifier key cap (Shift / Ctrl / Alt / Win / ⌘ / ⌥ / ⌃) supporting:
 * - Short tap: one-shot Armed (or Win Start Menu tap on Windows)
 * - Double tap within 380ms: haptic buzz + sticky Locked until next tap
 * - Hold + companion key/click: live two-handed chord, released on lift
 */
@ComponentV2
struct PcModifierKeyCap {
  @Param label: string = '';
  @Param scan: number = 0;
  @Param keyHeight: number = 34;
  @Param highlight: KeyBarModState = KeyBarModState.Off;
  @Param onModifierDown: ((scan: number) => number) | undefined = undefined;
  @Param onModifierUp: ((scan: number, canceled: boolean, gesture: number) => void) | undefined = undefined;
  @Param isLockedQuery: ((scan: number) => boolean) | undefined = undefined;
  @Event onHaptic: () => void = () => {};

  @Local private pressed: boolean = false;
  private activeGesture: number = -1;
  private readonly activeTouchIds: Set<number> = new Set<number>();
  private env: WindowEnvStore = windowEnv;

  @Monitor('env.pageVisible')
  onPageVisibleChanged(): void {
    if (!this.env.pageVisible) {
      this.activeTouchIds.clear();
      this.activeGesture = -1;
      this.pressed = false;
    }
  }

  @Computed
  get bgColor(): string {
    if (this.highlight === KeyBarModState.Locked) {
      return '#FFFFFFFF';
    }
    if (this.highlight === KeyBarModState.Armed) {
      return '#47FFFFFF';
    }
    if (this.pressed) {
      return '#3DFFFFFF';
    }
    return '#1AFFFFFF';
  }

  @Computed
  get keyBorderColor(): string {
    if (this.highlight === KeyBarModState.Locked) {
      return '#FFFFFFFF';
    }
    if (this.highlight === KeyBarModState.Armed || this.pressed) {
      return '#66FFFFFF';
    }
    return '#1AFFFFFF';
  }

  @Computed
  get textColor(): string {
    return this.highlight === KeyBarModState.Locked ? '#FF111111' : '#FFFFFFFF';
  }

  private setPressedAnimated(next: boolean): void {
    try {
      this.getUIContext().animateTo(MotionParams.liquidPress(next), () => {
        this.pressed = next;
      });
    } catch {
      this.pressed = next;
    }
  }

  private finishModifierTouch(canceled: boolean): void {
    if (this.onModifierDown !== undefined && this.onModifierUp !== undefined) {
      const gesture = this.activeGesture;
      this.activeGesture = -1;
      if (gesture < 0) {
        return;
      }
      const wasLocked: boolean =
        this.isLockedQuery !== undefined ? this.isLockedQuery(this.scan) : this.highlight === KeyBarModState.Locked;
      this.onModifierUp(this.scan, canceled, gesture);
      const nowLocked: boolean =
        this.isLockedQuery !== undefined ? this.isLockedQuery(this.scan) : this.highlight === KeyBarModState.Locked;
      if (!wasLocked && nowLocked) {
        this.onHaptic();
      }
    }
  }

  aboutToDisappear(): void {
    if (this.activeTouchIds.size > 0) {
      this.activeTouchIds.clear();
      this.pressed = false;
      if (this.onModifierUp !== undefined && this.activeGesture >= 0) {
        const gesture = this.activeGesture;
        this.activeGesture = -1;
        this.onModifierUp(this.scan, true, gesture);
      }
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(this.label)
        .fontColor(this.textColor)
        .fontSize(resolveKeyFontSize(this.keyHeight, this.label))
        .fontWeight(this.highlight !== KeyBarModState.Off ? FontWeight.Medium : FontWeight.Normal)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Clip })
    }
    .width('100%')
    .height(this.keyHeight)
    .borderRadius(7)
    .clip(true)
    .backgroundColor(this.bgColor)
    .border({ width: 0.5, color: this.keyBorderColor, radius: 7 })
    .scale({ x: this.pressed ? 0.94 : 1.0, y: this.pressed ? 0.94 : 1.0 })
    .onTouch((event: TouchEvent) => {
      event.stopPropagation();
      if (event.type === TouchType.Down) {
        const wasEmpty: boolean = this.activeTouchIds.size === 0;
        for (let i = 0; i < event.changedTouches.length; i++) {
          this.activeTouchIds.add(event.changedTouches[i].id);
        }
        if (wasEmpty && this.activeTouchIds.size > 0) {
          this.setPressedAnimated(true);
          this.onHaptic();
          if (this.onModifierDown !== undefined && this.onModifierUp !== undefined) {
            this.activeGesture = this.onModifierDown(this.scan);
          }
        }
      } else if (event.type === TouchType.Up) {
        const wasActive: boolean = this.activeTouchIds.size > 0;
        for (let i = 0; i < event.changedTouches.length; i++) {
          this.activeTouchIds.delete(event.changedTouches[i].id);
        }
        if (wasActive && this.activeTouchIds.size === 0) {
          this.setPressedAnimated(false);
          this.finishModifierTouch(false);
        }
      } else if (event.type === TouchType.Cancel) {
        const wasActive: boolean = this.activeTouchIds.size > 0;
        this.activeTouchIds.clear();
        this.setPressedAnimated(false);
        if (wasActive) {
          this.finishModifierTouch(true);
        }
      }
    })
  }
}

/**
 * Standard / repeat / caps key cap that fires on press like a real keyboard and repeats while held
 * when `repeat` is true. Never takes input focus so it does not disturb the soft keyboard.
 */
@ComponentV2
struct PcKeyCap {
  @Param label: string = '';
  @Param keyHeight: number = 34;
  @Param highlight: KeyBarModState = KeyBarModState.Off;
  @Param repeat: boolean = false;
  @Param onKeyDown: (() => number) | undefined = undefined;
  @Param onKeyRepeat: ((gesture: number) => void) | undefined = undefined;
  @Param onKeyUp: ((gesture: number) => void) | undefined = undefined;
  @Event onHaptic: () => void = () => {};

  @Local private pressed: boolean = false;
  private readonly activeTouchIds: Set<number> = new Set<number>();
  private activeGesture: number = -1;
  private repeatTimer: number = -1;
  private repeatStep: number = 0;
  private env: WindowEnvStore = windowEnv;

  @Monitor('env.pageVisible')
  onPageVisibleChanged(): void {
    if (!this.env.pageVisible) {
      this.stopRepeat();
      this.activeTouchIds.clear();
      this.activeGesture = -1;
      this.pressed = false;
    }
  }

  @Computed
  get bgColor(): string {
    if (this.highlight === KeyBarModState.Locked) {
      return '#FFFFFFFF';
    }
    if (this.highlight === KeyBarModState.Armed) {
      return '#47FFFFFF';
    }
    if (this.pressed) {
      return '#3DFFFFFF';
    }
    return '#1AFFFFFF';
  }

  @Computed
  get keyBorderColor(): string {
    if (this.highlight === KeyBarModState.Locked) {
      return '#FFFFFFFF';
    }
    if (this.highlight === KeyBarModState.Armed) {
      return '#66FFFFFF';
    }
    return '#1AFFFFFF';
  }

  @Computed
  get textColor(): string {
    return this.highlight === KeyBarModState.Locked ? '#FF111111' : '#FFFFFFFF';
  }

  private setPressedAnimated(next: boolean): void {
    try {
      this.getUIContext().animateTo(MotionParams.liquidPress(next), () => {
        this.pressed = next;
      });
    } catch {
      this.pressed = next;
    }
  }

  private stopRepeat(): void {
    if (this.repeatTimer !== -1) {
      clearTimeout(this.repeatTimer);
      this.repeatTimer = -1;
    }
    this.repeatStep = 0;
  }

  private scheduleNextRepeat(): void {
    const interval: number = keyRepeatIntervalMs(this.repeatStep);
    this.repeatStep++;
    const gesture: number = this.activeGesture;
    this.repeatTimer = setTimeout(() => {
      this.repeatTimer = -1;
      if (this.activeTouchIds.size === 0 || this.activeGesture !== gesture) {
        return;
      }
      if (this.onKeyRepeat !== undefined) {
        this.onKeyRepeat(gesture);
      }
      this.scheduleNextRepeat();
    }, interval);
  }

  private releaseKey(): void {
    this.stopRepeat();
    this.activeTouchIds.clear();
    this.setPressedAnimated(false);
    if (this.activeGesture >= 0) {
      const gesture: number = this.activeGesture;
      this.activeGesture = -1;
      if (this.onKeyUp !== undefined) {
        this.onKeyUp(gesture);
      }
    }
  }

  aboutToDisappear(): void {
    this.stopRepeat();
    if (this.activeTouchIds.size > 0 || this.activeGesture >= 0) {
      this.activeTouchIds.clear();
      this.pressed = false;
      const gesture: number = this.activeGesture;
      this.activeGesture = -1;
      if (gesture >= 0 && this.onKeyUp !== undefined) {
        this.onKeyUp(gesture);
      }
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(this.label)
        .fontColor(this.textColor)
        .fontSize(resolveKeyFontSize(this.keyHeight, this.label))
        .fontWeight(this.highlight !== KeyBarModState.Off ? FontWeight.Medium : FontWeight.Normal)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Clip })
    }
    .width('100%')
    .height(this.keyHeight)
    .borderRadius(7)
    .clip(true)
    .backgroundColor(this.bgColor)
    .border({ width: 0.5, color: this.keyBorderColor, radius: 7 })
    .scale({ x: this.pressed ? 0.94 : 1.0, y: this.pressed ? 0.94 : 1.0 })
    .onTouch((event: TouchEvent) => {
      event.stopPropagation();
      if (event.type === TouchType.Down) {
        const wasEmpty: boolean = this.activeTouchIds.size === 0;
        for (let i = 0; i < event.changedTouches.length; i++) {
          this.activeTouchIds.add(event.changedTouches[i].id);
        }
        if (wasEmpty && this.activeTouchIds.size > 0) {
          this.stopRepeat();
          this.setPressedAnimated(true);
          this.onHaptic();
          const gesture: number = this.onKeyDown !== undefined ? this.onKeyDown() : 0;
          this.activeGesture = gesture;
          if (this.repeat) {
            this.repeatStep = 0;
            this.repeatTimer = setTimeout(() => {
              this.repeatTimer = -1;
              if (this.activeTouchIds.size === 0 || this.activeGesture !== gesture) {
                return;
              }
              if (this.onKeyRepeat !== undefined) {
                this.onKeyRepeat(gesture);
              }
              this.scheduleNextRepeat();
            }, KEY_REPEAT_INITIAL_DELAY_MS);
          }
        }
      } else if (event.type === TouchType.Up) {
        const wasActive: boolean = this.activeTouchIds.size > 0;
        for (let i = 0; i < event.changedTouches.length; i++) {
          this.activeTouchIds.delete(event.changedTouches[i].id);
        }
        if (wasActive && this.activeTouchIds.size === 0) {
          this.releaseKey();
        }
      } else if (event.type === TouchType.Cancel) {
        const wasActive: boolean = this.activeTouchIds.size > 0;
        this.activeTouchIds.clear();
        if (wasActive) {
          this.releaseKey();
        } else {
          this.stopRepeat();
          this.setPressedAnimated(false);
        }
      }
    })
  }
}

/**
 * Remote PC / Mac full keyboard and direct IME sink (V2 1:1 port of Android `RemoteKeyBar`).
 */
@ComponentV2
export struct RemoteKeyBar {
  @Param compact: boolean = false;
  @Param phoneKeyboardOn: boolean = false;
  @Param pcKeyboardOpen: boolean = false;
  @Param hasHardwareKeyboard: boolean = false;
  @Param modStates: Map<number, KeyBarModState> = new Map<number, KeyBarModState>();
  @Param activeTab: KbTab | undefined = undefined;
  @Param suspendDirectIme: boolean = false;
  @Param macHost: boolean = false;
  @Param hostWindow: window.Window | undefined = undefined;

  @Param onModifierDown: ((scan: number) => number) | undefined = undefined;
  @Param onModifierUp: ((scan: number, canceled: boolean, gesture: number) => void) | undefined = undefined;
  @Param onKeyDown: ((scan: number) => number) | undefined = undefined;
  @Param onKeyRepeat: ((scan: number, gesture: number) => void) | undefined = undefined;
  @Param onKeyUp: ((scan: number, gesture: number) => void) | undefined = undefined;
  @Param onCapsKey: ((down: boolean) => void) | undefined = undefined;
  @Param onCollapse: (() => void) | undefined = undefined;

  @Event onKey: (scan: number) => void = () => {};
  @Event onSendDraft: (text: string, withEnter: boolean) => void = () => {};
  @Event onModifierChordText: (text: string) => void = () => {};
  @Event onDraftFocused: () => void = () => {};
  @Event onDraftBlurred: () => void = () => {};
  @Event onTogglePhoneKeyboard: () => void = () => {};
  @Event onTogglePcKeyboard: () => void = () => {};
  @Event onImeHeightChange: (heightVp: number) => void = () => {};
  @Event onImeHiddenByUser: () => void = () => {};
  @Event onBackPressedPreIme: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private capsOn: boolean = false;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get resolvedTab(): KbTab {
    if (this.activeTab !== undefined) {
      return this.activeTab;
    }
    return this.pcKeyboardOpen ? KbTab.Pc : KbTab.Ime;
  }

  @Computed
  get pcH(): number {
    return this.compact ? 25 : 34;
  }

  @Computed
  get rowGap(): number {
    return this.compact ? 4 : 5;
  }

  @Computed
  get shiftActive(): boolean {
    const left = this.modStates.get(Scan.SHIFT);
    const right = this.modStates.get(0x36);
    return (left !== undefined && left !== KeyBarModState.Off) ||
      (right !== undefined && right !== KeyBarModState.Off);
  }

  @Computed
  get anyModifierActive(): boolean {
    let active: boolean = false;
    this.modStates.forEach((st: KeyBarModState): void => {
      if (st !== KeyBarModState.Off) {
        active = true;
      }
    });
    return active;
  }

  @Computed
  get keyboardRows(): PcKeyDef[][] {
    const src: ReadonlyArray<ReadonlyArray<PcKeyDef>> = this.macHost ? MacPcRows : PC_ROWS;
    return src.map((r: ReadonlyArray<PcKeyDef>): PcKeyDef[] => r.slice());
  }

  private modStateFor(scan: number): KeyBarModState {
    const st = this.modStates.get(scan);
    return st !== undefined ? st : KeyBarModState.Off;
  }

  private keyHighlight(k: PcKeyDef): KeyBarModState {
    if (k.mod) {
      return this.modStateFor(k.scan);
    }
    if (k.caps && this.capsOn) {
      return KeyBarModState.Armed;
    }
    return KeyBarModState.Off;
  }

  private keyLabel(k: PcKeyDef): string {
    const useShift: boolean = k.isLetter ? (this.shiftActive !== this.capsOn) : this.shiftActive;
    return useShift && k.shiftLabel !== null ? k.shiftLabel : k.label;
  }

  private collapseKeyboard(): void {
    if (this.onCollapse !== undefined) {
      this.onCollapse();
      return;
    }
    if (this.pcKeyboardOpen) {
      this.onTogglePcKeyboard();
    }
    if (this.phoneKeyboardOn) {
      this.onTogglePhoneKeyboard();
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // Hidden 1vp native IME sink: ONLY mounted in System IME mode when not suspended for Draft Box.
      if (this.resolvedTab === KbTab.Ime && !this.suspendDirectIme) {
        RemoteDirectImeSink({
          active: this.phoneKeyboardOn && !this.pcKeyboardOpen,
          suspendDirectIme: this.suspendDirectIme,
          hasHardwareKeyboard: this.hasHardwareKeyboard,
          modifierActive: this.anyModifierActive,
          hostWindow: this.hostWindow,
          onCommitText: (text: string, withEnter: boolean) => {
            this.onSendDraft(text, withEnter);
          },
          onKey: (scan: number) => {
            this.onKey(scan);
          },
          onModifierChordText: (text: string) => {
            this.onModifierChordText(text);
          },
          onFocused: () => {
            this.onDraftFocused();
          },
          onBlurred: () => {
            this.onDraftBlurred();
          },
          onImeHeightChange: (heightVp: number) => {
            this.onImeHeightChange(heightVp);
          },
          onImeHiddenByUser: () => {
            this.onImeHiddenByUser();
          },
          onBackPressedPreIme: () => {
            this.onBackPressedPreIme();
          },
        })
      }

      // Full PC / Mac Keyboard (bottom-docked, red-tinted × close separated from Del at end of Row 0)
      if (this.resolvedTab === KbTab.Pc) {
        Column({ space: this.rowGap }) {
          ForEach(this.keyboardRows, (row: PcKeyDef[], ri: number) => {
            Row({ space: ri === 0 ? 2.5 : 3.5 }) {
              ForEach(row, (k: PcKeyDef, ki: number) => {
                Column() {
                  if (k.mod) {
                    PcModifierKeyCap({
                      label: this.keyLabel(k),
                      scan: k.scan,
                      keyHeight: this.pcH,
                      highlight: this.keyHighlight(k),
                      onModifierDown: this.onModifierDown,
                      onModifierUp: this.onModifierUp,
                      isLockedQuery: (scan: number): boolean => this.modStateFor(scan) === KeyBarModState.Locked,
                      onHaptic: () => {
                        this.onHaptic();
                      },
                    })
                  } else {
                    PcKeyCap({
                      label: this.keyLabel(k),
                      keyHeight: this.pcH,
                      highlight: this.keyHighlight(k),
                      repeat: k.caps ? false : k.repeat,
                      onKeyDown: (): number => {
                        if (k.caps) {
                          this.capsOn = !this.capsOn;
                          if (this.onCapsKey !== undefined) {
                            this.onCapsKey(true);
                          } else {
                            this.onKey(Scan.CAPS);
                          }
                          return 0;
                        }
                        if (this.onKeyDown !== undefined) {
                          return this.onKeyDown(k.scan);
                        }
                        this.onKey(k.scan);
                        return 0;
                      },
                      onKeyRepeat: (gesture: number): void => {
                        if (k.caps) {
                          return;
                        }
                        if (this.onKeyRepeat !== undefined) {
                          this.onKeyRepeat(k.scan, gesture);
                        } else {
                          this.onKey(k.scan);
                        }
                      },
                      onKeyUp: (gesture: number): void => {
                        if (k.caps) {
                          if (this.onCapsKey !== undefined) {
                            this.onCapsKey(false);
                          }
                          return;
                        }
                        if (this.onKeyUp !== undefined) {
                          this.onKeyUp(k.scan, gesture);
                        }
                      },
                      onHaptic: () => {
                        this.onHaptic();
                      },
                    })
                  }
                }
                .layoutWeight(Math.max(1, Math.round(k.w * 10)))
              }, (k: PcKeyDef, ki: number) => `${this.macHost ? 'm' : 'p'}_${ri}_${ki}_${k.scan}`)

              if (ri === 0) {
                Column()
                  .width(1)
                  .height(this.pcH * 0.62)
                  .margin({ left: 4, right: 2 })
                  .backgroundColor('#33FFFFFF')

                Stack({ alignContent: Alignment.Center }) {
                  Text('×')
                    .fontColor('#FFFF857D')
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                }
                .width(24)
                .height(this.pcH)
                .borderRadius(7)
                .clip(true)
                .backgroundColor('#2EFF453A')
                .border({ width: 0.5, color: '#4DFF453A', radius: 7 })
                .accessibilityText(stringsFor(this.env.effectiveLang).close)
                .onClick(() => {
                  this.onHaptic();
                  this.collapseKeyboard();
                })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }, (_row: PcKeyDef[], ri: number) => `${this.macHost ? 'mr' : 'pr'}_${ri}`)
        }
        .width('100%')
        .constraintSize({ maxWidth: 740 })
        .borderRadius(20)
        .clip(true)
        .backgroundColor('#EB16171C')
        .border({ width: 0.75, color: '#29FFFFFF', radius: 20 })
        .padding({
          left: this.env.safeLeft + (this.compact ? 8 : 6),
          right: this.env.safeRight + (this.compact ? 8 : 6),
          top: this.compact ? 5 : 7,
          bottom: this.env.safeBottom + (this.compact ? 5 : 7),
        })
        .onTouch((event: TouchEvent) => {
          event.stopPropagation();
        })
      }
    }
    .width('100%')
  }
}
