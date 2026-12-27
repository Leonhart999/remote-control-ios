import { MobileUiStrings as Texts } from './MobileUiSpec';
import { kbmShareError } from './UiTextFormat';
import { LengthMetrics } from '@kit.ArkUI';
import {
  KBM_DEFAULT_PROFILE_ID,
  KBM_MAX_GYRO_SENSITIVITY,
  KBM_MAX_OPACITY,
  KBM_MAX_PROFILE_NAME_LEN,
  KBM_MAX_SENSITIVITY,
  KBM_MIN_GYRO_SENSITIVITY,
  KBM_MIN_OPACITY,
  KBM_MIN_SENSITIVITY,
  KbmBlankTapMode,
  KbmCameraMode,
  KbmGyroMode,
  KbmImportErrorCode,
  KbmProfile,
} from '../input/VirtualKbmModels';
import type { KbmImportError, KbmImportResult } from '../input/VirtualKbmModels';
import { VirtualKbmTemplates } from '../input/VirtualKbmStore';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import {
  BackArrowIcon,
  HairlineDivider,
  LiquidRowPillButton,
  RcSwitch,
  RcSymbols,
} from './DesignSystem';
import { GlassRimDrawModifier, ROOT_BACKDROP_SCRIM_COLOR } from './OhosGlassEffect';
import { DarkRcPalette, RcRadii } from './Theme';
import {
  canAdjustLookSensitivity,
  formatKbmMultiplier,
  formatKbmPercent,
  kbmProfileDisplayName,
} from '../input/VirtualKbmModels';

export interface KbmSegmentOption {
  readonly value: string;
  readonly label: string;
}

@ComponentV2
struct KbmSegmentedBar {
  @Param options: KbmSegmentOption[] = [];
  @Param selectedValue: string = '';
  @Event onSelect: (value: string) => void = () => {};

  build() {
    Row({ space: 4 }) {
      ForEach(
        this.options,
        (opt: KbmSegmentOption): void => {
          Stack({ alignContent: Alignment.Center }) {
            Text(opt.label)
              .fontSize(11)
              .fontWeight(this.selectedValue === opt.value ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedValue === opt.value ? '#FF141519' : DarkRcPalette.label)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .height(30)
          .borderRadius(RcRadii.pill)
          .backgroundColor(this.selectedValue === opt.value ? '#F2FFFFFF' : Color.Transparent)
          .onClick((): void => {
            if (this.selectedValue !== opt.value) {
              this.onSelect(opt.value);
            }
          })
        },
        (opt: KbmSegmentOption): string => `${opt.value}|${opt.label}`,
      )
    }
    .width('100%')
    .padding(3)
    .borderRadius(RcRadii.pill)
    .backgroundColor(DarkRcPalette.segTrack)
  }
}

function extractKbmGestureLocalX(event: GestureEvent): number | null {
  if (event.fingerList && event.fingerList.length > 0) {
    const finger: FingerInfo = event.fingerList[0];
    if (finger !== undefined && finger !== null && Number.isFinite(finger.localX)) {
      return finger.localX;
    }
  }
  return null;
}

@ComponentV2
struct KbmSliderRow {
  @Param label: string = '';
  @Param valueText: string = '';
  @Param value: number = 1;
  @Param minVal: number = 0;
  @Param maxVal: number = 1;
  @Param stepVal: number = 0.05;
  @Param isEnabled: boolean = true;
  @Event onPreviewValue: (val: number) => void = () => {};
  @Event onChangeValue: (val: number) => void = () => {};
  @Event onCancelPreview: () => void = () => {};

  @Local private trackWidth: number = 0;
  @Local private draggingVal: number | null = null;
  private dragging: boolean = false;
  private originVal: number = 1;

  private get effectiveValue(): number {
    return this.draggingVal !== null ? this.draggingVal : this.value;
  }

  private get fillRatio(): number {
    const span: number = this.maxVal - this.minVal;
    if (span <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1, (this.effectiveValue - this.minVal) / span));
  }

  private computeValueFromLocalX(localX: number): number | null {
    if (this.trackWidth <= 1) {
      return null;
    }
    const frac: number = Math.max(0, Math.min(1, localX / this.trackWidth));
    const raw: number = this.minVal + frac * (this.maxVal - this.minVal);
    const step: number = this.stepVal > 0 ? this.stepVal : 0.05;
    const stepped: number = Math.round(raw / step) * step;
    return Math.max(this.minVal, Math.min(this.maxVal, Number(stepped.toFixed(4))));
  }

  build() {
    Column({ space: 6 }) {
      Row() {
        Text(this.label)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label)
        Blank()
        Text(this.valueText)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label2)
      }
      .width('100%')

