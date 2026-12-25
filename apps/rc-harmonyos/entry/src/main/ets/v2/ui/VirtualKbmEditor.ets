import { LengthMetrics } from '@kit.ArkUI';
import {
  baseDiameterDp,
  clampControlPercent,
  KBM_MAX_CONTROLS,
  KBM_MAX_LABEL_LEN,
  KBM_MAX_SCALE,
  KBM_MAX_TURBO_RATE_HZ,
  KBM_MIN_SCALE,
  KBM_MIN_TURBO_RATE_HZ,
  KbmBinding,
  KbmCameraMode,
  KbmComboPreset,
  KbmControl,
  KbmControlHaptic,
  KbmControlType,
  KbmKeyCatalog,
  KbmMouseAction,
  kbmMouseActionMeta,
  KbmProfile,
  KbmTriggerMode,
  KbmWheelSector,
} from '../input/VirtualKbmModels';
import type {
  KbmInputSink,
  KbmPillPos,
  KbmStrings,
  KbmTimerScheduler,
} from '../input/VirtualKbmModels';
import { DefaultKbmGestureEngine, KbmHapticCue } from '../input/VirtualKbmEngine';
import { VirtualKbmHapticsPlayer } from '../input/VirtualKbmHaptics';
import { VirtualKbmTemplates } from '../input/VirtualKbmStore';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { kbmRedo, RcStrings, stringsFor } from './AppStrings';
import { FloatingGlass, HairlineDivider, LiquidRowPillButton } from './DesignSystem';
import { GlassBackdrop } from './GlassBackdrop';
import { MotionParams } from './Motion';
import { DarkRcPalette, RcRadii } from './Theme';
import {
  buildKeyComboBinding,
  buildMouseComboBinding,
  formatKbmPercent,
  initialArmedModifiers,
  kbmButtonLabelFontSizeSp,
  kbmControlHapticName,
  kbmControlModeName,
  kbmControlTypeName,
  kbmEditorControlLabel,
  KbmEditorState,
  toggleBindingModifier,
} from './VirtualKbmEditorLogic';
import { VirtualKbmOverlay } from './VirtualKbmOverlay';

const PILL_HEIGHT_VP: number = 30;
const PILL_SNAP_THRESHOLD_VP: number = 14;
const PILL_PORTRAIT_DEFAULT_TOP_Y_VP: number = 60;
const KBM_TURBO_AMBER: string = '#FFFFB340';
const KBM_GUIDE_BLUE: string = '#FF5AC8FA';

const CONTROL_TYPES_TO_ADD: ReadonlyArray<KbmControlType> = [
  KbmControlType.KEY,
  KbmControlType.FIRE_AIM,
  KbmControlType.LOOK_ORB,
  KbmControlType.STICK,
  KbmControlType.WHEEL,
];

const HAPTIC_OPTIONS: ReadonlyArray<KbmControlHaptic> = [
  KbmControlHaptic.OFF,
  KbmControlHaptic.LIGHT,
  KbmControlHaptic.MEDIUM,
  KbmControlHaptic.STRONG,
];

const MOUSE_ACTIONS: ReadonlyArray<KbmMouseAction> = [
  KbmMouseAction.LMB,
  KbmMouseAction.RMB,
  KbmMouseAction.MMB,
  KbmMouseAction.WHEEL_UP,
  KbmMouseAction.WHEEL_DOWN,
];

const EXTRA_FULL_KEYBOARD_KEYS: ReadonlyArray<string> = ['Grave', 'Backslash'];

function clampVal(v: number, lo: number, hi: number): number {
  if (v < lo) {
    return lo;
  }
  if (v > hi) {
    return hi;
  }
  return v;
}

function resolveEditorPillOffset(
  pillPos: KbmPillPos | null,
  viewportW: number,
  viewportH: number,
  pillW: number,
  pillH: number,
  isPortrait: boolean,
): [number, number] {
  const maxX: number = Math.max(0, viewportW - pillW);
  const maxY: number = Math.max(0, viewportH - pillH);
  if (pillPos !== null) {
    const nx: number = Number.isFinite(pillPos.x) ? clampVal(pillPos.x, 0, 1) : 0.5;
    const ny: number = Number.isFinite(pillPos.y) ? clampVal(pillPos.y, 0, 1) : 0;
    return [clampVal(nx * maxX, 0, maxX), clampVal(ny * maxY, 0, maxY)];
  }
  if (!isPortrait) {
    return [
      clampVal(viewportW - pillW - 12, 0, maxX),
      clampVal(4, 0, maxY),
    ];
  }
  return [
    clampVal((viewportW - pillW) / 2, 0, maxX),
    clampVal(PILL_PORTRAIT_DEFAULT_TOP_Y_VP, 0, maxY),
  ];
}

function snapEditorPillPos(
  rawX: number,
  rawY: number,
  viewportW: number,
  viewportH: number,
  pillW: number,
  pillH: number,
): KbmPillPos {
  const maxX: number = Math.max(0, viewportW - pillW);
  const maxY: number = Math.max(0, viewportH - pillH);
  const clampedX: number = clampVal(rawX, 0, maxX);
  const clampedY: number = clampVal(rawY, 0, maxY);
  let snappedX: number = clampedX;
  if (clampedX <= PILL_SNAP_THRESHOLD_VP) {
    snappedX = 0;
  } else if (maxX - clampedX <= PILL_SNAP_THRESHOLD_VP) {
    snappedX = maxX;
  }
  let snappedY: number = clampedY;
  if (clampedY <= PILL_SNAP_THRESHOLD_VP) {
    snappedY = 0;
  } else if (maxY - clampedY <= PILL_SNAP_THRESHOLD_VP) {
    snappedY = maxY;
  }
  return {
    x: maxX > 0 ? clampVal(snappedX / maxX, 0, 1) : 0,
    y: maxY > 0 ? clampVal(snappedY / maxY, 0, 1) : 0,
  };
}

function previewCueForControl(type: KbmControlType): KbmHapticCue {
  switch (type) {
    case KbmControlType.FIRE_AIM:
      return KbmHapticCue.TRIGGER_HEAVY;
    case KbmControlType.STICK:
      return KbmHapticCue.STICK_EDGE;
    case KbmControlType.LOOK_ORB:
      return KbmHapticCue.LOOK_TOUCH;
    case KbmControlType.WHEEL:
      return KbmHapticCue.WHEEL_OPEN;
    case KbmControlType.KEY:
      return KbmHapticCue.KEY_CLICK;
  }
}

function bindingsStructEqual(a: KbmBinding | null, b: KbmBinding | null): boolean {
  if (a === b) {
    return true;
  }
  if (a === null || b === null) {
    return false;
  }
  if (a.mouseAction !== b.mouseAction || a.label !== b.label || a.keyIds.length !== b.keyIds.length) {
    return false;
  }
  for (let i = 0; i < a.keyIds.length; i++) {
    if (a.keyIds[i] !== b.keyIds[i]) {
      return false;
    }
  }
  return true;
}

function sectorsStructEqual(a: ReadonlyArray<KbmWheelSector>, b: ReadonlyArray<KbmWheelSector>): boolean {
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    if (a[i].index !== b[i].index || !bindingsStructEqual(a[i].binding, b[i].binding)) {
      return false;
    }
  }
  return true;
}

