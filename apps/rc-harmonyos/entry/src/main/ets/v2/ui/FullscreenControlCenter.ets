import { monitorTitleAt, monitorKind, virtualMonitorOrdinal } from './UiTextFormat';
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
  VDISP_KIND_PERSISTENT,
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
import { GlassBackdrop, GlassRimStroke } from './GlassBackdrop';
import { MobileUiTokens, MobileUiStrings as Texts } from './MobileUiSpec';
import { MorphShortcutCustomizerContent } from './MorphKeyBar';
import { ControlCenterGuidePage } from './OnboardingGuide';
import { DEFAULT_MORPH_WIDTH_PCT, MorphShortcutDef } from './KeyboardCatalog';
import { argbToCssRgba, DarkRcPalette, RcRadii } from './Theme';
import { VirtualGamepadHaptics } from './TouchHaptics';
import { MonitorDpiRow } from './VirtualDisplayUi';
import { ControlCenterKbmPage, ControlCenterKbmProfilesPage } from './VirtualKbmControlCenter';

export enum ControlCenterPage {
  Root = 'root',
  Display = 'display',
  Quality = 'quality',
  Audio = 'audio',
  FileTransfer = 'files',
  Gamepad = 'gamepad',
  KeyboardMouse = 'keyboard_mouse',
  KeyboardMouseProfiles = 'keyboard_mouse_profiles',
  Security = 'security',
  KeyboardShortcuts = 'keyboard_shortcuts',
  TouchFeedback = 'touch_feedback',
  Guide = 'guide',
}

interface SegOption {
  readonly key: string;
  readonly label: string;
  readonly disabled?: boolean;
}

const CC = MobileUiTokens.controlCenter;
const CC_FROSTED_FILL: Array<[string, number]> = [['#87121622', 0], ['#970B0E17', 1]];
const CARD_BG: string = '#14FFFFFF';
const CARD_GRADIENT: Array<[string, number]> = [['#1BFFFFFF', 0.0], ['#13FFFFFF', 1.0]];
const PING_GREEN: string = '#FF6AF292';
const CC_MUTED_CORAL: string = '#FFFFA69E';
const CC_DANGER: string = '#FFFF6961';
const CC_DANGER_BG: string = '#29FF453A';
const CC_WARN: string = '#FFFFD166';
const CC_TRACK_RIM: string = '#21FFFFFF';

const CC_GLASS_RIM_STOPS: Array<[number, string]> = [
  [0.00, '#85FFFFFF'],
  [0.38, '#1FFFFFFF'],
  [0.62, '#0AFFFFFF'],
  [1.00, '#47FFFFFF'],
];

const CC_WHITE_ACTIVE_RIM_STOPS: Array<[number, string]> = [
  [0.00, '#FFFFFFFF'],
  [0.40, '#73FFFFFF'],
  [0.64, '#33FFFFFF'],
  [1.00, '#C7FFFFFF'],
];

const CC_SHEET_OPTICAL_RIM_STOPS: Array<[number, string]> = [
  [0.00, '#A3FFFFFF'],
  [0.36, '#29FFFFFF'],
  [0.60, '#0DFFFFFF'],
  [1.00, '#5CFFFFFF'],
];

/**
 * Reusable directional 135-degree optical glass rim wrapper matching Android
 * `CcGlassRimBrush` / `CcWhiteActiveRimBrush` without using `.overlay()`.
 */
@ComponentV2
struct CcGlassRimCard {
  @Param cornerRadius: number = 20;
  @Param strokeWidth: number = 0.75;
  @Param activeRim: boolean = false;
  @Param fillColor: string = '';
  @Param useCardGradient: boolean = true;
  @Param fillWidth: boolean = true;
  @Param fillHeight: boolean = false;
  @BuilderParam content: () => void = this.emptyContent;

  @Local private boxW: number = 0;
  @Local private boxH: number = 0;

  @Builder
  private emptyContent(): void {
  }

  @Builder
  private buildRim(): void {
    if (this.boxW > 0 && this.boxH > 0) {
      GlassRimStroke({
        strokeW: this.boxW,
        strokeH: this.boxH,
        cornerRadius: Math.min(this.cornerRadius, Math.min(this.boxW, this.boxH) / 2),
        strokeWidth: this.strokeWidth,
        stops: this.activeRim ? CC_WHITE_ACTIVE_RIM_STOPS : CC_GLASS_RIM_STOPS,
      })
      .position({ x: 0, y: 0 })
      .hitTestBehavior(HitTestMode.None)
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.content()
      this.buildRim()
    }
    .width(this.fillWidth ? '100%' : 'auto')
    .height(this.fillHeight ? '100%' : 'auto')
    .borderRadius(this.cornerRadius)
    .clip(true)
    .backgroundColor(this.useCardGradient ? Color.Transparent : (this.fillColor.length > 0 ? this.fillColor : CARD_BG))
    .linearGradient(this.useCardGradient ? { angle: 135, colors: CARD_GRADIENT } : undefined)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
      const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
      if (w > 0 && h > 0 && (Math.abs(w - this.boxW) > 0.5 || Math.abs(h - this.boxH) > 0.5)) {
        this.boxW = w;
        this.boxH = h;
      }
    })
  }
}

/**
 * Subtle top-left and bottom-right radial corner highlights + 1.25vp optical rim
 * for the outer Control Center glass sheet, matching Android `ControlCenterBackdropLayers`.
 */
@ComponentV2
struct CcSheetOpticalOverlay {
  @Param overlayW: number = 0;
  @Param overlayH: number = 0;
  @Param cornerRadius: number = 28;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  @Monitor('overlayW', 'overlayH', 'cornerRadius')
  onMetricsChange(): void {
    this.drawHighlights();
  }

  private drawHighlights(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.clearRect(0, 0, w, h);

    // Top-left radial glass highlight (subtle specular without milky washout)
    const tlRadius: number = w * 0.52;
    if (tlRadius > 1) {
      const tlGrad: CanvasGradient = ctx.createRadialGradient(w * 0.14, 0, 0, w * 0.14, 0, tlRadius);
      tlGrad.addColorStop(0, 'rgba(255, 255, 255, 0.06)');
      tlGrad.addColorStop(1, 'rgba(255, 255, 255, 0)');
      ctx.fillStyle = tlGrad;
      ctx.fillRect(0, 0, w, h);
    }

    // Bottom-right subtle counter-glow
    const brRadius: number = w * 0.42;
    if (brRadius > 1) {
      const brGrad: CanvasGradient = ctx.createRadialGradient(w * 0.92, h, 0, w * 0.92, h, brRadius);
      brGrad.addColorStop(0, 'rgba(255, 255, 255, 0.03)');
      brGrad.addColorStop(1, 'rgba(255, 255, 255, 0)');
      ctx.fillStyle = brGrad;
      ctx.fillRect(0, 0, w, h);
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Canvas(this.ctx)
        .width(this.overlayW)
        .height(this.overlayH)
        .borderRadius(this.cornerRadius)
        .clip(true)
        .hitTestBehavior(HitTestMode.None)
        .focusable(false)
        .onReady(() => {
          this.ready = true;
          this.drawHighlights();
        })
        .onAreaChange(() => {
          this.drawHighlights();
        })

      GlassRimStroke({
        strokeW: this.overlayW,
        strokeH: this.overlayH,
        cornerRadius: this.cornerRadius,
        strokeWidth: 1.25,
        stops: CC_SHEET_OPTICAL_RIM_STOPS,
      })
    }
    .width(this.overlayW)
    .height(this.overlayH)
    .hitTestBehavior(HitTestMode.None)
    .focusable(false)
  }
}

/**
 * Crisp 14x14 smartphone / phone-muted vector icon for the Stream-to-Phone slider,
 * matching Android `Icons.Rounded.Smartphone` / `Icons.Rounded.PhonelinkOff`.
 */
@ComponentV2
struct CcPhoneAudioIcon {
  @Param muted: boolean = false;
  @Param tint: string = '#E6FFFFFF';
  @Param iconSize: number = 14;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  @Monitor('muted', 'tint', 'iconSize')
  onPropsChange(): void {
    this.drawIcon();
  }

  private drawIcon(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.clearRect(0, 0, w, h);
    const cssColor: string = argbToCssRgba(this.tint);
    ctx.strokeStyle = cssColor;
    ctx.fillStyle = cssColor;
    ctx.lineWidth = 1.35;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';

    const pw: number = w * 0.56;
    const ph: number = h * 0.84;
    const x: number = (w - pw) * 0.5;
    const y: number = (h - ph) * 0.5;
    const r: number = 2.0;

    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.lineTo(x + pw - r, y);
    ctx.arc(x + pw - r, y + r, r, -Math.PI / 2, 0, false);
    ctx.lineTo(x + pw, y + ph - r);
    ctx.arc(x + pw - r, y + ph - r, r, 0, Math.PI / 2, false);
    ctx.lineTo(x + r, y + ph);
    ctx.arc(x + r, y + ph - r, r, Math.PI / 2, Math.PI, false);
    ctx.lineTo(x, y + r);
    ctx.arc(x + r, y + r, r, Math.PI, Math.PI * 1.5, false);
    ctx.closePath();
    ctx.stroke();

    // Small bottom speaker/home bar
    ctx.beginPath();
    ctx.moveTo(w * 0.42, y + ph - 2.1);
    ctx.lineTo(w * 0.58, y + ph - 2.1);
    ctx.stroke();

    if (this.muted) {
      ctx.beginPath();
      ctx.moveTo(w * 0.16, h * 0.18);
      ctx.lineTo(w * 0.84, h * 0.82);
      ctx.stroke();
    }
  }

