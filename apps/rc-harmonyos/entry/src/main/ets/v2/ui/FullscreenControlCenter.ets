import { VirtualGamepadLayoutConfig } from '../input/VirtualGamepadLayout';
import {
  KBM_DEFAULT_PROFILE_ID,
  KbmBlankTapMode,
  KbmCameraMode,
  KbmGyroMode,
  KbmImportErrorCode,
  KbmProfile,
} from '../input/VirtualKbmModels';
import type { KbmImportResult } from '../input/VirtualKbmModels';
import { VirtualKbmTemplates } from '../input/VirtualKbmStore';
import {
  AudioState,
  FeedbackPrefs,
  GDRIVER_FAILED,
  GDRIVER_INSTALLED,
  GDRIVER_INSTALLING,
  GDRIVER_NOT_INSTALLED,
  HapticLevel,
  MAX_VIRTUAL_DISPLAYS,
  MonitorInfo,
  QualityPrefs,
  TouchMode,
  VDRIVER_FAILED,
  VDRIVER_INSTALLED,
  VDRIVER_INSTALLING,
  VdisplayPref,
} from '../model/Models';
import {
  isTransferActive,
  TransferJobSnapshot,
  transferProgressPercent,
} from '../state/FileTransfers';
import { liveStatsStore, LiveStatsStore } from '../state/LiveStatsStore';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { RcStrings, stringsFor, virtualMonitorOrdinal } from './AppStrings';
import {
  BackArrowIcon,
  FloatingGlass,
  HairlineDivider,
  LiquidRowPillButton,
  PillButtonStyle,
  RcMediaIcons,
  RcSwitch,
  RcSymbols,
  StatusBadge,
} from './DesignSystem';
import { FeedbackMatrix } from './FeedbackMatrix';
import { formatFileSize } from './FileActions';
import { GlassBackdrop } from './GlassBackdrop';
import { MorphShortcutCustomizerContent } from './MorphKeyBar';
import { ControlCenterGuidePage } from './OnboardingGuide';
import { DEFAULT_MORPH_WIDTH_PCT, MorphShortcutDef } from './RemoteKeyboardLogic';
import { DarkRcPalette, RcRadii } from './Theme';
import { MonitorDpiRow } from './VirtualDisplayUi';
import { ControlCenterKbmPage, ControlCenterKbmProfilesPage } from './VirtualKbmControlCenter';

export enum ControlCenterPage {
  Root = 'Root',
  Display = 'Display',
  Quality = 'Quality',
  Audio = 'Audio',
  FileTransfer = 'FileTransfer',
  Gamepad = 'Gamepad',
  KeyboardMouse = 'KeyboardMouse',
  KeyboardMouseProfiles = 'KeyboardMouseProfiles',
  Security = 'Security',
  KeyboardShortcuts = 'KeyboardShortcuts',
  TouchFeedback = 'TouchFeedback',
  Guide = 'Guide',
}

interface SegOption {
  readonly key: string;
  readonly label: string;
  readonly disabled?: boolean;
}

const CARD_BG: string = '#14FFFFFF';
const CARD_BORDER: string = '#26FFFFFF';
const PILL_ACTIVE_BG: string = '#F2FFFFFF';
const PILL_ACTIVE_INK: string = '#FF141519';
const PING_GREEN: string = '#FF6AF292';

function clampVal(v: number, min: number, max: number): number {
  if (v < min) {
    return min;
  }
  if (v > max) {
    return max;
  }
  return v;
}

@ComponentV2
struct CcCircleCloseButton {
  @Param btnSize: number = 28;
  @Param iconSize: number = 12;
  @Param accessibilityLabel: string = 'Close';
  @Event onTap: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(RcSymbols.CLOSE)
        .fontSize(this.iconSize)
        .fontColor(['#E6FFFFFF'])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width(this.btnSize)
    .height(this.btnSize)
    .borderRadius(RcRadii.pill)
    .backgroundColor('#1AFFFFFF')
    .border({ width: 0.75, color: '#29FFFFFF' })
    .accessibilityText(this.accessibilityLabel)
    .onClick(() => {
      this.onHaptic();
      this.onTap();
    })
  }
}

