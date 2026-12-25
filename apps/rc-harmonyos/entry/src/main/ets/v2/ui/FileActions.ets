import { window } from '@kit.ArkUI';
import { getActiveWindow } from '../../entryability/EntryAbility';
import { DeviceItem } from '../model/Models';
import {
  isTransferActive,
  transferProgressPercent,
} from '../state/FileTransfers';
import type { TransferJobSnapshot } from '../state/NativeEventMap';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { RcStrings, stringsFor } from './AppStrings';
import {
  DeviceFormIcon,
  HairlineDivider,
  LiquidGlassGroup,
  LiquidGlassSheetContent,
  LiquidIconTile,
  LiquidRowPillButton,
  LiquidSheetButton,
  RcSymbols,
  StatusDot,
} from './DesignSystem';
import { GlassBackdrop, scaleGlassBlurRadius } from './GlassBackdrop';
import { MotionParams, SCALE_PRESS_BUTTON } from './Motion';
import { DarkRcPalette, getRcPalette, RcPalette, RcRadii } from './Theme';

const MAX_TRANSFER_TEXT_BYTES: number = 65536;
const LINK_SYMBOL: Resource = $r('sys.symbol.link');
const SEND_TEXT_AREA_ID: string = 'rcSendTextArea';
const EMPTY_TRANSFER_JOB: TransferJobSnapshot = {
  jobId: '',
  peerId: '',
  direction: 'Receive',
  phase: 'Completed',
  title: '',
  filesDone: 0,
  filesTotal: 0,
  bytesDone: 0,
  bytesTotal: 0,
  speedBps: 0,
  etaSecs: null,
  primarySavedPath: null,
  savedDir: null,
  errorMessage: null,
  canRetry: false,
  canCancel: false,
  updatedAtMs: 0,
  progressLine: '',
};

export interface ReceivedTextItem {
  readonly id: string;
  readonly peer: string;
  readonly text: string;
  readonly isLink: boolean;
}

export interface ReceivedFileItem {
  readonly name: string;
  readonly uri: string;
  readonly size?: number;
}

export interface SharedTransferItems {
  readonly text: string | null;
  readonly files: string[];
}

export function utf8ByteLength(str: string): number {
  let bytes = 0;
  for (let i = 0; i < str.length; i++) {
    const code = str.charCodeAt(i);
    if (code < 0x80) {
      bytes += 1;
    } else if (code < 0x800) {
      bytes += 2;
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < str.length) {
      const next = str.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        bytes += 4;
        i += 1;
      } else {
        bytes += 3;
      }
    } else {
      bytes += 3;
    }
  }
  return bytes;
}

export function validTransferText(text: string): boolean {
  if (text.trim().length === 0) {
    return false;
  }
  return utf8ByteLength(text) <= MAX_TRANSFER_TEXT_BYTES;
}

export function formatFileSize(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) {
    return '0 B';
  }
  if (bytes < 1024) {
    return `${Math.round(bytes)} B`;
  }
  const kb = bytes / 1024;
  if (kb < 1024) {
    return `${kb.toFixed(kb >= 100 ? 0 : 1)} KB`;
  }
  const mb = kb / 1024;
  if (mb < 1024) {
    return `${mb.toFixed(mb >= 100 ? 0 : 1)} MB`;
  }
  const gb = mb / 1024;
  return `${gb.toFixed(gb >= 100 ? 0 : 2)} GB`;
}

function resolvePeerName(devices: DeviceItem[], peerId: string): string {
  for (let i = 0; i < devices.length; i++) {
    if (devices[i].id === peerId) {
      return devices[i].name;
    }
  }
  return peerId.slice(0, 8);
}

@ComponentV2
struct SmallDismissButton {
  @Param accessibilityLabel: string = '关闭';
  @Param darkOverlay: boolean = false;
  @Param buttonSize: number = 26;
  @Param iconSize: number = 12;
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private pressed: boolean = false;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(RcSymbols.CLOSE)
        .fontSize(this.iconSize)
        .fontColor([this.palette.label2])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .hitTestBehavior(HitTestMode.None)
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
    .borderRadius(RcRadii.pill)
    .backgroundColor(this.palette.bgField)
    .responseRegion({
      x: -7,
      y: -7,
      width: this.buttonSize + 14,
      height: this.buttonSize + 14,
    })
    .accessibilityText(this.accessibilityLabel)
    .scale({
      x: this.pressed ? SCALE_PRESS_BUTTON : 1.0,
      y: this.pressed ? SCALE_PRESS_BUTTON : 1.0,
    })
    .animation(MotionParams.liquidPress(this.pressed))
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      this.onHaptic();
      this.onDismiss();
    })
  }
}

@ComponentV2
export struct SendTextDialog {
  @Param targetName: string | null = null;
  @Param darkOverlay: boolean = false;
  @Param backdrop: GlassBackdrop | undefined = undefined;
  @Event onSend: (text: string) => boolean = () => true;
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private draft: string = '';
  @Local private fieldFocused: boolean = false;
  @Local private overlayHeightVp: number = 0;
  @Local private keyboardHeightVp: number = 0;
  private env: WindowEnvStore = windowEnv;
  private keyboardWindow: window.Window | undefined = undefined;
  private readonly textAreaController: TextAreaController = new TextAreaController();
  private focusTimer: number = -1;
  private readonly onKeyboardHeight = (heightPx: number): void => {
    this.keyboardHeightVp = this.getUIContext().px2vp(heightPx);
  };