  build() {
    Canvas(this.ctx)
      .width(this.iconSize)
      .height(this.iconSize)
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)
      .onReady(() => {
        this.ready = true;
        this.drawIcon();
      })
      .onAreaChange(() => {
        this.drawIcon();
      })
  }
}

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

      GlassRimStroke({
        strokeW: this.btnSize,
        strokeH: this.btnSize,
        cornerRadius: this.btnSize / 2,
        strokeWidth: 0.75,
        stops: CC_GLASS_RIM_STOPS,
      })
    }
    .width(this.btnSize)
    .height(this.btnSize)
    .borderRadius(RcRadii.pill)
    .backgroundColor('#1AFFFFFF')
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
  @Param titleAccessoryText: string = '';
  @Param secondaryActionText: string = '';
  @Param actionText: string = '';
  @Param actionEnabled: boolean = true;
  @Event onBack: () => void = () => {};
  @Event onClose: () => void = () => {};
  @Event onTitleAccessory: () => void = () => {};
  @Event onSecondaryAction: () => void = () => {};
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
        .border({ width: 0.5, color: '#1FFFFFFF' })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onHaptic();
          this.onBack();
        })

        Column()
          .width(0.75)
          .height(14)
          .backgroundColor('#26FFFFFF')

        Row({ space: 8 }) {
          Text(this.title)
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(DarkRcPalette.label)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)

          if (this.titleAccessoryText.length > 0) {
            Row() {
              Text(this.titleAccessoryText)
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(DarkRcPalette.label2)
                .maxLines(1)
            }
            .height(22)
            .padding({ left: 9, right: 9 })
            .borderRadius(RcRadii.pill)
            .backgroundColor('#14FFFFFF')
            .border({ width: 0.6, color: '#28FFFFFF', radius: RcRadii.pill })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.onHaptic();
              this.onTitleAccessory();
            })
          }
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)

        if (this.secondaryActionText.length > 0) {
          Row() {
            Text(this.secondaryActionText)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(DarkRcPalette.label)
              .maxLines(1)
          }
          .height(26)
          .padding({ left: 10, right: 10 })
          .borderRadius(RcRadii.pill)
          .backgroundColor('#17FFFFFF')
          .border({ width: 0.5, color: '#1FFFFFFF' })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.onHaptic();
            this.onSecondaryAction();
          })
        }

        if (this.actionText.length > 0) {
          Row() {
            Text(this.actionText)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(MobileUiTokens.capsuleToggleActiveInk)
              .maxLines(1)
          }
          .height(26)
          .padding({ left: 10, right: 10 })
          .borderRadius(RcRadii.pill)
          .backgroundColor(MobileUiTokens.capsuleToggleActiveFill)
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
  @Param tablet: boolean = false;
  @Event onTap: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Computed
  get orbSize(): number {
    return this.tablet ? CC.orbSizeTablet : (this.compact ? CC.orbSizeNarrow : CC.orbSize);
  }

  @Computed
  get iconSize(): number {
    return this.compact ? CC.orbIconSizeNarrow : CC.orbIconSize;
  }

  build() {
    Column({ space: 4 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.mediaIcon !== undefined) {
          Image(this.mediaIcon)
            .width(this.iconSize)
            .height(this.iconSize)
            .objectFit(ImageFit.Contain)
            .fillColor(this.active ? MobileUiTokens.capsuleToggleActiveInk : '#E6FFFFFF')
            .draggable(false)
        } else {
          SymbolGlyph(this.symbol)
            .fontSize(this.iconSize)
            .fontColor([this.active ? MobileUiTokens.capsuleToggleActiveInk : '#E6FFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }

        GlassRimStroke({
          strokeW: this.orbSize,
          strokeH: this.orbSize,
          cornerRadius: this.orbSize / 2,
          strokeWidth: 0.85,
          stops: this.active ? CC_WHITE_ACTIVE_RIM_STOPS : CC_GLASS_RIM_STOPS,
        })
      }
      .width(this.orbSize)
      .height(this.orbSize)
      .borderRadius(RcRadii.pill)
      .backgroundColor(this.active ? MobileUiTokens.capsuleToggleActiveFill : '#1BFFFFFF')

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
    .opacity(this.isEnabled ? 1 : 0.48)
    .onClick(() => {
      this.onHaptic();
      this.onTap();
    })
  }
}

@ComponentV2
struct CcSplitPill {
  @Param icon: Resource = RcSymbols.GAMEPAD;
  @Param title: string = '';
  @Param statusText: string = '';
  @Param active: boolean = false;
  @Param compact: boolean = false;
  @Param tablet: boolean = false;
  @Event onToggle: () => void = () => {};
  @Event onOpenSubpage: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private boxW: number = 0;
  @Local private boxH: number = 0;

  @Computed
  get pillHeight(): number {
    return this.tablet ? CC.splitPillHeightTablet : (this.compact ? CC.splitPillHeightNarrow : CC.splitPillHeight);
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Row() {
        Row({ space: 7 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.icon)
              .fontSize(15)
              .fontColor([this.active ? MobileUiTokens.capsuleToggleActiveInk : '#E6FFFFFF'])
              .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          }
          .width(this.compact ? 24 : 26)
          .height(this.compact ? 24 : 26)
          .borderRadius(RcRadii.pill)
          .backgroundColor(this.active ? '#17141519' : '#1FFFFFFF')

          Column({ space: 1 }) {
            Text(this.title)
              .fontSize(this.compact ? 11 : 11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.active ? MobileUiTokens.capsuleToggleActiveInk : '#F2FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Text(this.statusText)
              .fontSize(9.5)
              .fontColor(this.active ? '#B3141519' : '#8CFFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .height('100%')
        .padding({ left: 9, right: 4 })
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
      .width('100%')
      .height(this.pillHeight)
      .alignItems(VerticalAlign.Center)

      if (this.boxW > 0 && this.boxH > 0) {
        GlassRimStroke({
          strokeW: this.boxW,
          strokeH: this.boxH,
          cornerRadius: this.boxH / 2,
          strokeWidth: 0.85,
          stops: this.active ? CC_WHITE_ACTIVE_RIM_STOPS : CC_GLASS_RIM_STOPS,
        })
      }
    }
    .layoutWeight(1)
    .height(this.pillHeight)
    .borderRadius(RcRadii.pill)
    .clip(true)
    .backgroundColor(this.active ? MobileUiTokens.capsuleToggleActiveFill : '#1BFFFFFF')
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
      const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
      if (w > 0 && h > 0 && (Math.abs(w - this.boxW) > 0.5 || Math.abs(h - this.boxH) > 0.5)) {
        this.boxW = w;
        this.boxH = h;
      }
    })
  }
}

/**
 * Apple iOS 26 in-bar full-capsule volume slider:
 * - Zero circular thumb; full pill-rounded white fill on translucent dark track.
 * - Dual-layer inverted contrast (white text on dark track, dark ink #141519 on white fill).
 * - Tap left icon zone (<= 34vp) to toggle mute; horizontal drag (absX > absY * 1.15) to adjust 0..100%.
 * - Previews locally with commit=false on Move, commits with commit=true on Up/tap.
 */
@ComponentV2
struct CcCapsuleVolumeSlider {
  @Param label: string = '';
  @Param volume: number = 0;
  @Param active: boolean = true;
  @Param barHeight: number = 34;
  @Param mutedText: string = '静音';
  @Param activeIcon: Resource = RcSymbols.SPEAKER;
  @Param mutedIcon: Resource = RcSymbols.SPEAKER_MUTE;
  @Param isPhoneStream: boolean = false;
  @Event onToggleMute: () => void = () => {};
  @Param sessionToken: number = 0;
  @Event onEdit: (token: number, stage: string, value?: number) => void = () => {};
  private ownerToken: number = 0;
  aboutToAppear(): void {
    this.ownerToken = this.sessionToken;
    this.onEdit(this.ownerToken, 'begin');
  }
  aboutToDisappear(): void { this.onEdit(this.ownerToken, 'dispose'); }

  private setVolume(value: number, finish: boolean): void {
    this.onEdit(this.ownerToken, 'preview', value);
    if (finish) { this.onEdit(this.ownerToken, 'finish'); }
  }
  @Event onHaptic: () => void = () => {};

  @Local private trackWidth: number = 280;
  @Local private dragging: boolean = false;
  @Local private dragPct: number = 0;
  private downX: number = 0;
  private downY: number = 0;
  private claimed: boolean = false;
  private gestureRejected: boolean = false;
  private startedInMuteZone: boolean = false;
  private lastEmittedVol: number = -1;

  @Computed
  get effectivePct(): number {
    if (this.dragging) {
      return clampVal(Math.round(this.dragPct), 0, 100);
    }
    if (!this.active || this.volume <= 0) {
      return 0;
    }
    return clampVal(Math.round(this.volume), 0, 100);
  }

  @Computed
  get isNowActive(): boolean {
    return this.dragging ? this.dragPct > 0 : (this.active && this.volume > 0);
  }

  @Computed
  get valueDisplay(): string {
    if (!this.isNowActive) {
      return this.mutedText;
    }
    return `${this.effectivePct}%`;
  }

  private pctFromX(localX: number): number {
    const w: number = this.trackWidth > 0 ? this.trackWidth : 280;
    return Math.round(clampVal((localX / w) * 100, 0, 100));
  }

  @Builder
  private buildLabelLayer(iconColor: string, labelColor: string, valueColor: string): void {
    Row({ space: 8 }) {
      if (this.isPhoneStream) {
        CcPhoneAudioIcon({
          muted: !this.isNowActive,
          tint: iconColor,
          iconSize: 14,
        })
      } else {
        SymbolGlyph(this.isNowActive ? this.activeIcon : this.mutedIcon)
          .fontSize(14)
          .fontColor([iconColor])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }

      Text(this.label)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(labelColor)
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
      // Base layer: light text on dark glass track (coral tint on icon & value when muted)
      this.buildLabelLayer(
        this.isNowActive ? '#E6FFFFFF' : CC_MUTED_CORAL,
        '#E6FFFFFF',
        this.isNowActive ? '#E6FFFFFF' : CC_MUTED_CORAL,
      )

      // Fill layer: pure white pill clipped to effectivePct% with inverted dark ink
      if (this.effectivePct > 0) {
        Row() {
          this.buildLabelLayer(MobileUiTokens.capsuleToggleActiveInk, MobileUiTokens.capsuleToggleActiveInk, '#B3141519')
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
    .border({ width: 0.5, color: CC_TRACK_RIM })
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
      if (w > 10 && Math.abs(w - this.trackWidth) > 0.5) {
        this.trackWidth = w;
      }
    })
    .onTouch((event: TouchEvent) => {
      const pt: TouchObject | null =
        event.changedTouches.length > 0
          ? event.changedTouches[0]
          : (event.touches.length > 0 ? event.touches[0] : null);
      if (pt === null) {
        return;
      }
      if (event.type === TouchType.Down) {
        this.downX = pt.x;
        this.downY = pt.y;
        this.claimed = false;
        this.gestureRejected = false;
        this.startedInMuteZone = pt.x <= 34;
        this.lastEmittedVol = this.effectivePct;
      } else if (event.type === TouchType.Move) {
        if (this.gestureRejected) {
          return;
        }
        if (!this.claimed) {
          const dx: number = Math.abs(pt.x - this.downX);
          const dy: number = Math.abs(pt.y - this.downY);
          if (dx > 4 || dy > 4) {
            if (dx > dy * 1.15) {
              this.claimed = true;
              this.dragging = true;
              event.stopPropagation();
              const pct: number = this.pctFromX(pt.x);
              this.dragPct = pct;
              this.lastEmittedVol = pct;
              this.onHaptic();
              this.setVolume(pct, false);
            } else {
              this.gestureRejected = true;
            }
          }
        } else {
          event.stopPropagation();
          const pct: number = this.pctFromX(pt.x);
          this.dragPct = pct;
          if (pct !== this.lastEmittedVol) {
            this.lastEmittedVol = pct;
            this.setVolume(pct, false);
          }
        }
      } else if (event.type === TouchType.Up) {
        if (this.claimed) {
          event.stopPropagation();
          const pct: number = this.pctFromX(pt.x);
          this.dragPct = pct;
          this.dragging = false;
          this.claimed = false;
          this.gestureRejected = false;
          this.lastEmittedVol = -1;
          this.setVolume(pct, true);
        } else if (!this.gestureRejected) {
          event.stopPropagation();
          if (this.startedInMuteZone) {
            this.onHaptic();
            this.onToggleMute();
          } else {
            const pct: number = this.pctFromX(pt.x);
            this.onHaptic();
            this.setVolume(pct, true);
          }
          this.lastEmittedVol = -1;
        } else {
          this.gestureRejected = false;
          this.lastEmittedVol = -1;
        }
      } else if (event.type === TouchType.Cancel) {
        if (this.claimed) {
          const finalPct: number = this.dragPct;
          this.dragging = false;
          this.claimed = false;
          this.setVolume(finalPct, true);
        }
        this.gestureRejected = false;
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
  @Param compact: boolean = false;
  @Param fillHeight: boolean = false;
  @Param minRowHeight: number = CC.navRowMinHeight;
  @Event onTap: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Row({ space: this.compact ? CC.navItemGapNarrow : CC.navItemGap }) {
      if (this.icon !== undefined) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.icon)
            .fontSize(CC.navIconSize)
            .fontColor(['#E6FFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(this.compact ? CC.navIconBgSizeNarrow : CC.navIconBgSize)
        .height(this.compact ? CC.navIconBgSizeNarrow : CC.navIconBgSize)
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
    .height(this.fillHeight ? '100%' : 'auto')
    .constraintSize(this.fillHeight ? undefined : { minHeight: this.minRowHeight })
    .padding({ left: this.compact ? CC.navRowPadHNarrow : CC.navRowPadH, right: this.compact ? CC.navRowPadHNarrow : CC.navRowPadH })
    .alignItems(VerticalAlign.Center)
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
  @Param lockedBadge: string = '';
  @Event onCheckedChange: (next: boolean) => void = () => {};
  @Event onDisabledTap: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text(this.title)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isEnabled ? DarkRcPalette.label : DarkRcPalette.label3)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)

          if (this.lockedBadge.length > 0) {
            StatusBadge({
              text: this.lockedBadge,
              tone: 'neutral',
              compact: true,
              showDot: false,
              darkOverlay: true,
            })
          }
        }
        .alignItems(VerticalAlign.Center)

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
    .onClick(() => {
      if (!this.isEnabled) {
        this.onDisabledTap();
      }
    })
  }
}

@ComponentV2
struct CcSegmentedBar {
  @Param options: SegOption[] = [];
  @Param selectedKey: string = '';
  @Param isEnabled: boolean = true;
  @Event onSelect: (key: string) => void = () => {};
  @Event onDisabledTap: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private trackWidth: number = 0;

  @Computed
  get selectedIndex(): number {
    for (let i = 0; i < this.options.length; i++) {
      if (this.options[i].key === this.selectedKey) {
        return i;
      }
    }
    return 0;
  }

  @Computed
  get segWidth(): number {
    if (this.trackWidth <= 6 || this.options.length === 0) {
      return 0;
    }
    return (this.trackWidth - 6) / this.options.length;
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      if (this.segWidth > 0 && this.options.length > 0) {
        Column()
          .width(this.segWidth)
          .height(24)
          .borderRadius(RcRadii.pill)
          .backgroundColor(MobileUiTokens.capsuleToggleActiveFill)
          .translate({ x: this.selectedIndex * this.segWidth, y: 0 })
          .animation({ duration: 220, curve: Curve.FastOutSlowIn })
          .hitTestBehavior(HitTestMode.None)
          .focusable(false)
      }

      Row() {
        ForEach(this.options, (opt: SegOption) => {
          Stack({ alignContent: Alignment.Center }) {
            Text(opt.label)
              .fontSize(11.5)
              .fontWeight(this.selectedKey === opt.key ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.selectedKey === opt.key ? MobileUiTokens.capsuleToggleActiveInk : '#C7FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .height(24)
          .borderRadius(RcRadii.pill)
          .backgroundColor(this.segWidth <= 0 && this.selectedKey === opt.key ? MobileUiTokens.capsuleToggleActiveFill : Color.Transparent)
          .opacity(opt.disabled === true ? 0.38 : 1)
          .onClick(() => {
            if (!this.isEnabled) {
              this.onDisabledTap();
              return;
            }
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
      .height(24)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(30)
    .padding(3)
    .borderRadius(RcRadii.pill)
    .backgroundColor(DarkRcPalette.segTrack)
    .border({ width: 0.5, color: CC_TRACK_RIM })
    .opacity(this.isEnabled ? 1 : 0.48)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
      if (w > 10 && Math.abs(w - this.trackWidth) > 0.5) {
        this.trackWidth = w;
      }
    })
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
  @Event onValueChangeFinished: () => void = () => {};

  @Local private trackWidth: number = 220;
  private downX: number = 0;
  private downY: number = 0;
  private claimed: boolean = false;
  private gestureRejected: boolean = false;
  private lastEmitted: number = Number.NaN;

  @Computed
  get fillPct(): number {
    const span: number = Math.max(0.0001, this.maxVal - this.minVal);
    return clampVal(((this.value - this.minVal) / span) * 100, 0, 100);
  }

  private emitFromX(localX: number): void {
    const w: number = this.trackWidth > 0 ? this.trackWidth : 220;
    const norm: number = clampVal(localX / w, 0, 1);
    const raw: number = this.minVal + norm * (this.maxVal - this.minVal);
    const step: number = this.stepVal > 0 ? this.stepVal : 1;
    const snapped: number = clampVal(
      this.minVal + Math.round((raw - this.minVal) / step) * step,
      this.minVal,
      this.maxVal,
    );
    if (snapped !== this.lastEmitted) {
      this.lastEmitted = snapped;
      this.onValueChange(snapped);
    }
  }

  build() {
    Column({ space: 5 }) {
      Row() {
        Text(this.label)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isEnabled ? DarkRcPalette.label : DarkRcPalette.label3)
        Blank()
        Text(this.valueText)
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(DarkRcPalette.label2)
          .fontFamily('monospace')
      }
      .width('100%')

      Stack({ alignContent: Alignment.Start }) {
        if (this.fillPct > 0) {
          Column()
            .width(`${this.fillPct}%`)
            .height(20)
            .borderRadius(RcRadii.pill)
            .backgroundColor('#FFFFFFFF')
            .hitTestBehavior(HitTestMode.None)
            .focusable(false)
        }
      }
      .width('100%')
      .height(20)
      .borderRadius(RcRadii.pill)
      .clip(true)
      .backgroundColor('#61000000')
      .border({ width: 0.5, color: CC_TRACK_RIM })
      .enabled(this.isEnabled)
      .opacity(this.isEnabled ? 1 : 0.45)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
        if (w > 10 && Math.abs(w - this.trackWidth) > 0.5) {
          this.trackWidth = w;
        }
      })
      .onTouch((event: TouchEvent) => {
        if (!this.isEnabled) {
          return;
        }
        const pt: TouchObject | null =
          event.changedTouches.length > 0
            ? event.changedTouches[0]
            : (event.touches.length > 0 ? event.touches[0] : null);
        if (pt === null) {
          return;
        }
        if (event.type === TouchType.Down) {
          this.downX = pt.x;
          this.downY = pt.y;
          this.claimed = false;
          this.gestureRejected = false;
          this.lastEmitted = this.value;
        } else if (event.type === TouchType.Move) {
          if (this.gestureRejected) {
            return;
          }
          if (!this.claimed) {
            const dx: number = Math.abs(pt.x - this.downX);
            const dy: number = Math.abs(pt.y - this.downY);
            if (dx >= 4 || dy >= 4) {
              if (dx > dy * 1.2) {
                this.claimed = true;
                event.stopPropagation();
                this.emitFromX(pt.x);
              } else {
                this.gestureRejected = true;
              }
            }
          } else {
            event.stopPropagation();
            this.emitFromX(pt.x);
          }
        } else if (event.type === TouchType.Up) {
          if (this.claimed) {
            event.stopPropagation();
            this.emitFromX(pt.x);
            this.onValueChangeFinished();
          } else if (!this.gestureRejected) {
            event.stopPropagation();
            this.emitFromX(pt.x);
            this.onValueChangeFinished();
          }
          this.claimed = false;
          this.gestureRejected = false;
          this.lastEmitted = Number.NaN;
        } else if (event.type === TouchType.Cancel) {
          if (this.claimed) {
            this.onValueChangeFinished();
          }
          this.claimed = false;
          this.gestureRejected = false;
          this.lastEmitted = Number.NaN;
        }
      })
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 3, bottom: 3 })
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
  @Param page: ControlCenterPage = ControlCenterPage.Root;
  @Param backdrop: GlassBackdrop | undefined = undefined;

  // Session & host metadata
  @Param deviceName: string = '';
  @Param vpnDegraded: boolean = false;
  @Param sessionPaused: boolean = false;
  @Param hostMac: boolean = false;
  @Param hostLinux: boolean = false;
  @Param touchMode: TouchMode = TouchMode.Trackpad;
  @Param nativeMultiTouch: boolean = false;
  @Param scrollSpeedPct: number = 100;
  @Param trackpadSensitivityPct: number = 100;
  @Param hostSupportsMultiTouch: boolean = false;
  @Param hasOwnRelay: boolean = false;
  @Param edgeAutoHide: boolean = true;
  @Param canCaptureMouse: boolean = false;
  @Param gameMouseActive: boolean = false;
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
  @Param yuv444: boolean = false;
  @Param audio: AudioState = new AudioState();

  // Security & Privacy
  @Param privacyScreen: boolean = false;
  @Param privacyPhysical: boolean = false;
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
  @Param gamepadDriverError: string = '';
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
  @Event onPageChange: (page: ControlCenterPage) => void = () => {};
  @Event onDisconnect: () => void = () => {};
  @Event onSelectMonitor: (index: number) => void = () => {};
  @Event onSetMonitorDpi: (monitorId: string, dpiPercent: number) => void = () => {};
  @Event onSetRememberMonitorDpi: (remember: boolean) => void = () => {};
  @Event onOpenCreateDisplay: () => void = () => {};
  @Event onCloseVirtualDisplay: (slot: number) => void = () => {};
  @Event onInstallVirtualDriver: () => void = () => {};
  @Event onUpdateQuality: (next: QualityPrefs) => void = () => {};
  @Event onSetYuv444: (enabled: boolean) => void = () => {};
  @Event onSetRelayOnly: (relayOnly: boolean) => void = () => {};
  @Event onSetShowStatsHud: (show: boolean) => void = () => {};
  @Event onToggleAudioEnabled: () => void = () => {};
  @Param sessionToken: number = 0;
  @Event onVolumeEdit: (token: number, control: string, stage: string, value?: number) => void = () => {};
  @Event onToggleHostAudioMute: () => void = () => {};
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
  @Event onSetScrollSpeedPct: (pct: number) => void = () => {};
  @Event onSetTrackpadSensitivityPct: (pct: number) => void = () => {};
  @Event onSetEdgeAutoHide: (enabled: boolean) => void = () => {};
  @Event onSetClipboardSyncEnabled: (enabled: boolean) => void = () => {};
  @Event onSendFile: () => void = () => {};
  @Event onOpenFileFolder: () => void = () => {};
  @Event onOpenRemoteFileFolder: () => void = () => {};
  @Event onCancelFileTransfer: (jobId: string) => void = () => {};
  @Event onRetryFileTransfer: (jobId: string) => void = () => {};
  @Event onDismissFileTransfer: (jobId: string) => void = () => {};
  @Event onCaptureMouse: () => void = () => {};
  @Event onToggleGameMouse: (() => void) | undefined = undefined;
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
  @Event onCreateKbmProfile: (name: string) => void = () => {};
  @Event onDuplicateKbmProfile: (id: string) => void = () => {};
  @Event onRenameKbmProfile: (id: string, name: string) => void = () => {};
  @Event onDeleteKbmProfile: (id: string) => boolean = () => false;
  @Event onUndoDeleteKbmProfile: () => boolean = () => false;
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

  @Local private localYuv444: boolean = false;
  @Local private sheetBoxW: number = 0;
  @Local private sheetBoxH: number = 0;
  @Local private dualLeftHeight: number = 0;
  private lastRumblePreviewMs: number = 0;
  private readonly env: WindowEnvStore = windowEnv;
  private readonly stats: LiveStatsStore = liveStatsStore;

  @Monitor('yuv444')
  onYuv444Changed(): void {
    this.localYuv444 = this.yuv444;
  }

  aboutToAppear(): void {
    this.localYuv444 = this.yuv444;
  }

  @Computed
  get availW(): number {
    return this.env.windowWidthVp - 2 * Math.max(this.env.safeLeft, this.env.safeRight);
  }

  @Computed
  get availH(): number {
    return Math.max(220, this.env.windowHeightVp - this.env.safeTop - this.env.safeBottom);
  }

  @Computed
  get isNarrow(): boolean {
    return this.availW < 390;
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
    return Math.min(Math.max(0, this.availW - 24), 420);
  }

  @Computed
  get sheetMaxHeight(): number {
    if (this.isDualColumn) {
      return Math.min(this.availH - 24, CC.dualMaxHeight);
    }
    return Math.min(this.availH - 36, CC.singleMaxHeight);
  }

  @Computed
  get sheetPadTop(): number {
    if (this.isTabletTier) {
      return 15;
    }
    return this.isNarrow ? 11 : 12;
  }

  @Computed
  get sheetPadBottom(): number {
    if (this.isTabletTier) {
      return 16;
    }
    return this.isNarrow ? 12 : 13;
  }

  @Computed
  get sheetPadH(): number {
    if (this.isTabletTier) {
      return 18;
    }
    return this.isNarrow ? 11 : 16;
  }

  @Computed
  get sheetCornerRadius(): number {
    if (this.isTabletTier) {
      return 30;
    }
    if (this.availW < 390) {
      return 26;
    }
    return 28;
  }

  @Computed
  get streamBitrateLabel(): string {
    const kbps: number = this.stats.kbps;
    if (kbps <= 0) {
      return '—';
    }
    return kbps < 1000 ? `${kbps} kbps` : `${(kbps / 1000).toFixed(1)} Mbps`;
  }

  @Computed
  get showVpnDegradeHint(): boolean {
    if (!this.vpnDegraded) {
      return false;
    }
    const pk: string = this.stats.pathKind;
    return this.sessionPaused || pk === 'public' || (pk === 'relay' && this.stats.rttMs >= 150);
  }

  @Computed
  get resolvedDeviceTitle(): string {
    const trimmed: string = this.deviceName.trim();
    if (trimmed.length > 0) {
      return trimmed;
    }
    return !this.env.isChinese ? 'Computer' : '电脑';
  }

  @Computed
  get activeMonitor(): MonitorInfo | null {
    return this.monitors.find((m: MonitorInfo): boolean => m.index === this.currentMonitorIndex) ?? this.monitors[0] ?? null;
  }

  @Computed
  get virtualDisplayCount(): number { return this.monitors.filter((m: MonitorInfo): boolean => m.isVirtual).length; }

  @Computed
  get canCreateVirtualDisplay(): boolean {
    return !this.sessionPaused && this.virtualDisplayCount < MAX_VIRTUAL_DISPLAYS;
  }

  @Computed
  get canUseNativeMultiTouch(): boolean {
    return !this.hostMac && this.touchMode === TouchMode.Direct && this.hostSupportsMultiTouch;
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

  private liveRouteLabel(): string {
    const zh: boolean = this.env.isChinese;
    const pk: string = this.stats.pathKind;
    if (pk === 'direct') {
      return Texts.devicesStatusDirect(zh);
    }
    if (pk === 'relay') {
      return Texts.devicesStatusRelay(zh);
    }
    if (pk === 'public') {
      return !zh ? 'Trying direct' : '等待直连';
    }
    return this.quality.relayOnly ? Texts.devicesStatusRelay(zh) : Texts.devicesStatusDirect(zh);
  }

  private qualitySummary(): string {
    const zh: boolean = this.env.isChinese;
    const resText: string =
      this.quality.resPreset === 0
        ? Texts.sessionFsAuto(zh)
        : (this.quality.resPreset === 1 ? Texts.sessionFsNative(zh) : `${this.quality.resPreset}p`);
    const fpsText: string = this.quality.fpsPreset === 0 ? Texts.sessionFsAuto(zh) : `${this.quality.fpsPreset}fps`;
    const routeText: string = this.liveRouteLabel();
    return `${routeText} · ${resText} · ${fpsText}`;
  }

  private liveTransferJob(jobId: string, fallback: TransferJobSnapshot): TransferJobSnapshot {
    for (let i = 0; i < this.fileTransfers.length; i++) {
      if (this.fileTransfers[i].jobId === jobId) {
        return this.fileTransfers[i];
      }
    }
    return fallback;
  }

  private audioRateLabel(): string {
    const hz: number = this.audio.activeRateHz;
    if (hz <= 0) {
      return '—';
    }
    if (hz % 1000 === 0) {
      return `${hz / 1000} kHz`;
    }
    return `${(hz / 1000).toFixed(1)} kHz`;
  }

  private fileTransferSummary(): string {
    const activeCount = this.fileTransfers.filter((job: TransferJobSnapshot): boolean => isTransferActive(job.phase)).length;
    const firstActivePct = activeCount > 0 ? transferProgressPercent(this.fileTransfers[0]) : 0;
    if (activeCount > 0) {
      return !this.env.isChinese
        ? `${activeCount} transferring · ${firstActivePct}%`
        : `${activeCount} 项传输中 · ${firstActivePct}%`;
    }
    if (this.fileTransfers.length > 0) {
      return !this.env.isChinese
        ? `${this.fileTransfers.length} transfer records`
        : `共 ${this.fileTransfers.length} 条传输记录`;
    }
    return !this.env.isChinese ? 'Send files & view progress' : '传输文件与查看进度';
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
      p.tapTextAutoIme === d.tapTextAutoIme &&
      p.capsuleSize === d.capsuleSize &&
      p.glassTranslucency === d.glassTranslucency &&
      p.glassBlur === d.glassBlur &&
      this.scrollSpeedPct === 100 &&
      this.trackpadSensitivityPct === 100;
  }

  private transferMetaText(job: TransferJobSnapshot): string {
    if (job.progressLine.length > 0) {
      return job.progressLine;
    }
    if (job.phase === 'Failed') {
      return job.errorMessage !== null && job.errorMessage.length > 0
        ? job.errorMessage
        : (!this.env.isChinese ? 'Transfer failed' : '传输失败');
    }
    if (job.phase === 'Cancelled') {
      return !this.env.isChinese ? 'Transfer canceled' : '传输已取消';
    }
    if (job.phase === 'Completed') {
      const sizeStr: string = job.bytesTotal > 0 ? formatFileSize(job.bytesTotal) : '';
      const dirInfo: string = job.direction === 'Receive' && job.savedDir !== null && job.savedDir.length > 0
        ? job.savedDir
        : (!this.env.isChinese ? `Sent to ${this.resolvedDeviceTitle}` : `已送达 ${this.resolvedDeviceTitle}`);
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
    CcGlassRimCard({
      cornerRadius: RcRadii.pill,
      strokeWidth: 0.75,
      useCardGradient: false,
      fillColor: '#16FFFFFF',
      fillWidth: !this.isDualColumn,
    }) {
      Row({ space: 4 }) {
        Scroll() {
          Row({ space: 4 }) {
            if (this.monitors.length === 0) {
              Text(Texts.displayVdNoDisplayTitle(this.env.isChinese))
                .fontSize(11)
                .fontColor(DarkRcPalette.label3)
                .maxLines(1)
                .padding({ left: 8, right: 8 })
            } else {
              ForEach(this.monitors.slice(), (mon: MonitorInfo, idx: number) => {
                Row() {
                  Text(monitorTitleAt(this.env.isChinese, this.monitors, idx))
                    .fontSize(11)
                    .fontWeight(mon.index === this.currentMonitorIndex ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(mon.index === this.currentMonitorIndex ? MobileUiTokens.capsuleToggleActiveInk : '#E0FFFFFF')
                    .maxLines(1)
                }
                .height(24)
                .padding({ left: 10, right: 10 })
                .borderRadius(RcRadii.pill)
                .backgroundColor(mon.index === this.currentMonitorIndex ? MobileUiTokens.capsuleToggleActiveFill : Color.Transparent)
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  if (mon.index !== this.currentMonitorIndex) {
                    this.onHaptic();
                    this.onSelectMonitor(mon.index);
                  }
                })
              }, (mon: MonitorInfo, idx: number) => `top_mon_${mon.index}_${mon.id}_v${virtualMonitorOrdinal(this.monitors, idx)}`)
            }

            if (!this.hostMac || this.vdriverStatus === VDRIVER_INSTALLED) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(RcSymbols.PLUS)
                  .fontSize(13)
                  .fontColor(['#FFFFFFFF'])
                  .renderingStrategy(SymbolRenderingStrategy.SINGLE)
              }
              .width(24)
              .height(24)
              .borderRadius(RcRadii.pill)
              .backgroundColor('#1AFFFFFF')
              .opacity(this.canCreateVirtualDisplay ? 1 : 0.42)
              .enabled(this.canCreateVirtualDisplay)
              .accessibilityText(Texts.displayCreateVirtualDisplay(this.env.isChinese))
              .onClick(() => {
                if (this.canCreateVirtualDisplay) {
                  this.onHaptic();
                  this.onDismiss();
                  this.onOpenCreateDisplay();
                }
              })
            }
          }
          .alignItems(VerticalAlign.Center)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.Start)
        .layoutWeight(this.isDualColumn ? 0 : 1)
        .constraintSize(this.isDualColumn ? { maxWidth: this.isTabletTier ? 340 : 220 } : {})

        // Pinned Manage button outside horizontal Scroll
        Row({ space: 2 }) {
          Text(Texts.sessionFsManage(this.env.isChinese))
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#D1FFFFFF')
            .maxLines(1)
          SymbolGlyph(RcSymbols.CHEVRON_RIGHT)
            .fontSize(12)
            .fontColor(['#99FFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .height(24)
        .padding({ left: 8, right: 6 })
        .borderRadius(RcRadii.pill)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onHaptic();
          this.onPageChange(ControlCenterPage.Display);
        })
      }
      .width(this.isDualColumn ? 'auto' : '100%')
      .padding({ left: 2, right: 4, top: 2, bottom: 2 })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private buildRootHeader(): void {
    Column({ space: this.isDualColumn ? 6 : 8 }) {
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
            .textAlign(TextAlign.End)
            .constraintSize({ minWidth: 50 })
            .maxLines(1)

          Text('·')
            .fontSize(11)
            .fontColor(DarkRcPalette.label3)

          Text(`${this.stats.rttMs} ms`)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(PING_GREEN)
            .fontFamily('monospace')
            .textAlign(TextAlign.Start)
            .constraintSize({ minWidth: 46 })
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
          accessibilityLabel: Texts.commonClose(this.env.isChinese),
          onTap: () => this.onDismiss(),
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
      .height(30)
      .alignItems(VerticalAlign.Center)

      if (!this.isDualColumn) {
        Row() {
          this.buildMonitorPillStrip()
        }
        .width('100%')
        this.buildVpnDegradeHint()
      }
    }
    .width('100%')
  }

  @Builder
  private buildVpnDegradeHint(): void {
    if (this.showVpnDegradeHint) {
      Row() {
        Text(Texts.sessionFsVpnDegradeHint(this.env.isChinese))
          .fontSize(10.5)
          .lineHeight(14)
          .fontColor(CC_WARN)
          .width('100%')
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(12)
      .backgroundColor('#24FFD166')
      .border({ width: 0.5, color: '#57FFD166' })
    }
  }

  @Builder
  private buildQuickControls(): void {
    Column({ space: this.isTabletTier ? CC.orbToPillsGapTablet : (this.isDualColumn ? CC.orbToPillsGapDual : CC.orbToPillsGap) }) {
      // 1. 5-Orb Quick Toggles
      Row({ space: CC.orbGap }) {
        CcOrbButton({
          symbol: RcSymbols.EYE_SLASH,
          label: !this.env.isChinese ? 'Privacy' : '隐私屏',
          sublabel: (this.pendingPrivacy !== null ? this.pendingPrivacy : this.privacyScreen)
            ? Texts.sessionFsStateOn(this.env.isChinese)
            : Texts.sessionFsStateOff(this.env.isChinese),
          active: this.pendingPrivacy !== null ? this.pendingPrivacy : this.privacyScreen,
          isEnabled: this.privacyAllowed && this.pendingPrivacy === null,
          compact: this.isNarrow,
          tablet: this.isTabletTier,
          onTap: () => {
            if (this.privacyAllowed && this.pendingPrivacy === null) {
              this.onSetPrivacyScreen(!this.privacyScreen);
            } else if (!this.privacyAllowed) {
              this.onShowToast(Texts.securityPrivacyNoPerm(this.env.isChinese));
            }
          },
          onHaptic: () => this.onHaptic(),
        })

        CcOrbButton({
          mediaIcon: RcMediaIcons.MOUSE,
          label: !this.env.isChinese ? 'Game Mouse' : '游戏鼠标',
          sublabel: this.gameMouseActive ? Texts.sessionFsStateOn(this.env.isChinese) : Texts.sessionFsStateOff(this.env.isChinese),
          active: this.gameMouseActive,
          isEnabled: this.canCaptureMouse || this.gameMouseActive || this.onToggleGameMouse !== undefined,
          compact: this.isNarrow,
          tablet: this.isTabletTier,
          onTap: () => {
            if (this.onToggleGameMouse !== undefined) {
              this.onToggleGameMouse();
            } else if (this.canCaptureMouse) {
              this.onDismiss();
              this.onCaptureMouse();
            } else {
              this.onShowToast(
                !this.env.isChinese
                  ? 'Game mouse capture is unavailable on this device'
                  : '当前设备暂不支持游戏鼠标独占捕获',
              );
            }
          },
          onHaptic: () => this.onHaptic(),
        })

        CcOrbButton({
          symbol: RcSymbols.TEXT_CLIPBOARD,
          label: Texts.sessionCcClipboard(this.env.isChinese),
          sublabel: this.clipboardSyncEnabled ? Texts.sessionFsStateOn(this.env.isChinese) : Texts.sessionFsStateOff(this.env.isChinese),
          active: this.clipboardSyncEnabled,
          isEnabled: true,
          compact: this.isNarrow,
          tablet: this.isTabletTier,
          onTap: () => this.onSetClipboardSyncEnabled(!this.clipboardSyncEnabled),
          onHaptic: () => this.onHaptic(),
        })

        CcOrbButton({
          symbol: RcSymbols.TOUCHPAD,
          label: Texts.sessionCcNativeTouch(this.env.isChinese),
          sublabel: (this.canUseNativeMultiTouch && this.nativeMultiTouch)
            ? Texts.sessionFsStateOn(this.env.isChinese)
            : Texts.sessionFsStateOff(this.env.isChinese),
          active: this.canUseNativeMultiTouch && this.nativeMultiTouch,
          isEnabled: this.canUseNativeMultiTouch,
          compact: this.isNarrow,
          tablet: this.isTabletTier,
          onTap: () => {
            if (this.canUseNativeMultiTouch) {
              this.onSetNativeMultiTouch(!this.nativeMultiTouch);
            } else {
              const hint: string = this.hostMac
                ? (!this.env.isChinese ? 'Unavailable on Mac host' : 'Mac 被控端暂不支持原生多点触控')
                : (this.touchMode !== TouchMode.Direct
                  ? (!this.env.isChinese ? 'Switch to Direct mode first' : '请先切换到直触模式')
                  : (!this.env.isChinese ? 'Host does not support native multi-touch' : '需要支持此功能的 Windows 被控端'));
              this.onShowToast(hint);
            }
          },
          onHaptic: () => this.onHaptic(),
        })

        CcOrbButton({
          symbol: RcSymbols.CLOSE_SIDEBAR,
          label: !this.env.isChinese ? 'Edge Hide' : '胶囊缩光条',
          sublabel: this.edgeAutoHide ? Texts.sessionFsStateOn(this.env.isChinese) : Texts.sessionFsStateOff(this.env.isChinese),
          active: this.edgeAutoHide,
          isEnabled: true,
          compact: this.isNarrow,
          tablet: this.isTabletTier,
          onTap: () => this.onSetEdgeAutoHide(!this.edgeAutoHide),
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      // 2. Two Split Pills: Virtual Gamepad (non-Mac) + Virtual KBM
      Row({ space: CC.splitPillGap }) {
        if (!this.hostMac) {
          CcSplitPill({
            icon: RcSymbols.GAMEPAD,
            title: !this.env.isChinese ? 'Gamepad' : '虚拟手柄',
            statusText: this.virtualGamepadOpen ? Texts.sessionFsStateOn(this.env.isChinese) : Texts.sessionFsStateOff(this.env.isChinese),
            active: this.virtualGamepadOpen,
            compact: this.isNarrow,
            tablet: this.isTabletTier,
            onToggle: () => this.onSetVirtualGamepadOpen(!this.virtualGamepadOpen),
            onOpenSubpage: () => {
              this.onPageChange(ControlCenterPage.Gamepad);
            },
            onHaptic: () => this.onHaptic(),
          })
        }

        CcSplitPill({
          icon: RcSymbols.KEYBOARD,
          title: Texts.kbmTitle(this.env.isChinese),
          statusText: this.virtualKbmOpen ? Texts.sessionFsStateOn(this.env.isChinese) : Texts.sessionFsStateOff(this.env.isChinese),
          active: this.virtualKbmOpen,
          compact: this.isNarrow,
          tablet: this.isTabletTier,
          onToggle: () => this.onSetVirtualKbmOpen(!this.virtualKbmOpen),
          onOpenSubpage: () => {
            this.onPageChange(ControlCenterPage.KeyboardMouse);
          },
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  private buildLeftColumnContent(): void {
    Column({ space: this.isTabletTier ? CC.pillsToAudioGapTablet : (this.isDualColumn ? CC.pillsToAudioGapDual : CC.pillsToAudioGap) }) {
      this.buildQuickControls()

      // 3. Compact 22vp Volume Glass Card with 2 in-bar full-capsule sliders
      Column() {
        CcGlassRimCard({
          cornerRadius: 22,
          strokeWidth: 0.75,
          fillHeight: false,
        }) {
          Column({ space: CC.audioCardGap }) {
            CcSubHeaderLinkRow({
              leftText: Texts.audioFsAudio(this.env.isChinese),
              rightText: this.audio.statusSummary,
              onRightClick: () => {
                this.onPageChange(ControlCenterPage.Audio);
              },
              onHaptic: () => this.onHaptic(),
            })

            CcCapsuleVolumeSlider({
              label: Texts.audioFsHostSpeaker(this.env.isChinese),
              volume: this.audio.displayHostVolume,
              active: this.audio.displayHostVolume > 0,
              barHeight: this.isTabletTier ? CC.sliderHeightTablet : CC.sliderHeight,
              mutedText: !this.env.isChinese ? 'Muted' : '静音',
              activeIcon: RcSymbols.SPEAKER,
              mutedIcon: RcSymbols.SPEAKER_MUTE,
              onToggleMute: () => this.onToggleHostAudioMute(),
              sessionToken: this.sessionToken,
              onEdit: (token: number, stage: string, value?: number) => this.onVolumeEdit(token, 'host_volume', stage, value),
              onHaptic: () => this.onHaptic(),
            })

            CcCapsuleVolumeSlider({
              label: Texts.audioFsStreamToPhone(this.env.isChinese),
              volume: this.audio.displayVolume,
              active: this.audio.enabled && this.audio.volume > 0,
              barHeight: this.isTabletTier ? CC.sliderHeightTablet : CC.sliderHeight,
              mutedText: !this.env.isChinese ? 'Muted' : '静音',
              isPhoneStream: true,
              onToggleMute: () => this.onToggleAudioEnabled(),
              sessionToken: this.sessionToken,
              onEdit: (token: number, stage: string, value?: number) => this.onVolumeEdit(token, 'volume', stage, value),
              onHaptic: () => this.onHaptic(),
            })
          }
          .width('100%')
          .height('auto')
          .justifyContent(FlexAlign.Start)
          .padding({ left: 12, right: 12, top: this.isTabletTier ? 14 : 13, bottom: this.isTabletTier ? 15 : 14 })
        }
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  private buildNavDivider(): void {
    HairlineDivider({
      darkOverlay: true,
      insetStart: this.isNarrow ? CC.navHairlineStartNarrow : CC.navHairlineStart,
      insetEnd: this.isNarrow ? CC.navHairlineEndNarrow : CC.navHairlineEnd,
    })
  }

  @Computed
  get dualSettingsRowHeight(): number {
    if (!this.isDualColumn || this.dualLeftHeight <= 0) {
      return CC.navRowMinHeight;
    }
    const rowCount: number = MobileUiTokens.controlCenterMenuOrder.length;
    if (rowCount <= 0) {
      return CC.navRowMinHeight;
    }
    const cardGap: number = this.isTabletTier ? CC.cardGapTablet : CC.cardGap;
    const fileCardH: number = this.isTabletTier ? 58 : 56;
    const dividersH: number = Math.max(0, rowCount - 1) * 0.5;
    return Math.max(CC.navRowMinHeight, (this.dualLeftHeight - cardGap - fileCardH - dividersH) / rowCount);
  }

  @Builder
  private settingsRow(page: ControlCenterPage, icon: Resource, title: string, value: string, accent: boolean = false): void {
    Column() {
      CcNavRow({ compact: this.isNarrow, icon, title, valueText: value, valueAccent: accent, fillHeight: false,
        minRowHeight: this.dualSettingsRowHeight,
        onTap: () => this.onPageChange(page), onHaptic: () => this.onHaptic() })
    }.width('100%')
  }

  @Builder
  private buildRightColumnContent(): void {
    Column({ space: this.isTabletTier ? CC.cardGapTablet : CC.cardGap }) {
      // 1. Unified Settings Glass Card (5 nav rows)
      Column() {
        CcGlassRimCard({
          cornerRadius: 24,
          strokeWidth: 0.75,
          fillHeight: false,
        }) {
          Column() {
            ForEach(MobileUiTokens.controlCenterMenuOrder.slice(), (key: string, index: number) => {
              if (index > 0) { this.buildNavDivider() }
              if (key === 'quality') {
                this.settingsRow(ControlCenterPage.Quality, RcSymbols.TUNE, Texts.sessionFsNavQualityTitle(this.env.isChinese), this.qualitySummary())
              } else if (key === 'security') {
                this.settingsRow(ControlCenterPage.Security, RcSymbols.SHIELD, Texts.securityFsNavSecurityTitle(this.env.isChinese),
                  this.privacyScreen ? Texts.securityFsPrivacyOnShort(this.env.isChinese) : Texts.securityFsSystemControlShort(this.env.isChinese), this.privacyScreen)
              } else if (key === 'keyboardShortcuts') {
                this.settingsRow(ControlCenterPage.KeyboardShortcuts, RcSymbols.KEYBOARD,
                  this.env.isChinese ? '自定义键盘快捷键' : 'Keyboard Shortcuts',
                  this.morphOrder.length + (this.env.isChinese ? ' 键' : ' keys'))
              } else if (key === 'touchFeedback') {
                this.settingsRow(ControlCenterPage.TouchFeedback, RcSymbols.TOUCHPAD, Texts.feedbackSecTouchFeedback(this.env.isChinese),
                  this.isFeedbackPrefsDefault() ? (this.env.isChinese ? '默认' : 'Default') : (this.env.isChinese ? '已自定义' : 'Custom'))
              } else if (key === 'guide') {
                this.settingsRow(ControlCenterPage.Guide, RcSymbols.HELP_CIRCLE, this.env.isChinese ? '操作指南' : 'Gesture & UI Guide',
                  this.touchMode === TouchMode.Direct ? (this.env.isChinese ? '直触' : 'Direct') : (this.env.isChinese ? '触控板' : 'Trackpad'))
              }
            }, (key: string): string => key)
          }
          .width('100%')
        }
      }
      .width('100%')

      // 2. Standalone Bottom-Right File Transfer Card (ZERO "发送文字")
      CcGlassRimCard({
        cornerRadius: 22,
        strokeWidth: 0.75,
      }) {
        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            Row() {
              SymbolGlyph(RcSymbols.ARROW_UP)
                .fontSize(12)
                .fontColor(['#F2FFFFFF'])
              SymbolGlyph(RcSymbols.ARROW_DOWN)
                .fontSize(12)
                .fontColor(['#F2FFFFFF'])
            }
            .width(24)
            .height(15)
            .scale({ x: 15 / 24, y: 1 })
            .alignItems(VerticalAlign.Center)
          }
          .width(28)
          .height(28)
          .borderRadius(RcRadii.pill)
          .backgroundColor('#17FFFFFF')

          Column({ space: 1 }) {
            Text(Texts.sessionCcFiles(this.env.isChinese))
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

          // Secondary frosted icon button: open remote host folder
          Row() {
            SymbolGlyph(RcSymbols.FOLDER)
              .fontSize(14)
              .fontColor([DarkRcPalette.label])
              .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          }
          .width(30)
          .height(30)
          .borderRadius(RcRadii.pill)
          .backgroundColor('#17FFFFFF')
          .border({ width: 0.5, color: '#1FFFFFFF' })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .accessibilityText(Texts.filesFileOpenDir(this.env.isChinese))
          .onClick(() => {
            this.onHaptic();
            this.onOpenRemoteFileFolder();
            this.onDismiss();
          })

          // Pure-white CTA pill: ↑ 发文件
          Row({ space: 3 }) {
            Text('↑')
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(MobileUiTokens.capsuleToggleActiveInk)
            Text(!this.env.isChinese ? 'Send' : '发文件')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(MobileUiTokens.capsuleToggleActiveInk)
              .maxLines(1)
          }
          .height(30)
          .padding({ left: 11, right: 11 })
          .borderRadius(RcRadii.pill)
          .backgroundColor(MobileUiTokens.capsuleToggleActiveFill)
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
        .height(this.isTabletTier ? 58 : (this.isDualColumn ? 56 : (this.isNarrow ? 52 : 54)))
        .padding({ left: 12, right: 10, top: 7, bottom: 7 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onHaptic();
          this.onPageChange(ControlCenterPage.FileTransfer);
        })
      }
    }
    .width('100%')
  }

  @Computed
  get rootPageGap(): number {
    return this.isTabletTier ? CC.pageGapTablet : (this.isNarrow ? CC.pageGapNarrow : CC.pageGap);
  }

  @Builder
  private buildRootPage(): void {
    Column({ space: this.rootPageGap }) {
      this.buildRootHeader()

      if (this.isDualColumn) {
        Scroll() {
          Column({ space: 6 }) {
            this.buildVpnDegradeHint()
            Row({ space: this.isTabletTier ? CC.columnGapTablet : CC.columnGap }) {
              Column() {
                this.buildLeftColumnContent()
              }
              .layoutWeight(48)
              .alignItems(HorizontalAlign.Start)
              .onAreaChange((_oldArea: Area, newArea: Area) => {
                const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
                if (h > 0 && Math.abs(h - this.dualLeftHeight) > 0.5) {
                  this.dualLeftHeight = h;
                }
              })

              Column() {
                this.buildRightColumnContent()
              }
              .layoutWeight(52)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }
          .width('100%')
        }
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .constraintSize({ maxHeight: Math.max(120, this.sheetMaxHeight - this.sheetPadTop -
          this.sheetPadBottom - 30 - this.rootPageGap) })
      } else {
        Scroll() {
          Column({ space: 10 }) {
            this.buildLeftColumnContent()
            this.buildRightColumnContent()
          }
          .width('100%')
          .padding({ bottom: 4 })
        }
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .constraintSize({ maxHeight: Math.max(120, this.sheetMaxHeight - 104) })
      }
    }
    .width('100%')
  }

  @Builder
  private buildFileTransferPage(): void {
    Column({ space: 10 }) {
      CcSubHeader({
        title: Texts.sessionCcFiles(this.env.isChinese),
        backLabel: Texts.commonBack(this.env.isChinese),
        secondaryActionText: Texts.filesFileOpenDir(this.env.isChinese),
        actionText: !this.env.isChinese ? '↑ Send File' : '↑ 发送文件',
        onBack: () => {
          this.onPageChange(ControlCenterPage.Root);
        },
        onClose: () => this.onDismiss(),
        onSecondaryAction: () => {
          this.onOpenRemoteFileFolder();
          this.onDismiss();
        },
        onAction: () => this.onSendFile(),
        onHaptic: () => this.onHaptic(),
      })

      Column() {
        CcGlassRimCard({
          cornerRadius: 22,
          strokeWidth: 0.75,
          fillHeight: this.isDualColumn,
        }) {
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text(!this.env.isChinese ? 'Transfer Queue' : '传输任务')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor('#CCFFFFFF')
                .maxLines(1)
              Blank()
              Text(!this.env.isChinese ? 'Saved to Download/RemoteControl/' : '接收目录：Download/RemoteControl/')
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
                    Text(!this.env.isChinese ? 'No active transfers' : '当前没有传输任务')
                      .fontSize(12.5)
                      .fontColor(DarkRcPalette.label2)
                    Text(!this.env.isChinese ? 'Tap "Send File" to pick files from this device' : '点击右上角「发送文件」从本机选择文件发送')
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
                          Text(this.liveTransferJob(job.jobId, job).direction === 'Send' ? '↑' : '↓')
                            .fontSize(13)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#F2FFFFFF')
                        }
                        .width(26)
                        .height(26)
                        .borderRadius(RcRadii.pill)
                        .backgroundColor('#1AFFFFFF')

                        Column({ space: 2 }) {
                          Text(this.liveTransferJob(job.jobId, job).title)
                            .fontSize(12.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(DarkRcPalette.label)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })

                          Text(this.transferMetaText(this.liveTransferJob(job.jobId, job)))
                            .fontSize(10.5)
                            .fontColor(DarkRcPalette.label2)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)

                        StatusBadge({
                          text: isTransferActive(this.liveTransferJob(job.jobId, job).phase)
                            ? `${transferProgressPercent(this.liveTransferJob(job.jobId, job))}%`
                            : (this.liveTransferJob(job.jobId, job).phase === 'Completed'
                              ? (!this.env.isChinese ? 'Done' : '已完成')
                              : (this.liveTransferJob(job.jobId, job).phase === 'Failed'
                                ? (!this.env.isChinese ? 'Failed' : '失败')
                                : (!this.env.isChinese ? 'Canceled' : '已取消'))),
                          tone: this.liveTransferJob(job.jobId, job).phase === 'Completed'
                            ? 'online'
                            : (this.liveTransferJob(job.jobId, job).phase === 'Failed' ? 'danger' : 'neutral'),
                          compact: true,
                          showDot: false,
                          darkOverlay: true,
                        })

                        if (this.liveTransferJob(job.jobId, job).canCancel) {
                          LiquidRowPillButton({
                            text: Texts.commonCancel(this.env.isChinese),
                            pillStyle: PillButtonStyle.Danger,
                            darkOverlay: true,
                            onAction: () => this.onCancelFileTransfer(job.jobId),
                            onHaptic: () => this.onHaptic(),
                          })
                        }

                        if (this.liveTransferJob(job.jobId, job).canRetry) {
                          LiquidRowPillButton({
                            text: Texts.commonRetry(this.env.isChinese),
                            pillStyle: PillButtonStyle.Secondary,
                            darkOverlay: true,
                            onAction: () => this.onRetryFileTransfer(job.jobId),
                            onHaptic: () => this.onHaptic(),
                          })
                        }

                        if (this.liveTransferJob(job.jobId, job).phase === 'Completed') {
                          LiquidRowPillButton({
                            text: Texts.filesFileOpenDir(this.env.isChinese),
                            pillStyle: PillButtonStyle.Secondary,
                            darkOverlay: true,
                            onAction: () => {
                              if (this.liveTransferJob(job.jobId, job).direction === 'Send') {
                                this.onOpenRemoteFileFolder();
                                this.onDismiss();
                              } else {
                                this.onOpenFileFolder();
                              }
                            },
                            onHaptic: () => this.onHaptic(),
                          })
                        }

                        if (!isTransferActive(this.liveTransferJob(job.jobId, job).phase)) {
                          CcCircleCloseButton({
                            btnSize: 24,
                            iconSize: 10,
                            accessibilityLabel: !this.env.isChinese ? 'Dismiss transfer' : '清除此条记录',
                            onTap: () => this.onDismissFileTransfer(job.jobId),
                            onHaptic: () => this.onHaptic(),
                          })
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      if (isTransferActive(this.liveTransferJob(job.jobId, job).phase)) {
                        Stack({ alignContent: Alignment.Start }) {
                          Column()
                            .width('100%')
                            .height(3)
                            .borderRadius(2)
                            .backgroundColor('#1FFFFFFF')
                          Column()
                            .width(`${transferProgressPercent(this.liveTransferJob(job.jobId, job))}%`)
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
                    .border({ width: 0.5, color: '#1AFFFFFF' })
                  }, (job: TransferJobSnapshot) => job.jobId)
                }
              }
              .width('100%')
              .padding({ bottom: 4 })
            }
            .scrollBar(BarState.Off)
            .align(Alignment.Top)
            .layoutWeight(this.isDualColumn ? 1 : 0)
            .constraintSize(this.isDualColumn ? undefined : { maxHeight: Math.max(120, this.sheetMaxHeight - 130) })
          }
          .width('100%')
          .height(this.isDualColumn ? '100%' : 'auto')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        }
      }
      .width('100%')
      .layoutWeight(this.isDualColumn ? 1 : 0)
    }
    .width('100%')
    .height(this.isDualColumn ? '100%' : 'auto')
  }

  @Builder
  private buildDisplayLeftCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 8 }) {
        CcSectionLabel({ text: Texts.displayFsAllDisplays(this.env.isChinese) })

        ForEach(this.monitors.slice(), (mon: MonitorInfo, idx: number) => {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Row({ space: 6 }) {
                Text(monitorTitleAt(this.env.isChinese, this.monitors, idx))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(DarkRcPalette.label)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                if (mon.index === this.currentMonitorIndex) {
                  StatusBadge({
                    text: Texts.displayFsCurrentBadge(this.env.isChinese),
                    tone: 'online',
                    compact: true,
                    showDot: false,
                    darkOverlay: true,
                  })
                }

                if (monitorKind(this.env.isChinese, mon.kind).length > 0) {
                  StatusBadge({
                    text: monitorKind(this.env.isChinese, mon.kind),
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
                text: Texts.displayFsSwitch(this.env.isChinese),
                pillStyle: PillButtonStyle.Primary,
                darkOverlay: true,
                onAction: () => this.onSelectMonitor(mon.index),
                onHaptic: () => this.onHaptic(),
              })
            }

            if (mon.isVirtual && mon.kind !== VDISP_KIND_PERSISTENT) {
              LiquidRowPillButton({
                text: Texts.displayFsRemove(this.env.isChinese),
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
            width: 0.5,
            color: mon.index === this.currentMonitorIndex ? '#47FFFFFF' : '#1AFFFFFF',
          })
          .onClick(() => {
            if (mon.index !== this.currentMonitorIndex) {
              this.onHaptic();
              this.onSelectMonitor(mon.index);
            }
          })
        }, (mon: MonitorInfo, idx: number) => `mon_${mon.index}_${mon.id}_${mon.width}x${mon.height}_${mon.hz}_${mon.dpiPercent}_${mon.primary ? 1 : 0}_${mon.isVirtual ? 1 : 0}_${mon.slot}_v${virtualMonitorOrdinal(this.monitors, idx)}`)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 9, bottom: 10 })
    }
  }

  @Builder
  private buildDisplayRightCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 6 }) {
        if (this.activeMonitor !== null && this.activeMonitor.dpiSteps.length > 0) {
          MonitorDpiRow({
            monitor: this.activeMonitor,
            activeDpi: this.activeMonitorDpi,
            rememberDpi: this.vdisplayPref.rememberMonitorDpi,
            darkOverlay: true,
            onSelectDpi: (monitorId: string, dpi: number) => this.onSetMonitorDpi(monitorId, dpi),
            onSetRememberDpi: (remember: boolean) => this.onSetRememberMonitorDpi(remember),
            onHaptic: () => this.onHaptic(),
          })
        } else {
          CcSectionLabel({ text: !this.env.isChinese ? 'Display Scaling' : '当前屏缩放' })
          Text(
            !this.env.isChinese
              ? 'DPI scaling controls appear when the host reports supported scale steps.'
              : '主机上报缩放档位后可在此实时调节显示器 DPI。',
          )
            .fontSize(11)
            .lineHeight(15)
            .fontColor(DarkRcPalette.label3)
            .width('100%')
            .padding({ left: 4, right: 4, bottom: 2 })
        }

        if (!this.hostMac && this.vdriverStatus !== VDRIVER_INSTALLED) {
          HairlineDivider({ darkOverlay: true })
          Row({ space: 8 }) {
            Text(
              this.vdriverStatus === VDRIVER_INSTALLING
                ? Texts.displayVdInstallingDriver(this.env.isChinese)
                : (this.vdriverStatus === VDRIVER_FAILED
                  ? Texts.displayVdDriverFailed(this.env.isChinese)
                  : Texts.displayVdNoDriverTitle(this.env.isChinese)),
            )
              .fontSize(12)
              .fontColor(DarkRcPalette.label2)
              .layoutWeight(1)

            if (this.vdriverStatus !== VDRIVER_INSTALLING) {
              LiquidRowPillButton({
                text: Texts.displayVdInstallDriverBtn(this.env.isChinese),
                pillStyle: PillButtonStyle.Primary,
                darkOverlay: true,
                onAction: () => this.onInstallVirtualDriver(),
                onHaptic: () => this.onHaptic(),
              })
            }
          }
          .width('100%')
          .padding({ left: 2, right: 2, top: 2 })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 9, bottom: 10 })
    }
  }

  @Builder
  private displayHeader(): void {
    CcSubHeader({
      title: this.hostMac ? Texts.displayFsNavDisplayTitleMac(this.env.isChinese) : Texts.displayFsNavDisplayTitle(this.env.isChinese),
      backLabel: Texts.commonBack(this.env.isChinese),
      actionText: (!this.hostMac || this.vdriverStatus === VDRIVER_INSTALLED)
        ? (!this.env.isChinese
          ? `+ Virtual (${this.virtualDisplayCount}/${MAX_VIRTUAL_DISPLAYS})`
          : `＋ 新建虚拟屏 (${this.virtualDisplayCount}/${MAX_VIRTUAL_DISPLAYS})`)
        : '',
      actionEnabled: this.canCreateVirtualDisplay,
      onBack: () => {
        this.onPageChange(ControlCenterPage.Root);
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
  }

  @Builder
  private buildQualityLeftCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 8 }) {
        CcSectionLabel({ text: Texts.sessionFsResolution(this.env.isChinese) })
        CcSegmentedBar({
          options: [
            { key: '0', label: Texts.sessionFsAuto(this.env.isChinese) },
            { key: '1', label: Texts.sessionFsNative(this.env.isChinese) },
            { key: '1440', label: '1440p' },
            { key: '1080', label: '1080p' },
            { key: '720', label: '720p' },
          ],
          selectedKey: `${this.quality.resPreset}`,
          onSelect: (k: string) => this.updateQualityPatch(Number(k), undefined, undefined),
          onHaptic: () => this.onHaptic(),
        })

        CcSectionLabel({ text: Texts.sessionFsFps(this.env.isChinese) })
        CcSegmentedBar({
          options: [
            { key: '0', label: Texts.sessionFsAuto(this.env.isChinese) },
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

        CcSectionLabel({ text: Texts.sessionFsBitrateLimit(this.env.isChinese) })
        CcSegmentedBar({
          options: [
            { key: '0', label: Texts.sessionFsAuto(this.env.isChinese) },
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

        CcSectionLabel({ text: !this.env.isChinese ? 'Chroma (YUV)' : '色度采样' })
        CcSegmentedBar({
          options: [
            { key: '0', label: !this.env.isChinese ? '4:2:0 · Save Bandwidth' : '4:2:0 · 省流量' },
            { key: '1', label: !this.env.isChinese ? '4:4:4 · Sharp Text' : '4:4:4 · 锐利文字' },
          ],
          selectedKey: this.localYuv444 ? '1' : '0',
          onSelect: (k: string) => {
            const next: boolean = k === '1';
            this.localYuv444 = next;
            this.onSetYuv444(next);
          },
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 12 })
    }
  }

  @Builder
  private buildQualityRightCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text(!this.env.isChinese ? 'Connection & HUD' : '连接与状态浮层')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(DarkRcPalette.label2)
          Blank()
          StatusBadge({
            text: this.liveRouteLabel(),
            tone: 'online',
            compact: true,
            showDot: false,
            darkOverlay: true,
          })
        }
        .width('100%')
        .padding({ left: 4, right: 4 })
        .alignItems(VerticalAlign.Center)

        if (this.hasOwnRelay) {
          CcToggleRow({
            title: Texts.sessionFsRelayOnlyTitle(this.env.isChinese),
            subtitle: `${Texts.sessionFsRelayOnlySub(this.env.isChinese)} · ${!this.env.isChinese ? `Now: ${this.liveRouteLabel()}` : `当前：${this.liveRouteLabel()}`}`,
            checked: this.quality.relayOnly,
            onCheckedChange: (next: boolean) => this.onSetRelayOnly(next),
            onHaptic: () => this.onHaptic(),
          })
          HairlineDivider({ darkOverlay: true })
        }

        CcToggleRow({
          title: Texts.sessionFsShowStatsHudTitle(this.env.isChinese),
          subtitle: !this.env.isChinese
            ? 'Live fps, latency, bitrate & route overlay'
            : '实时显示 fps、延迟、码率与传输路径',
          checked: this.quality.showStatsHud,
          onCheckedChange: (next: boolean) => this.onSetShowStatsHud(next),
          onHaptic: () => this.onHaptic(),
        })

        Column({ space: 3 }) {
          Text(
            !this.env.isChinese
              ? `Stream: ${this.activeMonitor !== null ? `${this.activeMonitor.width}×${this.activeMonitor.height}` : '—'} · ${this.stats.fps} fps · ${this.streamBitrateLabel}\nDecode: Auto hardware fallback`
              : `当前流：${this.activeMonitor !== null ? `${this.activeMonitor.width}×${this.activeMonitor.height}` : '—'} · ${this.stats.fps} fps · ${this.streamBitrateLabel}\n解码：硬件自动降级（不支持手动切换）`,
          )
            .fontSize(10.5)
            .lineHeight(15.5)
            .fontColor(DarkRcPalette.label3)
            .fontFamily('monospace')
        }
        .width('100%')
        .padding({ left: 11, right: 11, top: 9, bottom: 9 })
        .borderRadius(13)
        .backgroundColor('#38000000')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 12 })
    }
  }

  @Builder
  private buildSubpageLeftCard(): void {
    if (this.page === ControlCenterPage.Display) {
      this.buildDisplayLeftCard()
    } else if (this.page === ControlCenterPage.Quality) {
      this.buildQualityLeftCard()
    } else if (this.page === ControlCenterPage.Audio) {
      this.buildAudioLeftCard()
    } else if (this.page === ControlCenterPage.Gamepad) {
      this.buildGamepadLeftCard()
    } else if (this.page === ControlCenterPage.Security) {
      this.buildSecurityLeftCard()
    }
  }

  @Builder
  private buildSubpageRightCard(): void {
    if (this.page === ControlCenterPage.Display) {
      this.buildDisplayRightCard()
    } else if (this.page === ControlCenterPage.Quality) {
      this.buildQualityRightCard()
    } else if (this.page === ControlCenterPage.Audio) {
      this.buildAudioRightCard()
    } else if (this.page === ControlCenterPage.Gamepad) {
      this.buildGamepadRightCard()
    } else if (this.page === ControlCenterPage.Security) {
      this.buildSecurityRightCard()
    }
  }

  @Builder
  private buildSubpage(title: string, leftWeight: number): void {
    Column({ space: 10 }) {
      if (this.page === ControlCenterPage.Display) {
        this.displayHeader()
      } else {
        CcSubHeader({
        title: title,
        backLabel: Texts.commonBack(this.env.isChinese),
        onBack: () => {
          this.onPageChange(ControlCenterPage.Root);
        },
        onClose: () => this.onDismiss(),
        onHaptic: () => this.onHaptic(),
      })

      }
      Scroll() {
        if (this.isDualColumn) {
          Row({ space: 12 }) {
            Column() {
              this.buildSubpageLeftCard()
            }
            .layoutWeight(leftWeight)
            .alignItems(HorizontalAlign.Start)

            Column() {
              this.buildSubpageRightCard()
            }
            .layoutWeight(100 - leftWeight)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .padding({ bottom: 4 })
        } else {
          Column({ space: 10 }) {
            this.buildSubpageLeftCard()
            if (this.page !== ControlCenterPage.Display || (this.activeMonitor !== null && this.activeMonitor.dpiSteps.length > 0) ||
              (!this.hostMac && this.vdriverStatus !== VDRIVER_INSTALLED)) { this.buildSubpageRightCard() }
          }
          .width('100%')
          .padding({ bottom: 8 })
        }
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .layoutWeight(this.isDualColumn ? 1 : 0)
      .constraintSize(this.isDualColumn ? undefined : { maxHeight: Math.max(120, this.sheetMaxHeight - 76) })
    }
    .width('100%')
    .height(this.isDualColumn ? '100%' : 'auto')
  }

  @Builder
  private buildAudioLeftCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text(Texts.audioFsAudioCodec(this.env.isChinese))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#CCFFFFFF')
            .maxLines(1)
          Blank()
          Text(this.audio.lossless ? Texts.audioFsAudioLosslessShort(this.env.isChinese) : 'Opus')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(DarkRcPalette.label2)
            .maxLines(1)
        }
        .width('100%')
        .padding({ left: 2, right: 2 })
        .alignItems(VerticalAlign.Center)

        CcSegmentedBar({
          options: [
            { key: 'opus', label: Texts.audioFsAudioStd(this.env.isChinese) },
            { key: 'pcm', label: Texts.audioFsAudioLosslessShort(this.env.isChinese) },
          ],
          selectedKey: this.audio.lossless ? 'pcm' : 'opus',
          onSelect: (k: string) => this.onSetAudioOptions(this.audio.channels, k === 'pcm'),
          onHaptic: () => this.onHaptic(),
        })

        Text(
          this.audio.lossless
            ? (!this.env.isChinese
              ? 'Lossless PCM: zero compression loss for LAN listening and media; higher bandwidth.'
              : '无损 24-bit PCM：零压缩损耗，适合局域网监听与影音，带宽占用较高。')
            : (!this.env.isChinese
              ? 'Standard Opus 48 kHz: ultra-low latency and bandwidth, stays stable on weak networks.'
              : '标准 Opus 48 kHz：极低延迟与低带宽占用，弱网下依然稳定清晰。'),
        )
          .fontSize(11)
          .lineHeight(16)
          .fontColor(DarkRcPalette.label3)
          .width('100%')
          .padding({ left: 2, right: 2, top: 4 })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 12 })
    }
  }

  @Builder
  private buildAudioRightCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text(Texts.audioFsAudioChannel(this.env.isChinese))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#CCFFFFFF')
            .maxLines(1)
          Blank()
          Text(this.audio.channels === 1 ? Texts.audioFsMono(this.env.isChinese) : Texts.audioFsStereo(this.env.isChinese))
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(DarkRcPalette.label2)
            .maxLines(1)
        }
        .width('100%')
        .padding({ left: 2, right: 2 })
        .alignItems(VerticalAlign.Center)

        CcSegmentedBar({
          options: [
            { key: '2', label: Texts.audioFsStereo(this.env.isChinese) },
            { key: '1', label: Texts.audioFsMono(this.env.isChinese) },
          ],
          selectedKey: `${this.audio.channels === 1 ? 1 : 2}`,
          onSelect: (k: string) => this.onSetAudioOptions(Number(k), this.audio.lossless),
          onHaptic: () => this.onHaptic(),
        })

        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(!this.env.isChinese ? 'Sample Rate (Auto)' : '当前采样率（系统自动协商）')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(DarkRcPalette.label)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Text(
              !this.env.isChinese
                ? 'Matched to native audio output'
                : '由本机原生音频输出采样率决定',
            )
              .fontSize(10)
              .fontColor(DarkRcPalette.label3)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          StatusBadge({
            text: this.audioRateLabel(),
            tone: 'neutral',
            compact: true,
            showDot: false,
            darkOverlay: true,
          })
        }
        .width('100%')
        .padding({ left: 2, right: 2, top: 4 })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 12 })
    }
  }

  @Builder
  private buildGamepadLeftCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 8 }) {
        CcToggleRow({
          title: Texts.gamepadFsShowGamepad(this.env.isChinese),
          subtitle: Texts.gamepadFsShowGamepadSub(this.env.isChinese),
          checked: this.virtualGamepadOpen,
          onCheckedChange: (next: boolean) => this.onSetVirtualGamepadOpen(next),
          onHaptic: () => this.onHaptic(),
        })

        HairlineDivider({ darkOverlay: true })

        CcToggleRow({
          title: !this.env.isChinese ? 'Lock Touch (No Mouse)' : '防误触锁定（屏蔽鼠标）',
          subtitle: this.gamepadLayout.pureGamepadMode
            ? (!this.env.isChinese ? 'Locked on in Pure Gamepad mode' : '纯手柄模式下强制开启')
            : (!this.env.isChinese ? 'Block stray touches outside buttons' : '开启后空白区域不再触发鼠标点击'),
          checked: this.gamepadLayout.effectiveLockTouch,
          isEnabled: !this.gamepadLayout.pureGamepadMode,
          onCheckedChange: (next: boolean) => {
            this.onUpdateGamepadLayout(this.gamepadLayout.copy({ lockTouch: next }));
          },
          onHaptic: () => this.onHaptic(),
        })

        HairlineDivider({ darkOverlay: true })

        CcToggleRow({
          title: !this.env.isChinese ? 'Pure Gamepad (Black Screen)' : '纯手柄模式（黑屏省电）',
          subtitle: !this.env.isChinese
            ? 'OLED black background, controls only'
            : '隐藏视频画面，仅将手机作为纯无线手柄',
          checked: this.gamepadLayout.pureGamepadMode,
          onCheckedChange: (next: boolean) => {
            this.onUpdateGamepadLayout(this.gamepadLayout.copy({ pureGamepadMode: next }));
            if (next && !this.virtualGamepadOpen) {
              this.onSetVirtualGamepadOpen(true);
            }
          },
          onHaptic: () => this.onHaptic(),
        })

        HairlineDivider({ darkOverlay: true })

        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(Texts.gamepadFsEditGamepadLayout(this.env.isChinese))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(DarkRcPalette.label)
            Text(Texts.gamepadFsEditGamepadLayoutHint(this.env.isChinese))
              .fontSize(11)
              .fontColor(DarkRcPalette.label2)
              .maxLines(2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          LiquidRowPillButton({
            text: !this.env.isChinese ? 'Edit' : '调整',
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
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 10, bottom: 12 })
    }
  }

  @Builder
  private buildGamepadRightCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 8 }) {
        CcSliderRow({
          label: Texts.gamepadFsGpOpacity(this.env.isChinese),
          valueText: `${Math.round(clampVal(1 - this.gamepadLayout.alpha, 0, 1) * 100)}%`,
          value: Math.round(clampVal(1 - this.gamepadLayout.alpha, 0, 1) * 100),
          minVal: 0,
          maxVal: 100,
          stepVal: 5,
          onValueChange: (v: number) => this.onUpdateGamepadLayout(this.gamepadLayout.withAlpha(1 - v / 100)),
        })

        CcSliderRow({
          label: Texts.gamepadFsGpGameRumble(this.env.isChinese),
          valueText: Math.round(clampVal(this.gamepadLayout.rumbleStrength, 0, 1) * 100) === 0
            ? (!this.env.isChinese ? 'Off' : '关')
            : `${Math.round(clampVal(this.gamepadLayout.rumbleStrength, 0, 1) * 100)}%`,
          value: Math.round(clampVal(this.gamepadLayout.rumbleStrength, 0, 1) * 100),
          minVal: 0,
          maxVal: 100,
          stepVal: 10,
          onValueChange: (v: number) => {
            const strength: number = v / 100;
            this.onUpdateGamepadLayout(this.gamepadLayout.withRumbleStrength(strength));
            VirtualGamepadHaptics.setRumbleStrength(strength);
            if (strength <= 0) {
              VirtualGamepadHaptics.clearRumbleStateLocked();
            } else {
              const now: number = Date.now();
              if (now - this.lastRumblePreviewMs >= 160) {
                this.lastRumblePreviewMs = now;
                const level: HapticLevel = strength >= 0.7
                  ? HapticLevel.STRONG
                  : (strength >= 0.35 ? HapticLevel.MEDIUM : HapticLevel.LIGHT);
                this.onPreviewHaptic(level);
              }
            }
          },
        })

        CcSectionLabel({ text: Texts.gamepadFsGpButtonHaptic(this.env.isChinese) })
        CcSegmentedBar({
          options: [
            { key: HapticLevel.OFF, label: !this.env.isChinese ? 'Off' : '关' },
            { key: HapticLevel.LIGHT, label: !this.env.isChinese ? 'Light' : '轻' },
            { key: HapticLevel.MEDIUM, label: !this.env.isChinese ? 'Med' : '中' },
            { key: HapticLevel.STRONG, label: !this.env.isChinese ? 'Strong' : '强' },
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

        if (!this.hostMac) {
          HairlineDivider({ darkOverlay: true })
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text(Texts.gamepadFsGpDriverTitle(this.env.isChinese))
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(DarkRcPalette.label)
              Text(
                this.gamepadDriverStatus === GDRIVER_INSTALLED
                  ? Texts.gamepadFsGpDriverReadySub(this.env.isChinese)
                  : (this.gamepadDriverStatus === GDRIVER_INSTALLING
                    ? Texts.gamepadFsGpDriverInstallingSub(this.env.isChinese)
                    : (this.gamepadDriverStatus === GDRIVER_FAILED
                      ? (this.gamepadDriverError.length > 0 ? this.gamepadDriverError : Texts.gamepadFsGpDriverFailedSub(this.env.isChinese))
                      : (this.gamepadDriverStatus === GDRIVER_NOT_INSTALLED
                        ? Texts.gamepadFsGpDriverMissingSub(this.env.isChinese)
                        : Texts.gamepadFsGpDriverUnknownSub(this.env.isChinese)))),
              )
                .fontSize(11)
                .fontColor(this.gamepadDriverStatus === GDRIVER_FAILED ? CC_DANGER : DarkRcPalette.label2)
                .maxLines(2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (this.gamepadDriverStatus === GDRIVER_INSTALLED) {
              StatusBadge({
                text: Texts.gamepadFsGpDriverReadyBadge(this.env.isChinese),
                tone: 'online',
                compact: true,
                showDot: false,
                darkOverlay: true,
              })
            } else if (this.gamepadDriverStatus === GDRIVER_NOT_INSTALLED) {
              LiquidRowPillButton({
                text: Texts.gamepadBtnInstallGamepadDriver(this.env.isChinese),
                pillStyle: PillButtonStyle.Primary,
                darkOverlay: true,
                onAction: () => this.onInstallGamepadDriver(),
                onHaptic: () => this.onHaptic(),
              })
            } else if (this.gamepadDriverStatus === GDRIVER_INSTALLING) {
              Row() {
                LoadingProgress()
                  .width(14)
                  .height(14)
                  .color('#FAFFFFFF')
              }
              .height(26)
              .padding({ left: 12, right: 12 })
              .borderRadius(RcRadii.pill)
              .backgroundColor('#1DFFFFFF')
              .border({ width: 0.75, color: '#33FFFFFF' })
              .alignItems(VerticalAlign.Center)
            } else if (this.gamepadDriverStatus === GDRIVER_FAILED) {
              LiquidRowPillButton({
                text: Texts.commonRetry(this.env.isChinese),
                pillStyle: PillButtonStyle.Danger,
                darkOverlay: true,
                onAction: () => this.onInstallGamepadDriver(),
                onHaptic: () => this.onHaptic(),
              })
            } else {
              StatusBadge({
                text: Texts.gamepadFsGpDriverOldBadge(this.env.isChinese),
                tone: 'neutral',
                compact: true,
                showDot: false,
                darkOverlay: true,
              })
            }
          }
          .width('100%')
          .padding({ left: 4, right: 4, top: 4 })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 12 })
    }
  }

  @Builder
  private buildSecurityLeftCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 8 }) {
        CcToggleRow({
          title: Texts.securityPrivacyScreen(this.env.isChinese),
          subtitle: !this.privacyAllowed
            ? Texts.securityPrivacyNoPerm(this.env.isChinese)
            : (this.pendingPrivacy !== null
              ? (this.pendingPrivacy ? Texts.securityPrivacyStarting(this.env.isChinese) : Texts.securityPrivacyStopping(this.env.isChinese))
              : (this.privacyScreen ? Texts.securityPrivacyOnDesc(this.env.isChinese) : Texts.securityPrivacyOffDesc(this.env.isChinese))),
          checked: this.pendingPrivacy !== null ? this.pendingPrivacy : this.privacyScreen,
          isEnabled: this.privacyAllowed && this.pendingPrivacy === null,
          onCheckedChange: (next: boolean) => this.onSetPrivacyScreen(next),
          onHaptic: () => this.onHaptic(),
        })

        if (this.privacyNotice.length > 0) {
          Row() {
            Text(this.privacyNotice)
              .fontSize(10.5)
              .lineHeight(14)
              .fontColor(CC_DANGER)
              .width('100%')
          }
          .width('100%')
          .padding({ left: 9, right: 9, top: 5, bottom: 5 })
          .borderRadius(10)
          .backgroundColor(CC_DANGER_BG)
        }

        HairlineDivider({ darkOverlay: true })

        CcToggleRow({
          title: Texts.securityPrivacyAutoEnable(this.env.isChinese),
          checked: this.vdisplayPref.autoPrivacy,
          isEnabled: this.privacyAllowed,
          onCheckedChange: (next: boolean) => this.onSetAutoPrivacy(next),
          onHaptic: () => this.onHaptic(),
        })

        HairlineDivider({ darkOverlay: true })

        CcToggleRow({
          title: Texts.securityLockOnDisconnect(this.env.isChinese),
          subtitle: this.privacyScreen
            ? Texts.securityFsPrivacyForcedLockSub(this.env.isChinese)
            : (this.hostMac ? Texts.securityFsLockOnDiscMacSub(this.env.isChinese) : Texts.securityFsLockOnDiscNormalSub(this.env.isChinese)),
          checked: this.privacyScreen || this.vdisplayPref.lockOnDisconnect,
          isEnabled: this.privacyAllowed && !this.privacyScreen,
          lockedBadge: this.privacyScreen ? Texts.securityFsPrivacyLockedBadge(this.env.isChinese) : '',
          onCheckedChange: (next: boolean) => this.onSetLockOnDisconnect(next),
          onDisabledTap: () => {
            if (this.privacyScreen) {
              this.onShowToast(Texts.securityFsPrivacyForcedLockSub(this.env.isChinese));
            }
          },
          onHaptic: () => this.onHaptic(),
        })

        if (!this.hostMac) {
          HairlineDivider({ darkOverlay: true })
          Row({ space: 6 }) {
            Text(Texts.securityPrivacyModeLabel(this.env.isChinese))
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(DarkRcPalette.label2)
              .maxLines(1)
            Blank()
            if (this.privacyScreen) {
              Text(Texts.securityPrivacyModeSwitchHint(this.env.isChinese))
                .fontSize(10)
                .fontColor(DarkRcPalette.label3)
                .maxLines(1)
            }
          }
          .width('100%')
          .padding({ left: 4, right: 4, top: 2 })
          .alignItems(VerticalAlign.Center)

          CcSegmentedBar({
            options: [
              { key: 'blackout', label: Texts.securityPrivacyModePhysical(this.env.isChinese), disabled: this.hostLinux },
              { key: 'overlay', label: Texts.securityPrivacyModeOverlay(this.env.isChinese) },
            ],
            selectedKey: (this.hostLinux || (this.privacyScreen ? !this.privacyPhysical : this.vdisplayPref.privacyOverlay)) ? 'overlay' : 'blackout',
            isEnabled: this.privacyAllowed && !this.privacyScreen && this.pendingPrivacy === null,
            onSelect: (k: string) => {
              if (k === 'blackout' && this.hostLinux) {
                return;
              }
              this.onSetPrivacyOverlay(k === 'overlay');
            },
            onDisabledTap: () => {
              if (this.privacyScreen) {
                this.onShowToast(Texts.securityPrivacyModeSwitchHint(this.env.isChinese));
              }
            },
            onHaptic: () => this.onHaptic(),
          })
        }
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 10, bottom: 12 })
    }
  }

  @Builder
  private buildSecurityRightCard(): void {
    CcGlassRimCard({
      cornerRadius: 20,
      strokeWidth: 0.75,
    }) {
      Column({ space: 8 }) {
        CcSectionLabel({ text: !this.env.isChinese ? 'System Control' : '系统控制' })

        if (this.remoteLocked && this.remoteCanUnlock) {
          Row({ space: 8 }) {
            Text(!this.env.isChinese ? 'Remote host is locked' : '远端电脑已锁屏或屏保')
              .fontSize(12.5)
              .fontColor(DarkRcPalette.warnText)
              .layoutWeight(1)

            LiquidRowPillButton({
              text: this.canVaultUnlock
                ? (!this.env.isChinese ? 'Unlock' : '一键解锁')
                : (!this.env.isChinese ? 'Unlock' : '输入密码'),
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
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .borderRadius(13)
          .backgroundColor('#11FFFFFF')
          .alignItems(VerticalAlign.Center)
        }

        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(this.hostMac ? Texts.securityFsForceQuitMac(this.env.isChinese) : Texts.securityFsSendCtrlAltDel(this.env.isChinese))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(DarkRcPalette.label)
            if (!this.hostMac) {
              Text(Texts.securityFsSecurityScreenHint(this.env.isChinese))
                .fontSize(11)
                .fontColor(DarkRcPalette.label2)
                .maxLines(2)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          LiquidRowPillButton({
            text: !this.env.isChinese ? 'Send' : '发送',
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
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .borderRadius(13)
        .backgroundColor('#11FFFFFF')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 12 })
    }
  }

  build() {
    if (this.visible) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#0A0A0E16')
          .onClick(() => {
            this.onHaptic();
            this.onDismiss();
          })

        Column() {
          // Only the page measures the sheet. A rim sized from the last subpage must not hold Root open.
          Stack() {
            FloatingGlass({
              cornerRadius: this.sheetCornerRadius,
              darkOverlay: true,
              translucent: true,
              elevation: 24,
              backdrop: this.backdrop,
              frostedFill: CC_FROSTED_FILL,
            }) {
              Column().width('100%').height('100%')
            }
          }
          .width(this.sheetBoxW)
          .height(this.sheetBoxH)
          .position({ x: 0, y: 0 })
          .hitTestBehavior(HitTestMode.None)

          Column() {
            if (this.page === ControlCenterPage.Root) {
              this.buildRootPage()
            } else if (this.page === ControlCenterPage.Display) {
              this.buildSubpage('', 54)
            } else if (this.page === ControlCenterPage.Quality) {
              this.buildSubpage(Texts.sessionFsNavQualityTitle(this.env.isChinese), 56)
            } else if (this.page === ControlCenterPage.Audio) {
              this.buildSubpage(Texts.audioFsAudioSubTitle(this.env.isChinese), 50)
            } else if (this.page === ControlCenterPage.FileTransfer) {
              this.buildFileTransferPage()
            } else if (this.page === ControlCenterPage.Gamepad) {
              this.buildSubpage(Texts.gamepadFsNavGamepadTitle(this.env.isChinese), 52)
            } else if (this.page === ControlCenterPage.KeyboardMouse) {
              ControlCenterKbmPage({
                isEnabled: this.virtualKbmOpen,
                activeProfile: this.kbmActiveProfile,
                gyroSupported: this.gyroSupported,
                isDualColumn: this.isDualColumn,
                backdrop: this.backdrop !== undefined ? this.backdrop : null,
                onBack: () => {
                  this.onPageChange(ControlCenterPage.Root);
                },
                onToggleEnabled: (enabled: boolean) => this.onSetVirtualKbmOpen(enabled),
                onOpenProfiles: () => {
                  this.onPageChange(ControlCenterPage.KeyboardMouseProfiles);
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
                isDualColumn: this.isDualColumn,
                backdrop: this.backdrop !== undefined ? this.backdrop : null,
                onBack: () => {
                  this.onPageChange(ControlCenterPage.KeyboardMouse);
                },
                onSelectProfile: (id: string) => this.onSelectKbmProfile(id),
                onCreateProfile: (name: string) => this.onCreateKbmProfile(name),
                onDuplicateProfile: (id: string) => this.onDuplicateKbmProfile(id),
                onRenameProfile: (id: string, name: string) => this.onRenameKbmProfile(id, name),
                onDeleteProfile: (id: string): boolean => this.onDeleteKbmProfile(id),
                onUndoDelete: (): boolean => this.onUndoDeleteKbmProfile(),
                onResetBuiltin: (id: string) => this.onResetKbmBuiltin(id),
                onExportShareCode: (profile: KbmProfile) => this.onExportKbmShareCode(profile),
                onImportShareCode: (code: string): KbmImportResult => this.onImportKbmShareCode(code),
                onHaptic: () => this.onHaptic(),
              })
            } else if (this.page === ControlCenterPage.Security) {
              this.buildSubpage(Texts.securityFsNavSecurityTitle(this.env.isChinese), 54)
            } else if (this.page === ControlCenterPage.KeyboardShortcuts) {
              MorphShortcutCustomizerContent({
                order: this.morphOrder,
                customKeys: this.morphCustomKeys,
                widthPct: this.morphWidthPct,
                macHost: this.hostMac,
                isDualColumn: this.isDualColumn,
                onAddCustomKey: (def: MorphShortcutDef) => this.onMorphAddCustomKey(def),
                onDeleteCustomKey: (id: string) => this.onMorphDeleteCustomKey(id),
                onWidthPctChange: (pct: number) => this.onMorphWidthPctChange(pct),
                onBack: () => {
                  this.onPageChange(ControlCenterPage.Root);
                },
                onOrderChange: (nextOrder: string[]) => this.onMorphOrderChange(nextOrder),
                onResetDefault: () => this.onMorphResetDefault(),
                onShowToast: (msg: string) => this.onShowToast(msg),
                onHaptic: () => this.onHaptic(),
              })
            } else if (this.page === ControlCenterPage.TouchFeedback) {
              Column({ space: 10 }) {
                CcSubHeader({
                  title: Texts.feedbackSecTouchFeedback(this.env.isChinese),
                  backLabel: Texts.commonBack(this.env.isChinese),
                  titleAccessoryText: this.isFeedbackPrefsDefault() ? '' : Texts.feedbackFbResetDefault(this.env.isChinese),
                  onTitleAccessory: () => {
                    this.onUpdateFeedbackPrefs(new FeedbackPrefs());
                    if (this.scrollSpeedPct !== 100) {
                      this.onSetScrollSpeedPct(100);
                    }
                    if (this.trackpadSensitivityPct !== 100) {
                      this.onSetTrackpadSensitivityPct(100);
                    }
                  },
                  onBack: () => {
                    this.onPageChange(ControlCenterPage.Root);
                  },
                  onClose: () => this.onDismiss(),
                  onHaptic: () => this.onHaptic(),
                })
                Scroll() {
                  FeedbackMatrix({
                    prefs: this.feedbackPrefs,
                    scrollSpeedPct: this.scrollSpeedPct,
                    trackpadSensitivityPct: this.trackpadSensitivityPct,
                    darkOverlay: true,
                    isDualColumn: this.isDualColumn,
                    onChange: (next: FeedbackPrefs) => this.onUpdateFeedbackPrefs(next),
                    onSetScrollSpeedPct: (pct: number) => this.onSetScrollSpeedPct(pct),
                    onSetTrackpadSensitivityPct: (pct: number) => this.onSetTrackpadSensitivityPct(pct),
                    onPreviewHaptic: (level: HapticLevel) => this.onPreviewHaptic(level),
                    onHaptic: () => this.onHaptic(),
                  })
                }
                .scrollBar(BarState.Off)
                .align(Alignment.Top)
                .layoutWeight(this.isDualColumn ? 1 : 0)
                .constraintSize(this.isDualColumn ? undefined : { maxHeight: Math.max(120, this.sheetMaxHeight - 76) })
              }
              .width('100%')
              .height(this.isDualColumn ? '100%' : 'auto')
            } else if (this.page === ControlCenterPage.Guide) {
              Column({ space: 10 }) {
                CcSubHeader({
                  title: !this.env.isChinese ? 'Gesture Guide' : '手势说明',
                  backLabel: Texts.commonBack(this.env.isChinese),
                  onBack: () => {
                    this.onPageChange(ControlCenterPage.Root);
                  },
                  onClose: () => this.onDismiss(),
                  onHaptic: () => this.onHaptic(),
                })
                Scroll() {
                  ControlCenterGuidePage({
                    activeMode: this.touchMode,
                    hostMac: this.hostMac,
                    darkOverlay: true,
                    isDualColumn: this.isDualColumn,
                    onReplayTutorials: () => {
                      this.onDismiss();
                      this.onReplayTutorials();
                    },
                    onHaptic: () => this.onHaptic(),
                  })
                }
                .scrollBar(BarState.Off)
                .align(Alignment.Top)
                .layoutWeight(this.isDualColumn ? 1 : 0)
                .constraintSize(this.isDualColumn ? undefined : { maxHeight: Math.max(120, this.sheetMaxHeight - 76) })
              }
              .width('100%')
              .height(this.isDualColumn ? '100%' : 'auto')
            }
          }
          .width(this.sheetWidth)
          .height(this.isDualColumn && this.page !== ControlCenterPage.Root ? this.sheetMaxHeight : 'auto')
          .constraintSize({ maxHeight: this.sheetMaxHeight })
          .padding({
            left: this.sheetPadH,
            right: this.sheetPadH,
            top: this.sheetPadTop,
            bottom: this.sheetPadBottom,
          })
          .borderRadius(this.sheetCornerRadius)
          .clip(true)

          if (this.sheetBoxW > 0 && this.sheetBoxH > 0) {
            CcSheetOpticalOverlay({
              overlayW: this.sheetBoxW,
              overlayH: this.sheetBoxH,
              cornerRadius: this.sheetCornerRadius,
            })
            .position({ x: 0, y: 0 })
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
          const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
          if (w > 0 && h > 0 && (Math.abs(w - this.sheetBoxW) > 0.5 || Math.abs(h - this.sheetBoxH) > 0.5)) {
            this.sheetBoxW = w;
            this.sheetBoxH = h;
          }
        })
        .onClick(() => {
          // Consume taps inside the sheet so they do not dismiss via the scrim
        })
      }
      .width('100%')
      .height('100%')
    }
  }
}
