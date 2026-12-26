import { MobileUiStrings as Texts } from './MobileUiSpec';
import { LengthMetrics, window } from '@kit.ArkUI';
import { getActiveWindow } from '../../entryability/EntryAbility';
import {
  MAX_VIRTUAL_DISPLAYS,
  MonitorInfo,
  PhoneDisplaySpec,
  VdisplayPref,
  VDRIVER_FAILED,
  VDRIVER_INSTALLED,
  VDRIVER_INSTALLING,
  vdisplaySpecValid,
} from '../model/Models';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import {
  FloatingGlass,
  HairlineDivider,
  LiquidRowPillButton,
  RcSwitch,
  RcSymbols,
} from './DesignSystem';
import { GlassBackdrop } from './GlassBackdrop';
import { MacNoDisplayHintContent } from './MacHostUi';
import { DarkRcPalette, getRcPalette, RcPalette, RcRadii } from './Theme';

function clampInt(value: number, lo: number, hi: number): number {
  if (!Number.isFinite(value)) {
    return lo;
  }
  return Math.max(lo, Math.min(hi, Math.trunc(value)));
}

export interface VdisplayResPreset {
  readonly label: string;
  readonly labelEn: string;
  readonly w: number;
  readonly h: number;
}

export const P2ResPresets: Array<VdisplayResPreset> = [
  { label: '720p', labelEn: '720p', w: 1280, h: 720 },
  { label: '1080p', labelEn: '1080p', w: 1920, h: 1080 },
  { label: '2K', labelEn: '2K', w: 2560, h: 1440 },
  { label: '4K', labelEn: '4K', w: 3840, h: 2160 },
  { label: '手机竖', labelEn: 'Phone', w: 1080, h: 2340 },
];

export const P2HzPresets: Array<number> = [60, 90, 120, 144];

@ComponentV2
export struct NoDisplayHintContent {
  @Param vdriverStatus: number = 0;
  @Param vdriverError: string = '';
  @Param hostMac: boolean = false;
  @Param compact: boolean = false;
  @Event onInstallDriver: () => void = () => {};
  @Event onCreateDisplay: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  build() {
    if (this.hostMac) {
      MacNoDisplayHintContent({ compact: this.compact })
    } else {
      Column({ space: this.compact ? 8 : 12 }) {
        SymbolGlyph(RcSymbols.DISPLAY)
          .fontSize(this.compact ? 26 : 34)
          .fontColor(['#CCFFFFFF'])
          .accessibilityLevel('no')

        if (this.vdriverStatus === VDRIVER_INSTALLED) {
          Text(Texts.displayVdNoDisplayTitle(this.env.isChinese))
            .fontColor(Color.White)
            .fontSize(this.compact ? 13 : 15)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
          LiquidRowPillButton({
            text: Texts.displayCreateVirtualDisplay(this.env.isChinese),
            primary: true,
            darkOverlay: true,
            onAction: () => this.onCreateDisplay(),
            onHaptic: () => this.onHaptic(),
          })
        } else if (this.vdriverStatus === VDRIVER_INSTALLING) {
          LoadingProgress()
            .width(22)
            .height(22)
            .color(Color.White)
          Text(Texts.displayVdInstallingDriver(this.env.isChinese))
            .fontColor('#CCFFFFFF')
            .fontSize(this.compact ? 12.5 : 14)
            .textAlign(TextAlign.Center)
        } else if (this.vdriverStatus === VDRIVER_FAILED) {
          Text(Texts.displayVdDriverFailed(this.env.isChinese))
            .fontColor('#FFFF8A80')
            .fontSize(this.compact ? 13 : 14.5)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
          if (this.vdriverError.length > 0) {
            Text(this.vdriverError)
              .fontColor('#99FFFFFF')
              .fontSize(12)
              .textAlign(TextAlign.Center)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          LiquidRowPillButton({
            text: Texts.commonRetry(this.env.isChinese),
            primary: true,
            darkOverlay: true,
            onAction: () => this.onInstallDriver(),
            onHaptic: () => this.onHaptic(),
          })
        } else {
          Text(Texts.displayVdNoDriverTitle(this.env.isChinese))
            .fontColor(Color.White)
            .fontSize(this.compact ? 13 : 15)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
          LiquidRowPillButton({
            text: Texts.displayVdInstallDriverBtn(this.env.isChinese),
            primary: true,
            darkOverlay: true,
            onAction: () => this.onInstallDriver(),
            onHaptic: () => this.onHaptic(),
          })
        }
      }
      .alignItems(HorizontalAlign.Center)
      .padding({ left: 20, right: 20 })
    }
  }
}

@ComponentV2
struct P2ModalSectionLabel {
  @Param text: string = '';