  aboutToAppear(): void {
    if (this.targetName !== null) {
      this.scheduleAutoFocus();
    }
  }

  aboutToDisappear(): void {
    this.clearFocusTimer();
    this.detachKeyboardListener();
  }

  @Monitor('targetName')
  onTargetChanged(): void {
    if (this.targetName !== null) {
      this.draft = '';
      this.fieldFocused = false;
      this.scheduleAutoFocus();
    } else {
      this.clearFocusTimer();
      this.stopImeEditing();
    }
  }

  private clearFocusTimer(): void {
    if (this.focusTimer >= 0) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
  }

  private scheduleAutoFocus(): void {
    this.clearFocusTimer();
    this.focusTimer = setTimeout((): void => {
      this.focusTimer = -1;
      if (this.targetName !== null) {
        try {
          this.getUIContext().getFocusController().requestFocus(SEND_TEXT_AREA_ID);
        } catch {
          // Ignore focus failures during transitions.
        }
      }
    }, 80);
  }

  private stopImeEditing(): void {
    try {
      this.textAreaController.stopEditing();
    } catch {
      // Ignore if not currently editing.
    }
  }

  private attachKeyboardListener(): void {
    this.detachKeyboardListener();
    const win = getActiveWindow();
    if (win !== undefined) {
      win.on('keyboardHeightChange', this.onKeyboardHeight);
      this.keyboardWindow = win;
      this.onKeyboardHeight(win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD).bottomRect.height);
    }
  }

  private detachKeyboardListener(): void {
    this.keyboardWindow?.off('keyboardHeightChange', this.onKeyboardHeight);
    this.keyboardWindow = undefined;
    this.keyboardHeightVp = 0;
  }

  private dismissWithImeHide(): void {
    this.clearFocusTimer();
    this.stopImeEditing();
    this.onDismiss();
  }

  @Computed
  get bottomInset(): number {
    const removedHeight: number = this.overlayHeightVp > 0
      ? Math.max(0, this.env.windowHeightVp - this.overlayHeightVp)
      : 0;
    return Math.max(this.env.safeBottom, this.keyboardHeightVp - removedHeight);
  }

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get isValid(): boolean {
    return validTransferText(this.draft);
  }

  @Computed
  get isInvalid(): boolean {
    return this.draft.trim().length > 0 && !this.isValid;
  }

  build() {
    if (this.targetName !== null) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.darkOverlay ? '#8F000000' : this.palette.sheetBackdrop)
          .onClick(() => {
            this.dismissWithImeHide();
          })

        Column() {
          LiquidGlassSheetContent({
            title: this.strings.textSendTo(this.targetName),
            darkOverlay: this.darkOverlay,
            backdrop: this.backdrop,
            closeAccessibilityText: this.strings.close,
            onDismiss: () => this.dismissWithImeHide(),
            onHaptic: () => this.onHaptic(),
          }) {
            TextArea({
              text: this.draft,
              placeholder: this.strings.textInputPlaceholder,
              controller: this.textAreaController,
            })
              .id(SEND_TEXT_AREA_ID)
              .fontSize(15)
              .fontColor(this.palette.label)
              .placeholderColor(this.palette.label3)
              .caretColor(this.palette.accent)
              .backgroundColor(this.palette.bgField)
              .borderRadius(14)
              .border({
                width: this.isInvalid || this.fieldFocused ? 1.5 : 0.8,
                color: this.isInvalid
                  ? this.palette.red
                  : (this.fieldFocused ? this.palette.accent : this.palette.separator),
                radius: 14,
              })
              .width('100%')
              .constraintSize({ minHeight: 88, maxHeight: 160 })
              .onFocus(() => {
                this.fieldFocused = true;
              })
              .onBlur(() => {
                this.fieldFocused = false;
              })
              .onChange((val: string) => {
                this.draft = val;
              })

            if (this.isInvalid) {
              Text(this.strings.textInvalid)
                .fontSize(12.5)
                .fontColor(this.palette.redText)
                .width('100%')
                .padding({ left: 4, right: 4 })
            }

            Row({ space: 10 }) {
              Column() {
                LiquidSheetButton({
                  text: this.strings.cancel,
                  primary: false,
                  darkOverlay: this.darkOverlay,
                  onAction: () => this.dismissWithImeHide(),
                  onHaptic: () => this.onHaptic(),
                })
              }
              .layoutWeight(1)

              Column() {
                LiquidSheetButton({
                  text: this.strings.textSend,
                  primary: true,
                  isEnabled: this.isValid,
                  darkOverlay: this.darkOverlay,
                  onAction: () => {
                    if (this.onSend(this.draft)) {
                      this.draft = '';
                      this.dismissWithImeHide();
                    }
                  },
                  onHaptic: () => this.onHaptic(),
                })
              }
              .layoutWeight(1)
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, bottom: this.bottomInset + 14 })
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_old: Area, area: Area) => {
        this.overlayHeightVp = Number(area.height);
      })
      .onAppear(() => {
        this.attachKeyboardListener();
        if (this.targetName !== null) {
          this.scheduleAutoFocus();
        }
      })
      .onDisAppear(() => {
        this.clearFocusTimer();
        this.detachKeyboardListener();
      })
    }
  }
}