      Stack({ alignContent: Alignment.Start }) {
        Column()
          .width(`${Math.round(this.fillRatio * 1000) / 10}%`)
          .height('100%')
          .backgroundColor('#FFFFFFFF')
      }
      .width('100%')
      .height(20)
      .borderRadius(999)
      .backgroundColor('#61000000')
      .border({ width: 0.5, color: '#1FFFFFFF', radius: 999 })
      .clip(true)
      .onAreaChange((_oldArea: Area, newArea: Area): void => {
        const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
        if (w > 0) {
          this.trackWidth = w;
        }
      })
      .gesture(
        GestureGroup(
          GestureMode.Exclusive,
          PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 4 })
            .onActionStart((event: GestureEvent): void => {
              if (!this.isEnabled) {
                return;
              }
              this.dragging = true;
              this.originVal = this.value;
              const localX: number | null = extractKbmGestureLocalX(event);
              const next: number | null = localX !== null
                ? this.computeValueFromLocalX(localX)
                : this.originVal;
              if (next !== null) {
                this.draggingVal = next;
                this.onPreviewValue(next);
              }
            })
            .onActionUpdate((event: GestureEvent): void => {
              if (!this.dragging || !this.isEnabled) {
                return;
              }
              const localX: number | null = extractKbmGestureLocalX(event);
              if (localX === null) {
                return;
              }
              const next: number | null = this.computeValueFromLocalX(localX);
              if (next !== null && next !== this.draggingVal) {
                this.draggingVal = next;
                this.onPreviewValue(next);
              }
            })
            .onActionEnd((event: GestureEvent): void => {
              if (!this.dragging) {
                return;
              }
              this.dragging = false;
              const localX: number | null = extractKbmGestureLocalX(event);
              const computed: number | null = localX !== null ? this.computeValueFromLocalX(localX) : null;
              const finalVal: number | null = computed !== null ? computed : this.draggingVal;
              this.draggingVal = null;
              if (finalVal !== null && this.isEnabled) {
                this.onChangeValue(finalVal);
              } else {
                this.onCancelPreview();
              }
            })
            .onActionCancel((): void => {
              if (this.dragging || this.draggingVal !== null) {
                this.dragging = false;
                this.draggingVal = null;
                this.onCancelPreview();
              }
            }),
          TapGesture({ count: 1 })
            .onAction((event: GestureEvent): void => {
              if (!this.isEnabled) {
                return;
              }
              const localX: number | null = extractKbmGestureLocalX(event);
              if (localX === null) {
                return;
              }
              const next: number | null = this.computeValueFromLocalX(localX);
              if (next !== null) {
                this.draggingVal = null;
                this.onChangeValue(next);
              }
            }),
        ),
      )
    }
    .width('100%')
    .opacity(this.isEnabled ? 1 : 0.42)
  }
}

/**
 * Control Center sub-page for Virtual Keyboard & Mouse (KBM) settings.
 * Takes explicit @Param data and @Event callbacks (zero direct RcAppStore import).
 */
@ComponentV2
export struct ControlCenterKbmPage {
  @Param isEnabled: boolean = false;
  @Param activeProfile: KbmProfile = VirtualKbmTemplates.defaultProfile();
  @Param profiles: KbmProfile[] = [];
  @Param gyroSupported: boolean = false;
  @Param isDualColumn: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onToggleEnabled: (enabled: boolean) => void = () => {};
  @Event onSelectProfile: (id: string) => void = () => {};
  @Event onOpenProfiles: () => void = () => {};
  @Event onOpenEditor: () => void = () => {};
  @Event onCameraModeChange: (mode: KbmCameraMode) => void = () => {};
  @Event onBlankTapModeChange: (mode: KbmBlankTapMode) => void = () => {};
  @Event onSensitivityChange: (value: number) => void = () => {};
  @Event onOpacityChange: (value: number) => void = () => {};
  @Event onPreviewOpacity: (value: number | null) => void = () => {};
  @Event onGyroModeChange: (mode: KbmGyroMode) => void = () => {};
  @Event onGyroSensitivityChange: (value: number) => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private previewOpacityVal: number | null = null;
  @Local private previewSensitivityVal: number | null = null;
  @Local private previewGyroSensitivityVal: number | null = null;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get sortedProfiles(): KbmProfile[] {
    const source: KbmProfile[] = this.profiles.length > 0 ? this.profiles : [this.activeProfile];
    const custom: KbmProfile[] = [];
    const builtins: KbmProfile[] = [];
    for (let i = 0; i < source.length; i++) {
      const p: KbmProfile = source[i];
      if (p.builtin) {
        builtins.push(p);
      } else {
        custom.push(p);
      }
    }
    return custom.concat(builtins);
  }

  @Computed
  get cameraOptions(): KbmSegmentOption[] {
    return [
      { value: KbmCameraMode.FPS_LOOK, label: Texts.kbmCameraFps(this.env.isChinese) },
      { value: KbmCameraMode.MMO_BLANK_RMB, label: Texts.kbmCameraMmoRmb(this.env.isChinese) },
      { value: KbmCameraMode.PASSTHROUGH, label: Texts.kbmCameraPassthrough(this.env.isChinese) },
    ];
  }