@ComponentV2
struct CcSubHeader {
  @Param title: string = '';
  @Param backLabel: string = '';
  @Param actionText: string = '';
  @Param actionEnabled: boolean = true;
  @Event onBack: () => void = () => {};
  @Event onClose: () => void = () => {};
  @Event onAction: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Column() {
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          BackArrowIcon({
            tint: DarkRcPalette.label,
            iconSize: 13,
            strokeWidth: 2,
          })
          if (this.backLabel.length > 0) {
            Text(this.backLabel)
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(DarkRcPalette.label)
              .maxLines(1)
          }
        }
        .height(28)
        .padding({ left: 8, right: this.backLabel.length > 0 ? 10 : 8 })
        .borderRadius(RcRadii.pill)
        .backgroundColor('#17FFFFFF')
        .border({ width: 0.75, color: '#29FFFFFF' })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onHaptic();
          this.onBack();
        })

        Column()
          .width(0.75)
          .height(14)
          .backgroundColor('#26FFFFFF')

        Text(this.title)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.actionText.length > 0) {
          Row() {
            Text(this.actionText)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(PILL_ACTIVE_INK)
              .maxLines(1)
          }
          .height(26)
          .padding({ left: 10, right: 10 })
          .borderRadius(RcRadii.pill)
          .backgroundColor(PILL_ACTIVE_BG)
          .opacity(this.actionEnabled ? 1 : 0.42)
          .enabled(this.actionEnabled)
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            if (this.actionEnabled) {
              this.onHaptic();
              this.onAction();
            }
          })
        }

        CcCircleCloseButton({
          btnSize: 28,
          iconSize: 12,
          onTap: () => this.onClose(),
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
      .padding({ left: 2, right: 2, top: 2, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      HairlineDivider({ darkOverlay: true })
    }
    .width('100%')
  }
}

@ComponentV2
struct CcSectionLabel {
  @Param text: string = '';

  build() {
    Text(this.text)
      .fontSize(11.5)
      .fontWeight(FontWeight.Medium)
      .fontColor(DarkRcPalette.label2)
      .width('100%')
      .padding({ left: 4, right: 4, top: 6, bottom: 2 })
      .maxLines(1)
  }
}

@ComponentV2
struct CcSubHeaderLinkRow {
  @Param leftText: string = '';
  @Param rightText: string = '';
  @Event onRightClick: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Row({ space: 6 }) {
      Text(this.leftText)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor('#CCFFFFFF')
        .maxLines(1)

      Blank()

      Row({ space: 2 }) {
        Text(this.rightText)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 180 })

        SymbolGlyph(RcSymbols.CHEVRON_RIGHT)
          .fontSize(11)
          .fontColor([DarkRcPalette.label3])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .alignItems(VerticalAlign.Center)
      .padding({ left: 6, right: 2, top: 2, bottom: 2 })
      .borderRadius(RcRadii.pill)
      .onClick(() => {
        this.onHaptic();
        this.onRightClick();
      })
    }
    .width('100%')
    .padding({ left: 2, right: 2, top: 0, bottom: 2 })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
struct CcOrbButton {
  @Param symbol: Resource = RcSymbols.EYE_SLASH;
  @Param mediaIcon: Resource | undefined = undefined;
  @Param label: string = '';
  @Param sublabel: string = '';
  @Param active: boolean = false;
  @Param isEnabled: boolean = true;
  @Param compact: boolean = false;
  @Event onTap: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Column({ space: 4 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.mediaIcon !== undefined) {
          Image(this.mediaIcon)
            .width(this.compact ? 17 : 18)
            .height(this.compact ? 17 : 18)
            .objectFit(ImageFit.Contain)
            .fillColor(this.active ? PILL_ACTIVE_INK : '#E6FFFFFF')
            .draggable(false)
        } else {
          SymbolGlyph(this.symbol)
            .fontSize(this.compact ? 17 : 18)
            .fontColor([this.active ? PILL_ACTIVE_INK : '#E6FFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
      }
      .width(this.compact ? 40 : 44)
      .height(this.compact ? 40 : 44)
      .borderRadius(RcRadii.pill)
      .backgroundColor(this.active ? PILL_ACTIVE_BG : '#17FFFFFF')
      .border({
        width: 0.75,
        color: this.active ? '#FFFFFFFF' : '#2EFFFFFF',
      })

      Column({ space: 1 }) {
        Text(this.label)
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#F2FFFFFF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.sublabel.length > 0) {
          Text(this.sublabel)
            .fontSize(9.5)
            .fontColor(this.active ? '#D9FFFFFF' : '#78FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Center)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .opacity(this.isEnabled ? 1 : 0.42)
    .enabled(this.isEnabled)
    .onClick(() => {
      if (this.isEnabled) {
        this.onHaptic();
        this.onTap();
      }
    })
  }
}

@ComponentV2
struct CcSplitPill {
  @Param icon: Resource = RcSymbols.GAMEPAD;
  @Param title: string = '';
  @Param statusText: string = '';
  @Param active: boolean = false;
  @Event onToggle: () => void = () => {};
  @Event onOpenSubpage: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Row() {
      Row({ space: 8 }) {
        SymbolGlyph(this.icon)
          .fontSize(16)
          .fontColor([this.active ? PILL_ACTIVE_INK : '#E6FFFFFF'])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)

        Column({ space: 1 }) {
          Text(this.title)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.active ? PILL_ACTIVE_INK : '#F2FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Text(this.statusText)
            .fontSize(10)
            .fontColor(this.active ? '#B3141519' : '#8CFFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .height('100%')
      .padding({ left: 13, right: 6 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.onHaptic();
        this.onToggle();
      })

      Column()
        .width(0.75)
        .height(22)
        .backgroundColor(this.active ? '#26000000' : '#26FFFFFF')

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(RcSymbols.CHEVRON_RIGHT)
          .fontSize(12)
          .fontColor([this.active ? '#B3141519' : '#99FFFFFF'])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width(32)
      .height('100%')
      .onClick(() => {
        this.onHaptic();
        this.onOpenSubpage();
      })
    }
    .layoutWeight(1)
    .height(50)
    .borderRadius(RcRadii.pill)
    .clip(true)
    .backgroundColor(this.active ? PILL_ACTIVE_BG : '#17FFFFFF')
    .border({
      width: 0.75,
      color: this.active ? '#FFFFFFFF' : '#2EFFFFFF',
    })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * Apple iOS 26 in-bar full-capsule volume slider:
 * - Zero circular thumb; full pill-rounded white fill on translucent dark track.
 * - Dual-layer inverted contrast (white text on dark track, dark ink #141519 on white fill).
 * - Tap left icon zone (<= 38vp) to toggle mute; drag anywhere to adjust 0..100%.
 */
@ComponentV2
struct CcCapsuleVolumeSlider {
  @Param label: string = '';
  @Param volume: number = 0;
  @Param active: boolean = true;
  @Param barHeight: number = 34;
  @Param mutedText: string = '静音';
  @Event onToggleMute: () => void = () => {};
  @Event onSetVolume: (vol: number) => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private trackWidth: number = 280;
  private downX: number = 0;
  private moved: boolean = false;
  private startedInMuteZone: boolean = false;
  private lastEmittedVol: number = -1;

  @Computed
  get effectivePct(): number {
    if (!this.active || this.volume <= 0) {
      return 0;
    }
    return clampVal(Math.round(this.volume), 0, 100);
  }

  @Computed
  get valueDisplay(): string {
    if (!this.active || this.volume <= 0) {
      return this.mutedText;
    }
    return `${Math.round(this.volume)}%`;
  }

  private emitFromX(localX: number): void {
    const w: number = this.trackWidth > 0 ? this.trackWidth : 280;
    const pct: number = Math.round(clampVal((localX / w) * 100, 0, 100));
    if (pct !== this.lastEmittedVol) {
      this.lastEmittedVol = pct;
      this.onSetVolume(pct);
    }
  }

  @Builder
  private buildLabelLayer(inkColor: string, valueColor: string): void {
    Row({ space: 8 }) {
      SymbolGlyph(this.effectivePct > 0 ? RcSymbols.SPEAKER : RcSymbols.SPEAKER_MUTE)
        .fontSize(14)
        .fontColor([inkColor])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)

      Text(this.label)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(inkColor)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Text(this.valueDisplay)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(valueColor)
        .fontFamily('monospace')
        .maxLines(1)
    }
    .width(this.trackWidth > 0 ? this.trackWidth : '100%')
    .height(this.barHeight)
    .padding({ left: 12, right: 12 })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      // Base layer: light text on dark glass track
      this.buildLabelLayer('#E6FFFFFF', '#B3FFFFFF')

      // Fill layer: pure white pill clipped to effectivePct% with inverted dark ink
      if (this.effectivePct > 0) {
        Row() {
          this.buildLabelLayer(PILL_ACTIVE_INK, '#B3141519')
        }
        .width(`${this.effectivePct}%`)
        .height(this.barHeight)
        .backgroundColor('#FFFFFFFF')
        .borderRadius(RcRadii.pill)
        .clip(true)
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height(this.barHeight)
    .borderRadius(RcRadii.pill)
    .clip(true)
    .backgroundColor('#5C000000')
    .border({ width: 0.75, color: '#21FFFFFF' })
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
      if (w > 10 && Math.abs(w - this.trackWidth) > 0.5) {
        this.trackWidth = w;
      }
    })
    .onTouch((event: TouchEvent) => {
      event.stopPropagation();
      const pt: TouchObject | null =
        event.changedTouches.length > 0
          ? event.changedTouches[0]
          : (event.touches.length > 0 ? event.touches[0] : null);
      if (pt === null) {
        return;
      }
      if (event.type === TouchType.Down) {
        this.downX = pt.x;
        this.moved = false;
        this.startedInMuteZone = pt.x <= 38;
        this.lastEmittedVol = this.effectivePct;
      } else if (event.type === TouchType.Move) {
        if (!this.moved && Math.abs(pt.x - this.downX) > 4) {
          this.moved = true;
        }
        if (this.moved) {
          this.emitFromX(pt.x);
        }
      } else if (event.type === TouchType.Up) {
        if (!this.moved && this.startedInMuteZone) {
          this.onHaptic();
          this.onToggleMute();
        } else if (!this.moved) {
          this.onHaptic();
          this.emitFromX(pt.x);
        }
        this.moved = false;
        this.lastEmittedVol = -1;
      } else if (event.type === TouchType.Cancel) {
        this.moved = false;
        this.lastEmittedVol = -1;
      }
    })
  }
}

@ComponentV2
struct CcNavRow {
  @Param icon: Resource | undefined = undefined;
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param valueText: string = '';
  @Param valueAccent: boolean = false;
  @Event onTap: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Row({ space: 10 }) {
      if (this.icon !== undefined) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.icon)
            .fontSize(14)
            .fontColor(['#E6FFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(26)
        .height(26)
        .borderRadius(RcRadii.pill)
        .backgroundColor('#17FFFFFF')
      }

      Column({ space: 1 }) {
        Text(this.title)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(10.5)
            .fontColor(DarkRcPalette.label2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.valueText.length > 0) {
        Text(this.valueText)
          .fontSize(11.5)
          .fontWeight(this.valueAccent ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.valueAccent ? '#FFFFFFFF' : DarkRcPalette.label2)
          .maxLines(1)
      }

      SymbolGlyph(RcSymbols.CHEVRON_RIGHT)
        .fontSize(12)
        .fontColor([DarkRcPalette.label3])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(12)
    .onClick(() => {
      this.onHaptic();
      this.onTap();
    })
  }
}

@ComponentV2
struct CcToggleRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param checked: boolean = false;
  @Param isEnabled: boolean = true;
  @Event onCheckedChange: (next: boolean) => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isEnabled ? DarkRcPalette.label : DarkRcPalette.label3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(11)
            .fontColor(DarkRcPalette.label2)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      RcSwitch({
        checked: this.checked,
        darkOverlay: true,
        onCheckedChange: (next: boolean) => {
          if (this.isEnabled) {
            this.onCheckedChange(next);
          }
        },
        onHaptic: () => this.onHaptic(),
      })
        .opacity(this.isEnabled ? 1 : 0.45)
        .enabled(this.isEnabled)
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 7, bottom: 7 })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
struct CcSegmentedBar {
  @Param options: SegOption[] = [];
  @Param selectedKey: string = '';
  @Event onSelect: (key: string) => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Row({ space: 3 }) {
      ForEach(this.options, (opt: SegOption) => {
        Stack({ alignContent: Alignment.Center }) {
          Text(opt.label)
            .fontSize(11.5)
            .fontWeight(this.selectedKey === opt.key ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selectedKey === opt.key ? PILL_ACTIVE_INK : DarkRcPalette.label)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .height(30)
        .borderRadius(RcRadii.pill)
        .backgroundColor(this.selectedKey === opt.key ? PILL_ACTIVE_BG : Color.Transparent)
        .opacity(opt.disabled === true ? 0.38 : 1)
        .enabled(opt.disabled !== true)
        .onClick(() => {
          if (opt.disabled === true) {
            return;
          }
          if (this.selectedKey !== opt.key) {
            this.onHaptic();
            this.onSelect(opt.key);
          }
        })
      }, (opt: SegOption) => opt.key)
    }
    .width('100%')
    .padding(3)
    .borderRadius(RcRadii.pill)
    .backgroundColor(DarkRcPalette.segTrack)
  }
}

@ComponentV2
struct CcSliderRow {
  @Param label: string = '';
  @Param valueText: string = '';
  @Param value: number = 0;
  @Param minVal: number = 0;
  @Param maxVal: number = 100;
  @Param stepVal: number = 1;
  @Param isEnabled: boolean = true;
  @Event onValueChange: (next: number) => void = () => {};

  build() {
    Column({ space: 4 }) {
      Row() {
        Text(this.label)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isEnabled ? DarkRcPalette.label : DarkRcPalette.label3)
        Blank()
        Text(this.valueText)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label2)
          .fontFamily('monospace')
      }
      .width('100%')

      Slider({
        value: this.value,
        min: this.minVal,
        max: this.maxVal,
        step: this.stepVal,
        style: SliderStyle.OutSet,
      })
        .width('100%')
        .trackColor('#33FFFFFF')
        .selectedColor('#FFFFFFFF')
        .enabled(this.isEnabled)
        .opacity(this.isEnabled ? 1 : 0.45)
        .onChange((v: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.Begin && Math.round(v) === Math.round(this.value)) {
            return;
          }
          this.onValueChange(v);
        })
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
  }
}

/**
 * Fullscreen Control Center — SLIM-G6-A Apple iOS 26 Dark Liquid Glass design.
 *
 * - Universal clamped layout driven purely from available window dimensions (availW, availH)
 *   to support phones, wide phones, Pura X, Mate XT tri-fold, MatePad, and split-screen.
 * - Zero blue accents; pure-white active pills/orbs with dark ink #141519.
 * - Covers all 12 pages: Root, Display, Quality, Audio, FileTransfer, Gamepad,
 *   KeyboardMouse, KeyboardMouseProfiles, Security, KeyboardShortcuts, TouchFeedback, Guide.
 */
@ComponentV2
export struct FullscreenControlCenter {
  @Param visible: boolean = false;
  @Param initialPage: ControlCenterPage = ControlCenterPage.Root;
  @Param backdrop: GlassBackdrop | undefined = undefined;

  // Session & host metadata
  @Param deviceName: string = '';
  @Param vpnDegraded: boolean = false;
  @Param hostMac: boolean = false;
  @Param hostLinux: boolean = false;
  @Param touchMode: TouchMode = TouchMode.Trackpad;
  @Param nativeMultiTouch: boolean = false;
  @Param hostSupportsMultiTouch: boolean = false;
  @Param hasOwnRelay: boolean = false;
  @Param edgeAutoHide: boolean = true;
  @Param canCaptureMouse: boolean = false;
  @Param clipboardSyncEnabled: boolean = true;
  @Param fileTransfers: ReadonlyArray<TransferJobSnapshot> = [];

  // Displays
  @Param monitors: ReadonlyArray<MonitorInfo> = [];
  @Param currentMonitorIndex: number = 0;
  @Param vdriverStatus: number = 0;
  @Param vdisplayPref: VdisplayPref = new VdisplayPref();
  @Param sessionMonitorDpi: Map<string, number> = new Map<string, number>();

  // Quality & Audio
  @Param quality: QualityPrefs = new QualityPrefs();
  @Param audio: AudioState = new AudioState();

  // Security & Privacy
  @Param privacyScreen: boolean = false;
  @Param privacyAllowed: boolean = false;
  @Param pendingPrivacy: boolean | null = null;
  @Param privacyNotice: string = '';
  @Param remoteLocked: boolean = false;
  @Param remoteCanUnlock: boolean = false;
  @Param canVaultUnlock: boolean = false;

  // Feedback
  @Param feedbackPrefs: FeedbackPrefs = new FeedbackPrefs();

  // Virtual Gamepad
  @Param virtualGamepadOpen: boolean = false;
  @Param gamepadDriverStatus: number = -1;
  @Param gamepadLayout: VirtualGamepadLayoutConfig = VirtualGamepadLayoutConfig.defaultLandscape();

  // Virtual KBM
  @Param virtualKbmOpen: boolean = false;
  @Param kbmProfiles: KbmProfile[] = VirtualKbmTemplates.builtinProfiles();
  @Param kbmActiveProfile: KbmProfile = VirtualKbmTemplates.defaultProfile();
  @Param kbmActiveProfileId: string = KBM_DEFAULT_PROFILE_ID;
  @Param gyroSupported: boolean = false;

  // Morph Keyboard Shortcuts
  @Param morphOrder: ReadonlyArray<string> = [];
  @Param morphCustomKeys: ReadonlyArray<MorphShortcutDef> = [];
  @Param morphWidthPct: number = DEFAULT_MORPH_WIDTH_PCT;

  // Callbacks
  @Event onDismiss: () => void = () => {};
  @Event onDisconnect: () => void = () => {};
  @Event onSelectMonitor: (index: number) => void = () => {};
  @Event onSetMonitorDpi: (monitorId: string, dpiPercent: number) => void = () => {};
  @Event onSetRememberMonitorDpi: (remember: boolean) => void = () => {};
  @Event onOpenCreateDisplay: () => void = () => {};
  @Event onCloseVirtualDisplay: (slot: number) => void = () => {};
  @Event onInstallVirtualDriver: () => void = () => {};
  @Event onUpdateQuality: (next: QualityPrefs) => void = () => {};
  @Event onSetRelayOnly: (relayOnly: boolean) => void = () => {};
  @Event onSetShowStatsHud: (show: boolean) => void = () => {};
  @Event onToggleAudioEnabled: () => void = () => {};
  @Event onSetAudioVolume: (vol: number) => void = () => {};
  @Event onToggleHostAudioMute: () => void = () => {};
  @Event onSetHostAudioVolume: (vol: number) => void = () => {};
  @Event onSetAudioOptions: (channels: number, lossless: boolean) => void = () => {};
  @Event onSetPrivacyScreen: (enabled: boolean) => void = () => {};
  @Event onSetAutoPrivacy: (enabled: boolean) => void = () => {};
  @Event onSetPrivacyOverlay: (overlay: boolean) => void = () => {};
  @Event onSetLockOnDisconnect: (enabled: boolean) => void = () => {};
  @Event onUnlockWithVault: () => void = () => {};
  @Event onOpenUnlockDialog: () => void = () => {};
  @Event onSendCtrlAltDel: () => void = () => {};
  @Event onSendForceQuitMac: () => void = () => {};
  @Event onSetNativeMultiTouch: (enabled: boolean) => void = () => {};
  @Event onSetEdgeAutoHide: (enabled: boolean) => void = () => {};
  @Event onSetClipboardSyncEnabled: (enabled: boolean) => void = () => {};
  @Event onSendFile: () => void = () => {};
  @Event onCancelFileTransfer: (jobId: string) => void = () => {};
  @Event onRetryFileTransfer: (jobId: string) => void = () => {};
  @Event onDismissFileTransfer: (jobId: string) => void = () => {};
  @Event onCaptureMouse: () => void = () => {};
  @Event onUpdateFeedbackPrefs: (next: FeedbackPrefs) => void = () => {};
  @Event onPreviewHaptic: (level: HapticLevel) => void = () => {};
  @Event onSetVirtualGamepadOpen: (open: boolean) => void = () => {};
  @Event onOpenGamepadEditor: () => void = () => {};
  @Event onUpdateGamepadLayout: (next: VirtualGamepadLayoutConfig) => void = () => {};
  @Event onInstallGamepadDriver: () => void = () => {};
  @Event onSetVirtualKbmOpen: (open: boolean) => void = () => {};
  @Event onOpenKbmEditor: () => void = () => {};
  @Event onKbmCameraModeChange: (mode: KbmCameraMode) => void = () => {};
  @Event onKbmBlankTapModeChange: (mode: KbmBlankTapMode) => void = () => {};
  @Event onKbmSensitivityChange: (value: number) => void = () => {};
  @Event onKbmOpacityChange: (value: number) => void = () => {};
  @Event onKbmGyroModeChange: (mode: KbmGyroMode) => void = () => {};
  @Event onKbmGyroSensitivityChange: (value: number) => void = () => {};
  @Event onSelectKbmProfile: (id: string) => void = () => {};
  @Event onDuplicateKbmProfile: (id: string) => void = () => {};
  @Event onRenameKbmProfile: (id: string, name: string) => void = () => {};
  @Event onDeleteKbmProfile: (id: string) => void = () => {};
  @Event onResetKbmBuiltin: (id: string) => void = () => {};
  @Event onExportKbmShareCode: (profile: KbmProfile) => void = () => {};
  @Event onImportKbmShareCode: (code: string) => KbmImportResult = (): KbmImportResult => ({
    ok: false,
    code: KbmImportErrorCode.INVALID_JSON,
  });
  @Event onMorphAddCustomKey: (def: MorphShortcutDef) => void = () => {};
  @Event onMorphDeleteCustomKey: (id: string) => void = () => {};
  @Event onMorphWidthPctChange: (pct: number) => void = () => {};
  @Event onMorphOrderChange: (nextOrder: string[]) => void = () => {};
  @Event onMorphResetDefault: () => void = () => {};
  @Event onReplayTutorials: () => void = () => {};
  @Event onShowToast: (message: string) => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private page: ControlCenterPage = ControlCenterPage.Root;
  private readonly env: WindowEnvStore = windowEnv;
  private readonly stats: LiveStatsStore = liveStatsStore;

  @Monitor('visible', 'initialPage')
  onVisibilityChanged(): void {
    if (this.visible) {
      this.page = this.initialPage;
    }
  }

  @Computed
  get strings(): RcStrings {
    return stringsFor(this.env.effectiveLang);
  }

  @Computed
  get availW(): number {
    return Math.max(280, this.env.windowWidthVp - this.env.safeLeft - this.env.safeRight);
  }

  @Computed
  get availH(): number {
    return Math.max(220, this.env.windowHeightVp - this.env.safeTop - this.env.safeBottom);
  }

  @Computed
  get isDualColumn(): boolean {
    return this.availW >= 580;
  }

  @Computed
  get isTabletTier(): boolean {
    return this.availW >= 960 && this.availH >= 560;
  }

  @Computed
  get sheetWidth(): number {
    if (this.isDualColumn) {
      const cap: number = this.isTabletTier ? 820 : 760;
      return Math.min(this.availW - 32, cap);
    }
    return Math.min(this.availW - 24, 420);
  }

  @Computed
  get sheetMaxHeight(): number {
    if (this.isDualColumn) {
      return Math.min(this.availH - 24, this.availH >= 560 ? 440 : this.availH - 24);
    }
    return Math.min(this.availH - 36, 680);
  }

  @Computed
  get resolvedDeviceTitle(): string {
    const trimmed: string = this.deviceName.trim();
    if (trimmed.length > 0) {
      return trimmed;
    }
    return this.strings.isEn ? 'Computer' : '电脑';
  }

  @Computed
  get activeMonitor(): MonitorInfo | null {
    for (let i = 0; i < this.monitors.length; i++) {
      if (this.monitors[i].index === this.currentMonitorIndex) {
        return this.monitors[i];
      }
    }
    return this.monitors.length > 0 ? this.monitors[0] : null;
  }

  @Computed
  get virtualDisplayCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.monitors.length; i++) {
      if (this.monitors[i].isVirtual) {
        count++;
      }
    }
    return count;
  }

  @Computed
  get canCreateVirtualDisplay(): boolean {
    return !this.hostMac &&
      this.vdriverStatus === VDRIVER_INSTALLED &&
      this.virtualDisplayCount < MAX_VIRTUAL_DISPLAYS;
  }

  @Computed
  get canUseNativeMultiTouch(): boolean {
    return this.touchMode === TouchMode.Direct && this.hostSupportsMultiTouch;
  }

  @Computed
  get activeMonitorDpi(): number {
    const mon: MonitorInfo | null = this.activeMonitor;
    if (mon === null) {
      return 0;
    }
    const sessionVal: number | undefined = this.sessionMonitorDpi.get(mon.id);
    if (sessionVal !== undefined && sessionVal > 0) {
      return sessionVal;
    }
    return mon.dpiPercent;
  }

  private qualitySummary(): string {
    const s: RcStrings = this.strings;
    const resText: string =
      this.quality.resPreset === 0
        ? s.fsAuto
        : (this.quality.resPreset === 1 ? s.fsNative : `${this.quality.resPreset}p`);
    const fpsText: string = this.quality.fpsPreset === 0 ? s.fsAuto : `${this.quality.fpsPreset}fps`;
    const routeText: string = this.quality.relayOnly
      ? (s.isEn ? 'Relay' : '中转')
      : (s.isEn ? 'Direct' : '直连');
    return `${routeText} · ${resText} · ${fpsText}`;
  }

  private fileTransferSummary(): string {
    let activeCount: number = 0;
    let firstActivePct: number = 0;
    for (let i = 0; i < this.fileTransfers.length; i++) {
      const job: TransferJobSnapshot = this.fileTransfers[i];
      if (isTransferActive(job.phase)) {
        if (activeCount === 0) {
          firstActivePct = transferProgressPercent(job);
        }
        activeCount++;
      }
    }
    if (activeCount > 0) {
      return this.strings.isEn
        ? `${activeCount} transferring · ${firstActivePct}%`
        : `${activeCount} 项传输中 · ${firstActivePct}%`;
    }
    if (this.fileTransfers.length > 0) {
      return this.strings.isEn
        ? `${this.fileTransfers.length} transfer records`
        : `共 ${this.fileTransfers.length} 条传输记录`;
    }
    return this.strings.isEn ? 'Send files & view progress' : '传输文件与查看进度';
  }

  private updateQualityPatch(
    resPreset?: number,
    fpsPreset?: number,
    mbpsPreset?: number,
  ): void {
    this.onUpdateQuality(
      new QualityPrefs({
        resPreset: resPreset !== undefined ? resPreset : this.quality.resPreset,
        fpsPreset: fpsPreset !== undefined ? fpsPreset : this.quality.fpsPreset,
        mbpsPreset: mbpsPreset !== undefined ? mbpsPreset : this.quality.mbpsPreset,
        relayOnly: this.quality.relayOnly,
        showStatsHud: this.quality.showStatsHud,
      }),
    );
  }

  private isFeedbackPrefsDefault(): boolean {
    const p: FeedbackPrefs = this.feedbackPrefs;
    const d: FeedbackPrefs = new FeedbackPrefs();
    return p.trackpadRipple === d.trackpadRipple &&
      p.trackpadHoldRing === d.trackpadHoldRing &&
      p.trackpadHaptic === d.trackpadHaptic &&
      p.directRipple === d.directRipple &&
      p.directHoldRing === d.directHoldRing &&
      p.directHaptic === d.directHaptic &&
      p.nativeTouchHaptic === d.nativeTouchHaptic &&
      p.keyboardWheelHaptic === d.keyboardWheelHaptic &&
      p.uiHaptic === d.uiHaptic &&
      p.showScrollWheel === d.showScrollWheel &&
      p.showPanWheel === d.showPanWheel &&
      p.threeFingerAutoIme === d.threeFingerAutoIme &&
      p.tapTextAutoIme === d.tapTextAutoIme;
  }

  private transferMetaText(job: TransferJobSnapshot): string {
    if (job.progressLine.length > 0) {
      return job.progressLine;
    }
    if (job.phase === 'Failed') {
      return job.errorMessage !== null && job.errorMessage.length > 0
        ? job.errorMessage
        : (this.strings.isEn ? 'Transfer failed' : '传输失败');
    }
    if (job.phase === 'Cancelled') {
      return this.strings.isEn ? 'Transfer canceled' : '传输已取消';
    }
    if (job.phase === 'Completed') {
      const sizeStr: string = job.bytesTotal > 0 ? formatFileSize(job.bytesTotal) : '';
      const dirInfo: string = job.direction === 'Receive' && job.savedDir !== null && job.savedDir.length > 0
        ? job.savedDir
        : (this.strings.isEn ? `Sent to ${this.resolvedDeviceTitle}` : `已送达 ${this.resolvedDeviceTitle}`);
      return sizeStr.length > 0
        ? `${job.filesDone}/${job.filesTotal} · ${sizeStr} · ${dirInfo}`
        : `${job.filesDone}/${job.filesTotal} · ${dirInfo}`;
    }
    const doneStr: string = formatFileSize(job.bytesDone);
    const totalStr: string = formatFileSize(job.bytesTotal);
    return `${doneStr} / ${totalStr}`;
  }

  @Builder
  private buildMonitorPillStrip(): void {
    Scroll() {
      Row({ space: 4 }) {
        ForEach(this.monitors.slice(), (mon: MonitorInfo, idx: number) => {
          Row() {
            Text(this.strings.monitorTitle(mon.index, mon.primary, mon.isVirtual, virtualMonitorOrdinal(this.monitors, idx)))
              .fontSize(11)
              .fontWeight(mon.index === this.currentMonitorIndex ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(mon.index === this.currentMonitorIndex ? PILL_ACTIVE_INK : '#E6FFFFFF')
              .maxLines(1)
          }
          .height(24)
          .padding({ left: 9, right: 9 })
          .borderRadius(RcRadii.pill)
          .backgroundColor(mon.index === this.currentMonitorIndex ? PILL_ACTIVE_BG : '#14FFFFFF')
          .border({
            width: 0.75,
            color: mon.index === this.currentMonitorIndex ? '#FFFFFFFF' : '#24FFFFFF',
          })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            if (mon.index !== this.currentMonitorIndex) {
              this.onHaptic();
              this.onSelectMonitor(mon.index);
            }
          })
        }, (mon: MonitorInfo, idx: number) => `top_mon_${mon.index}_${mon.id}_v${virtualMonitorOrdinal(this.monitors, idx)}`)

        if (!this.hostMac) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(RcSymbols.PLUS)
              .fontSize(12)
              .fontColor(['#E6FFFFFF'])
              .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          }
          .width(24)
          .height(24)
          .borderRadius(RcRadii.pill)
          .backgroundColor(this.canCreateVirtualDisplay ? '#17FFFFFF' : '#0DFFFFFF')
          .border({ width: 0.75, color: '#24FFFFFF' })
          .opacity(this.canCreateVirtualDisplay ? 1 : 0.42)
          .enabled(this.canCreateVirtualDisplay)
          .onClick(() => {
            if (this.canCreateVirtualDisplay) {
              this.onHaptic();
              this.onDismiss();
              this.onOpenCreateDisplay();
            }
          })
        }

        Row({ space: 2 }) {
          Text(this.strings.fsManage)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#CCFFFFFF')
            .maxLines(1)
          SymbolGlyph(RcSymbols.CHEVRON_RIGHT)
            .fontSize(10)
            .fontColor(['#99FFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .height(24)
        .padding({ left: 8, right: 7 })
        .borderRadius(RcRadii.pill)
        .backgroundColor('#12FFFFFF')
        .border({ width: 0.75, color: '#1FFFFFFF' })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onHaptic();
          this.page = ControlCenterPage.Display;
        })
      }
      .alignItems(VerticalAlign.Center)
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
  }

  @Builder
  private buildRootHeader(): void {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        // Left: status dot + device name + telemetry
        Row({ space: 6 }) {
          Column()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor(DarkRcPalette.green)

          Text(this.resolvedDeviceTitle)
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(DarkRcPalette.label)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: this.isDualColumn ? 130 : 140 })

          Column()
            .width(0.75)
            .height(12)
            .backgroundColor('#2EFFFFFF')

          Text(`${this.stats.fps} fps`)
            .fontSize(11)
            .fontColor(DarkRcPalette.label2)
            .fontFamily('monospace')
            .maxLines(1)

          Text('·')
            .fontSize(11)
            .fontColor(DarkRcPalette.label3)

          Text(`${this.stats.rttMs} ms`)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(PING_GREEN)
            .fontFamily('monospace')
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)

        if (this.isDualColumn) {
          Column()
            .width(0.75)
            .height(14)
            .backgroundColor('#26FFFFFF')

          Column() {
            this.buildMonitorPillStrip()
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        } else {
          Blank()
        }

        // Right: ONLY circular × close button
        CcCircleCloseButton({
          btnSize: 28,
          iconSize: 12,
          accessibilityLabel: this.strings.close,
          onTap: () => this.onDismiss(),
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (!this.isDualColumn) {
        Row() {
          this.buildMonitorPillStrip()
        }
        .width('100%')
      }

      if (this.vpnDegraded) {
        Text(this.strings.fsVpnDegradeHint)
          .fontSize(10.5)
          .lineHeight(14)
          .fontColor(DarkRcPalette.warnText)
          .width('100%')
          .padding({ left: 2, right: 2 })
      }
    }
    .width('100%')
  }

  @Builder
  private buildLeftColumnContent(): void {
    Column({ space: 10 }) {
      // 1. 5-Orb Quick Toggles
      Row({ space: 4 }) {
        CcOrbButton({
          symbol: RcSymbols.EYE_SLASH,
          label: this.strings.isEn ? 'Privacy' : '隐私屏',
          sublabel: (this.pendingPrivacy !== null ? this.pendingPrivacy : this.privacyScreen)
            ? this.strings.fsStateOn
            : this.strings.fsStateOff,
          active: this.pendingPrivacy !== null ? this.pendingPrivacy : this.privacyScreen,
          isEnabled: this.privacyAllowed && this.pendingPrivacy === null,
          compact: this.availW < 380,
          onTap: () => this.onSetPrivacyScreen(!this.privacyScreen),
          onHaptic: () => this.onHaptic(),
        })

        CcOrbButton({
          mediaIcon: RcMediaIcons.MOUSE,
          label: this.strings.isEn ? 'Game Mouse' : '游戏鼠标',
          sublabel: this.canCaptureMouse
            ? (this.strings.isEn ? 'Capture' : '点击启用')
            : (this.strings.isEn ? 'Unavailable' : '不可用'),
          active: false,
          isEnabled: this.canCaptureMouse,
          compact: this.availW < 380,
          onTap: () => {
            this.onDismiss();
            this.onCaptureMouse();
          },
          onHaptic: () => this.onHaptic(),
        })

        CcOrbButton({
          symbol: RcSymbols.CLIPBOARD,
          label: this.strings.isEn ? 'Clipboard' : '剪贴板同步',
          sublabel: this.clipboardSyncEnabled ? this.strings.fsStateOn : this.strings.fsStateOff,
          active: this.clipboardSyncEnabled,
          isEnabled: true,
          compact: this.availW < 380,
          onTap: () => this.onSetClipboardSyncEnabled(!this.clipboardSyncEnabled),
          onHaptic: () => this.onHaptic(),
        })

        if (!this.hostMac) {
          CcOrbButton({
            symbol: RcSymbols.TOUCHPAD,
            label: this.strings.isEn ? 'Multi-Touch' : '原生多点',
            sublabel: (this.canUseNativeMultiTouch && this.nativeMultiTouch)
              ? this.strings.fsStateOn
              : this.strings.fsStateOff,
            active: this.canUseNativeMultiTouch && this.nativeMultiTouch,
            isEnabled: this.canUseNativeMultiTouch,
            compact: this.availW < 380,
            onTap: () => this.onSetNativeMultiTouch(!this.nativeMultiTouch),
            onHaptic: () => this.onHaptic(),
          })
        }

        CcOrbButton({
          symbol: RcSymbols.MORE,
          label: this.strings.isEn ? 'Edge Hide' : '胶囊缩光条',
          sublabel: this.edgeAutoHide ? this.strings.fsStateOn : this.strings.fsStateOff,
          active: this.edgeAutoHide,
          isEnabled: true,
          compact: this.availW < 380,
          onTap: () => this.onSetEdgeAutoHide(!this.edgeAutoHide),
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      // 2. Two Split Pills: Virtual Gamepad (non-Mac) + Virtual KBM
      Row({ space: 8 }) {
        if (!this.hostMac) {
          CcSplitPill({
            icon: RcSymbols.GAMEPAD,
            title: this.strings.isEn ? 'Gamepad' : '虚拟手柄',
            statusText: this.virtualGamepadOpen ? this.strings.fsStateOn : this.strings.fsStateOff,
            active: this.virtualGamepadOpen,
            onToggle: () => this.onSetVirtualGamepadOpen(!this.virtualGamepadOpen),
            onOpenSubpage: () => {
              this.page = ControlCenterPage.Gamepad;
            },
            onHaptic: () => this.onHaptic(),
          })
        }

        CcSplitPill({
          icon: RcSymbols.KEYBOARD,
          title: this.strings.kbmStrings.title,
          statusText: this.virtualKbmOpen ? this.strings.kbmStrings.stateOn : this.strings.kbmStrings.stateOff,
          active: this.virtualKbmOpen,
          onToggle: () => this.onSetVirtualKbmOpen(!this.virtualKbmOpen),
          onOpenSubpage: () => {
            this.page = ControlCenterPage.KeyboardMouse;
          },
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')

      // 3. Expanded 24vp Volume Glass Card with 2 in-bar full-capsule sliders
      Column({ space: 8 }) {
        CcSubHeaderLinkRow({
          leftText: this.strings.fsAudio,
          rightText: this.audio.statusSummary,
          onRightClick: () => {
            this.page = ControlCenterPage.Audio;
          },
          onHaptic: () => this.onHaptic(),
        })

        CcCapsuleVolumeSlider({
          label: this.strings.fsHostSpeaker,
          volume: this.audio.displayHostVolume,
          active: this.audio.displayHostVolume > 0,
          barHeight: this.isTabletTier ? 36 : 34,
          mutedText: this.strings.isEn ? 'Muted' : '静音',
          onToggleMute: () => this.onToggleHostAudioMute(),
          onSetVolume: (v: number) => this.onSetHostAudioVolume(v),
          onHaptic: () => this.onHaptic(),
        })

        CcCapsuleVolumeSlider({
          label: this.strings.fsStreamToPhone,
          volume: this.audio.displayVolume,
          active: this.audio.enabled && this.audio.volume > 0,
          barHeight: this.isTabletTier ? 36 : 34,
          mutedText: this.strings.isEn ? 'Muted' : '静音',
          onToggleMute: () => this.onToggleAudioEnabled(),
          onSetVolume: (v: number) => this.onSetAudioVolume(v),
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 11, bottom: 12 })
      .borderRadius(24)
      .backgroundColor(CARD_BG)
      .border({ width: 0.75, color: CARD_BORDER })
    }
    .width('100%')
  }

  @Builder
  private buildRightColumnContent(): void {
    Column({ space: 10 }) {
      // 1. Unified Settings Glass Card (5 nav rows)
      Column({ space: 2 }) {
        CcNavRow({
          icon: RcSymbols.SETTINGS,
          title: this.strings.fsNavQualityTitle,
          valueText: this.qualitySummary(),
          onTap: () => {
            this.page = ControlCenterPage.Quality;
          },
          onHaptic: () => this.onHaptic(),
        })

        HairlineDivider({ darkOverlay: true })

        CcNavRow({
          icon: RcSymbols.SHIELD,
          title: this.strings.fsNavSecurityTitle,
          valueText: this.privacyScreen ? this.strings.fsPrivacyOnShort : this.strings.fsSystemControlShort,
          valueAccent: this.privacyScreen,
          onTap: () => {
            this.page = ControlCenterPage.Security;
          },
          onHaptic: () => this.onHaptic(),
        })

        HairlineDivider({ darkOverlay: true })

        CcNavRow({
          icon: RcSymbols.KEYBOARD,
          title: this.strings.isEn ? 'Keyboard Shortcuts' : '自定义键盘快捷键',
          valueText: this.strings.isEn ? `${this.morphOrder.length} keys` : `${this.morphOrder.length} 键`,
          onTap: () => {
            this.page = ControlCenterPage.KeyboardShortcuts;
          },
          onHaptic: () => this.onHaptic(),
        })

        HairlineDivider({ darkOverlay: true })

        CcNavRow({
          icon: RcSymbols.TOUCHPAD,
          title: this.strings.secTouchFeedback,
          valueText: this.isFeedbackPrefsDefault()
            ? (this.strings.isEn ? 'Default' : '默认')
            : (this.strings.isEn ? 'Custom' : '已自定义'),
          onTap: () => {
            this.page = ControlCenterPage.TouchFeedback;
          },
          onHaptic: () => this.onHaptic(),
        })

        HairlineDivider({ darkOverlay: true })

        CcNavRow({
          icon: RcSymbols.DISPLAY,
          title: this.strings.isEn ? 'Gesture & UI Guide' : '操作指南',
          valueText: this.touchMode === TouchMode.Direct
            ? (this.strings.isEn ? 'Direct' : '直触')
            : (this.strings.isEn ? 'Trackpad' : '触控板'),
          onTap: () => {
            this.page = ControlCenterPage.Guide;
          },
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
      .padding({ left: 4, right: 4, top: 4, bottom: 4 })
      .borderRadius(24)
      .backgroundColor(CARD_BG)
      .border({ width: 0.75, color: CARD_BORDER })

      // 2. Standalone Bottom-Right File Transfer Card (ZERO "发送文字")
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(RcSymbols.FILE)
            .fontSize(15)
            .fontColor(['#F2FFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(32)
        .height(32)
        .borderRadius(RcRadii.pill)
        .backgroundColor('#17FFFFFF')

        Column({ space: 1 }) {
          Text(this.strings.isEn ? 'File Transfer' : '文件传输')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(DarkRcPalette.label)
            .maxLines(1)

          Text(this.fileTransferSummary())
            .fontSize(10.5)
            .fontColor(DarkRcPalette.label2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        // Pure-white CTA pill: ↑ 发文件
        Row({ space: 3 }) {
          Text('↑')
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(PILL_ACTIVE_INK)
          Text(this.strings.isEn ? 'Send' : '发文件')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(PILL_ACTIVE_INK)
            .maxLines(1)
        }
        .height(30)
        .padding({ left: 11, right: 11 })
        .borderRadius(RcRadii.pill)
        .backgroundColor(PILL_ACTIVE_BG)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onHaptic();
          this.onSendFile();
        })

        SymbolGlyph(RcSymbols.CHEVRON_RIGHT)
          .fontSize(12)
          .fontColor([DarkRcPalette.label3])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width('100%')
      .constraintSize({ minHeight: 56 })
      .padding({ left: 12, right: 10, top: 10, bottom: 10 })
      .borderRadius(22)
      .backgroundColor(CARD_BG)
      .border({ width: 0.75, color: CARD_BORDER })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.onHaptic();
        this.page = ControlCenterPage.FileTransfer;
      })
    }
    .width('100%')
  }

  @Builder
  private buildRootPage(): void {
    Column({ space: 10 }) {
      this.buildRootHeader()

      Scroll() {
        if (this.isDualColumn) {
          Row({ space: 10 }) {
            Column() {
              this.buildLeftColumnContent()
            }
            .layoutWeight(48)
            .alignItems(HorizontalAlign.Start)

            Column() {
              this.buildRightColumnContent()
            }
            .layoutWeight(52)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .padding({ bottom: 2 })
        } else {
          Column({ space: 10 }) {
            this.buildLeftColumnContent()
            this.buildRightColumnContent()
          }
          .width('100%')
          .padding({ bottom: 4 })
        }
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private buildFileTransferPage(): void {
    Column({ space: 8 }) {
      CcSubHeader({
        title: this.strings.isEn ? 'File Transfer' : '文件传输',
        backLabel: this.strings.back,
        actionText: this.strings.isEn ? '↑ Send File' : '↑ 发送文件',
        onBack: () => {
          this.page = ControlCenterPage.Root;
        },
        onClose: () => this.onDismiss(),
        onAction: () => this.onSendFile(),
        onHaptic: () => this.onHaptic(),
      })

      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text(this.strings.isEn ? 'Transfer Queue' : '传输任务')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#CCFFFFFF')
            .maxLines(1)
          Blank()
          Text(this.strings.isEn ? 'Saved to Download/RemoteControl/' : '接收目录：Download/RemoteControl/')
            .fontSize(10.5)
            .fontColor(DarkRcPalette.label3)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')

        Scroll() {
          Column({ space: 8 }) {
            if (this.fileTransfers.length === 0) {
              Column({ space: 6 }) {
                Text(this.strings.isEn ? 'No active transfers' : '当前没有传输任务')
                  .fontSize(12.5)
                  .fontColor(DarkRcPalette.label2)
                Text(this.strings.isEn ? 'Tap "Send File" to pick files from this device' : '点击右上角「发送文件」从本机选择文件发送')
                  .fontSize(11)
                  .fontColor(DarkRcPalette.label3)
              }
              .width('100%')
              .padding({ top: 32, bottom: 32 })
              .alignItems(HorizontalAlign.Center)
            } else {
              ForEach(this.fileTransfers.slice(), (job: TransferJobSnapshot) => {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      Text(job.direction === 'Send' ? '↑' : '↓')
                        .fontSize(13)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#F2FFFFFF')
                    }
                    .width(26)
                    .height(26)
                    .borderRadius(RcRadii.pill)
                    .backgroundColor('#1AFFFFFF')

                    Column({ space: 2 }) {
                      Text(job.title)
                        .fontSize(12.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(DarkRcPalette.label)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })

                      Text(this.transferMetaText(job))
                        .fontSize(10.5)
                        .fontColor(DarkRcPalette.label2)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    StatusBadge({
                      text: isTransferActive(job.phase)
                        ? `${transferProgressPercent(job)}%`
                        : (job.phase === 'Completed'
                          ? (this.strings.isEn ? 'Done' : '已完成')
                          : (job.phase === 'Failed'
                            ? (this.strings.isEn ? 'Failed' : '失败')
                            : (this.strings.isEn ? 'Canceled' : '已取消'))),
                      tone: job.phase === 'Completed'
                        ? 'online'
                        : (job.phase === 'Failed' ? 'danger' : 'neutral'),
                      compact: true,
                      showDot: false,
                      darkOverlay: true,
                    })

                    if (job.canCancel) {
                      LiquidRowPillButton({
                        text: this.strings.cancel,
                        pillStyle: PillButtonStyle.Danger,
                        darkOverlay: true,
                        onAction: () => this.onCancelFileTransfer(job.jobId),
                        onHaptic: () => this.onHaptic(),
                      })
                    }

                    if (job.canRetry) {
                      LiquidRowPillButton({
                        text: this.strings.retry,
                        pillStyle: PillButtonStyle.Secondary,
                        darkOverlay: true,
                        onAction: () => this.onRetryFileTransfer(job.jobId),
                        onHaptic: () => this.onHaptic(),
                      })
                    }

                    if (!isTransferActive(job.phase)) {
                      CcCircleCloseButton({
                        btnSize: 24,
                        iconSize: 10,
                        accessibilityLabel: this.strings.isEn ? 'Dismiss transfer' : '清除此条记录',
                        onTap: () => this.onDismissFileTransfer(job.jobId),
                        onHaptic: () => this.onHaptic(),
                      })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (isTransferActive(job.phase)) {
                    Stack({ alignContent: Alignment.Start }) {
                      Column()
                        .width('100%')
                        .height(3)
                        .borderRadius(2)
                        .backgroundColor('#1FFFFFFF')
                      Column()
                        .width(`${transferProgressPercent(job)}%`)
                        .height(3)
                        .borderRadius(2)
                        .backgroundColor('#FFFFFFFF')
                    }
                    .width('100%')
                    .height(3)
                  }
                }
                .width('100%')
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .borderRadius(14)
                .backgroundColor('#12FFFFFF')
                .border({ width: 0.75, color: '#1FFFFFFF' })
              }, (job: TransferJobSnapshot) => `ft_${job.jobId}_${job.phase}_${job.bytesDone}_${job.filesDone}`)
            }
          }
          .width('100%')
          .padding({ bottom: 4 })
        }
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .layoutWeight(1)
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(22)
      .backgroundColor(CARD_BG)
      .border({ width: 0.75, color: CARD_BORDER })
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private buildDisplayPage(): void {
    Column({ space: 6 }) {
      CcSubHeader({
        title: this.hostMac ? this.strings.fsNavDisplayTitleMac : this.strings.fsNavDisplayTitle,
        backLabel: this.strings.back,
        actionText: !this.hostMac && this.vdriverStatus === VDRIVER_INSTALLED
          ? (this.strings.isEn
            ? `+ Virtual (${this.virtualDisplayCount}/${MAX_VIRTUAL_DISPLAYS})`
            : `＋ 新建虚拟屏 (${this.virtualDisplayCount}/${MAX_VIRTUAL_DISPLAYS})`)
          : '',
        actionEnabled: this.canCreateVirtualDisplay,
        onBack: () => {
          this.page = ControlCenterPage.Root;
        },
        onClose: () => this.onDismiss(),
        onAction: () => {
          if (this.canCreateVirtualDisplay) {
            this.onDismiss();
            this.onOpenCreateDisplay();
          }
        },
        onHaptic: () => this.onHaptic(),
      })

      Scroll() {
        Column({ space: 8 }) {
          CcSectionLabel({ text: this.strings.fsAllDisplays })

          ForEach(this.monitors.slice(), (mon: MonitorInfo, idx: number) => {
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Row({ space: 6 }) {
                  Text(this.strings.monitorTitle(mon.index, mon.primary, mon.isVirtual, virtualMonitorOrdinal(this.monitors, idx)))
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(DarkRcPalette.label)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })

                  if (mon.index === this.currentMonitorIndex) {
                    StatusBadge({
                      text: this.strings.fsCurrentBadge,
                      tone: 'online',
                      compact: true,
                      showDot: false,
                      darkOverlay: true,
                    })
                  }

                  if (this.strings.monitorKind(mon.kind).length > 0) {
                    StatusBadge({
                      text: this.strings.monitorKind(mon.kind),
                      tone: 'neutral',
                      compact: true,
                      showDot: false,
                      darkOverlay: true,
                    })
                  }
                }
                .alignItems(VerticalAlign.Center)

                Text(`${mon.width}×${mon.height} · ${mon.hz}Hz${mon.scaleLabel}`)
                  .fontSize(11)
                  .fontColor(DarkRcPalette.label2)
                  .maxLines(1)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (mon.index !== this.currentMonitorIndex) {
                LiquidRowPillButton({
                  text: this.strings.fsSwitch,
                  pillStyle: PillButtonStyle.Primary,
                  darkOverlay: true,
                  onAction: () => this.onSelectMonitor(mon.index),
                  onHaptic: () => this.onHaptic(),
                })
              }

              if (mon.isVirtual) {
                LiquidRowPillButton({
                  text: this.strings.fsRemove,
                  pillStyle: PillButtonStyle.Danger,
                  darkOverlay: true,
                  onAction: () => this.onCloseVirtualDisplay(mon.slot),
                  onHaptic: () => this.onHaptic(),
                })
              }
            }
            .width('100%')
            .padding({ left: 10, right: 8, top: 8, bottom: 8 })
            .borderRadius(RcRadii.tile)
            .backgroundColor(mon.index === this.currentMonitorIndex ? '#21FFFFFF' : '#12FFFFFF')
            .border({
              width: 0.75,
              color: mon.index === this.currentMonitorIndex ? '#47FFFFFF' : '#17FFFFFF',
            })
          }, (mon: MonitorInfo, idx: number) => `mon_${mon.index}_${mon.id}_${mon.width}x${mon.height}_${mon.hz}_${mon.dpiPercent}_${mon.primary ? 1 : 0}_${mon.isVirtual ? 1 : 0}_${mon.slot}_v${virtualMonitorOrdinal(this.monitors, idx)}`)

          if (this.activeMonitor !== null && this.activeMonitor.dpiSteps.length > 0) {
            HairlineDivider({ darkOverlay: true })
            MonitorDpiRow({
              monitor: this.activeMonitor,
              activeDpi: this.activeMonitorDpi,
              rememberDpi: this.vdisplayPref.rememberMonitorDpi,
              darkOverlay: true,
              onSelectDpi: (monitorId: string, dpi: number) => this.onSetMonitorDpi(monitorId, dpi),
              onSetRememberDpi: (remember: boolean) => this.onSetRememberMonitorDpi(remember),
              onHaptic: () => this.onHaptic(),
            })
          }

          if (!this.hostMac && this.vdriverStatus !== VDRIVER_INSTALLED) {
            HairlineDivider({ darkOverlay: true })
            Row({ space: 8 }) {
              Text(
                this.vdriverStatus === VDRIVER_INSTALLING
                  ? this.strings.vdInstallingDriver
                  : (this.vdriverStatus === VDRIVER_FAILED
                    ? this.strings.vdDriverFailed
                    : this.strings.vdNoDriverTitle),
              )
                .fontSize(12)
                .fontColor(DarkRcPalette.label2)
                .layoutWeight(1)

              if (this.vdriverStatus !== VDRIVER_INSTALLING) {
                LiquidRowPillButton({
                  text: this.strings.vdInstallDriverBtn,
                  pillStyle: PillButtonStyle.Primary,
                  darkOverlay: true,
                  onAction: () => this.onInstallVirtualDriver(),
                  onHaptic: () => this.onHaptic(),
                })
              }
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 4 })
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .padding({ bottom: 8 })
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private buildQualityPage(): void {
    Column({ space: 6 }) {
      CcSubHeader({
        title: this.strings.fsNavQualityTitle,
        backLabel: this.strings.back,
        onBack: () => {
          this.page = ControlCenterPage.Root;
        },
        onClose: () => this.onDismiss(),
        onHaptic: () => this.onHaptic(),
      })

      Scroll() {
        Column({ space: 8 }) {
          CcSectionLabel({ text: this.strings.fsResolution })
          CcSegmentedBar({
            options: [
              { key: '0', label: this.strings.fsAuto },
              { key: '1', label: this.strings.fsNative },
              { key: '1440', label: '1440p' },
              { key: '1080', label: '1080p' },
              { key: '720', label: '720p' },
            ],
            selectedKey: `${this.quality.resPreset}`,
            onSelect: (k: string) => this.updateQualityPatch(Number(k), undefined, undefined),
            onHaptic: () => this.onHaptic(),
          })

          CcSectionLabel({ text: this.strings.fsFps })
          CcSegmentedBar({
            options: [
              { key: '0', label: this.strings.fsAuto },
              { key: '30', label: '30' },
              { key: '60', label: '60' },
              { key: '90', label: '90' },
              { key: '120', label: '120' },
              { key: '144', label: '144' },
            ],
            selectedKey: `${this.quality.fpsPreset}`,
            onSelect: (k: string) => this.updateQualityPatch(undefined, Number(k), undefined),
            onHaptic: () => this.onHaptic(),
          })

          CcSectionLabel({ text: this.strings.fsBitrateLimit })
          CcSegmentedBar({
            options: [
              { key: '0', label: this.strings.fsAuto },
              { key: '2', label: '2M' },
              { key: '5', label: '5M' },
              { key: '10', label: '10M' },
              { key: '20', label: '20M' },
              { key: '40', label: '40M' },
              { key: '80', label: '80M' },
            ],
            selectedKey: `${this.quality.mbpsPreset}`,
            onSelect: (k: string) => this.updateQualityPatch(undefined, undefined, Number(k)),
            onHaptic: () => this.onHaptic(),
          })

          HairlineDivider({ darkOverlay: true })

          if (this.hasOwnRelay) {
            CcToggleRow({
              title: this.strings.fsRelayOnlyTitle,
              subtitle: this.strings.fsRelayOnlySub,
              checked: this.quality.relayOnly,
              onCheckedChange: (next: boolean) => this.onSetRelayOnly(next),
              onHaptic: () => this.onHaptic(),
            })
          }

          CcToggleRow({
            title: this.strings.fsShowStatsHudTitle,
            checked: this.quality.showStatsHud,
            onCheckedChange: (next: boolean) => this.onSetShowStatsHud(next),
            onHaptic: () => this.onHaptic(),
          })
        }
        .width('100%')
        .padding({ bottom: 8 })
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private buildAudioPage(): void {
    Column({ space: 6 }) {
      CcSubHeader({
        title: this.strings.fsAudioSubTitle,
        backLabel: this.strings.back,
        onBack: () => {
          this.page = ControlCenterPage.Root;
        },
        onClose: () => this.onDismiss(),
        onHaptic: () => this.onHaptic(),
      })

      Scroll() {
        Column({ space: 8 }) {
          CcSectionLabel({ text: this.strings.fsAudioCodec })
          CcSegmentedBar({
            options: [
              { key: 'opus', label: this.strings.fsAudioStd },
              { key: 'pcm', label: this.strings.fsAudioLosslessShort },
            ],
            selectedKey: this.audio.lossless ? 'pcm' : 'opus',
            onSelect: (k: string) => this.onSetAudioOptions(this.audio.channels, k === 'pcm'),
            onHaptic: () => this.onHaptic(),
          })

          CcSectionLabel({ text: this.strings.fsAudioChannel })
          CcSegmentedBar({
            options: [
              { key: '2', label: this.strings.fsStereo },
              { key: '1', label: this.strings.fsMono },
            ],
            selectedKey: `${this.audio.channels === 1 ? 1 : 2}`,
            onSelect: (k: string) => this.onSetAudioOptions(Number(k), this.audio.lossless),
            onHaptic: () => this.onHaptic(),
          })
        }
        .width('100%')
        .padding({ bottom: 8 })
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private buildGamepadPage(): void {
    Column({ space: 6 }) {
      CcSubHeader({
        title: this.strings.fsNavGamepadTitle,
        backLabel: this.strings.back,
        onBack: () => {
          this.page = ControlCenterPage.Root;
        },
        onClose: () => this.onDismiss(),
        onHaptic: () => this.onHaptic(),
      })

      Scroll() {
        Column({ space: 8 }) {
          CcToggleRow({
            title: this.strings.fsShowGamepad,
            subtitle: this.strings.fsShowGamepadSub,
            checked: this.virtualGamepadOpen,
            onCheckedChange: (next: boolean) => this.onSetVirtualGamepadOpen(next),
            onHaptic: () => this.onHaptic(),
          })

          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text(this.strings.fsEditGamepadLayout)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(DarkRcPalette.label)
              Text(this.strings.fsEditGamepadLayoutHint)
                .fontSize(11)
                .fontColor(DarkRcPalette.label2)
                .maxLines(2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            LiquidRowPillButton({
              text: this.strings.isEn ? 'Edit' : '调整',
              pillStyle: PillButtonStyle.Primary,
              darkOverlay: true,
              onAction: () => {
                this.onDismiss();
                this.onOpenGamepadEditor();
              },
              onHaptic: () => this.onHaptic(),
            })
          }
          .width('100%')
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .alignItems(VerticalAlign.Center)

          CcSliderRow({
            label: this.strings.fsGpOpacity,
            valueText: `${Math.round(this.gamepadLayout.alpha * 100)}%`,
            value: Math.round(this.gamepadLayout.alpha * 100),
            minVal: 15,
            maxVal: 100,
            stepVal: 5,
            onValueChange: (v: number) => this.onUpdateGamepadLayout(this.gamepadLayout.withAlpha(v / 100)),
          })

          CcSliderRow({
            label: this.strings.fsGpGameRumble,
            valueText: `${Math.round(this.gamepadLayout.rumbleStrength * 100)}%`,
            value: Math.round(this.gamepadLayout.rumbleStrength * 100),
            minVal: 0,
            maxVal: 100,
            stepVal: 10,
            onValueChange: (v: number) => this.onUpdateGamepadLayout(this.gamepadLayout.withRumbleStrength(v / 100)),
          })

          CcSectionLabel({ text: this.strings.fsGpButtonHaptic })
          CcSegmentedBar({
            options: [
              { key: HapticLevel.OFF, label: this.strings.isEn ? 'Off' : '关' },
              { key: HapticLevel.LIGHT, label: this.strings.isEn ? 'Light' : '轻' },
              { key: HapticLevel.MEDIUM, label: this.strings.isEn ? 'Med' : '中' },
              { key: HapticLevel.STRONG, label: this.strings.isEn ? 'Strong' : '强' },
            ],
            selectedKey: this.gamepadLayout.controls.values().next().value?.hapticLevel ?? HapticLevel.MEDIUM,
            onSelect: (k: string) => {
              const level: HapticLevel =
                k === HapticLevel.OFF
                  ? HapticLevel.OFF
                  : (k === HapticLevel.LIGHT
                    ? HapticLevel.LIGHT
                    : (k === HapticLevel.STRONG ? HapticLevel.STRONG : HapticLevel.MEDIUM));
              this.onPreviewHaptic(level);
              this.onUpdateGamepadLayout(this.gamepadLayout.withAllHaptics(level));
            },
          })

          CcToggleRow({
            title: this.strings.isEn ? 'Pure Gamepad Mode' : '纯手柄防误触',
            subtitle: this.strings.isEn
              ? 'Ignore touches outside gamepad controls'
              : '锁定画面空白区域，避免游戏中误触鼠标',
            checked: this.gamepadLayout.pureGamepadMode,
            onCheckedChange: (next: boolean) => {
              this.onUpdateGamepadLayout(this.gamepadLayout.copy({ pureGamepadMode: next }));
            },
            onHaptic: () => this.onHaptic(),
          })

          if (!this.hostMac) {
            HairlineDivider({ darkOverlay: true })
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text(this.strings.fsGpDriverTitle)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(DarkRcPalette.label)
                Text(
                  this.gamepadDriverStatus === GDRIVER_INSTALLED
                    ? this.strings.fsGpDriverReadySub
                    : (this.gamepadDriverStatus === GDRIVER_INSTALLING
                      ? this.strings.fsGpDriverInstallingSub
                      : (this.gamepadDriverStatus === GDRIVER_FAILED
                        ? this.strings.fsGpDriverFailedSub
                        : (this.gamepadDriverStatus === GDRIVER_NOT_INSTALLED
                          ? this.strings.fsGpDriverMissingSub
                          : this.strings.fsGpDriverUnknownSub))),
                )
                  .fontSize(11)
                  .fontColor(DarkRcPalette.label2)
                  .maxLines(2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.gamepadDriverStatus === GDRIVER_INSTALLED) {
                StatusBadge({
                  text: this.strings.fsGpDriverReadyBadge,
                  tone: 'online',
                  compact: true,
                  showDot: false,
                  darkOverlay: true,
                })
              } else if (this.gamepadDriverStatus !== GDRIVER_INSTALLING) {
                LiquidRowPillButton({
                  text: this.strings.btnInstallGamepadDriver,
                  pillStyle: PillButtonStyle.Primary,
                  darkOverlay: true,
                  onAction: () => this.onInstallGamepadDriver(),
                  onHaptic: () => this.onHaptic(),
                })
              }
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 4 })
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .padding({ bottom: 8 })
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private buildSecurityPage(): void {
    Column({ space: 6 }) {
      CcSubHeader({
        title: this.strings.fsNavSecurityTitle,
        backLabel: this.strings.back,
        onBack: () => {
          this.page = ControlCenterPage.Root;
        },
        onClose: () => this.onDismiss(),
        onHaptic: () => this.onHaptic(),
      })

      Scroll() {
        Column({ space: 8 }) {
          CcToggleRow({
            title: this.strings.privacyScreen,
            subtitle: !this.privacyAllowed
              ? this.strings.privacyNoPerm
              : (this.pendingPrivacy !== null
                ? (this.pendingPrivacy ? this.strings.privacyStarting : this.strings.privacyStopping)
                : (this.privacyScreen ? this.strings.privacyOnDesc : this.strings.privacyOffDesc)),
            checked: this.pendingPrivacy !== null ? this.pendingPrivacy : this.privacyScreen,
            isEnabled: this.privacyAllowed && this.pendingPrivacy === null,
            onCheckedChange: (next: boolean) => this.onSetPrivacyScreen(next),
            onHaptic: () => this.onHaptic(),
          })

          if (!this.hostMac) {
            CcSectionLabel({ text: this.strings.isEn ? 'Privacy Mode' : '隐私屏方式' })
            CcSegmentedBar({
              options: [
                { key: 'blackout', label: this.strings.isEn ? 'True Blackout' : '真熄屏', disabled: this.hostLinux },
                { key: 'overlay', label: this.strings.isEn ? 'Screen Curtain' : '黑幕遮挡' },
              ],
              selectedKey: (this.hostLinux || this.vdisplayPref.privacyOverlay) ? 'overlay' : 'blackout',
              onSelect: (k: string) => {
                if (k === 'blackout' && this.hostLinux) {
                  return;
                }
                this.onSetPrivacyOverlay(k === 'overlay');
              },
              onHaptic: () => this.onHaptic(),
            })
          }

          CcToggleRow({
            title: this.strings.privacyAutoEnable,
            checked: this.vdisplayPref.autoPrivacy,
            isEnabled: this.privacyAllowed,
            onCheckedChange: (next: boolean) => this.onSetAutoPrivacy(next),
            onHaptic: () => this.onHaptic(),
          })

          CcToggleRow({
            title: this.strings.lockOnDisconnect,
            subtitle: this.privacyScreen
              ? this.strings.fsPrivacyForcedLockSub
              : (this.hostMac ? this.strings.fsLockOnDiscMacSub : this.strings.fsLockOnDiscNormalSub),
            checked: this.privacyScreen || this.vdisplayPref.lockOnDisconnect,
            isEnabled: !this.privacyScreen,
            onCheckedChange: (next: boolean) => this.onSetLockOnDisconnect(next),
            onHaptic: () => this.onHaptic(),
          })

          HairlineDivider({ darkOverlay: true })

          if (this.remoteLocked && this.remoteCanUnlock) {
            Row({ space: 8 }) {
              Text(this.strings.isEn ? 'Remote host is locked' : '远端电脑已锁屏或屏保')
                .fontSize(12.5)
                .fontColor(DarkRcPalette.warnText)
                .layoutWeight(1)

              LiquidRowPillButton({
                text: this.canVaultUnlock
                  ? (this.strings.isEn ? 'Unlock' : '一键解锁')
                  : (this.strings.isEn ? 'Unlock' : '输入密码'),
                pillStyle: PillButtonStyle.Primary,
                darkOverlay: true,
                onAction: () => {
                  if (this.canVaultUnlock) {
                    this.onUnlockWithVault();
                  } else {
                    this.onOpenUnlockDialog();
                  }
                },
                onHaptic: () => this.onHaptic(),
              })
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .alignItems(VerticalAlign.Center)
          }

          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text(this.hostMac ? this.strings.fsForceQuitMac : this.strings.fsSendCtrlAltDel)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(DarkRcPalette.label)
              if (!this.hostMac) {
                Text(this.strings.fsSecurityScreenHint)
                  .fontSize(11)
                  .fontColor(DarkRcPalette.label2)
                  .maxLines(2)
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            LiquidRowPillButton({
              text: this.strings.isEn ? 'Send' : '发送',
              pillStyle: PillButtonStyle.Secondary,
              darkOverlay: true,
              onAction: () => {
                if (this.hostMac) {
                  this.onSendForceQuitMac();
                } else {
                  this.onSendCtrlAltDel();
                }
              },
              onHaptic: () => this.onHaptic(),
            })
          }
          .width('100%')
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .alignItems(VerticalAlign.Center)

          Row({ space: 10 }) {
            Text(this.strings.fsDisconnectRemote)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(DarkRcPalette.redText)
              .maxLines(1)
              .layoutWeight(1)

            SymbolGlyph(RcSymbols.POWER)
              .fontSize(16)
              .fontColor([DarkRcPalette.redText])
              .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(RcRadii.tile)
          .backgroundColor(DarkRcPalette.redTint)
          .border({ width: 0.75, color: '#33FF453A' })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.onHaptic();
            this.onDismiss();
            this.onDisconnect();
          })
        }
        .width('100%')
        .padding({ bottom: 8 })
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    if (this.visible) {
      Stack({ alignContent: Alignment.Center }) {
        // Scrim to dismiss popover when tapping outside
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#66000000')
          .onClick(() => {
            this.onHaptic();
            this.onDismiss();
          })

        Column() {
          FloatingGlass({
            cornerRadius: 28,
            darkOverlay: true,
            elevation: 24,
            backdrop: this.backdrop,
          }) {
            Column() {
              if (this.page === ControlCenterPage.Root) {
                this.buildRootPage()
              } else if (this.page === ControlCenterPage.Display) {
                this.buildDisplayPage()
              } else if (this.page === ControlCenterPage.Quality) {
                this.buildQualityPage()
              } else if (this.page === ControlCenterPage.Audio) {
                this.buildAudioPage()
              } else if (this.page === ControlCenterPage.FileTransfer) {
                this.buildFileTransferPage()
              } else if (this.page === ControlCenterPage.Gamepad) {
                this.buildGamepadPage()
              } else if (this.page === ControlCenterPage.KeyboardMouse) {
                ControlCenterKbmPage({
                  isEnabled: this.virtualKbmOpen,
                  activeProfile: this.kbmActiveProfile,
                  gyroSupported: this.gyroSupported,
                  backdrop: this.backdrop !== undefined ? this.backdrop : null,
                  onBack: () => {
                    this.page = ControlCenterPage.Root;
                  },
                  onToggleEnabled: (enabled: boolean) => this.onSetVirtualKbmOpen(enabled),
                  onOpenProfiles: () => {
                    this.page = ControlCenterPage.KeyboardMouseProfiles;
                  },
                  onOpenEditor: () => {
                    this.onDismiss();
                    this.onOpenKbmEditor();
                  },
                  onCameraModeChange: (mode: KbmCameraMode) => this.onKbmCameraModeChange(mode),
                  onBlankTapModeChange: (mode: KbmBlankTapMode) => this.onKbmBlankTapModeChange(mode),
                  onSensitivityChange: (value: number) => this.onKbmSensitivityChange(value),
                  onOpacityChange: (value: number) => this.onKbmOpacityChange(value),
                  onGyroModeChange: (mode: KbmGyroMode) => this.onKbmGyroModeChange(mode),
                  onGyroSensitivityChange: (value: number) => this.onKbmGyroSensitivityChange(value),
                  onHaptic: () => this.onHaptic(),
                })
              } else if (this.page === ControlCenterPage.KeyboardMouseProfiles) {
                ControlCenterKbmProfilesPage({
                  profiles: this.kbmProfiles,
                  activeProfileId: this.kbmActiveProfileId,
                  backdrop: this.backdrop !== undefined ? this.backdrop : null,
                  onBack: () => {
                    this.page = ControlCenterPage.KeyboardMouse;
                  },
                  onSelectProfile: (id: string) => this.onSelectKbmProfile(id),
                  onDuplicateProfile: (id: string) => this.onDuplicateKbmProfile(id),
                  onRenameProfile: (id: string, name: string) => this.onRenameKbmProfile(id, name),
                  onDeleteProfile: (id: string) => this.onDeleteKbmProfile(id),
                  onResetBuiltin: (id: string) => this.onResetKbmBuiltin(id),
                  onExportShareCode: (profile: KbmProfile) => this.onExportKbmShareCode(profile),
                  onImportShareCode: (code: string): KbmImportResult => this.onImportKbmShareCode(code),
                  onHaptic: () => this.onHaptic(),
                })
              } else if (this.page === ControlCenterPage.Security) {
                this.buildSecurityPage()
              } else if (this.page === ControlCenterPage.KeyboardShortcuts) {
                MorphShortcutCustomizerContent({
                  order: this.morphOrder,
                  customKeys: this.morphCustomKeys,
                  widthPct: this.morphWidthPct,
                  macHost: this.hostMac,
                  onAddCustomKey: (def: MorphShortcutDef) => this.onMorphAddCustomKey(def),
                  onDeleteCustomKey: (id: string) => this.onMorphDeleteCustomKey(id),
                  onWidthPctChange: (pct: number) => this.onMorphWidthPctChange(pct),
                  onBack: () => {
                    this.page = ControlCenterPage.Root;
                  },
                  onOrderChange: (nextOrder: string[]) => this.onMorphOrderChange(nextOrder),
                  onResetDefault: () => this.onMorphResetDefault(),
                  onShowToast: (msg: string) => this.onShowToast(msg),
                  onHaptic: () => this.onHaptic(),
                })
              } else if (this.page === ControlCenterPage.TouchFeedback) {
                Column({ space: 6 }) {
                  CcSubHeader({
                    title: this.strings.secTouchFeedback,
                    backLabel: this.strings.back,
                    onBack: () => {
                      this.page = ControlCenterPage.Root;
                    },
                    onClose: () => this.onDismiss(),
                    onHaptic: () => this.onHaptic(),
                  })
                  Scroll() {
                    FeedbackMatrix({
                      prefs: this.feedbackPrefs,
                      darkOverlay: true,
                      onChange: (next: FeedbackPrefs) => this.onUpdateFeedbackPrefs(next),
                      onPreviewHaptic: (level: HapticLevel) => this.onPreviewHaptic(level),
                      onHaptic: () => this.onHaptic(),
                    })
                  }
                  .scrollBar(BarState.Off)
                  .align(Alignment.Top)
                  .layoutWeight(1)
                }
                .width('100%')
                .layoutWeight(1)
              } else if (this.page === ControlCenterPage.Guide) {
                Column({ space: 6 }) {
                  CcSubHeader({
                    title: this.strings.isEn ? 'Gesture Guide' : '手势说明',
                    backLabel: this.strings.back,
                    onBack: () => {
                      this.page = ControlCenterPage.Root;
                    },
                    onClose: () => this.onDismiss(),
                    onHaptic: () => this.onHaptic(),
                  })
                  Scroll() {
                    ControlCenterGuidePage({
                      activeMode: this.touchMode,
                      hostMac: this.hostMac,
                      darkOverlay: true,
                      onReplayTutorials: () => {
                        this.onDismiss();
                        this.onReplayTutorials();
                      },
                      onHaptic: () => this.onHaptic(),
                    })
                  }
                  .scrollBar(BarState.Off)
                  .align(Alignment.Top)
                  .layoutWeight(1)
                }
                .width('100%')
                .layoutWeight(1)
              }
            }
            .width(this.sheetWidth)
            .height(this.sheetMaxHeight)
            .constraintSize({ maxHeight: this.sheetMaxHeight })
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          }
        }
        .onClick(() => {
          // Consume taps inside the sheet so they do not dismiss via the scrim
        })
      }
      .width('100%')
      .height('100%')
    }
  }
}