@ComponentV2
export struct TextPreviewSheet {
  @Param item: ReceivedTextItem | null = null;
  @Param devices: DeviceItem[] = [];
  @Param darkOverlay: boolean = false;
  @Event onCopy: (item: ReceivedTextItem) => void = () => {};
  @Event onOpenLink: (item: ReceivedTextItem) => void = () => {};
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  build() {
    if (this.item !== null) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.darkOverlay ? '#8F000000' : this.palette.sheetBackdrop)
          .onClick(() => {
            this.onDismiss();
          })

        Column() {
          Column({ space: 14 }) {
            Row({ space: 12 }) {
              LiquidIconTile({
                darkOverlay: this.darkOverlay,
                symbol: this.item.isLink ? LINK_SYMBOL : RcSymbols.CLIPBOARD,
                tint: this.palette.label,
                tileSize: 38,
                cornerRadius: 11,
              })

              Column({ space: 2 }) {
                Text(this.strings.textFrom(resolvePeerName(this.devices, this.item.peer)))
                  .fontSize(16.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.label)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.strings.textPreviewTitle)
                  .fontSize(12)
                  .fontColor(this.palette.label2)
                  .maxLines(1)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              SmallDismissButton({
                accessibilityLabel: this.strings.close,
                darkOverlay: this.darkOverlay,
                buttonSize: 30,
                iconSize: 15,
                onDismiss: () => this.onDismiss(),
                onHaptic: () => this.onHaptic(),
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Scroll() {
              Text(this.item.text)
                .fontSize(14.5)
                .fontColor(this.palette.label)
                .lineHeight(21)
                .copyOption(CopyOptions.LocalDevice)
                .width('100%')
            }
            .width('100%')
            .constraintSize({ minHeight: 64, maxHeight: 220 })
            .padding(14)
            .borderRadius(14)
            .backgroundColor(this.darkOverlay ? '#22FFFFFF' : this.palette.bgField)
            .border({ width: 0.6, color: this.palette.separator, radius: 14 })

            Row({ space: 10 }) {
              if (this.item.isLink) {
                Column() {
                  LiquidSheetButton({
                    text: this.strings.copyBtn,
                    primary: false,
                    darkOverlay: this.darkOverlay,
                    onAction: () => {
                      if (this.item !== null) {
                        this.onCopy(this.item);
                      }
                    },
                    onHaptic: () => this.onHaptic(),
                  })
                }
                .layoutWeight(1)

                Column() {
                  LiquidSheetButton({
                    text: this.strings.textOpenLink,
                    primary: true,
                    darkOverlay: this.darkOverlay,
                    onAction: () => {
                      if (this.item !== null) {
                        this.onOpenLink(this.item);
                      }
                    },
                    onHaptic: () => this.onHaptic(),
                  })
                }
                .layoutWeight(1)
              } else {
                Column() {
                  LiquidSheetButton({
                    text: this.strings.close,
                    primary: false,
                    darkOverlay: this.darkOverlay,
                    onAction: () => this.onDismiss(),
                    onHaptic: () => this.onHaptic(),
                  })
                }
                .layoutWeight(1)

                Column() {
                  LiquidSheetButton({
                    text: this.strings.copyBtn,
                    primary: true,
                    darkOverlay: this.darkOverlay,
                    onAction: () => {
                      if (this.item !== null) {
                        this.onCopy(this.item);
                      }
                    },
                    onHaptic: () => this.onHaptic(),
                  })
                }
                .layoutWeight(1)
              }
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxWidth: 460 })
          .padding(18)
          .borderRadius(24)
          .clip(true)
          .backdropBlur(Math.max(0, Math.round(scaleGlassBlurRadius(28, this.env.glassBlur))))
          .backgroundColor(this.palette.isDark ? '#F51C1D24' : '#FAFFFFFF')
          .border({ width: 1, color: this.palette.rimHi, radius: 24 })
          .shadow({
            radius: 32,
            color: this.palette.isDark ? '#9E000000' : '#3D19243E',
            offsetX: 0,
            offsetY: 12,
          })
          .onClick(() => {
            // Absorb taps inside modal.
          })
        }
        .width('100%')
        .padding({
          top: this.env.safeTop + 16,
          bottom: this.env.safeBottom + 16,
          left: 18,
          right: 18,
        })
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
    }
  }
}

@ComponentV2
export struct FileShareTarget {
  @Param shared: SharedTransferItems | null = null;
  @Param devices: DeviceItem[] = [];
  @Param localDeviceId: string = '';
  @Param initError: string | null = null;
  @Param darkOverlay: boolean = false;
  @Param backdrop: GlassBackdrop | undefined = undefined;
  @Event onSendText: (deviceId: string, text: string) => void = () => {};
  @Event onSendFiles: (deviceId: string, files: string[]) => void = () => {};
  @Event onTriggerScan: () => void = () => {};
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private scanning: boolean = true;
  private env: WindowEnvStore = windowEnv;
  private scanTimer: number = -1;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get isLandscape(): boolean {
    return this.env.windowWidthVp > this.env.windowHeightVp;
  }