function controlsStructEqual(a: ReadonlyArray<KbmControl>, b: ReadonlyArray<KbmControl>): boolean {
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    const ca: KbmControl = a[i];
    const cb: KbmControl = b[i];
    if (
      ca.id !== cb.id ||
      ca.type !== cb.type ||
      ca.x !== cb.x ||
      ca.y !== cb.y ||
      ca.scale !== cb.scale ||
      ca.triggerMode !== cb.triggerMode ||
      ca.stickMode !== cb.stickMode ||
      ca.turboRateHz !== cb.turboRateHz ||
      ca.haptic !== cb.haptic ||
      !bindingsStructEqual(ca.binding, cb.binding) ||
      !sectorsStructEqual(ca.sectors, cb.sectors)
    ) {
      return false;
    }
  }
  return true;
}

function pillPosEqual(a: KbmPillPos | null, b: KbmPillPos | null): boolean {
  if (a === b) {
    return true;
  }
  if (a === null || b === null) {
    return false;
  }
  return a.x === b.x && a.y === b.y;
}

class PreviewKbmSink implements KbmInputSink {
  sendKey(_scan: number, _down: boolean): void {}
  sendMouseButton(_button: number, _down: boolean): void {}
  sendMouseDelta(_dx: number, _dy: number): void {}
  sendWheel(_delta: number, _horizontal: boolean): void {}
  releaseAll(): void {}
}

interface PreviewTimerHandle {
  readonly kind: 'timeout' | 'interval';
  readonly handle: number;
}

class PreviewKbmTimerScheduler implements KbmTimerScheduler {
  private readonly timers: Map<string, PreviewTimerHandle> = new Map<string, PreviewTimerHandle>();

  scheduleOnce(key: string, delayMs: number, action: () => void): void {
    this.cancel(key);
    const id: number = setTimeout((): void => {
      this.timers.delete(key);
      action();
    }, Math.max(0, delayMs));
    this.timers.set(key, { kind: 'timeout', handle: id });
  }

  scheduleRepeat(key: string, initialDelayMs: number, periodMs: number, action: () => void): void {
    this.cancel(key);
    const safePeriod: number = Math.max(10, periodMs);
    const firstId: number = setTimeout((): void => {
      action();
      const repeatId: number = setInterval((): void => {
        action();
      }, safePeriod);
      this.timers.set(key, { kind: 'interval', handle: repeatId });
    }, Math.max(0, initialDelayMs));
    this.timers.set(key, { kind: 'timeout', handle: firstId });
  }

  cancel(key: string): void {
    const entry: PreviewTimerHandle | undefined = this.timers.get(key);
    if (entry !== undefined) {
      if (entry.kind === 'timeout') {
        clearTimeout(entry.handle);
      } else {
        clearInterval(entry.handle);
      }
      this.timers.delete(key);
    }
  }

  cancelAll(): void {
    this.timers.forEach((entry: PreviewTimerHandle): void => {
      if (entry.kind === 'timeout') {
        clearTimeout(entry.handle);
      } else {
        clearInterval(entry.handle);
      }
    });
    this.timers.clear();
  }
}

@ComponentV2
struct KbmBindingSheet {
  @Param control: KbmControl = new KbmControl({ id: 'k', type: KbmControlType.KEY, x: 50, y: 50 });
  @Param backdrop: GlassBackdrop | null = null;
  @Event onApplyBinding: (binding: KbmBinding | null) => void = () => {};
  @Event onApplyWheelSectors: (bindings: Array<KbmBinding | null>) => void = () => {};
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private pickerTab: number = 0; // 0 = Common, 1 = Full Keyboard
  @Local private activeSectorIdx: number = 0;
  @Local private draftBinding: KbmBinding | null = null;
  @Local private draftSectors: Array<KbmBinding | null> = [null, null, null, null, null, null];
  @Local private armedModifiers: string[] = [];
  @Local private labelText: string = '';
  private env: WindowEnvStore = windowEnv;

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get kbmStrings(): KbmStrings {
    return this.strings.kbmStrings;
  }

  @Computed
  get isWheel(): boolean {
    return this.control.type === KbmControlType.WHEEL;
  }

  @Computed
  get currentBinding(): KbmBinding | null {
    return this.isWheel ? this.draftSectors[this.activeSectorIdx] : this.draftBinding;
  }

  aboutToAppear(): void {
    if (this.isWheel) {
      const normalized = this.control.normalizedSectors();
      const next: Array<KbmBinding | null> = [];
      for (let i = 0; i < 6; i++) {
        next.push(normalized[i].binding);
      }
      this.draftSectors = next;
      this.activeSectorIdx = 0;
      this.syncArmedFrom(next[0]);
    } else {
      this.draftBinding = this.control.binding;
      this.syncArmedFrom(this.control.binding);
    }
  }

  private syncArmedFrom(binding: KbmBinding | null): void {
    this.armedModifiers = Array.from(initialArmedModifiers(binding));
    this.labelText = binding !== null ? binding.label : '';
  }

  private setCurrentBinding(binding: KbmBinding | null, resetLabelWhenNull: boolean = false): void {
    if (this.isWheel) {
      const next = this.draftSectors.slice();
      next[this.activeSectorIdx] = binding;
      this.draftSectors = next;
    } else {
      this.draftBinding = binding;
    }
    if (binding !== null) {
      this.labelText = binding.label;
    } else if (resetLabelWhenNull) {
      this.labelText = '';
    }
  }

  private onTapModifier(modId: string): void {
    this.onHaptic();
    const res = toggleBindingModifier(this.currentBinding, new Set<string>(this.armedModifiers), modId);
    this.setCurrentBinding(res[0], false);
    this.armedModifiers = Array.from(res[1]);
  }

  private onTapKey(keyId: string): void {
    this.onHaptic();
    const built = buildKeyComboBinding(this.currentBinding, new Set<string>(this.armedModifiers), keyId);
    const next = this.labelText.length > 0 && built.label.length === 0
      ? built.copy({ label: this.labelText })
      : built;
    this.setCurrentBinding(next, false);
  }

  private onTapMouse(action: KbmMouseAction): void {
    this.onHaptic();
    const built = buildMouseComboBinding(this.currentBinding, new Set<string>(this.armedModifiers), action);
    const next = this.labelText.length > 0 && built.label.length === 0
      ? built.copy({ label: this.labelText })
      : built;
    this.setCurrentBinding(next, false);
  }

  private onTapPresetCombo(preset: KbmComboPreset): void {
    this.onHaptic();
    const next = new KbmBinding({
      keyIds: preset.keyIds,
      mouseAction: null,
      label: this.labelText,
    });
    this.setCurrentBinding(next, false);
    this.armedModifiers = Array.from(initialArmedModifiers(next));
  }