  build() {
    Text(this.text)
      .fontColor('#8FEBEBF5')
      .fontSize(11.5)
      .fontWeight(FontWeight.Medium)
      .padding({ left: 2, right: 2 })
  }
}

@ComponentV2
struct P2ModalPillButton {
  @Param label: string = '';
  @Param primary: boolean = false;
  @Event onAction: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(this.label)
        .fontColor(this.primary ? '#FF111111' : Color.White)
        .fontSize(11.5)
        .fontWeight(600)
        .maxLines(1)
    }
    .height(28)
    .padding({ left: 12, right: 12 })
    .borderRadius(999)
    .backgroundColor(this.primary ? Color.White : '#1FFFFFFF')
    .border({
      width: 0.75,
      color: this.primary ? Color.White : '#24FFFFFF',
      radius: 999,
    })
    .onClick(() => {
      this.onHaptic();
      this.onAction();
    })
  }
}

@ComponentV2
struct P2LiquidSegmentedBar {
  @Param labels: Array<string> = [];
  @Param selectedIndex: number = -1;
  @Event onSelect: (index: number) => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Row() {
      ForEach(this.labels, (label: string, idx: number) => {
        Stack({ alignContent: Alignment.Center }) {
          Text(label)
            .fontColor(idx === this.selectedIndex ? Color.White : '#ADFFFFFF')
            .fontSize(11.5)
            .fontWeight(idx === this.selectedIndex ? 600 : FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .height(28)
        .padding({ left: 3, right: 3 })
        .borderRadius(999)
        .clip(true)
        .linearGradient(
          idx === this.selectedIndex
            ? {
              angle: 180,
              colors: [
                ['#42FFFFFF', 0.0],
                ['#24FFFFFF', 1.0],
              ],
            }
            : {
              angle: 180,
              colors: [
                ['#00000000', 0.0],
                ['#00000000', 1.0],
              ],
            },
        )
        .border(
          idx === this.selectedIndex
            ? { width: 0.75, color: '#38FFFFFF', radius: 999 }
            : { width: 0, color: Color.Transparent, radius: 999 },
        )
        .onClick(() => {
          this.onHaptic();
          this.onSelect(idx);
        })

        if (idx < this.labels.length - 1) {
          Column()
            .width(1)
            .height(14)
            .backgroundColor(
              idx !== this.selectedIndex && (idx + 1) !== this.selectedIndex
                ? '#1FFFFFFF'
                : Color.Transparent,
            )
            .hitTestBehavior(HitTestMode.None)
        }
      }, (label: string, idx: number) => `${idx}_${label}`)
    }
    .width('100%')
    .padding(3)
    .borderRadius(999)
    .clip(true)
    .backgroundColor('#13FFFFFF')
    .border({ width: 0.75, color: '#17FFFFFF', radius: 999 })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
struct P2PillNumericField {
  @Param label: string = '';
  @Param value: string = '';
  @Param trailingUnit: string = '';
  @Param maxLength: number = 4;
  @Event onValueChange: (val: string) => void = () => {};

  build() {
    Row({ space: 6 }) {
      Text(this.label)
        .fontColor('#8CEBEBF5')
        .fontSize(11.5)
        .maxLines(1)

      TextInput({ text: this.value })
        .type(InputType.Number)
        .maxLength(this.maxLength)
        .fontSize(13)
        .fontWeight(600)
        .fontColor(Color.White)
        .caretColor(Color.White)
        .textAlign(TextAlign.End)
        .backgroundColor(Color.Transparent)
        .padding(0)
        .height(32)
        .layoutWeight(1)
        .onChange((val: string) => {
          this.onValueChange(val);
        })

      if (this.trailingUnit.length > 0) {
        Text(this.trailingUnit)
          .fontColor('#8CEBEBF5')
          .fontSize(11.5)
          .maxLines(1)
      }
    }
    .width('100%')
    .height(36)
    .padding({ left: 13, right: 13 })
    .borderRadius(999)
    .clip(true)
    .backgroundColor('#13FFFFFF')
    .border({ width: 0.75, color: '#1CFFFFFF', radius: 999 })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct CreateVirtualDisplayOverlay {
  @Param open: boolean = false;
  @Param forNoDisplay: boolean = false;
  @Param vdriverStatus: number = VDRIVER_INSTALLED;
  @Param vdriverError: string = '';
  @Param virtualCount: number = 0;
  @Param pref: VdisplayPref = new VdisplayPref();
  @Param phoneSpec: PhoneDisplaySpec = new PhoneDisplaySpec();
  @Param errorMessage: string | null = null;
  @Param darkOverlay: boolean = false;
  @Param backdrop: GlassBackdrop | undefined = undefined;
  @Event onInstallDriver: () => void = () => {};
  @Event onCreate: (autoMode: boolean, width: number, height: number, hz: number) => void = () => {};
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private autoMode: boolean = true;
  @Local private widthText: string = '1920';
  @Local private heightText: string = '1080';
  @Local private hzText: string = '60';
  @Local private hzCustomMode: boolean = false;
  @Local private validationError: string | null = null;
  private env: WindowEnvStore = windowEnv;
  @Local private overlayHeightVp: number = 0;
  @Local private keyboardHeightVp: number = 0;
  private keyboardWindow: window.Window | undefined = undefined;
  private readonly onKeyboardHeight = (heightPx: number): void => {
    this.keyboardHeightVp = this.getUIContext().px2vp(heightPx);
  };

  aboutToAppear(): void {
    this.syncFromPref();
  }

  @Monitor('open')
  onOpenChange(): void {
    if (this.open) {
      this.syncFromPref();
    }
  }

  private syncFromPref(): void {
    this.autoMode = this.pref.autoMode;
    this.widthText = String(clampInt(this.pref.customW, 720, 3840));
    this.heightText = String(clampInt(this.pref.customH, 720, 3840));
    const clampedHz = clampInt(this.pref.customHz, 60, 240);
    this.hzText = String(clampedHz);
    this.hzCustomMode = !P2HzPresets.includes(this.pref.customHz);
    this.validationError = null;
  }

  @Computed
  get bottomInset(): number {
    // RESIZE already removed part (or all) of the IME; fullscreen NONE removed none.
    const removedHeight = this.env.windowHeightVp - this.overlayHeightVp;
    return Math.max(this.env.safeBottom, this.keyboardHeightVp - Math.max(0, removedHeight));
  }

  @Computed
  get modalMaxHeight(): number {
    if (this.overlayHeightVp > 0) {
      return Math.min(580, Math.max(220, this.overlayHeightVp - Math.max(20, this.bottomInset + 14) - 20));
    }
    return 580;
  }

  @Computed
  get modalTitle(): string {
    return this.forNoDisplay ? Texts.displayVdNoDisplayTitle(this.env.isChinese) : Texts.displayVdModalTitle(this.env.isChinese);
  }

  @Computed
  get modeLabels(): Array<string> {
    return !this.env.isChinese
      ? ['Auto (Match Device)', 'Custom']
      : ['自动（按本机）', '自定义'];
  }

  @Computed
  get resPresetLabels(): Array<string> {
    const out: Array<string> = [];
    for (let i = 0; i < P2ResPresets.length; i++) {
      out.push(!this.env.isChinese ? P2ResPresets[i].labelEn : P2ResPresets[i].label);
    }
    return out;
  }

  @Computed
  get hzBarLabels(): Array<string> {
    const out: Array<string> = [];
    for (let i = 0; i < P2HzPresets.length; i++) {
      out.push(String(P2HzPresets[i]));
    }
    out.push(!this.env.isChinese ? 'Custom' : '自定义');
    return out;
  }

  @Computed
  get parsedW(): number {
    const n = Number.parseInt(this.widthText.trim(), 10);
    return Number.isFinite(n) ? n : 0;
  }

  @Computed
  get parsedH(): number {
    const n = Number.parseInt(this.heightText.trim(), 10);
    return Number.isFinite(n) ? n : 0;
  }

  @Computed
  get parsedHz(): number {
    const n = Number.parseInt(this.hzText.trim(), 10);
    return Number.isFinite(n) ? n : 0;
  }

  @Computed
  get customValid(): boolean {
    return vdisplaySpecValid(this.parsedW, this.parsedH, this.parsedHz);
  }

  @Computed
  get atLimit(): boolean {
    return this.virtualCount >= MAX_VIRTUAL_DISPLAYS;
  }

  @Computed
  get canCreate(): boolean {
    return !this.atLimit && (this.autoMode || this.customValid);
  }

  @Computed
  get resSelectedIndex(): number {
    for (let i = 0; i < P2ResPresets.length; i++) {
      if (P2ResPresets[i].w === this.parsedW && P2ResPresets[i].h === this.parsedH) {
        return i;
      }
    }
    return -1;
  }

  @Computed
  get isHzPreset(): boolean {
    return !this.hzCustomMode && P2HzPresets.includes(this.parsedHz);
  }

  @Computed
  get hzSelectedIndex(): number {
    return this.isHzPreset ? P2HzPresets.indexOf(this.parsedHz) : P2HzPresets.length;
  }

  @Computed
  get specErrorText(): string | null {
    if (this.validationError !== null && this.validationError.length > 0) {
      return this.validationError;
    }
    if (!this.autoMode && !this.customValid) {
      return !this.env.isChinese
        ? 'Long side must be 1280–3840, short side 720–2160, refresh rate 60–240 Hz'
        : '长边需 1280–3840，短边需 720–2160，刷新率需 60–240 Hz';
    }
    if (this.errorMessage !== null && this.errorMessage.length > 0) {
      return this.errorMessage;
    }
    return null;
  }

  build() {
    if (this.open) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#88000000')
          .onClick(() => {
            this.onDismiss();
          })

        Column() {
          Column() {
            FloatingGlass({
              cornerRadius: 28,
              darkOverlay: true,
              elevation: 24,
              backdrop: this.backdrop,
            }) {
              Scroll() {
                Column({ space: 10 }) {
                  // Header: ‹ 返回 pill + title + hairline divider
                  Column({ space: 10 }) {
                    Row({ space: 8 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        Text(!this.env.isChinese ? '‹ Back' : '‹ 返回')
                          .fontColor(Color.White)
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .maxLines(1)
                      }
                      .height(26)
                      .padding({ left: 8, right: 10 })
                      .borderRadius(999)
                      .backgroundColor('#1AFFFFFF')
                      .border({ width: 0.75, color: '#1AFFFFFF', radius: 999 })
                      .onClick(() => {
                        this.onHaptic();
                        this.onDismiss();
                      })

                      Text(this.modalTitle)
                        .fontColor(Color.White)
                        .fontSize(14.5)
                        .fontWeight(600)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    Column()
                      .width('100%')
                      .height(1)
                      .backgroundColor('#17FFFFFF')
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .width('100%')

                  if (this.vdriverStatus !== VDRIVER_INSTALLED) {
                    // Driver status gate (not installed / installing / failed)
                    Column({ space: 10 }) {
                      if (this.vdriverStatus === VDRIVER_INSTALLING) {
                        Row({ space: 10 }) {
                          LoadingProgress()
                            .width(18)
                            .height(18)
                            .color(Color.White)

                          Column({ space: 2 }) {
                            Text(Texts.displayVdInstallingDriver(this.env.isChinese))
                              .fontColor('#FFF5F5F7')
                              .fontSize(13.5)
                              .fontWeight(FontWeight.Medium)
                            Text(
                              !this.env.isChinese
                                ? 'Administrator permission is required, please wait'
                                : '安装需要管理员权限，请稍候',
                            )
                              .fontColor('#99EBEBF5')
                              .fontSize(11.5)
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)
                      } else if (this.vdriverStatus === VDRIVER_FAILED) {
                        Text(
                          this.vdriverError.length > 0
                            ? `${Texts.displayVdDriverFailed(this.env.isChinese)}${!this.env.isChinese ? ': ' : '：'}${this.vdriverError}`
                            : Texts.displayVdDriverFailed(this.env.isChinese),
                        )
                          .fontColor('#FFFF6961')
                          .fontSize(12.5)
                          .lineHeight(18)

                        P2ModalPillButton({
                          label: !this.env.isChinese ? 'Retry Install' : '重试安装',
                          primary: true,
                          onAction: () => this.onInstallDriver(),
                          onHaptic: () => this.onHaptic(),
                        })
                      } else {
                        Text(
                          !this.env.isChinese
                            ? 'Virtual display driver is not installed on host. Install remotely?'
                            : '对方尚未安装虚拟屏驱动，是否远程安装？',
                        )
                          .fontColor('#FFF5F5F7')
                          .fontSize(13)
                          .lineHeight(19)

                        P2ModalPillButton({
                          label: Texts.displayVdInstallDriverBtn(this.env.isChinese),
                          primary: true,
                          onAction: () => this.onInstallDriver(),
                          onHaptic: () => this.onHaptic(),
                        })
                      }
                    }
                    .width('100%')
                    .padding(14)
                    .borderRadius(16)
                    .backgroundColor('#14FFFFFF')
                    .border({ width: 0.75, color: '#1AFFFFFF', radius: 16 })
                    .alignItems(HorizontalAlign.Start)
                  } else {
                    // Spec segmented bar: 自动（按本机） | 自定义
                    P2ModalSectionLabel({
                      text: !this.env.isChinese ? 'Specification' : '规格',
                    })
                    P2LiquidSegmentedBar({
                      labels: this.modeLabels,
                      selectedIndex: this.autoMode ? 0 : 1,
                      onSelect: (idx: number) => {
                        this.autoMode = idx === 0;
                        this.validationError = null;
                      },
                      onHaptic: () => this.onHaptic(),
                    })

                    if (this.autoMode) {
                      Text(
                        !this.env.isChinese
                          ? `Automatically creates a virtual display matching this device's aspect ratio and refresh rate (${this.phoneSpec.width}×${this.phoneSpec.height} · ${this.phoneSpec.hz} Hz).`
                          : `自动按当前设备屏幕比例与刷新率创建虚拟显示器（${this.phoneSpec.width}×${this.phoneSpec.height} · ${this.phoneSpec.hz} Hz）。`,
                      )
                        .fontColor('#A8EBEBF5')
                        .fontSize(12)
                        .lineHeight(18)
                        .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                    } else {
                      // 5 Resolution presets segmented bar
                      P2ModalSectionLabel({
                        text: !this.env.isChinese ? 'Resolution' : '分辨率',
                      })
                      P2LiquidSegmentedBar({
                        labels: this.resPresetLabels,
                        selectedIndex: this.resSelectedIndex,
                        onSelect: (idx: number) => {
                          if (idx >= 0 && idx < P2ResPresets.length) {
                            this.widthText = String(P2ResPresets[idx].w);
                            this.heightText = String(P2ResPresets[idx].h);
                            this.validationError = null;
                          }
                        },
                        onHaptic: () => this.onHaptic(),
                      })

                      // Dark pill numeric inputs for 宽 × 高
                      Row({ space: 8 }) {
                        Column() {
                          P2PillNumericField({
                            label: !this.env.isChinese ? 'W' : '宽',
                            value: this.widthText,
                            maxLength: 4,
                            onValueChange: (val: string) => {
                              this.widthText = val.replace(/[^0-9]/g, '').slice(0, 4);
                              this.validationError = null;
                            },
                          })
                        }
                        .layoutWeight(1)

                        Text('×')
                          .fontColor('#73FFFFFF')
                          .fontSize(12)

                        Column() {
                          P2PillNumericField({
                            label: !this.env.isChinese ? 'H' : '高',
                            value: this.heightText,
                            maxLength: 4,
                            onValueChange: (val: string) => {
                              this.heightText = val.replace(/[^0-9]/g, '').slice(0, 4);
                              this.validationError = null;
                            },
                          })
                        }
                        .layoutWeight(1)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      // Refresh rate segmented bar: 60 | 90 | 120 | 144 | 自定义
                      P2ModalSectionLabel({
                        text: !this.env.isChinese ? 'Refresh Rate (Hz)' : '刷新率 (Hz)',
                      })
                      P2LiquidSegmentedBar({
                        labels: this.hzBarLabels,
                        selectedIndex: this.hzSelectedIndex,
                        onSelect: (idx: number) => {
                          if (idx >= 0 && idx < P2HzPresets.length) {
                            this.hzText = String(P2HzPresets[idx]);
                            this.hzCustomMode = false;
                          } else {
                            this.hzCustomMode = true;
                          }
                          this.validationError = null;
                        },
                        onHaptic: () => this.onHaptic(),
                      })

                      if (!this.isHzPreset) {
                        P2PillNumericField({
                          label: !this.env.isChinese ? 'Custom Hz (60–240)' : '自定义刷新率 (60–240)',
                          value: this.hzText,
                          trailingUnit: 'Hz',
                          maxLength: 3,
                          onValueChange: (val: string) => {
                            this.hzText = val.replace(/[^0-9]/g, '').slice(0, 3);
                            this.validationError = null;
                          },
                        })
                      }

                      Text(
                        !this.env.isChinese
                          ? 'Long side 1280–3840 · Short side 720–2160 (landscape or portrait) · 60–240 Hz'
                          : '长边 1280–3840 · 短边 720–2160（横竖皆可）· 60–240 Hz',
                      )
                        .fontColor('#7AEBEBF5')
                        .fontSize(11)
                        .lineHeight(16)
                        .padding({ left: 2, right: 2 })
                    }

                    if (this.specErrorText !== null) {
                      Text(this.specErrorText)
                        .fontColor('#FFFF6961')
                        .fontSize(11.5)
                        .lineHeight(16)
                        .padding({ left: 2, right: 2 })
                    }

                    if (this.atLimit) {
                      Text(
                        !this.env.isChinese
                          ? `Virtual display limit reached (max ${MAX_VIRTUAL_DISPLAYS})`
                          : `虚拟屏已达上限（最多 ${MAX_VIRTUAL_DISPLAYS} 块）`,
                      )
                        .fontColor(DarkRcPalette.warn)
                        .fontSize(11.5)
                        .padding({ left: 2, right: 2 })
                    }

                    // Full-width primary white pill CTA: 创建虚拟屏
                    Stack({ alignContent: Alignment.Center }) {
                      Text(!this.env.isChinese ? Texts.displayVdCreateBtn(this.env.isChinese) : '创建虚拟屏')
                        .fontColor('#FF111111')
                        .fontSize(13.5)
                        .fontWeight(600)
                        .maxLines(1)
                    }
                    .width('100%')
                    .height(42)
                    .margin({ top: 2 })
                    .borderRadius(999)
                    .backgroundColor('#FFF5F5F7')
                    .opacity(this.canCreate ? 1.0 : 0.45)
                    .enabled(!this.atLimit)
                    .onClick(() => {
                      this.onHaptic();
                      if (this.autoMode) {
                        this.onCreate(true, this.phoneSpec.width, this.phoneSpec.height, this.phoneSpec.hz);
                      } else if (this.customValid) {
                        const evenW = clampInt(this.parsedW, 720, 3840) & ~1;
                        const evenH = clampInt(this.parsedH, 720, 3840) & ~1;
                        const hz = clampInt(this.parsedHz, 60, 240);
                        this.onCreate(false, evenW, evenH, hz);
                      } else {
                        this.validationError = !this.env.isChinese
                          ? 'Long side must be 1280–3840, short side 720–2160, refresh rate 60–240 Hz'
                          : '长边需 1280–3840，短边需 720–2160，刷新率需 60–240 Hz';
                      }
                    })

                    // Bottom driver Ready status card
                    Column({ space: 12 }) {
                      Column()
                        .width('100%')
                        .height(1)
                        .margin({ top: 2 })
                        .backgroundColor('#17FFFFFF')
                        .hitTestBehavior(HitTestMode.None)

                      Row() {
                        Column({ space: 2 }) {
                          Text(!this.env.isChinese ? 'Virtual Display Driver' : '虚拟屏驱动')
                            .fontColor('#FFF5F5F7')
                            .fontSize(12.5)
                            .fontWeight(FontWeight.Medium)
                          Text(
                            !this.env.isChinese
                              ? `Ready to create anytime (max ${MAX_VIRTUAL_DISPLAYS})`
                              : `已就绪，可随时新建（最多 ${MAX_VIRTUAL_DISPLAYS} 块）`,
                          )
                            .fontColor('#80EBEBF5')
                            .fontSize(11)
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        Stack({ alignContent: Alignment.Center }) {
                          Text(!this.env.isChinese ? 'Ready' : '已就绪')
                            .fontColor('#FF30D158')
                            .fontSize(11.5)
                            .fontWeight(600)
                            .maxLines(1)
                        }
                        .height(26)
                        .padding({ left: 11, right: 11 })
                        .borderRadius(999)
                        .backgroundColor('#2230D158')
                        .border({ width: 0.75, color: '#5230D158', radius: 999 })
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                    }
                    .width('100%')
                  }
                }
                .width('100%')
                .padding(16)
                .alignItems(HorizontalAlign.Start)
              }
              .scrollable(ScrollDirection.Vertical)
              .scrollBar(BarState.Off)
              .width('100%')
              .constraintSize({ maxHeight: this.modalMaxHeight })
              .borderRadius(28)
              .backgroundColor('#E618191D')
              .border({ width: 0.85, color: '#24FFFFFF', radius: 28 })
              .onClick(() => {
                // Consume taps inside the card so they do not dismiss via the scrim
              })
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 356 })
        }
        .width('100%')
        .padding({
          left: 14,
          right: 14,
          top: 20,
          bottom: Math.max(20, this.bottomInset + 14),
        })
        .alignItems(HorizontalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_old: Area, area: Area) => {
        this.overlayHeightVp = Number(area.height);
      })
      .onAppear(() => {
        const win = getActiveWindow();
        if (win !== undefined) {
          win.on('keyboardHeightChange', this.onKeyboardHeight);
          this.keyboardWindow = win;
          this.onKeyboardHeight(win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD).bottomRect.height);
        }
      })
      .onDisAppear(() => {
        this.keyboardWindow?.off('keyboardHeightChange', this.onKeyboardHeight);
        this.keyboardWindow = undefined;
        this.keyboardHeightVp = 0;
      })
    }
  }
}

@ComponentV2
export struct MonitorDpiRow {
  @Param monitor: MonitorInfo | null = null;
  @Param activeDpi: number = 0;
  @Param rememberDpi: boolean = false;
  @Param darkOverlay: boolean = false;
  @Event onSelectDpi: (monitorId: string, dpiPercent: number) => void = () => {};
  @Event onSetRememberDpi: (remember: boolean) => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Computed
  get dpiOptions(): Array<number> {
    if (this.monitor === null || this.monitor.dpiSteps.length === 0) {
      return [];
    }
    const out: Array<number> = [0];
    for (let i = 0; i < this.monitor.dpiSteps.length; i++) {
      out.push(this.monitor.dpiSteps[i]);
    }
    return out;
  }

  @Computed
  get equalWeight(): boolean {
    return this.dpiOptions.length <= 6;
  }

  @Computed
  get activeDpiLabel(): string {
    if (this.activeDpi !== 0) {
      return `${this.activeDpi}%`;
    }
    return !this.env.isChinese ? 'Default' : '默认';
  }

  build() {
    if (this.monitor !== null && this.monitor.id.length > 0 && this.monitor.dpiSteps.length > 0) {
      if (this.darkOverlay) {
        Column({ space: 8 }) {
          Row() {
            Text(!this.env.isChinese ? 'Display Scaling' : '当前屏缩放')
              .fontSize(11)
              .fontWeight(600)
              .fontColor('#C2FFFFFF')

            Text(this.activeDpiLabel)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#8FFFFFFF')
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
          .alignItems(VerticalAlign.Center)

          if (this.equalWeight) {
            Row({ space: 2 }) {
              ForEach(this.dpiOptions, (dpi: number) => {
                Stack({ alignContent: Alignment.Center }) {
                  Text(dpi === 0 ? (!this.env.isChinese ? 'Reset' : '还原') : `${dpi}%`)
                    .fontSize(10)
                    .fontWeight(this.activeDpi === dpi ? 600 : FontWeight.Medium)
                    .fontColor(this.activeDpi === dpi ? '#FF141519' : '#D6FFFFFF')
                    .maxLines(1)
                }
                .layoutWeight(1)
                .height(26)
                .padding({ left: 2, right: 2 })
                .borderRadius(10)
                .backgroundColor(this.activeDpi === dpi ? '#FFFFFFFF' : Color.Transparent)
                .onClick(() => {
                  this.onHaptic();
                  if (this.monitor !== null) {
                    this.onSelectDpi(this.monitor.id, dpi);
                  }
                })
              }, (dpi: number) => String(dpi))
            }
            .width('100%')
            .padding(2)
            .borderRadius(12)
            .clip(true)
            .backgroundColor('#4D000000')
            .border({ width: 0.5, color: '#1FFFFFFF', radius: 12 })
            .alignItems(VerticalAlign.Center)
          } else {
            Scroll() {
              Row({ space: 2 }) {
                ForEach(this.dpiOptions, (dpi: number) => {
                  Stack({ alignContent: Alignment.Center }) {
                    Text(dpi === 0 ? (!this.env.isChinese ? 'Reset' : '还原') : `${dpi}%`)
                      .fontSize(10)
                      .fontWeight(this.activeDpi === dpi ? 600 : FontWeight.Medium)
                      .fontColor(this.activeDpi === dpi ? '#FF141519' : '#D6FFFFFF')
                      .maxLines(1)
                  }
                  .height(26)
                  .padding({ left: 9, right: 9 })
                  .borderRadius(10)
                  .backgroundColor(this.activeDpi === dpi ? '#FFFFFFFF' : Color.Transparent)
                  .onClick(() => {
                    this.onHaptic();
                    if (this.monitor !== null) {
                      this.onSelectDpi(this.monitor.id, dpi);
                    }
                  })
                }, (dpi: number) => String(dpi))
              }
              .alignItems(VerticalAlign.Center)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
            .padding(2)
            .borderRadius(12)
            .clip(true)
            .backgroundColor('#4D000000')
            .border({ width: 0.5, color: '#1FFFFFFF', radius: 12 })
          }

          HairlineDivider({ darkOverlay: true })

          Row() {
            Text(!this.env.isChinese ? 'Remember scaling' : '记住缩放')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FAFFFFFF')

            RcSwitch({
              checked: this.rememberDpi,
              darkOverlay: true,
              onCheckedChange: (checked: boolean) => {
                this.onSetRememberDpi(checked);
              },
              onHaptic: () => this.onHaptic(),
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
      } else {
        Column({ space: 8 }) {
          Row() {
            Text(!this.env.isChinese ? 'Display scale' : '当前屏缩放')
              .fontSize(11)
              .fontWeight(600)
              .fontColor(this.palette.label2)

            Row({ space: 8 }) {
              Text(!this.env.isChinese ? 'Remember' : '记住缩放')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.label2)

              RcSwitch({
                checked: this.rememberDpi,
                darkOverlay: false,
                onCheckedChange: (checked: boolean) => {
                  this.onSetRememberDpi(checked);
                },
                onHaptic: () => this.onHaptic(),
              })
            }
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
          .alignItems(VerticalAlign.Center)

          Flex({
            wrap: FlexWrap.Wrap,
            space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) },
          }) {
            ForEach(this.dpiOptions, (dpi: number) => {
              Stack({ alignContent: Alignment.Center }) {
                Text(dpi === 0 ? (!this.env.isChinese ? 'Restore' : '还原') : `${dpi}%`)
                  .fontSize(10.5)
                  .fontWeight(this.activeDpi === dpi ? 600 : FontWeight.Medium)
                  .fontColor(this.activeDpi === dpi ? this.palette.onPrimary : this.palette.label)
                  .maxLines(1)
              }
              .height(25)
              .padding({ left: 10, right: 10 })
              .borderRadius(RcRadii.pill)
              .backgroundColor(
                this.activeDpi === dpi ? this.palette.accent : this.palette.segTrack,
              )
              .onClick(() => {
                this.onHaptic();
                if (this.monitor !== null) {
                  this.onSelectDpi(this.monitor.id, dpi);
                }
              })
            }, (dpi: number) => String(dpi))
          }
          .width('100%')
        }
        .width('100%')
      }
    }
  }
}