  @Computed
  get centeredModal(): boolean {
    return this.isLandscape || this.darkOverlay;
  }

  @Computed
  get ready(): boolean {
    return this.localDeviceId.length > 0;
  }

  @Computed
  get computers(): DeviceItem[] {
    const out: DeviceItem[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      const d = this.devices[i];
      if (d.isOnline && d.form !== 'phone' && d.form !== 'tablet') {
        out.push(d);
      }
    }
    return out;
  }

  aboutToAppear(): void {
    this.restartScanTimer();
  }

  aboutToDisappear(): void {
    this.clearScanTimer();
  }

  @Monitor('shared', 'localDeviceId')
  onSharedChanged(): void {
    if (this.shared !== null) {
      this.scanning = true;
      this.restartScanTimer();
    } else {
      this.clearScanTimer();
    }
  }

  private clearScanTimer(): void {
    if (this.scanTimer >= 0) {
      clearTimeout(this.scanTimer);
      this.scanTimer = -1;
    }
  }

  private restartScanTimer(): void {
    this.clearScanTimer();
    if (this.shared === null || !this.ready || !this.scanning) {
      return;
    }
    this.scanTimer = setTimeout(() => {
      this.scanTimer = -1;
      this.scanning = false;
    }, 1500);
  }

  @Builder
  private buildShareBody(current: SharedTransferItems): void {
    Column({ space: 12 }) {
      if (current.text !== null && current.text.trim().length > 0) {
        Column() {
          Text(current.text)
            .fontSize(13.5)
            .fontColor(this.palette.label)
            .lineHeight(19)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .borderRadius(14)
        .backgroundColor(this.darkOverlay ? '#22FFFFFF' : this.palette.bgField)
        .border({ width: 0.6, color: this.palette.separator, radius: 14 })
      }

      if (this.computers.length > 0) {
        Text(this.strings.fileChooseDeviceHint)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.label2)
          .width('100%')
          .padding({ left: 4, right: 4 })
      }

      LiquidGlassGroup({ cornerRadius: 18, darkOverlay: this.darkOverlay }) {
        if (this.computers.length === 0) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.initError !== null) {
              Text(this.strings.initFailedPrefix + this.initError)
                .fontSize(13)
                .fontColor(this.palette.redText)
            } else if (this.scanning) {
              Row({ space: 10 }) {
                StatusDot({ color: this.palette.label2, breathing: true, dotSize: 7 })
                Text(this.strings.scanningLanEmpty)
                  .fontSize(13.5)
                  .fontColor(this.palette.label2)
              }
              .alignItems(VerticalAlign.Center)
            } else {
              Text(this.strings.fileOffline)
                .fontSize(13.5)
                .fontColor(this.palette.label2)
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 20, bottom: 20 })
        } else {
          Scroll() {
            Column() {
              ForEach(this.computers, (device: DeviceItem, idx: number) => {
                Column() {
                  if (idx > 0) {
                    HairlineDivider({ insetStart: 66, darkOverlay: this.darkOverlay })
                  }
                  Row({ space: 12 }) {
                    DeviceFormIcon({
                      darkOverlay: this.darkOverlay,
                      form: device.form,
                      offline: false,
                      asking: false,
                      remembered: device.remembered,
                    })
                    Column({ space: 2 }) {
                      Text(device.name)
                        .fontSize(15)
                        .fontWeight(600)
                        .fontColor(this.palette.label)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(device.shortId)
                        .fontSize(12)
                        .fontColor(this.palette.label2)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    SymbolGlyph(RcSymbols.CHEVRON_RIGHT)
                      .fontSize(16)
                      .fontColor([this.palette.label3])
                      .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    this.onHaptic();
                    if (current.text !== null) {
                      this.onSendText(device.id, current.text);
                    } else {
                      this.onSendFiles(device.id, current.files);
                    }
                    this.onDismiss();
                  })
                }
                .width('100%')
              }, (device: DeviceItem) => device.id)
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: this.isLandscape ? 180 : 280 })
          .scrollBar(BarState.Auto)
        }
      }