  @Builder
  private renderKeyChip(keyId: string) {
    Stack({ alignContent: Alignment.Center }) {
      Text(KbmKeyCatalog.shortLabel(keyId))
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(
          this.currentBinding !== null && this.currentBinding.keyIds.includes(keyId)
            ? '#FF141519'
            : DarkRcPalette.label,
        )
        .maxLines(1)
    }
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(8)
    .backgroundColor(
      this.currentBinding !== null && this.currentBinding.keyIds.includes(keyId)
        ? '#F2FFFFFF'
        : DarkRcPalette.bgGrouped,
    )
    .border({ width: 1, color: '#33FFFFFF' })
    .onClick((): void => this.onTapKey(keyId))
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        FloatingGlass({
          cornerRadius: RcRadii.card,
          darkOverlay: true,
          backdrop: this.backdrop ?? undefined,
        }) {
          Column({ space: 10 }) {
            Scroll() {
              Column({ space: 10 }) {
                // Header
                Row({ space: 8 }) {
                  Text(
                    this.isWheel
                      ? `${this.kbmStrings.typeWheel} (${this.activeSectorIdx + 1}/6)`
                      : this.kbmStrings.propBind,
                  )
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(DarkRcPalette.label)
                    .layoutWeight(1)

                  Text(
                    this.currentBinding !== null && !this.currentBinding.isEmpty()
                      ? this.currentBinding.displayText()
                      : this.kbmStrings.pickerNoKey,
                  )
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(KBM_GUIDE_BLUE)

                  LiquidRowPillButton({
                    text: this.kbmStrings.pickerClear,
                    darkOverlay: true,
                    onAction: (): void => {
                      this.setCurrentBinding(null, true);
                      this.armedModifiers = [];
                    },
                    onHaptic: (): void => this.onHaptic(),
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                // Wheel 6-sector selector
                if (this.isWheel) {
                  Row({ space: 4 }) {
                    ForEach(
                      [0, 1, 2, 3, 4, 5],
                      (idx: number): void => {
                        Stack({ alignContent: Alignment.Center }) {
                          Text(
                            this.draftSectors[idx] !== null && !this.draftSectors[idx]!.isEmpty()
                              ? this.draftSectors[idx]!.compactDisplayText()
                              : `${idx + 1}`,
                          )
                            .fontSize(10)
                            .fontWeight(this.activeSectorIdx === idx ? FontWeight.Bold : FontWeight.Medium)
                            .fontColor(this.activeSectorIdx === idx ? '#FF141519' : DarkRcPalette.label)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .layoutWeight(1)
                        .height(30)
                        .borderRadius(RcRadii.pill)
                        .backgroundColor(
                          this.activeSectorIdx === idx ? '#F2FFFFFF' : DarkRcPalette.bgGrouped,
                        )
                        .onClick((): void => {
                          this.onHaptic();
                          this.activeSectorIdx = idx;
                          this.syncArmedFrom(this.draftSectors[idx]);
                        })
                      },
                      (idx: number): string => `sec_${idx}`,
                    )
                  }
                  .width('100%')
                }

                // Modifier arming strip
                Row({ space: 6 }) {
                  ForEach(
                    KbmKeyCatalog.modifierIds as string[],
                    (modId: string): void => {
                      Stack({ alignContent: Alignment.Center }) {
                        Text(modId)
                          .fontSize(11)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.armedModifiers.includes(modId) ? '#FF141519' : DarkRcPalette.label)
                      }
                      .layoutWeight(1)
                      .height(28)
                      .borderRadius(RcRadii.pill)
                      .backgroundColor(
                        this.armedModifiers.includes(modId) ? KBM_GUIDE_BLUE : DarkRcPalette.bgGrouped,
                      )
                      .onClick((): void => this.onTapModifier(modId))
                    },
                    (modId: string): string => modId,
                  )
                }
                .width('100%')

                // Custom label field
                TextInput({ text: this.labelText, placeholder: this.kbmStrings.pickerLabelPlaceholder })
                  .maxLength(KBM_MAX_LABEL_LEN)
                  .height(34)
                  .fontSize(12)
                  .fontColor(DarkRcPalette.label)
                  .placeholderColor(DarkRcPalette.label3)
                  .backgroundColor(DarkRcPalette.bgField)
                  .borderRadius(RcRadii.chip)
                  .onChange((val: string): void => {
                    this.labelText = val;
                    const cur = this.currentBinding;
                    if (cur !== null) {
                      this.setCurrentBinding(cur.copy({ label: val }), false);
                    }
                  })

                // Picker mode tabs (Common vs Full keyboard)
                Row({ space: 4 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Text(this.kbmStrings.pickerTabCommon)
                      .fontSize(11)
                      .fontWeight(this.pickerTab === 0 ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.pickerTab === 0 ? '#FF141519' : DarkRcPalette.label)
                  }
                  .layoutWeight(1)
                  .height(28)
                  .borderRadius(RcRadii.pill)
                  .backgroundColor(this.pickerTab === 0 ? '#F2FFFFFF' : Color.Transparent)
                  .onClick((): void => {
                    this.pickerTab = 0;
                  })

                  Stack({ alignContent: Alignment.Center }) {
                    Text(this.kbmStrings.pickerTabFull)
                      .fontSize(11)
                      .fontWeight(this.pickerTab === 1 ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.pickerTab === 1 ? '#FF141519' : DarkRcPalette.label)
                  }
                  .layoutWeight(1)
                  .height(28)
                  .borderRadius(RcRadii.pill)
                  .backgroundColor(this.pickerTab === 1 ? '#F2FFFFFF' : Color.Transparent)
                  .onClick((): void => {
                    this.pickerTab = 1;
                  })
                }
                .width('100%')
                .padding(3)
                .borderRadius(RcRadii.pill)
                .backgroundColor(DarkRcPalette.segTrack)

                // Key & Mouse Picker content
                if (this.pickerTab === 0) {
                  // Mouse actions
                  Row({ space: 6 }) {
                    ForEach(
                      MOUSE_ACTIONS as KbmMouseAction[],
                      (action: KbmMouseAction): void => {
                        Stack({ alignContent: Alignment.Center }) {
                          Text(kbmMouseActionMeta(action).shortLabel)
                            .fontSize(11)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(
                              this.currentBinding !== null && this.currentBinding.mouseAction === action
                                ? '#FF141519'
                                : DarkRcPalette.label,
                            )
                        }
                        .layoutWeight(1)
                        .height(30)
                        .borderRadius(8)
                        .backgroundColor(
                          this.currentBinding !== null && this.currentBinding.mouseAction === action
                            ? '#F2FFFFFF'
                            : DarkRcPalette.bgGrouped,
                        )
                        .border({ width: 1, color: '#33FFFFFF' })
                        .onClick((): void => this.onTapMouse(action))
                      },
                      (action: KbmMouseAction): string => action,
                    )
                  }
                  .width('100%')

                  // Common combos
                  Row({ space: 6 }) {
                    ForEach(
                      KbmKeyCatalog.commonCombos as KbmComboPreset[],
                      (preset: KbmComboPreset): void => {
                        Stack({ alignContent: Alignment.Center }) {
                          Text(preset.label)
                            .fontSize(10)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(DarkRcPalette.label)
                            .maxLines(1)
                        }
                        .layoutWeight(1)
                        .height(28)
                        .borderRadius(8)
                        .backgroundColor(DarkRcPalette.bgGrouped)
                        .onClick((): void => this.onTapPresetCombo(preset))
                      },
                      (preset: KbmComboPreset): string => preset.label,
                    )
                  }
                  .width('100%')

                  // Common game keys grid
                  Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
                    ForEach(
                      KbmKeyCatalog.commonGameKeyIds as string[],
                      (keyId: string): void => {
                        this.renderKeyChip(keyId)
                      },
                      (keyId: string): string => keyId,
                    )
                  }
                  .width('100%')
                } else {
                  // Full keyboard rows
                  ForEach(
                    KbmKeyCatalog.fullKeyboardRows as string[][],
                    (rowKeys: string[], rowIdx: number): void => {
                      Scroll() {
                        Row({ space: 4 }) {
                          ForEach(
                            rowKeys,
                            (keyId: string): void => {
                              this.renderKeyChip(keyId)
                            },
                            (keyId: string): string => `${rowIdx}_${keyId}`,
                          )
                        }
                      }
                      .scrollable(ScrollDirection.Horizontal)
                      .scrollBar(BarState.Off)
                      .width('100%')
                    },
                    (_rowKeys: string[], rowIdx: number): string => `kb_row_${rowIdx}`,
                  )

                  // Extra Grave (`) and Backslash (\) row matching Android
                  Scroll() {
                    Row({ space: 4 }) {
                      ForEach(
                        EXTRA_FULL_KEYBOARD_KEYS as string[],
                        (keyId: string): void => {
                          this.renderKeyChip(keyId)
                        },
                        (keyId: string): string => `extra_${keyId}`,
                      )
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }
              }
              .width('100%')
            }
            .flexShrink(1)
            .scrollBar(BarState.Off)

            HairlineDivider({ darkOverlay: true })

            // Footer buttons
            Row({ space: 8 }) {
              Blank()
              LiquidRowPillButton({
                text: this.kbmStrings.cancel,
                darkOverlay: true,
                onAction: (): void => this.onDismiss(),
                onHaptic: (): void => this.onHaptic(),
              })
              LiquidRowPillButton({
                text: this.kbmStrings.done,
                primary: true,
                darkOverlay: true,
                onAction: (): void => {
                  if (this.isWheel) {
                    this.onApplyWheelSectors(this.draftSectors);
                  } else {
                    this.onApplyBinding(this.draftBinding);
                  }
                },
                onHaptic: (): void => this.onHaptic(),
              })
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: '100%' })
          .padding(14)
        }
      }
      .width('94%')
      .constraintSize({ maxWidth: 520, maxHeight: '94%' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#A605060A')
  }
}

/**
 * Full-screen Virtual Keyboard & Mouse layout editor with 25x25 alignment grid, snap guides,
 * 10-step undo/redo, live Test Mode preview, radius-aware scaling, per-control haptic preview,
 * discard confirmation, and 2-tab binding sheet.
 */
@ComponentV2
export struct VirtualKbmEditor {
  @Param profile: KbmProfile = VirtualKbmTemplates.defaultProfile();
  @Param isPortrait: boolean = false;
  @Param pillPos: KbmPillPos | null = null;
  @Param backdrop: GlassBackdrop | null = null;
  @Param haptics: VirtualKbmHapticsPlayer | null = null;
  @Event onSave: (landscape: KbmControl[], portrait: KbmControl[], pillPos: KbmPillPos | null) => void = () => {};
  @Event onCancel: () => void = () => {};
  @Event onHaptic: (level: KbmControlHaptic, cue?: KbmHapticCue) => void = () => {};

  @Local private editor: KbmEditorState = new KbmEditorState([]);
  @Local private innerW: number = 0;
  @Local private innerH: number = 0;
  @Local private dragControlId: string | null = null;
  @Local private dragX: number = 50;
  @Local private dragY: number = 50;
  @Local private guideX: number | null = null;
  @Local private guideY: number | null = null;
  @Local private addMenuOpen: boolean = false;
  @Local private bindingSheetOpen: boolean = false;
  @Local private isTesting: boolean = false;
  @Local private showDiscardModal: boolean = false;
  @Local private draftScale: number | null = null;
  @Local private draftTurboRate: number | null = null;
  @Local private draftPillPos: KbmPillPos | null = null;
  @Local private pillW: number = 96;
  @Local private pillH: number = PILL_HEIGHT_VP;
  @Local private pillDragging: boolean = false;
  @Local private pillDragX: number = 0;
  @Local private pillDragY: number = 0;

  private dragStartPctX: number = 50;
  private dragStartPctY: number = 50;
  private pillStartX: number = 0;
  private pillStartY: number = 0;
  private editingPortrait: boolean = false;
  private initialControls: KbmControl[] = [];
  private initialPillPos: KbmPillPos | null = null;
  private previewTimers: PreviewKbmTimerScheduler | null = null;
  private previewEngine: DefaultKbmGestureEngine | null = null;
  private readonly gridSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private readonly gridCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.gridSettings);
  private gridReady: boolean = false;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get kbmStrings(): KbmStrings {
    return this.strings.kbmStrings;
  }

  @Computed
  get selectedControl(): KbmControl | null {
    return this.editor.selected;
  }

  @Computed
  get isDragging(): boolean {
    return this.dragControlId !== null || this.pillDragging;
  }

  @Computed
  get isDirty(): boolean {
    return (
      !controlsStructEqual(this.editor.controls, this.initialControls) ||
      !pillPosEqual(this.draftPillPos, this.initialPillPos)
    );
  }

  @Computed
  get previewProfile(): KbmProfile {
    return this.profile.copy({
      layouts: this.profile.layouts.withOrientation(this.editingPortrait, this.editor.controls),
    });
  }

  aboutToAppear(): void {
    this.editingPortrait = this.isPortrait;
    const initialControls: KbmControl[] = this.profile.layouts.forOrientation(this.editingPortrait);
    this.initialControls = initialControls.slice();
    this.initialPillPos = this.pillPos;
    this.editor = new KbmEditorState(initialControls);
    this.draftPillPos = this.pillPos;
  }

  aboutToDisappear(): void {
    this.stopPreviewEngine();
  }

  private ensurePreviewEngine(): DefaultKbmGestureEngine {
    if (this.previewTimers === null) {
      this.previewTimers = new PreviewKbmTimerScheduler();
    }
    if (this.previewEngine === null) {
      this.previewEngine = new DefaultKbmGestureEngine(
        new PreviewKbmSink(),
        this.previewTimers,
        undefined,
        (cue: KbmHapticCue, level: KbmControlHaptic): void => {
          this.playFeedback(level, cue);
        },
        (cue: KbmHapticCue): void => {
          this.playFeedback(KbmControlHaptic.LIGHT, cue);
        },
      );
    }
    return this.previewEngine;
  }

  private stopPreviewEngine(): void {
    if (this.previewEngine !== null) {
      this.previewEngine.releaseAll(false);
    }
    if (this.previewTimers !== null) {
      this.previewTimers.cancelAll();
    }
  }

  private enterTestMode(): void {
    this.addMenuOpen = false;
    this.bindingSheetOpen = false;
    this.draftScale = null;
    this.draftTurboRate = null;
    this.ensurePreviewEngine();
    this.isTesting = true;
  }

  private exitTestMode(): void {
    this.stopPreviewEngine();
    this.isTesting = false;
  }

  private drawAlignmentGrid(): void {
    if (!this.gridReady) {
      return;
    }
    const w: number = this.gridCtx.width;
    const h: number = this.gridCtx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.gridCtx.clearRect(0, 0, w, h);
    this.gridCtx.strokeStyle = '#0AFFFFFF';
    this.gridCtx.lineWidth = 1;
    this.gridCtx.beginPath();
    for (let i = 1; i < 25; i++) {
      const x: number = (w * i) / 25;
      const y: number = (h * i) / 25;
      this.gridCtx.moveTo(x, 0);
      this.gridCtx.lineTo(x, h);
      this.gridCtx.moveTo(0, y);
      this.gridCtx.lineTo(w, y);
    }
    this.gridCtx.stroke();
  }

  private playFeedback(level: KbmControlHaptic, cue: KbmHapticCue = KbmHapticCue.KEY_CLICK): void {
    if (level === KbmControlHaptic.OFF) {
      return;
    }
    if (this.haptics !== null) {
      this.haptics.playPreview(level, cue);
    } else {
      this.onHaptic(level, cue);
    }
  }

  private effectiveControlScale(control: KbmControl): number {
    if (this.editor.selectedId === control.id && this.draftScale !== null) {
      return this.draftScale;
    }
    return control.scale;
  }

  private clampedControlPercent(control: KbmControl): [number, number] {
    const scale: number = this.effectiveControlScale(control);
    const radius: number = (baseDiameterDp(control) * scale) / 2;
    return clampControlPercent(control.x, control.y, radius, this.innerW, this.innerH);
  }

  private controlDisplayX(control: KbmControl): number {
    const pct: number = this.dragControlId === control.id
      ? this.dragX
      : this.clampedControlPercent(control)[0];
    return (pct / 100) * this.innerW;
  }

  private controlDisplayY(control: KbmControl): number {
    const pct: number = this.dragControlId === control.id
      ? this.dragY
      : this.clampedControlPercent(control)[1];
    return (pct / 100) * this.innerH;
  }

  private pillOffset(): [number, number] {
    if (this.pillDragging) {
      return [this.pillDragX, this.pillDragY];
    }
    return resolveEditorPillOffset(
      this.draftPillPos,
      this.innerW,
      this.innerH,
      this.pillW,
      this.pillH,
      this.editingPortrait,
    );
  }

  private requestCancel(): void {
    this.addMenuOpen = false;
    if (this.isDirty) {
      this.showDiscardModal = true;
    } else {
      this.onCancel();
    }
  }

  private commitSave(): void {
    const landscape = this.editingPortrait ? this.profile.layouts.landscape : this.editor.controls;
    const portrait = this.editingPortrait ? this.editor.controls : this.profile.layouts.portrait;
    this.onSave(landscape, portrait, this.draftPillPos);
  }

  @Builder
  private renderTopBar() {
    Column() {
      FloatingGlass({
        cornerRadius: RcRadii.pill,
        darkOverlay: true,
        backdrop: this.backdrop ?? undefined,
      }) {
        Row({ space: 6 }) {
          Scroll() {
            Row({ space: 6 }) {
              LiquidRowPillButton({
                text: `+ ${this.kbmStrings.addControl}`,
                darkOverlay: true,
                isEnabled: this.editor.controls.length < KBM_MAX_CONTROLS && !this.isDragging,
                onAction: (): void => {
                  if (this.editor.controls.length < KBM_MAX_CONTROLS) {
                    this.addMenuOpen = !this.addMenuOpen;
                    this.playFeedback(KbmControlHaptic.LIGHT);
                  }
                },
              })
                .opacity(this.editor.controls.length < KBM_MAX_CONTROLS ? 1 : 0.4)

              LiquidRowPillButton({
                text: this.kbmStrings.testMode,
                darkOverlay: true,
                isEnabled: !this.isDragging,
                onAction: (): void => {
                  this.playFeedback(KbmControlHaptic.LIGHT);
                  this.enterTestMode();
                },
              })

              LiquidRowPillButton({
                text: this.kbmStrings.undo,
                darkOverlay: true,
                isEnabled: this.editor.canUndo && !this.isDragging,
                onAction: (): void => {
                  if (this.editor.canUndo) {
                    this.draftScale = null;
                    this.draftTurboRate = null;
                    this.editor = this.editor.undo();
                    this.playFeedback(KbmControlHaptic.LIGHT);
                  }
                },
              })
                .opacity(this.editor.canUndo ? 1 : 0.4)

              LiquidRowPillButton({
                text: kbmRedo(this.kbmStrings),
                darkOverlay: true,
                isEnabled: this.editor.canRedo && !this.isDragging,
                onAction: (): void => {
                  if (this.editor.canRedo) {
                    this.draftScale = null;
                    this.draftTurboRate = null;
                    this.editor = this.editor.redo();
                    this.playFeedback(KbmControlHaptic.LIGHT);
                  }
                },
              })
                .opacity(this.editor.canRedo ? 1 : 0.4)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .align(Alignment.Start)
          .layoutWeight(1)

          LiquidRowPillButton({
            text: this.kbmStrings.cancel,
            darkOverlay: true,
            isEnabled: !this.isDragging,
            onAction: (): void => {
              this.playFeedback(KbmControlHaptic.LIGHT);
              this.requestCancel();
            },
          })

          LiquidRowPillButton({
            text: this.kbmStrings.done,
            primary: true,
            darkOverlay: true,
            isEnabled: !this.isDragging,
            onAction: (): void => {
              this.playFeedback(KbmControlHaptic.MEDIUM);
              this.commitSave();
            },
          })
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('94%')
    .constraintSize({ maxWidth: 560 })
    .margin({ top: 8 })
    .opacity(this.isDragging ? 0.15 : 1)
    .enabled(!this.isDragging)
    .hitTestBehavior(this.isDragging ? HitTestMode.None : HitTestMode.Default)
  }

  @Builder
  private renderAddMenu() {
    Column() {
      FloatingGlass({
        cornerRadius: RcRadii.card,
        darkOverlay: true,
        backdrop: this.backdrop ?? undefined,
      }) {
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
          ForEach(
            CONTROL_TYPES_TO_ADD as KbmControlType[],
            (type: KbmControlType): void => {
              LiquidRowPillButton({
                text: kbmControlTypeName(this.kbmStrings, type),
                darkOverlay: true,
                onAction: (): void => {
                  this.draftScale = null;
                  this.draftTurboRate = null;
                  this.editor = this.editor.addControl(type);
                  this.addMenuOpen = false;
                  this.playFeedback(KbmControlHaptic.MEDIUM);
                },
              })
            },
            (type: KbmControlType): string => type,
          )
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      }
    }
    .width('94%')
    .constraintSize({ maxWidth: 560 })
    .margin({ top: 56 })
  }

  @Builder
  private renderEditableControl(control: KbmControl) {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 2 }) {
        Text(kbmEditorControlLabel(control))
          .fontSize(kbmButtonLabelFontSizeSp(kbmEditorControlLabel(control), this.effectiveControlScale(control)))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.editor.selectedId === control.id ? '#FF111318' : '#F2FFFFFF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Clip })

        if (control.type === KbmControlType.KEY || control.type === KbmControlType.FIRE_AIM) {
          Text(kbmControlModeName(this.kbmStrings, control))
            .fontSize(Math.max(7, 8 * this.effectiveControlScale(control)))
            .fontColor(this.editor.selectedId === control.id ? '#CC111318' : '#B3FFFFFF')
        }
      }

      if (
        (control.type === KbmControlType.KEY || control.type === KbmControlType.FIRE_AIM) &&
        control.triggerMode === KbmTriggerMode.TURBO
      ) {
        Circle({ width: 5, height: 5 })
          .fill(KBM_TURBO_AMBER)
          .position({ x: (baseDiameterDp(control) * this.effectiveControlScale(control)) / 2, y: 5.5 })
          .markAnchor({ x: '50%', y: '50%' })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width(baseDiameterDp(control) * this.effectiveControlScale(control))
    .height(baseDiameterDp(control) * this.effectiveControlScale(control))
    .borderRadius((baseDiameterDp(control) * this.effectiveControlScale(control)) / 2)
    .backgroundColor(
      this.editor.selectedId === control.id
        ? '#E6FFFFFF'
        : control.type === KbmControlType.FIRE_AIM
          ? '#592B1618'
          : '#4D141720',
    )
    .border({
      width: this.editor.selectedId === control.id ? 2.2 : 1.2,
      color: this.editor.selectedId === control.id ? KBM_GUIDE_BLUE : '#66FFFFFF',
    })
    .position({
      x: this.controlDisplayX(control),
      y: this.controlDisplayY(control),
    })
    .markAnchor({ x: '50%', y: '50%' })
    .onClick((): void => {
      this.addMenuOpen = false;
      this.draftScale = null;
      this.draftTurboRate = null;
      this.editor = this.editor.select(control.id);
      this.playFeedback(KbmControlHaptic.LIGHT);
    })
    .gesture(
      PanGesture({ fingers: 1, distance: 6 })
        .onActionStart((): void => {
          this.addMenuOpen = false;
          this.draftScale = null;
          this.draftTurboRate = null;
          this.editor = this.editor.select(control.id);
          const clamped: [number, number] = this.clampedControlPercent(control);
          this.dragControlId = control.id;
          this.dragStartPctX = clamped[0];
          this.dragStartPctY = clamped[1];
          this.dragX = clamped[0];
          this.dragY = clamped[1];
        })
        .onActionUpdate((event: GestureEvent): void => {
          if (this.innerW <= 0 || this.innerH <= 0) {
            return;
          }
          const rawX: number = this.dragStartPctX + (event.offsetX / this.innerW) * 100;
          const rawY: number = this.dragStartPctY + (event.offsetY / this.innerH) * 100;
          const radiusDp: number = (baseDiameterDp(control) * control.scale) / 2;
          const snapped = this.editor.snap(control.id, rawX, rawY, this.innerW, this.innerH, radiusDp);
          this.dragX = snapped.x;
          this.dragY = snapped.y;
          this.guideX = snapped.guideX;
          this.guideY = snapped.guideY;
        })
        .onActionEnd((): void => {
          if (this.dragControlId === control.id) {
            this.editor = this.editor.moveControl(control.id, this.dragX, this.dragY);
            this.dragControlId = null;
            this.guideX = null;
            this.guideY = null;
          }
        })
        .onActionCancel((): void => {
          if (this.dragControlId === control.id) {
            this.dragControlId = null;
            this.guideX = null;
            this.guideY = null;
          }
        }),
    )
  }

  @Builder
  private renderEditorUnlockPill() {
    Row({ space: 6 }) {
      Text(this.kbmStrings.unlockCursor)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFFFF')
        .maxLines(1)
    }
    .height(PILL_HEIGHT_VP)
    .padding({ left: 12, right: 12 })
    .alignItems(VerticalAlign.Center)
    .borderRadius(RcRadii.pill)
    .backgroundColor('#B816181E')
    .border({ width: 1, color: '#805AC8FA' })
    .opacity(this.dragControlId !== null ? 0.35 : 1)
    .position({
      x: this.pillOffset()[0],
      y: this.pillOffset()[1],
    })
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      const w: number = Number(newArea.width);
      const h: number = Number(newArea.height);
      if (Number.isFinite(w) && w > 0 && w !== this.pillW) {
        this.pillW = w;
      }
      if (Number.isFinite(h) && h > 0 && h !== this.pillH) {
        this.pillH = h;
      }
    })
    .gesture(
      PanGesture({ fingers: 1, distance: 4 })
        .onActionStart((): void => {
          const cur: [number, number] = resolveEditorPillOffset(
            this.draftPillPos,
            this.innerW,
            this.innerH,
            this.pillW,
            this.pillH,
            this.editingPortrait,
          );
          this.pillStartX = cur[0];
          this.pillStartY = cur[1];
          this.pillDragX = cur[0];
          this.pillDragY = cur[1];
          this.pillDragging = true;
        })
        .onActionUpdate((event: GestureEvent): void => {
          const maxX: number = Math.max(0, this.innerW - this.pillW);
          const maxY: number = Math.max(0, this.innerH - this.pillH);
          this.pillDragX = clampVal(this.pillStartX + event.offsetX, 0, maxX);
          this.pillDragY = clampVal(this.pillStartY + event.offsetY, 0, maxY);
        })
        .onActionEnd((): void => {
          const snapped: KbmPillPos = snapEditorPillPos(
            this.pillDragX,
            this.pillDragY,
            this.innerW,
            this.innerH,
            this.pillW,
            this.pillH,
          );
          this.getUIContext().animateTo(
            MotionParams.capsuleSnap(),
            (): void => {
              this.pillDragging = false;
              this.draftPillPos = snapped;
            },
          );
        })
        .onActionCancel((): void => {
          this.pillDragging = false;
        }),
    )
  }

  @Builder
  private renderInspector() {
    if (this.selectedControl !== null) {
      Column() {
        FloatingGlass({
          cornerRadius: RcRadii.card,
          darkOverlay: true,
          backdrop: this.backdrop ?? undefined,
        }) {
          Column({ space: 8 }) {
            Scroll() {
              Row({ space: 6 }) {
                Text(`${kbmControlTypeName(this.kbmStrings, this.selectedControl!.type)} · ${kbmEditorControlLabel(this.selectedControl!)}`)
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(DarkRcPalette.label)
                  .margin({ right: 4 })

                if (
                  this.selectedControl!.type === KbmControlType.KEY ||
                  this.selectedControl!.type === KbmControlType.FIRE_AIM ||
                  this.selectedControl!.type === KbmControlType.WHEEL
                ) {
                  LiquidRowPillButton({
                    text: this.selectedControl!.type === KbmControlType.WHEEL ? this.kbmStrings.propSectors : this.kbmStrings.propBind,
                    primary: true,
                    darkOverlay: true,
                    onAction: (): void => {
                      this.bindingSheetOpen = true;
                      this.playFeedback(KbmControlHaptic.LIGHT);
                    },
                  })
                }

                if (
                  this.selectedControl!.type === KbmControlType.KEY ||
                  this.selectedControl!.type === KbmControlType.FIRE_AIM ||
                  this.selectedControl!.type === KbmControlType.STICK
                ) {
                  LiquidRowPillButton({
                    text: kbmControlModeName(this.kbmStrings, this.selectedControl!),
                    darkOverlay: true,
                    onAction: (): void => {
                      const target = this.selectedControl;
                      if (target !== null) {
                        this.draftTurboRate = null;
                        this.editor = this.editor.cycleMode(target.id);
                        this.playFeedback(KbmControlHaptic.LIGHT);
                      }
                    },
                  })
                }

                LiquidRowPillButton({
                  text: this.kbmStrings.propClone,
                  darkOverlay: true,
                  isEnabled: this.editor.controls.length < KBM_MAX_CONTROLS,
                  onAction: (): void => {
                    this.draftScale = null;
                    this.draftTurboRate = null;
                    this.editor = this.editor.cloneSelected();
                    this.playFeedback(KbmControlHaptic.LIGHT);
                  },
                })
                  .opacity(this.editor.controls.length < KBM_MAX_CONTROLS ? 1 : 0.4)

                LiquidRowPillButton({
                  text: this.kbmStrings.delete,
                  darkOverlay: true,
                  onAction: (): void => {
                    this.draftScale = null;
                    this.draftTurboRate = null;
                    this.editor = this.editor.deleteSelected();
                    this.playFeedback(KbmControlHaptic.MEDIUM);
                  },
                })
              }
              .alignItems(VerticalAlign.Center)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')

            // Per-control 4-option haptic row with control-type preview cue
            Scroll() {
              Row({ space: 6 }) {
                Text(this.kbmStrings.editorHapticLabel)
                  .fontSize(11)
                  .fontColor(DarkRcPalette.label2)

                ForEach(
                  HAPTIC_OPTIONS as KbmControlHaptic[],
                  (option: KbmControlHaptic): void => {
                    LiquidRowPillButton({
                      text: kbmControlHapticName(this.kbmStrings, option),
                      primary: this.selectedControl !== null && this.selectedControl.haptic === option,
                      darkOverlay: true,
                      onAction: (): void => {
                        const target = this.selectedControl;
                        if (target !== null) {
                          this.editor = this.editor.setHaptic(target.id, option);
                          if (option !== KbmControlHaptic.OFF) {
                            this.playFeedback(option, previewCueForControl(target.type));
                          }
                        }
                      },
                    })
                  },
                  (option: KbmControlHaptic): string => `hap_${option}`,
                )
              }
              .alignItems(VerticalAlign.Center)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')

            // Scale slider with draft state + Reset (100%) button
            Row({ space: 8 }) {
              Text(this.kbmStrings.editorSizeLabel)
                .fontSize(11)
                .fontColor(DarkRcPalette.label2)

              Slider({
                value: (this.draftScale !== null ? this.draftScale : this.selectedControl!.scale) * 100,
                min: KBM_MIN_SCALE * 100,
                max: KBM_MAX_SCALE * 100,
                step: 0.01,
                style: SliderStyle.OutSet,
              })
                .layoutWeight(1)
                .trackColor('#33FFFFFF')
                .selectedColor('#FFFFFFFF')
                .onChange((percent: number, mode: SliderChangeMode): void => {
                  const target = this.selectedControl;
                  if (target === null) {
                    return;
                  }
                  const val = percent / 100;
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.draftScale = val;
                  } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                    this.draftScale = null;
                    this.editor = this.editor.setScale(target.id, val, this.innerW, this.innerH);
                  }
                })

              Text(formatKbmPercent(this.draftScale !== null ? this.draftScale : this.selectedControl!.scale))
                .fontSize(11)
                .fontColor(DarkRcPalette.label2)
                .width(38)
                .textAlign(TextAlign.End)

              LiquidRowPillButton({
                text: this.kbmStrings.editorResetLabel,
                darkOverlay: true,
                isEnabled: (this.draftScale !== null ? this.draftScale : this.selectedControl!.scale) !== 1,
                onAction: (): void => {
                  const target = this.selectedControl;
                  if (target !== null) {
                    this.draftScale = null;
                    this.editor = this.editor.setScale(target.id, 1, this.innerW, this.innerH);
                    this.playFeedback(KbmControlHaptic.LIGHT);
                  }
                },
              })
                .opacity((this.draftScale !== null ? this.draftScale : this.selectedControl!.scale) !== 1 ? 1 : 0.4)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            // Turbo rate slider with -/+ step buttons, draft state, and anti-cheat hint
            if (
              (this.selectedControl!.type === KbmControlType.KEY || this.selectedControl!.type === KbmControlType.FIRE_AIM) &&
              this.selectedControl!.triggerMode === KbmTriggerMode.TURBO
            ) {
              Row({ space: 6 }) {
                Text(this.kbmStrings.turboRateLabel)
                  .fontSize(11)
                  .fontColor(DarkRcPalette.label2)

                LiquidRowPillButton({
                  text: '-',
                  darkOverlay: true,
                  isEnabled: (this.draftTurboRate !== null ? this.draftTurboRate : this.selectedControl!.turboRateHz) > KBM_MIN_TURBO_RATE_HZ,
                  onAction: (): void => {
                    const target = this.selectedControl;
                    if (target !== null) {
                      const cur: number = this.draftTurboRate !== null ? this.draftTurboRate : target.turboRateHz;
                      this.draftTurboRate = null;
                      this.editor = this.editor.setTurboRate(target.id, Math.max(KBM_MIN_TURBO_RATE_HZ, cur - 1));
                      this.playFeedback(KbmControlHaptic.LIGHT);
                    }
                  },
                })
                  .opacity((this.draftTurboRate !== null ? this.draftTurboRate : this.selectedControl!.turboRateHz) > KBM_MIN_TURBO_RATE_HZ ? 1 : 0.4)

                Slider({
                  value: this.draftTurboRate !== null ? this.draftTurboRate : this.selectedControl!.turboRateHz,
                  min: KBM_MIN_TURBO_RATE_HZ,
                  max: KBM_MAX_TURBO_RATE_HZ,
                  step: 1,
                  style: SliderStyle.OutSet,
                })
                  .layoutWeight(1)
                  .trackColor('#33FFFFFF')
                  .selectedColor(KBM_TURBO_AMBER)
                  .onChange((val: number, mode: SliderChangeMode): void => {
                    const target = this.selectedControl;
                    if (target === null) {
                      return;
                    }
                    const rounded: number = clampVal(Math.round(val), KBM_MIN_TURBO_RATE_HZ, KBM_MAX_TURBO_RATE_HZ);
                    if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                      this.draftTurboRate = rounded;
                    } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                      this.draftTurboRate = null;
                      this.editor = this.editor.setTurboRate(target.id, rounded);
                    }
                  })

                LiquidRowPillButton({
                  text: '+',
                  darkOverlay: true,
                  isEnabled: (this.draftTurboRate !== null ? this.draftTurboRate : this.selectedControl!.turboRateHz) < KBM_MAX_TURBO_RATE_HZ,
                  onAction: (): void => {
                    const target = this.selectedControl;
                    if (target !== null) {
                      const cur: number = this.draftTurboRate !== null ? this.draftTurboRate : target.turboRateHz;
                      this.draftTurboRate = null;
                      this.editor = this.editor.setTurboRate(target.id, Math.min(KBM_MAX_TURBO_RATE_HZ, cur + 1));
                      this.playFeedback(KbmControlHaptic.LIGHT);
                    }
                  },
                })
                  .opacity((this.draftTurboRate !== null ? this.draftTurboRate : this.selectedControl!.turboRateHz) < KBM_MAX_TURBO_RATE_HZ ? 1 : 0.4)

                Text(`${this.draftTurboRate !== null ? this.draftTurboRate : this.selectedControl!.turboRateHz} ${this.kbmStrings.turboRateUnit}`)
                  .fontSize(11)
                  .fontColor(KBM_TURBO_AMBER)
                  .maxLines(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Text(this.kbmStrings.turboAntiCheatHint)
                .fontSize(11)
                .lineHeight(14)
                .fontColor(KBM_TURBO_AMBER)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
          }
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        }
      }
      .width('94%')
      .constraintSize({ maxWidth: 560 })
      .margin({ bottom: 8 })
      .opacity(this.isDragging ? 0.15 : 1)
      .enabled(!this.isDragging)
      .hitTestBehavior(this.isDragging ? HitTestMode.None : HitTestMode.Default)
    }
  }

  @Builder
  private renderDiscardModal() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        FloatingGlass({
          cornerRadius: RcRadii.card,
          darkOverlay: true,
          backdrop: this.backdrop ?? undefined,
        }) {
          Column({ space: 12 }) {
            Text(this.kbmStrings.editorDiscardTitle)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(DarkRcPalette.label)
              .width('100%')

            Row({ space: 8 }) {
              Blank()
              LiquidRowPillButton({
                text: this.kbmStrings.editorKeepEditing,
                darkOverlay: true,
                onAction: (): void => {
                  this.showDiscardModal = false;
                },
                onHaptic: (): void => this.playFeedback(KbmControlHaptic.LIGHT),
              })
              LiquidRowPillButton({
                text: this.kbmStrings.editorDiscardAction,
                primary: true,
                darkOverlay: true,
                onAction: (): void => {
                  this.showDiscardModal = false;
                  this.onCancel();
                },
                onHaptic: (): void => this.playFeedback(KbmControlHaptic.MEDIUM),
              })
            }
            .width('100%')
          }
          .padding(14)
        }
      }
      .width('86%')
      .constraintSize({ maxWidth: 360 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#9905060A')
  }

  build() {
    if (this.isTesting) {
      Stack({ alignContent: Alignment.Top }) {
        VirtualKbmOverlay({
          profile: this.previewProfile,
          isPortrait: this.editingPortrait,
          pillPos: this.draftPillPos,
          gyroActive: false,
          engine: this.previewEngine,
          haptics: this.haptics,
          backdrop: this.backdrop,
          isTesting: true,
          onPillPosChange: (pos: KbmPillPos): void => {
            this.draftPillPos = pos;
          },
          onHaptic: (level: KbmControlHaptic, cue?: KbmHapticCue): void => {
            this.playFeedback(level, cue);
          },
        })

        Row() {
          Text(this.kbmStrings.editorTestingBadge)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FF16181E')
            .maxLines(1)
        }
        .height(32)
        .padding({ left: 14, right: 14 })
        .margin({ top: this.env.safeTop + 6 })
        .borderRadius(RcRadii.pill)
        .backgroundColor(KBM_GUIDE_BLUE)
        .alignItems(VerticalAlign.Center)
        .onClick((): void => {
          this.playFeedback(KbmControlHaptic.LIGHT);
          this.exitTestMode();
        })
      }
      .width('100%')
      .height('100%')
    } else {
      Column() {
        Stack({ alignContent: Alignment.Top }) {
          // Canvas background click clears selection
          Stack({ alignContent: Alignment.TopStart }) {
            if (this.innerW > 0 && this.innerH > 0) {
              // Subtle 25x25 alignment grid
              Canvas(this.gridCtx)
                .width(this.innerW)
                .height(this.innerH)
                .onReady((): void => {
                  this.gridReady = true;
                  this.drawAlignmentGrid();
                })
                .hitTestBehavior(HitTestMode.None)

              // Vertical snap guide
              if (this.guideX !== null) {
                Rect()
                  .width(1)
                  .height(this.innerH)
                  .fill('#CC5AC8FA')
                  .position({ x: (this.guideX / 100) * this.innerW, y: 0 })
                  .hitTestBehavior(HitTestMode.None)
              }

              // Horizontal snap guide
              if (this.guideY !== null) {
                Rect()
                  .width(this.innerW)
                  .height(1)
                  .fill('#CC5AC8FA')
                  .position({ x: 0, y: (this.guideY / 100) * this.innerH })
                  .hitTestBehavior(HitTestMode.None)
              }

              // Editable controls
              ForEach(
                this.editor.controls,
                (control: KbmControl): void => {
                  this.renderEditableControl(control)
                },
                (control: KbmControl): string =>
                  `${control.id}|${control.x}|${control.y}|${control.scale}|${control.triggerMode}|${control.turboRateHz}|${control.haptic}|${kbmEditorControlLabel(control)}`,
              )

              // Cursor unlock pill preview
              if (this.profile.cameraMode !== KbmCameraMode.PASSTHROUGH) {
                this.renderEditorUnlockPill()
              }
            }
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#7305060A')
          .onClick((): void => {
            this.addMenuOpen = false;
            this.draftScale = null;
            this.draftTurboRate = null;
            this.editor = this.editor.select(null);
          })
          .onAreaChange((_oldArea: Area, newArea: Area): void => {
            const w: number = Number(newArea.width);
            const h: number = Number(newArea.height);
            if (Number.isFinite(w) && Number.isFinite(h) && (w !== this.innerW || h !== this.innerH)) {
              this.innerW = w;
              this.innerH = h;
              this.drawAlignmentGrid();
            }
          })

          // Top toolbar
          this.renderTopBar()

          if (this.addMenuOpen && !this.isDragging) {
            this.renderAddMenu()
          }

          // Bottom inspector (non-blocking container so canvas behind remains interactive)
          if (this.selectedControl !== null) {
            Stack({ alignContent: Alignment.Bottom }) {
              this.renderInspector()
            }
            .width('100%')
            .height('100%')
            .hitTestBehavior(HitTestMode.None)
          }

          // Binding sheet overlay
          if (this.bindingSheetOpen && this.selectedControl !== null) {
            KbmBindingSheet({
              control: this.selectedControl,
              backdrop: this.backdrop,
              onApplyBinding: (binding: KbmBinding | null): void => {
                const target = this.selectedControl;
                if (target !== null) {
                  this.editor = this.editor.updateBinding(target.id, binding);
                }
                this.bindingSheetOpen = false;
              },
              onApplyWheelSectors: (bindings: Array<KbmBinding | null>): void => {
                const target = this.selectedControl;
                if (target !== null) {
                  this.editor = this.editor.updateWheelSectors(target.id, bindings);
                }
                this.bindingSheetOpen = false;
              },
              onDismiss: (): void => {
                this.bindingSheetOpen = false;
              },
              onHaptic: (): void => this.playFeedback(KbmControlHaptic.LIGHT),
            })
          }

          // Unsaved changes discard confirmation modal
          if (this.showDiscardModal) {
            this.renderDiscardModal()
          }
        }
        .width('100%')
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .padding({
        top: this.env.safeTop,
        bottom: this.env.safeBottom,
        left: this.env.safeLeft,
        right: this.env.safeRight,
      })
    }
  }
}