  @Computed
  get gyroOptions(): KbmSegmentOption[] {
    return [
      { value: KbmGyroMode.OFF, label: Texts.kbmGyroOff(this.env.isChinese) },
      { value: KbmGyroMode.AIM_OR_FIRE, label: Texts.kbmGyroAimOrFire(this.env.isChinese) },
      { value: KbmGyroMode.ALWAYS, label: Texts.kbmGyroAlways(this.env.isChinese) },
    ];
  }

  @Computed
  get showLookSensitivity(): boolean {
    return canAdjustLookSensitivity(this.activeProfile);
  }

  @Computed
  get showBlankTap(): boolean {
    return this.activeProfile.cameraMode === KbmCameraMode.FPS_LOOK;
  }

  @Monitor('activeProfile')
  onProfileSwitched(): void {
    this.clearPreviews();
  }

  aboutToDisappear(): void {
    this.clearPreviews();
  }

  private clearPreviews(): void {
    if (this.previewOpacityVal !== null) {
      this.previewOpacityVal = null;
      this.onPreviewOpacity(null);
    }
    this.previewSensitivityVal = null;
    this.previewGyroSensitivityVal = null;
  }

  private commitPendingEdits(): void {
    if (this.previewOpacityVal !== null) {
      const val: number = this.previewOpacityVal;
      this.previewOpacityVal = null;
      this.onPreviewOpacity(null);
      this.onOpacityChange(val);
    }
    if (this.previewSensitivityVal !== null) {
      const val: number = this.previewSensitivityVal;
      this.previewSensitivityVal = null;
      this.onSensitivityChange(val);
    }
    if (this.previewGyroSensitivityVal !== null) {
      const val: number = this.previewGyroSensitivityVal;
      this.previewGyroSensitivityVal = null;
      this.onGyroSensitivityChange(val);
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          BackArrowIcon({ tint: DarkRcPalette.label, iconSize: 18 })
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(DarkRcPalette.navBtnBg)
        .onClick((): void => {
          this.onHaptic();
          this.commitPendingEdits();
          this.onBack();
        })

        Text(Texts.kbmTitle(this.env.isChinese))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(DarkRcPalette.label)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      HairlineDivider({ darkOverlay: true })

      Scroll() {
        if (this.isDualColumn) {
          Row({ space: 10 }) {
            Column() {
              this.buildKbmLeftCard()
            }
            .layoutWeight(48)

            Column() {
              this.buildKbmRightCard()
            }
            .layoutWeight(52)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .padding({ bottom: 8 })
        } else {
          Column({ space: 10 }) {
            this.buildKbmLeftCard()
            this.buildKbmRightCard()
          }
          .width('100%')
          .padding({ bottom: 8 })
        }
      }
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .padding({
      top: 4,
      bottom: 4,
      left: 4,
      right: 4,
    })
  }

  @Builder
  private buildKbmLeftCard(): void {
    Column({ space: 10 }) {
      // KBM master toggle row with title + subtitle
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(Texts.kbmShowToggleTitle(this.env.isChinese))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(DarkRcPalette.label)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(Texts.kbmShowToggleSub(this.env.isChinese))
            .fontSize(10)
            .lineHeight(13)
            .fontColor(DarkRcPalette.label2)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        RcSwitch({
          checked: this.isEnabled,
          darkOverlay: true,
          onCheckedChange: (checked: boolean): void => this.onToggleEnabled(checked),
          onHaptic: (): void => this.onHaptic(),
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      HairlineDivider({ darkOverlay: true })

      // Current profile header + Manage Profiles link
      Row() {
        Text(Texts.kbmCurrentProfile(this.env.isChinese))
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label2)
        Blank()
        Text(`${Texts.kbmManageProfiles(this.env.isChinese)} ›`)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label2)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(RcRadii.pill)
          .onClick((): void => {
            this.onHaptic();
            this.commitPendingEdits();
            this.onOpenProfiles();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Inline quick-switch profile chips (custom first, then builtins)
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
        ForEach(
          this.sortedProfiles,
          (p: KbmProfile): void => {
            Stack({ alignContent: Alignment.Center }) {
              Text(kbmProfileDisplayName(p, this.env.isChinese))
                .fontSize(11)
                .fontWeight(p.id === this.activeProfile.id ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(p.id === this.activeProfile.id ? '#FF141519' : DarkRcPalette.label)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .height(28)
            .padding({ left: 10, right: 10 })
            .borderRadius(RcRadii.pill)
            .backgroundColor(p.id === this.activeProfile.id ? '#F2FFFFFF' : '#1FFFFFFF')
            .border({
              width: 0.5,
              color: p.id === this.activeProfile.id ? '#FFFFFFFF' : '#26FFFFFF',
              radius: RcRadii.pill,
            })
            .onClick((): void => {
              this.onHaptic();
              if (p.id !== this.activeProfile.id) {
                this.clearPreviews();
              }
              this.onSelectProfile(p.id);
            })
          },
          (p: KbmProfile): string => `${p.id}|${p.name}|${p.id === this.activeProfile.id ? '1' : '0'}`,
        )
      }
      .width('100%')

      // Opacity slider with live preview + commit on release
      KbmSliderRow({
        label: Texts.kbmOpacityLabel(this.env.isChinese),
        valueText: formatKbmPercent(this.previewOpacityVal !== null ? this.previewOpacityVal : this.activeProfile.opacity),
        value: this.activeProfile.opacity,
        minVal: KBM_MIN_OPACITY,
        maxVal: KBM_MAX_OPACITY,
        stepVal: 0.05,
        onPreviewValue: (val: number): void => {
          this.previewOpacityVal = val;
          this.onPreviewOpacity(val);
        },
        onChangeValue: (val: number): void => {
          this.previewOpacityVal = null;
          this.onPreviewOpacity(null);
          this.onOpacityChange(val);
        },
        onCancelPreview: (): void => {
          this.previewOpacityVal = null;
          this.onPreviewOpacity(null);
        },
      })

      // Edit Layout action row
      Row({ space: 8 }) {
        Text(Texts.kbmEditLayoutTitle(this.env.isChinese))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(Texts.kbmEditLayoutHint(this.env.isChinese))
          .fontSize(11)
          .fontColor(DarkRcPalette.label2)
          .maxLines(1)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(RcRadii.chip)
      .backgroundColor('#16FFFFFF')
      .border({ width: 0.5, color: '#24FFFFFF', radius: RcRadii.chip })
      .alignItems(VerticalAlign.Center)
      .onClick((): void => {
        this.onHaptic();
        this.commitPendingEdits();
        this.onOpenEditor();
      })
    }
    .width('100%')
    .padding(12)
    .borderRadius(RcRadii.tile)
    .backgroundColor(DarkRcPalette.bgGrouped)
    .border({ width: 0.5, color: '#1AFFFFFF', radius: RcRadii.tile })
  }

  @Builder
  private buildKbmRightCard(): void {
    Column({ space: 10 }) {
      Column({ space: 6 }) {
        Text(Texts.kbmCameraModeLabel(this.env.isChinese))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label2)
          .width('100%')

        KbmSegmentedBar({
          options: this.cameraOptions,
          selectedValue: this.activeProfile.cameraMode,
          onSelect: (val: string): void => {
            this.onHaptic();
            if (val === KbmCameraMode.FPS_LOOK) {
              this.onCameraModeChange(KbmCameraMode.FPS_LOOK);
            } else if (val === KbmCameraMode.MMO_BLANK_RMB) {
              this.onCameraModeChange(KbmCameraMode.MMO_BLANK_RMB);
            } else {
              this.onCameraModeChange(KbmCameraMode.PASSTHROUGH);
            }
          },
        })
      }
      .width('100%')

      if (this.showBlankTap) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(Texts.kbmBlankTapTitle(this.env.isChinese))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(DarkRcPalette.label)
            Text(Texts.kbmBlankTapSubtitle(this.env.isChinese))
              .fontSize(10)
              .fontColor(DarkRcPalette.label2)
              .maxLines(2)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          RcSwitch({
            checked: this.activeProfile.blankTapMode === KbmBlankTapMode.LEFT,
            darkOverlay: true,
            onCheckedChange: (checked: boolean): void => {
              this.onBlankTapModeChange(checked ? KbmBlankTapMode.LEFT : KbmBlankTapMode.OFF);
            },
            onHaptic: (): void => this.onHaptic(),
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      // Always rendered; dimmed/disabled when !showLookSensitivity
      KbmSliderRow({
        label: Texts.kbmSensitivityLabel(this.env.isChinese),
        valueText: formatKbmMultiplier(
          this.previewSensitivityVal !== null ? this.previewSensitivityVal : this.activeProfile.sensitivity,
        ),
        value: this.activeProfile.sensitivity,
        minVal: KBM_MIN_SENSITIVITY,
        maxVal: KBM_MAX_SENSITIVITY,
        stepVal: 0.1,
        isEnabled: this.showLookSensitivity,
        onPreviewValue: (val: number): void => {
          this.previewSensitivityVal = val;
        },
        onChangeValue: (val: number): void => {
          this.previewSensitivityVal = null;
          this.onSensitivityChange(val);
        },
        onCancelPreview: (): void => {
          this.previewSensitivityVal = null;
        },
      })

      HairlineDivider({ darkOverlay: true })

      // Always render Gyro Aiming section (shows gyroUnavailableHint when unsupported)
      Column({ space: 6 }) {
        Text(Texts.kbmGyroModeLabel(this.env.isChinese))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label2)
          .width('100%')

        if (this.gyroSupported) {
          KbmSegmentedBar({
            options: this.gyroOptions,
            selectedValue: this.activeProfile.gyroMode,
            onSelect: (val: string): void => {
              this.onHaptic();
              if (val === KbmGyroMode.ALWAYS) {
                this.onGyroModeChange(KbmGyroMode.ALWAYS);
              } else if (val === KbmGyroMode.AIM_OR_FIRE) {
                this.onGyroModeChange(KbmGyroMode.AIM_OR_FIRE);
              } else {
                this.onGyroModeChange(KbmGyroMode.OFF);
              }
            },
          })

          if (this.activeProfile.gyroMode !== KbmGyroMode.OFF) {
            KbmSliderRow({
              label: Texts.kbmGyroSensitivityLabel(this.env.isChinese),
              valueText: formatKbmMultiplier(
                this.previewGyroSensitivityVal !== null
                  ? this.previewGyroSensitivityVal
                  : this.activeProfile.gyroSensitivity,
              ),
              value: this.activeProfile.gyroSensitivity,
              minVal: KBM_MIN_GYRO_SENSITIVITY,
              maxVal: KBM_MAX_GYRO_SENSITIVITY,
              stepVal: 0.1,
              onPreviewValue: (val: number): void => {
                this.previewGyroSensitivityVal = val;
              },
              onChangeValue: (val: number): void => {
                this.previewGyroSensitivityVal = null;
                this.onGyroSensitivityChange(val);
              },
              onCancelPreview: (): void => {
                this.previewGyroSensitivityVal = null;
              },
            })
          }
        } else {
          Text(Texts.kbmGyroUnavailableHint(this.env.isChinese))
            .fontSize(11)
            .lineHeight(14)
            .fontColor(DarkRcPalette.label2)
            .width('100%')
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(12)
    .borderRadius(RcRadii.tile)
    .backgroundColor(DarkRcPalette.bgGrouped)
    .border({ width: 0.5, color: '#1AFFFFFF', radius: RcRadii.tile })
  }
}

/**
 * Control Center sub-page for managing, creating, duplicating, renaming, deleting (with undo),
 * importing, and exporting KBM profiles.
 */
@ComponentV2
export struct ControlCenterKbmProfilesPage {
  @Param profiles: KbmProfile[] = VirtualKbmTemplates.builtinProfiles();
  @Param activeProfileId: string = KBM_DEFAULT_PROFILE_ID;
  @Param isPortrait: boolean = false;
  @Param deletedProfileName: string | null = null;
  @Param isDualColumn: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onSelectProfile: (id: string) => void = () => {};
  @Event onCreateProfile: (name: string) => void = () => {};
  @Event onDuplicateProfile: (id: string) => void = () => {};
  @Event onRenameProfile: (id: string, name: string) => void = () => {};
  @Event onDeleteProfile: (id: string) => boolean = () => false;
  @Event onUndoDelete: () => boolean = () => false;
  @Event onResetBuiltin: (id: string) => void = () => {};
  @Event onExportShareCode: (profile: KbmProfile) => void = () => {};
  @Event onImportShareCode: (code: string) => KbmImportResult = (): KbmImportResult => ({
    ok: false,
    code: KbmImportErrorCode.INVALID_JSON,
  });
  @Event onHaptic: () => void = () => {};

  @Local private renamingId: string | null = null;
  @Local private renameDraft: string = '';
  @Local private importDraft: string = '';
  @Local private importError: string = '';
  @Local private notice: string = '';
  @Local private undoVisible: boolean = false;
  @Local private localDeletedName: string | null = null;
  private undoTimerId: number | null = null;
  private noticeTimerId: number | null = null;
  private env: WindowEnvStore = windowEnv;
  private readonly renameModalRimModifier: GlassRimDrawModifier = new GlassRimDrawModifier(RcRadii.card, 0.9);

  @Computed
  get customProfiles(): KbmProfile[] {
    return this.profiles.filter((p: KbmProfile): boolean => !p.builtin);
  }

  @Computed
  get builtinProfiles(): KbmProfile[] {
    return this.profiles.filter((p: KbmProfile): boolean => p.builtin);
  }

  @Computed
  get activeProfile(): KbmProfile | null {
    const found = this.profiles.find((p: KbmProfile): boolean => p.id === this.activeProfileId);
    return found !== undefined ? found : null;
  }

  @Computed
  get activeUndoName(): string | null {
    if (!this.undoVisible) {
      return null;
    }
    return this.deletedProfileName !== null ? this.deletedProfileName : this.localDeletedName;
  }

  @Monitor('deletedProfileName')
  onDeletedProfileNameChanged(): void {
    if (this.deletedProfileName !== null) {
      this.localDeletedName = this.deletedProfileName;
      this.startUndoBannerTimer();
    } else {
      this.hideUndoBanner();
    }
  }

  aboutToAppear(): void {
    if (this.deletedProfileName !== null) {
      this.localDeletedName = this.deletedProfileName;
      this.startUndoBannerTimer();
    }
  }

  aboutToDisappear(): void {
    if (this.undoTimerId !== null) {
      clearTimeout(this.undoTimerId);
      this.undoTimerId = null;
    }
    if (this.noticeTimerId !== null) {
      clearTimeout(this.noticeTimerId);
      this.noticeTimerId = null;
    }
  }

  private startUndoBannerTimer(): void {
    if (this.undoTimerId !== null) {
      clearTimeout(this.undoTimerId);
    }
    this.undoVisible = true;
    this.undoTimerId = setTimeout((): void => {
      this.undoTimerId = null;
      this.undoVisible = false;
      this.localDeletedName = null;
    }, 3000);
  }

  private hideUndoBanner(): void {
    if (this.undoTimerId !== null) {
      clearTimeout(this.undoTimerId);
      this.undoTimerId = null;
    }
    this.undoVisible = false;
    this.localDeletedName = null;
  }

  private showNotice(msg: string): void {
    if (this.noticeTimerId !== null) {
      clearTimeout(this.noticeTimerId);
    }
    this.notice = msg;
    this.noticeTimerId = setTimeout((): void => {
      this.noticeTimerId = null;
      this.notice = '';
    }, 2200);
  }

  @Builder
  private renderCustomProfileRow(profile: KbmProfile) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text((profile.id === this.activeProfileId ? '✓ ' : '') + profile.name)
          .fontSize(12)
          .fontWeight(profile.id === this.activeProfileId ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(DarkRcPalette.label)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Stack({ alignContent: Alignment.Center }) {
          Text(`${profile.layouts.forOrientation(this.isPortrait).length}`)
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(profile.id === this.activeProfileId ? '#FF141519' : DarkRcPalette.label2)
        }
        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
        .borderRadius(RcRadii.pill)
        .backgroundColor(profile.id === this.activeProfileId ? '#FFFFFFFF' : '#1AFFFFFF')
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .onClick((): void => {
        this.onHaptic();
        this.onSelectProfile(profile.id);
      })

      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
        LiquidRowPillButton({
          text: Texts.devicesActionRename(this.env.isChinese),
          darkOverlay: true,
          onAction: (): void => {
            const latest = this.profiles.find((p: KbmProfile): boolean => p.id === profile.id) ?? profile;
            this.renamingId = latest.id;
            this.renameDraft = latest.name;
          },
          onHaptic: (): void => this.onHaptic(),
        })

        LiquidRowPillButton({
          text: Texts.kbmDuplicate(this.env.isChinese),
          darkOverlay: true,
          onAction: (): void => this.onDuplicateProfile(profile.id),
          onHaptic: (): void => this.onHaptic(),
        })

        LiquidRowPillButton({
          text: Texts.kbmDelete(this.env.isChinese),
          darkOverlay: true,
          onAction: (): void => {
            if (this.onDeleteProfile(profile.id)) {
              this.localDeletedName = profile.name;
              this.startUndoBannerTimer();
            }
          },
          onHaptic: (): void => this.onHaptic(),
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(RcRadii.tile)
    .backgroundColor(
      profile.id === this.activeProfileId ? '#1CFFFFFF' : '#11FFFFFF',
    )
    .border({
      width: 0.5,
      color: profile.id === this.activeProfileId ? '#38FFFFFF' : '#1AFFFFFF',
      radius: RcRadii.tile,
    })
  }

  @Builder
  private renderBuiltinProfileRow(profile: KbmProfile) {
    Row({ space: 8 }) {
      Text((profile.id === this.activeProfileId ? '✓ ' : '') + kbmProfileDisplayName(profile, this.env.isChinese))
        .fontSize(12)
        .fontWeight(profile.id === this.activeProfileId ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(DarkRcPalette.label)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      LiquidRowPillButton({
        text: Texts.kbmDuplicate(this.env.isChinese),
        darkOverlay: true,
        onAction: (): void => this.onDuplicateProfile(profile.id),
        onHaptic: (): void => this.onHaptic(),
      })

      LiquidRowPillButton({
        text: Texts.kbmEditorResetLabel(this.env.isChinese),
        darkOverlay: true,
        onAction: (): void => this.onResetBuiltin(profile.id),
        onHaptic: (): void => this.onHaptic(),
      })
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(RcRadii.tile)
    .backgroundColor(
      profile.id === this.activeProfileId ? '#1CFFFFFF' : '#11FFFFFF',
    )
    .border({
      width: 0.5,
      color: profile.id === this.activeProfileId ? '#38FFFFFF' : '#1AFFFFFF',
      radius: RcRadii.tile,
    })
    .alignItems(VerticalAlign.Center)
    .onClick((): void => {
      this.onHaptic();
      this.onSelectProfile(profile.id);
    })
  }

  @Builder
  private renderProfilesLeftCard() {
    Column({ space: 8 }) {
      // 3-second Undo Delete banner
      if (this.activeUndoName !== null) {
        Row({ space: 8 }) {
          Text(`${Texts.kbmDeletedToast(this.env.isChinese)} · ${this.activeUndoName}`)
            .fontSize(11)
            .fontColor(DarkRcPalette.label2)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          LiquidRowPillButton({
            text: Texts.kbmUndo(this.env.isChinese),
            primary: true,
            darkOverlay: true,
            onAction: (): void => {
              if (this.onUndoDelete()) {
                this.hideUndoBanner();
              }
            },
            onHaptic: (): void => this.onHaptic(),
          })
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(12)
        .backgroundColor('#1CFFFFFF')
        .alignItems(VerticalAlign.Center)
      }

      // Custom section
      Text(Texts.kbmCustomSection(this.env.isChinese))
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(DarkRcPalette.label2)
        .width('100%')

      if (this.customProfiles.length === 0) {
        Text(Texts.kbmEmptyCustomHint(this.env.isChinese))
          .fontSize(11)
          .lineHeight(14)
          .fontColor(DarkRcPalette.label2)
          .width('100%')
      } else {
        ForEach(
          this.customProfiles,
          (profile: KbmProfile): void => {
            this.renderCustomProfileRow(profile)
          },
          (profile: KbmProfile): string =>
            `c|${profile.id}|${profile.name}|${profile.id === this.activeProfileId ? '1' : '0'}|${profile.layouts.landscape.length}|${profile.layouts.portrait.length}`,
        )
      }

      HairlineDivider({ darkOverlay: true })

      // Templates section
      Text(Texts.kbmTemplatesSection(this.env.isChinese))
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(DarkRcPalette.label2)
        .width('100%')

      ForEach(
        this.builtinProfiles,
        (profile: KbmProfile): void => {
          this.renderBuiltinProfileRow(profile)
        },
        (profile: KbmProfile): string =>
          `b|${profile.id}|${profile.id === this.activeProfileId ? '1' : '0'}|${profile.layouts.landscape.length}|${profile.layouts.portrait.length}`,
      )
    }
    .width('100%')
    .padding(12)
    .borderRadius(RcRadii.tile)
    .backgroundColor(DarkRcPalette.bgGrouped)
    .border({ width: 0.5, color: '#1AFFFFFF', radius: RcRadii.tile })
  }

  @Builder
  private renderShareRightCard() {
    Column({ space: 9 }) {
      Text(!this.env.isChinese ? 'Share Code' : '方案分享码')
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor(DarkRcPalette.label)
        .width('100%')

      if (this.activeProfile !== null) {
        Row({ space: 8 }) {
          Text(Texts.kbmCopyShareCode(this.env.isChinese))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(DarkRcPalette.label)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          SymbolGlyph(RcSymbols.COPY)
            .fontSize(14)
            .fontColor([DarkRcPalette.label2])
            .accessibilityLevel('no')
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .borderRadius(RcRadii.chip)
        .backgroundColor('#16FFFFFF')
        .border({ width: 0.5, color: '#24FFFFFF', radius: RcRadii.chip })
        .alignItems(VerticalAlign.Center)
        .onClick((): void => {
          this.onHaptic();
          const current = this.activeProfile;
          if (current !== null) {
            this.onExportShareCode(current);
            this.showNotice(Texts.kbmShareCopied(this.env.isChinese));
          }
        })
      }

      HairlineDivider({ darkOverlay: true })

      Text(Texts.kbmImportShareCode(this.env.isChinese))
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(DarkRcPalette.label2)
        .width('100%')

      TextArea({ text: this.importDraft, placeholder: Texts.kbmImportDialogPlaceholder(this.env.isChinese) })
        .height(84)
        .fontSize(11.5)
        .fontColor(DarkRcPalette.label)
        .placeholderColor(DarkRcPalette.label3)
        .backgroundColor(DarkRcPalette.bgField)
        .borderRadius(RcRadii.chip)
        .border({
          width: 0.5,
          color: this.importError.length > 0 ? DarkRcPalette.redText : '#26FFFFFF',
          radius: RcRadii.chip,
        })
        .onChange((val: string): void => {
          this.importDraft = val;
          this.importError = '';
        })

      if (this.importError.length > 0) {
        Text(this.importError)
          .fontSize(10.5)
          .lineHeight(14)
          .fontColor(DarkRcPalette.redText)
          .width('100%')
      }

      Stack({ alignContent: Alignment.Center }) {
        Text(Texts.kbmImportShareCode(this.env.isChinese))
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FF141519')
          .maxLines(1)
      }
      .width('100%')
      .height(32)
      .borderRadius(RcRadii.pill)
      .backgroundColor('#FFFFFFFF')
      .opacity(this.importDraft.trim().length > 0 ? 1 : 0.42)
      .enabled(this.importDraft.trim().length > 0)
      .onClick((): void => {
        if (this.importDraft.trim().length === 0) {
          return;
        }
        this.onHaptic();
        const res = this.onImportShareCode(this.importDraft.trim());
        if (res.ok) {
          this.importDraft = '';
          this.importError = '';
          this.showNotice(Texts.kbmImportSuccess(this.env.isChinese));
        } else {
          const err = res as KbmImportError;
          this.importError = `${Texts.kbmImportFailed(this.env.isChinese)} · ${kbmShareError(this.env.isChinese, err.code)}`;
        }
      })

      if (this.notice.length > 0) {
        Text(this.notice)
          .fontSize(10.5)
          .lineHeight(14)
          .fontColor(DarkRcPalette.label2)
          .width('100%')
      }
    }
    .width('100%')
    .padding(12)
    .borderRadius(RcRadii.tile)
    .backgroundColor(DarkRcPalette.bgGrouped)
    .border({ width: 0.5, color: '#1AFFFFFF', radius: RcRadii.tile })
  }

  @Builder
  private renderRenameModal() {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 10 }) {
        Text(Texts.devicesActionRename(this.env.isChinese))
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(DarkRcPalette.label)
          .width('100%')

        TextInput({ text: this.renameDraft, placeholder: Texts.devicesActionRename(this.env.isChinese) })
          .maxLength(KBM_MAX_PROFILE_NAME_LEN)
          .fontColor(DarkRcPalette.label)
          .placeholderColor(DarkRcPalette.label3)
          .backgroundColor(DarkRcPalette.bgField)
          .borderRadius(RcRadii.chip)
          .onChange((val: string): void => {
            this.renameDraft = val;
          })

        Row({ space: 8 }) {
          Blank()
          LiquidRowPillButton({
            text: Texts.commonCancel(this.env.isChinese),
            darkOverlay: true,
            onAction: (): void => {
              this.renamingId = null;
            },
            onHaptic: (): void => this.onHaptic(),
          })
          LiquidRowPillButton({
            text: Texts.commonConfirm(this.env.isChinese),
            primary: true,
            darkOverlay: true,
            isEnabled: this.renameDraft.trim().length > 0,
            onAction: (): void => {
              const targetId = this.renamingId;
              const trimmed = this.renameDraft.trim();
              if (targetId !== null && trimmed.length > 0) {
                this.onRenameProfile(targetId, trimmed);
              }
              this.renamingId = null;
            },
            onHaptic: (): void => this.onHaptic(),
          })
            .opacity(this.renameDraft.trim().length > 0 ? 1 : 0.4)
        }
        .width('100%')
      }
      .width('92%')
      .padding(14)
      .borderRadius(RcRadii.card)
      .clip(true)
      .backgroundColor(ROOT_BACKDROP_SCRIM_COLOR)
      .drawModifier(this.renameModalRimModifier)
      .shadow({
        radius: 20,
        color: '#66000000',
        offsetX: 0,
        offsetY: 8,
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#9905060A')
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            BackArrowIcon({ tint: DarkRcPalette.label, iconSize: 18 })
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(DarkRcPalette.navBtnBg)
          .onClick((): void => {
            this.onHaptic();
            this.onBack();
          })

          Text(Texts.kbmProfilesTitle(this.env.isChinese))
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(DarkRcPalette.label)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          LiquidRowPillButton({
            text: `＋ ${Texts.kbmNewProfile(this.env.isChinese)}`,
            primary: true,
            darkOverlay: true,
            onAction: (): void => this.onCreateProfile(`${Texts.kbmNewProfile(this.env.isChinese)} ${this.customProfiles.length + 1}`),
            onHaptic: (): void => this.onHaptic(),
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        HairlineDivider({ darkOverlay: true })

        Scroll() {
          if (this.isDualColumn) {
            Row({ space: 10 }) {
              Column() {
                this.renderProfilesLeftCard()
              }
              .layoutWeight(56)

              Column() {
                this.renderShareRightCard()
              }
              .layoutWeight(44)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({ bottom: 8 })
          } else {
            Column({ space: 10 }) {
              this.renderProfilesLeftCard()
              this.renderShareRightCard()
            }
            .width('100%')
            .padding({ bottom: 8 })
          }
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .padding(4)

      if (this.renamingId !== null) {
        this.renderRenameModal()
      }
    }
    .width('100%')
    .height('100%')
  }
}