      Row({ space: 10 }) {
        Column() {
          LiquidSheetButton({
            text: this.strings.cancel,
            primary: false,
            darkOverlay: this.darkOverlay,
            onAction: () => this.onDismiss(),
            onHaptic: () => this.onHaptic(),
          })
        }
        .layoutWeight(1)

        Column() {
          LiquidSheetButton({
            text: this.strings.fileRefresh,
            primary: true,
            isEnabled: this.ready && !this.scanning,
            busy: this.ready && this.scanning && this.computers.length === 0,
            darkOverlay: this.darkOverlay,
            onAction: () => {
              this.scanning = true;
              this.onTriggerScan();
              this.restartScanTimer();
            },
            onHaptic: () => this.onHaptic(),
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
    }
    .width('100%')
  }

  build() {
    if (this.shared !== null) {
      Stack({ alignContent: this.centeredModal ? Alignment.Center : Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.darkOverlay ? '#8F000000' : this.palette.sheetBackdrop)
          .onClick(() => {
            this.onDismiss();
          })

        if (this.centeredModal) {
          Column() {
            Column({ space: 12 }) {
              Row({ space: 12 }) {
                Text(
                  this.shared.text !== null
                    ? this.strings.textChooseTarget
                    : this.strings.fileSendTo(this.shared.files.length),
                )
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.label)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)

                SmallDismissButton({
                  accessibilityLabel: this.strings.close,
                  darkOverlay: this.darkOverlay,
                  buttonSize: 30,
                  iconSize: 15,
                  onDismiss: () => this.onDismiss(),
                  onHaptic: () => this.onHaptic(),
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              this.buildShareBody(this.shared)
            }
            .width('100%')
            .constraintSize({ maxWidth: 460 })
            .padding(18)
            .borderRadius(24)
            .clip(true)
            .backdropBlur(Math.max(0, Math.round(scaleGlassBlurRadius(28, this.env.glassBlur))))
            .backgroundColor(this.palette.isDark ? '#F51C1D24' : '#FAFFFFFF')
            .border({ width: 1, color: this.palette.rimHi, radius: 24 })
            .shadow({
              radius: 32,
              color: this.palette.isDark ? '#9E000000' : '#3D19243E',
              offsetX: 0,
              offsetY: 12,
            })
            .onClick(() => {
              // Absorb taps inside modal.
            })
          }
          .width('100%')
          .padding({
            top: this.env.safeTop + 16,
            bottom: this.env.safeBottom + 16,
            left: 18,
            right: 18,
          })
          .alignItems(HorizontalAlign.Center)
        } else {
          Column() {
            LiquidGlassSheetContent({
              title: this.shared.text !== null
                ? this.strings.textChooseTarget
                : this.strings.fileSendTo(this.shared.files.length),
              darkOverlay: false,
              backdrop: this.backdrop,
              closeAccessibilityText: this.strings.close,
              onDismiss: () => this.onDismiss(),
              onHaptic: () => this.onHaptic(),
            }) {
              this.buildShareBody(this.shared!)
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, bottom: this.env.safeBottom + 14 })
        }
      }
      .width('100%')
      .height('100%')
    }
  }
}

@ComponentV2
struct CompactFileTransferRow {
  @Param job: TransferJobSnapshot = EMPTY_TRANSFER_JOB;
  @Param isDark: boolean = false;
  @Param primaryInk: string = '#CC1D1D1F';
  @Param secondaryInk: string = '#883C3C43';
  @Param dividerColor: string = '#10000000';
  @Param showDivider: boolean = false;
  @Event onCancel: () => void = () => {};
  @Event onRetry: () => void = () => {};
  @Event onDismiss: () => void = () => {};
  @Event onOpenDir: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private indeterminateShift: boolean = false;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get isActive(): boolean {
    return isTransferActive(this.job.phase);
  }

  @Computed
  get isTerminal(): boolean {
    return !this.isActive;
  }

  @Computed
  get greenDot(): string {
    return this.isDark ? '#BF30D158' : '#BF248A3D';
  }

  @Computed
  get redTint(): string {
    return this.isDark ? '#CCFF6961' : '#CCD70015';
  }

  @Computed
  get warnTint(): string {
    return this.isDark ? '#CCFF9F0A' : '#CCB86800';
  }

  @Computed
  get dotColor(): string {
    if (this.job.phase === 'Completed') {
      return this.greenDot;
    }
    if (this.job.phase === 'Failed') {
      return this.redTint;
    }
    if (this.job.phase === 'Reconnecting') {
      return this.warnTint;
    }
    return this.secondaryInk;
  }

  @Computed
  get statusColor(): string {
    if (this.job.phase === 'Failed') {
      return this.redTint;
    }
    if (this.job.phase === 'Reconnecting') {
      return this.warnTint;
    }
    return this.secondaryInk;
  }

  @Computed
  get statusText(): string {
    if (this.job.phase === 'Preparing') {
      return this.strings.filePreparing;
    }
    if (this.job.phase === 'Transferring') {
      return this.job.bytesTotal > 0 ? `${transferProgressPercent(this.job)}%` : this.strings.fileRunning;
    }
    if (this.job.phase === 'Reconnecting') {
      return this.strings.fileReconnecting;
    }
    if (this.job.phase === 'Completed') {
      if (this.job.direction === 'Receive') {
        return this.strings.isEn ? 'Received' : '已接收';
      }
      return this.strings.isEn ? 'Sent' : '已发送';
    }
    if (this.job.phase === 'Cancelled') {
      return this.strings.fileCancelled;
    }
    if (this.job.phase === 'Failed') {
      return this.strings.isEn ? 'Failed' : '失败';
    }
    return this.job.phase;
  }

  @Computed
  get trackColor(): string {
    return this.isDark ? '#1AFFFFFF' : '#14000000';
  }

  @Computed
  get barColor(): string {
    if (this.job.phase === 'Reconnecting') {
      return this.warnTint;
    }
    return this.isDark ? '#99FFFFFF' : '#881D1D1F';
  }

  build() {
    Column() {
      if (this.showDivider) {
        Column() {
          Column()
            .width('100%')
            .height(0.5)
            .backgroundColor(this.dividerColor)
            .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .padding({ left: 12, right: 12 })
        .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 5 }) {
        Row({ space: 8 }) {
          Column()
            .width(5)
            .height(5)
            .borderRadius(2.5)
            .backgroundColor(this.dotColor)
            .hitTestBehavior(HitTestMode.None)

          Text(this.job.title.length > 0 ? this.job.title : this.strings.fileSend)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.primaryInk)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Text(this.statusText)
            .fontSize(11)
            .fontWeight(FontWeight.Normal)
            .fontColor(this.statusColor)
            .maxLines(1)

          if (this.job.direction === 'Receive' && this.job.phase === 'Completed') {
            Text(this.strings.fileOpenFolder)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.primaryInk)
              .maxLines(1)
              .padding({ left: 4, right: 4, top: 2, bottom: 2 })
              .borderRadius(6)
              .onClick(() => {
                this.onHaptic();
                this.onOpenDir();
              })
          }

          if (this.job.canRetry) {
            Text(this.strings.retry)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.primaryInk)
              .maxLines(1)
              .padding({ left: 4, right: 4, top: 2, bottom: 2 })
              .borderRadius(6)
              .onClick(() => {
                this.onHaptic();
                this.onRetry();
              })
          }

          if (this.isTerminal || this.job.canCancel) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(RcSymbols.CLOSE)
                .fontSize(13)
                .fontColor([this.secondaryInk])
                .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                .hitTestBehavior(HitTestMode.None)
            }
            .width(24)
            .height(24)
            .borderRadius(12)
            .responseRegion({ x: -6, y: -6, width: 36, height: 36 })
            .accessibilityText(this.isTerminal ? this.strings.close : this.strings.cancel)
            .onClick(() => {
              this.onHaptic();
              if (this.isTerminal) {
                this.onDismiss();
              } else {
                this.onCancel();
              }
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.isActive) {
          if (this.job.bytesTotal <= 0) {
            Stack({ alignContent: Alignment.Start }) {
              Column()
                .width('38%')
                .height(2)
                .borderRadius(1)
                .backgroundColor(this.barColor)
                .translate({ x: this.indeterminateShift ? '270%' : '-100%' })
                .animation({
                  duration: 1100,
                  curve: Curve.EaseInOut,
                  iterations: -1,
                  playMode: PlayMode.Normal,
                })
                .hitTestBehavior(HitTestMode.None)
            }
            .width('100%')
            .height(2)
            .borderRadius(1)
            .clip(true)
            .backgroundColor(this.trackColor)
            .hitTestBehavior(HitTestMode.None)
            .onAppear(() => {
              this.indeterminateShift = true;
            })
            .onDisAppear(() => {
              this.indeterminateShift = false;
            })
          } else {
            Stack({ alignContent: Alignment.Start }) {
              Column()
                .width('100%')
                .height(2)
                .borderRadius(1)
                .backgroundColor(this.trackColor)
                .hitTestBehavior(HitTestMode.None)
              Column()
                .width(`${transferProgressPercent(this.job)}%`)
                .height(2)
                .borderRadius(1)
                .backgroundColor(this.barColor)
                .hitTestBehavior(HitTestMode.None)
            }
            .width('100%')
            .height(2)
            .borderRadius(1)
            .clip(true)
            .hitTestBehavior(HitTestMode.None)
          }
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
    }
    .width('100%')
  }
}

@ComponentV2
export struct FilePendingRows {
  @Param devices: DeviceItem[] = [];
  @Param fileTransfers: TransferJobSnapshot[] = [];
  @Param receivedTexts: ReceivedTextItem[] = [];
  @Param lastReceivedFile: ReceivedFileItem | null = null;
  @Param darkOverlay: boolean = false;
  @Event onPreviewText: (item: ReceivedTextItem) => void = () => {};
  @Event onUseText: (item: ReceivedTextItem, open: boolean) => void = () => {};
  @Event onDismissText: (item: ReceivedTextItem) => void = () => {};
  @Event onCancelTransfer: (jobId: string) => void = () => {};
  @Event onRetryTransfer: (jobId: string) => void = () => {};
  @Event onDismissTransfer: (jobId: string) => void = () => {};
  @Event onClearFinishedTransfers: () => void = () => {};
  @Event onOpenFile: (file: ReceivedFileItem) => void = () => {};
  @Event onOpenDir: () => void = () => {};
  @Event onDismissLastFile: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get visibleLastReceivedFile(): ReceivedFileItem | null {
    if (this.lastReceivedFile === null) {
      return null;
    }
    for (let i = 0; i < this.fileTransfers.length; i++) {
      const job: TransferJobSnapshot = this.fileTransfers[i];
      if (job.primarySavedPath !== null && job.primarySavedPath === this.lastReceivedFile.uri) {
        return null;
      }
    }
    return this.lastReceivedFile;
  }

  @Computed
  get hasIncomingRows(): boolean {
    return this.receivedTexts.length > 0 || this.visibleLastReceivedFile !== null;
  }

  @Computed
  get hasAnyRow(): boolean {
    return this.fileTransfers.length > 0 || this.hasIncomingRows;
  }

  @Computed
  get finishedTransferCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.fileTransfers.length; i++) {
      if (!isTransferActive(this.fileTransfers[i].phase)) {
        count += 1;
      }
    }
    return count;
  }

  @Computed
  get stripFill(): string {
    return this.palette.isDark ? '#0DFFFFFF' : '#6BFFFFFF';
  }

  @Computed
  get stripBorder(): string {
    return this.palette.isDark ? '#1AFFFFFF' : '#14000000';
  }

  @Computed
  get stripDivider(): string {
    return this.palette.isDark ? '#12FFFFFF' : '#10000000';
  }

  @Computed
  get primaryInk(): string {
    return this.palette.isDark ? '#CCFFFFFF' : '#CC1D1D1F';
  }

  @Computed
  get secondaryInk(): string {
    return this.palette.isDark ? '#88FFFFFF' : '#883C3C43';
  }

  build() {
    if (this.hasAnyRow) {
      Column({ space: 10 }) {
        if (this.fileTransfers.length > 0) {
          Column() {
            if (this.finishedTransferCount >= 2) {
              Row() {
                Text(
                  this.strings.isEn
                    ? `${this.fileTransfers.length} transfers`
                    : `${this.fileTransfers.length} 项传输`,
                )
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.secondaryInk)
                  .maxLines(1)
                  .layoutWeight(1)

                Text(this.strings.fileClearFinished)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.primaryInk)
                  .maxLines(1)
                  .borderRadius(6)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .onClick(() => {
                    this.onHaptic();
                    this.onClearFinishedTransfers();
                  })
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 5, bottom: 5 })
              .alignItems(VerticalAlign.Center)

              Column()
                .width('100%')
                .height(0.5)
                .backgroundColor(this.stripDivider)
                .hitTestBehavior(HitTestMode.None)
            }

            Repeat<TransferJobSnapshot>(this.fileTransfers)
              .each((ri: RepeatItem<TransferJobSnapshot>) => {
                CompactFileTransferRow({
                  job: ri.item,
                  isDark: this.palette.isDark,
                  primaryInk: this.primaryInk,
                  secondaryInk: this.secondaryInk,
                  dividerColor: this.stripDivider,
                  showDivider: ri.index > 0,
                  onCancel: () => this.onCancelTransfer(ri.item.jobId),
                  onRetry: () => this.onRetryTransfer(ri.item.jobId),
                  onDismiss: () => this.onDismissTransfer(ri.item.jobId),
                  onOpenDir: () => this.onOpenDir(),
                  onHaptic: () => this.onHaptic(),
                })
              })
              .key((job: TransferJobSnapshot) => job.jobId)
          }
          .width('100%')
          .borderRadius(13)
          .clip(true)
          .backgroundColor(this.stripFill)
          .border({ width: 0.5, color: this.stripBorder, radius: 13 })
        }

        if (this.hasIncomingRows) {
          Column({ space: 7 }) {
            Text(this.strings.fileIncomingSection)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.label2)
              .letterSpacing(0.1)
              .width('100%')
              .padding({ left: 14, right: 14 })

            LiquidGlassGroup({ cornerRadius: 22, darkOverlay: this.darkOverlay }) {
              Column() {
                ForEach(this.receivedTexts, (item: ReceivedTextItem, idx: number) => {
                  Column() {
                    if (idx > 0) {
                      HairlineDivider({ insetStart: 66, darkOverlay: this.darkOverlay })
                    }
                    Column({ space: 10 }) {
                      Row({ space: 12 }) {
                        Column() {
                          LiquidIconTile({
                            darkOverlay: this.darkOverlay,
                            symbol: item.isLink ? LINK_SYMBOL : RcSymbols.CLIPBOARD,
                            tint: this.palette.label,
                            tileSize: 40,
                            cornerRadius: 11,
                          })
                        }
                        .onClick(() => {
                          this.onHaptic();
                          this.onPreviewText(item);
                        })

                        Column({ space: 2 }) {
                          Text(this.strings.textFrom(resolvePeerName(this.devices, item.peer)))
                            .fontSize(14.5)
                            .fontWeight(600)
                            .fontColor(this.palette.label)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Text(item.text)
                            .fontSize(13.5)
                            .fontColor(this.palette.label2)
                            .lineHeight(18.5)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Text(this.strings.textTapToPreview)
                            .fontSize(11.5)
                            .fontColor(this.palette.label3)
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)
                        .onClick(() => {
                          this.onHaptic();
                          this.onPreviewText(item);
                        })

                        SmallDismissButton({
                          accessibilityLabel: this.strings.close,
                          darkOverlay: this.darkOverlay,
                          onDismiss: () => this.onDismissText(item),
                          onHaptic: () => this.onHaptic(),
                        })
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Top)

                      Row({ space: 8 }) {
                        if (item.isLink) {
                          LiquidRowPillButton({
                            text: this.strings.textOpenLink,
                            primary: true,
                            darkOverlay: this.darkOverlay,
                            onAction: () => this.onUseText(item, true),
                            onHaptic: () => this.onHaptic(),
                          })
                          LiquidRowPillButton({
                            text: this.strings.copyBtn,
                            primary: false,
                            darkOverlay: this.darkOverlay,
                            onAction: () => this.onUseText(item, false),
                            onHaptic: () => this.onHaptic(),
                          })
                        } else {
                          LiquidRowPillButton({
                            text: this.strings.copyBtn,
                            primary: true,
                            darkOverlay: this.darkOverlay,
                            onAction: () => this.onUseText(item, false),
                            onHaptic: () => this.onHaptic(),
                          })
                        }
                      }
                      .width('100%')
                      .padding({ left: 52 })
                    }
                    .width('100%')
                    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
                  }
                  .width('100%')
                }, (item: ReceivedTextItem) => item.id)

                if (this.visibleLastReceivedFile !== null) {
                  Column() {
                    if (this.receivedTexts.length > 0) {
                      HairlineDivider({ insetStart: 66, darkOverlay: this.darkOverlay })
                    }
                    Column({ space: 10 }) {
                      Row({ space: 12 }) {
                        LiquidIconTile({
                          darkOverlay: this.darkOverlay,
                          symbol: RcSymbols.FILE,
                          tint: this.palette.label,
                          tileSize: 40,
                          cornerRadius: 11,
                        })

                        Column({ space: 2 }) {
                          Text(this.strings.fileComplete)
                            .fontSize(12)
                            .fontColor(this.palette.label2)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Text(this.strings.fileReceived(this.visibleLastReceivedFile.name))
                            .fontSize(14.5)
                            .fontWeight(600)
                            .fontColor(this.palette.label)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        SmallDismissButton({
                          accessibilityLabel: this.strings.close,
                          darkOverlay: this.darkOverlay,
                          onDismiss: () => this.onDismissLastFile(),
                          onHaptic: () => this.onHaptic(),
                        })
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Top)

                      Row({ space: 8 }) {
                        LiquidRowPillButton({
                          text: this.visibleLastReceivedFile.name.toLowerCase().endsWith('.hap')
                            ? this.strings.fileInstall
                            : this.strings.fileOpen,
                          primary: true,
                          darkOverlay: this.darkOverlay,
                          onAction: () => {
                            if (this.visibleLastReceivedFile !== null) {
                              this.onOpenFile(this.visibleLastReceivedFile);
                            }
                          },
                          onHaptic: () => this.onHaptic(),
                        })
                        LiquidRowPillButton({
                          text: this.strings.fileOpenFolder,
                          primary: false,
                          darkOverlay: this.darkOverlay,
                          onAction: () => this.onOpenDir(),
                          onHaptic: () => this.onHaptic(),
                        })
                      }
                      .width('100%')
                      .padding({ left: 52 })
                    }
                    .width('100%')
                    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
                  }
                  .width('100%')
                }
              }
              .width('100%')
            }
          }
          .width('100%')
        }
      }
      .width('100%')
    }
  }
}

@ComponentV2
export struct IncomingTextBanner {
  @Param item: ReceivedTextItem | null = null;
  @Param devices: DeviceItem[] = [];
  @Param darkOverlay: boolean = false;
  @Event onPreview: (item: ReceivedTextItem) => void = () => {};
  @Event onAction: (item: ReceivedTextItem) => void = () => {};
  @Event onDismiss: (item: ReceivedTextItem) => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  build() {
    if (this.item !== null) {
      Row({ space: 10 }) {
        LiquidIconTile({
          darkOverlay: this.darkOverlay,
          symbol: this.item.isLink ? LINK_SYMBOL : RcSymbols.CLIPBOARD,
          tint: this.palette.label,
          tileSize: 34,
          cornerRadius: 10,
        })

        Column({ space: 1 }) {
          Text(this.strings.textFrom(resolvePeerName(this.devices, this.item.peer)))
            .fontSize(13)
            .fontWeight(600)
            .fontColor(this.palette.label)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.item.text)
            .fontSize(12)
            .fontColor(this.palette.label2)
            .lineHeight(16)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        LiquidRowPillButton({
          text: this.item.isLink ? this.strings.textOpenLink : this.strings.copyBtn,
          primary: true,
          darkOverlay: this.darkOverlay,
          onAction: () => {
            if (this.item !== null) {
              this.onAction(this.item);
            }
          },
          onHaptic: () => this.onHaptic(),
        })

        SmallDismissButton({
          accessibilityLabel: this.strings.close,
          darkOverlay: this.darkOverlay,
          onDismiss: () => {
            if (this.item !== null) {
              this.onDismiss(this.item);
            }
          },
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: 440 })
      .padding({ left: 12, right: 10, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .borderRadius(RcRadii.card)
      .clip(true)
      .backdropBlur(Math.max(0, Math.round(scaleGlassBlurRadius(24, this.env.glassBlur))))
      .backgroundColor(this.palette.isDark ? '#F51C1D24' : '#FAFFFFFF')
      .border({ width: 1, color: this.palette.rimHi, radius: RcRadii.card })
      .shadow({
        radius: 20,
        color: this.palette.isDark ? '#9E000000' : '#3D19243E',
        offsetX: 0,
        offsetY: 8,
      })
      .onClick(() => {
        this.onHaptic();
        if (this.item !== null) {
          this.onPreview(this.item);
        }
      })
    }
  }
}
