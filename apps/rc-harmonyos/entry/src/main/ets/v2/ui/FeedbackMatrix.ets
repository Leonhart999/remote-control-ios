import { MobileUiStrings as Texts } from './MobileUiSpec';
import {
  CapsuleSize,
  DEFAULT_GLASS_BLUR,
  DEFAULT_GLASS_TRANSLUCENCY,
  FeedbackPrefs,
  HapticLevel,
  hapticLevelNext,
} from '../model/Models';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import {
  HairlineDivider,
  LiquidGlassGroup,
  LiquidRowPillButton,
  PillButtonStyle,
  RcSwitch,
} from './DesignSystem';
import { GlassRimStroke } from './GlassBackdrop';
import { MotionCurves, MotionParams, SCALE_PRESS_PILL } from './Motion';
import { DarkRcPalette, getRcPalette, RcPalette, RcRadii } from './Theme';

const MULTIPLIER_MIN_PCT: number = 50;
const MULTIPLIER_MAX_PCT: number = 500;
const MULTIPLIER_STEP_PCT: number = 10;
const COL_RIPPLE_W: number = 48;
const COL_HOLD_W: number = 58;
const COL_HAPTIC_W: number = 54;
const L2_CARD_RADIUS: number = 20;
const L2_CARD_RIM_WIDTH: number = 0.9;
const L2_SPECULAR_RIM_STOPS: Array<[number, string]> = [
  [0.0, '#85FFFFFF'],
  [0.38, '#1FFFFFFF'],
  [0.62, '#0AFFFFFF'],
  [1.0, '#47FFFFFF'],
];

@ComponentV2
struct L2GlassCard {
  @Param contentSpacing: number = 8;
  @BuilderParam content: () => void = this.defaultEmptyBuilder;

  @Local private boxW: number = 0;
  @Local private boxH: number = 0;

  @Builder
  private defaultEmptyBuilder(): void {
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: this.contentSpacing }) {
        this.content()
      }
      .width('100%')
      .padding({ left: 13, right: 13, top: 11, bottom: 11 })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
        const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
        if (w > 0 && h > 0 && (Math.abs(w - this.boxW) > 0.5 || Math.abs(h - this.boxH) > 0.5)) {
          this.boxW = w;
          this.boxH = h;
        }
      })

      if (this.boxW > 0 && this.boxH > 0) {
        GlassRimStroke({
          strokeW: this.boxW,
          strokeH: this.boxH,
          cornerRadius: L2_CARD_RADIUS,
          strokeWidth: L2_CARD_RIM_WIDTH,
          stops: L2_SPECULAR_RIM_STOPS,
        })
      }
    }
    .width('100%')
    .borderRadius(L2_CARD_RADIUS)
    .clip(true)
    .linearGradient({
      angle: 135,
      colors: [
        ['#1AFFFFFF', 0.0],
        ['#11FFFFFF', 1.0],
      ],
    })
  }
}

@ComponentV2
struct L2GlassSwitch {
  @Param checked: boolean = false;
  @Event onCheckedChange: (next: boolean) => void = () => {};
  @Event onHaptic: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Start }) {
      Column()
        .width(18)
        .height(18)
        .borderRadius(9)
        .backgroundColor(this.checked ? '#FF141519' : '#E0FFFFFF')
        .translate({ x: this.checked ? 16 : 0 })
        .animation({ curve: MotionCurves.switchSpring() })
        .hitTestBehavior(HitTestMode.None)
        .focusable(false)
    }
    .width(38)
    .height(22)
    .padding(2)
    .borderRadius(RcRadii.pill)
    .backgroundColor(this.checked ? '#FFFFFFFF' : '#57000000')
    .border(
      this.checked
        ? { width: 0, color: '#00000000' }
        : { width: 0.5, color: '#29FFFFFF', radius: RcRadii.pill },
    )
    .animation({ duration: 180, curve: Curve.EaseInOut })
    .onClick(() => {
      this.onHaptic();
      this.onCheckedChange(!this.checked);
    })
  }
}

function isDefaultFeedbackPrefs(p: FeedbackPrefs): boolean {
  return (
    p.trackpadRipple === true &&
    p.trackpadHoldRing === true &&
    p.trackpadHaptic === HapticLevel.LIGHT &&
    p.directRipple === true &&
    p.directHoldRing === true &&
    p.directHaptic === HapticLevel.LIGHT &&
    p.nativeTouchHaptic === HapticLevel.LIGHT &&
    p.keyboardWheelHaptic === HapticLevel.LIGHT &&
    p.uiHaptic === HapticLevel.LIGHT &&
    p.showScrollWheel === true &&
    p.showPanWheel === true &&
    p.threeFingerAutoIme === true &&
    p.tapTextAutoIme === true &&
    p.capsuleSize === CapsuleSize.MEDIUM &&
    p.glassTranslucency === DEFAULT_GLASS_TRANSLUCENCY &&
    p.glassBlur === DEFAULT_GLASS_BLUR
  );
}

function hapticLabel(zh: boolean, level: HapticLevel): string {
  switch (level) {
    case HapticLevel.OFF:
      return Texts.feedbackFbHapticOff(zh);
    case HapticLevel.LIGHT:
      return Texts.feedbackFbHapticLight(zh);
    case HapticLevel.MEDIUM:
      return Texts.feedbackFbHapticMedium(zh);
    case HapticLevel.STRONG:
      return Texts.feedbackFbHapticStrong(zh);
  }
}

@ComponentV2
struct FeedbackTogglePill {
  @Param isEnabled: boolean = true;
  @Param darkOverlay: boolean = false;
  @Event onToggle: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private pressed: boolean = false;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(this.isEnabled ? Texts.feedbackFbToggleOn(this.env.isChinese) : Texts.feedbackFbToggleOff(this.env.isChinese))
        .fontSize(this.darkOverlay ? 10 : 11.5)
        .fontWeight(600)
        .fontColor(
          this.darkOverlay
            ? (this.isEnabled ? '#FF141519' : '#B8FFFFFF')
            : (this.isEnabled ? this.palette.onPrimary : this.palette.label3),
        )
        .maxLines(1)
    }
    .constraintSize({ minWidth: 42 })
    .height(this.darkOverlay ? 22 : 26)
    .padding({ left: 8, right: 8 })
    .borderRadius(RcRadii.pill)
    .backgroundColor(
      this.darkOverlay
        ? (this.isEnabled ? '#FFFFFFFF' : '#17FFFFFF')
        : (this.isEnabled ? this.palette.accent : this.palette.bgField),
    )
    .border(
      this.darkOverlay || this.isEnabled
        ? { width: 0, color: '#00000000' }
        : { width: 0.75, color: this.palette.separator, radius: RcRadii.pill },
    )
    .scale({
      x: this.pressed ? SCALE_PRESS_PILL : 1.0,
      y: this.pressed ? SCALE_PRESS_PILL : 1.0,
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
      this.onToggle();
    })
  }
}

@ComponentV2
struct HapticLevelPill {
  @Param level: HapticLevel = HapticLevel.MEDIUM;
  @Param darkOverlay: boolean = false;
  @Event onCycle: (next: HapticLevel) => void = () => {};

  @Local private pressed: boolean = false;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Computed
  get isActive(): boolean {
    return this.level !== HapticLevel.OFF;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text(hapticLabel(this.env.isChinese, this.level))
        .fontSize(this.darkOverlay ? 10 : 11.5)
        .fontWeight(600)
        .fontColor(
          this.darkOverlay
            ? (this.isActive ? '#FF141519' : '#B8FFFFFF')
            : (this.isActive ? this.palette.onPrimary : this.palette.label3),
        )
        .maxLines(1)
    }
    .constraintSize({ minWidth: 42 })
    .height(this.darkOverlay ? 22 : 26)
    .padding({ left: 8, right: 8 })
    .borderRadius(RcRadii.pill)
    .backgroundColor(
      this.darkOverlay
        ? (this.isActive ? '#FFFFFFFF' : '#17FFFFFF')
        : (this.isActive ? this.palette.accent : this.palette.bgField),
    )
    .border(
      this.darkOverlay || this.isActive
        ? { width: 0, color: '#00000000' }
        : { width: 0.75, color: this.palette.separator, radius: RcRadii.pill },
    )
    .scale({
      x: this.pressed ? SCALE_PRESS_PILL : 1.0,
      y: this.pressed ? SCALE_PRESS_PILL : 1.0,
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
      const next: HapticLevel = hapticLevelNext(this.level);
      this.onCycle(next);
    })
  }
}

@ComponentV2
export struct FeedbackMatrixTable {
  @Param prefs: FeedbackPrefs = new FeedbackPrefs();
  @Param darkOverlay: boolean = false;
  @Event onChange: (next: FeedbackPrefs) => void = () => {};
  @Event onPreviewHaptic: (level: HapticLevel) => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Builder
  private buildDash(colWidth: number): void {
    Text('—')
      .fontSize(13)
      .fontColor(this.palette.label3)
      .textAlign(TextAlign.Center)
      .width(colWidth)
  }

  build() {
    Column() {
      // Header row
      Row() {
        Text(Texts.feedbackFbColMode(this.env.isChinese))
          .fontSize(this.darkOverlay ? 11 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#8FFFFFFF' : this.palette.label3)
          .layoutWeight(1)
        Text(Texts.feedbackFbColRipple(this.env.isChinese))
          .fontSize(this.darkOverlay ? 11 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#8FFFFFFF' : this.palette.label3)
          .textAlign(TextAlign.Center)
          .width(COL_RIPPLE_W)
        Text(Texts.feedbackFbColHoldRing(this.env.isChinese))
          .fontSize(this.darkOverlay ? 11 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#8FFFFFFF' : this.palette.label3)
          .textAlign(TextAlign.Center)
          .width(COL_HOLD_W)
        Text(Texts.feedbackFbColHaptic(this.env.isChinese))
          .fontSize(this.darkOverlay ? 11 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#8FFFFFFF' : this.palette.label3)
          .textAlign(TextAlign.Center)
          .width(COL_HAPTIC_W)
      }
      .width('100%')
      .padding({
        left: this.darkOverlay ? 0 : 14,
        right: this.darkOverlay ? 0 : 14,
        top: this.darkOverlay ? 2 : 10,
        bottom: this.darkOverlay ? 6 : 8,
      })
      .alignItems(VerticalAlign.Center)

      HairlineDivider({
        insetStart: this.darkOverlay ? 0 : 14,
        insetEnd: this.darkOverlay ? 0 : 14,
        darkOverlay: this.darkOverlay,
      })

      // Row 1: Trackpad
      Row() {
        Text(Texts.sessionFsTrackpad(this.env.isChinese))
          .fontSize(this.darkOverlay ? 12.5 : 14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#FAFFFFFF' : this.palette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Stack({ alignContent: Alignment.Center }) {
          FeedbackTogglePill({
            isEnabled: this.prefs.trackpadRipple,
            darkOverlay: this.darkOverlay,
            onToggle: () => {
              this.onChange(this.prefs.copy({ trackpadRipple: !this.prefs.trackpadRipple }));
            },
            onHaptic: () => this.onHaptic(),
          })
        }
        .width(COL_RIPPLE_W)
        Stack({ alignContent: Alignment.Center }) {
          FeedbackTogglePill({
            isEnabled: this.prefs.trackpadHoldRing,
            darkOverlay: this.darkOverlay,
            onToggle: () => {
              this.onChange(this.prefs.copy({ trackpadHoldRing: !this.prefs.trackpadHoldRing }));
            },
            onHaptic: () => this.onHaptic(),
          })
        }
        .width(COL_HOLD_W)
        Stack({ alignContent: Alignment.Center }) {
          HapticLevelPill({
            level: this.prefs.trackpadHaptic,
            darkOverlay: this.darkOverlay,
            onCycle: (next: HapticLevel) => {
              this.onPreviewHaptic(next);
              this.onChange(this.prefs.copy({ trackpadHaptic: next }));
            },
          })
        }
        .width(COL_HAPTIC_W)
      }
      .width('100%')
      .padding({
        left: this.darkOverlay ? 0 : 14,
        right: this.darkOverlay ? 0 : 14,
        top: this.darkOverlay ? 7 : 9,
        bottom: this.darkOverlay ? 7 : 9,
      })
      .alignItems(VerticalAlign.Center)

      HairlineDivider({
        insetStart: this.darkOverlay ? 0 : 14,
        insetEnd: this.darkOverlay ? 0 : 14,
        darkOverlay: this.darkOverlay,
      })

      // Row 2: Direct Touch
      Row() {
        Text(Texts.feedbackFbRowDirect(this.env.isChinese))
          .fontSize(this.darkOverlay ? 12.5 : 14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#FAFFFFFF' : this.palette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Stack({ alignContent: Alignment.Center }) {
          FeedbackTogglePill({
            isEnabled: this.prefs.directRipple,
            darkOverlay: this.darkOverlay,
            onToggle: () => {
              this.onChange(this.prefs.copy({ directRipple: !this.prefs.directRipple }));
            },
            onHaptic: () => this.onHaptic(),
          })
        }
        .width(COL_RIPPLE_W)
        Stack({ alignContent: Alignment.Center }) {
          FeedbackTogglePill({
            isEnabled: this.prefs.directHoldRing,
            darkOverlay: this.darkOverlay,
            onToggle: () => {
              this.onChange(this.prefs.copy({ directHoldRing: !this.prefs.directHoldRing }));
            },
            onHaptic: () => this.onHaptic(),
          })
        }
        .width(COL_HOLD_W)
        Stack({ alignContent: Alignment.Center }) {
          HapticLevelPill({
            level: this.prefs.directHaptic,
            darkOverlay: this.darkOverlay,
            onCycle: (next: HapticLevel) => {
              this.onPreviewHaptic(next);
              this.onChange(this.prefs.copy({ directHaptic: next }));
            },
          })
        }
        .width(COL_HAPTIC_W)
      }
      .width('100%')
      .padding({
        left: this.darkOverlay ? 0 : 14,
        right: this.darkOverlay ? 0 : 14,
        top: this.darkOverlay ? 7 : 9,
        bottom: this.darkOverlay ? 7 : 9,
      })
      .alignItems(VerticalAlign.Center)

      HairlineDivider({
        insetStart: this.darkOverlay ? 0 : 14,
        insetEnd: this.darkOverlay ? 0 : 14,
        darkOverlay: this.darkOverlay,
      })

      // Row 3: Native Touch
      Row() {
        Text(Texts.feedbackFbRowNative(this.env.isChinese))
          .fontSize(this.darkOverlay ? 12.5 : 14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#FAFFFFFF' : this.palette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        this.buildDash(COL_RIPPLE_W)
        this.buildDash(COL_HOLD_W)
        Stack({ alignContent: Alignment.Center }) {
          HapticLevelPill({
            level: this.prefs.nativeTouchHaptic,
            darkOverlay: this.darkOverlay,
            onCycle: (next: HapticLevel) => {
              this.onPreviewHaptic(next);
              this.onChange(this.prefs.copy({ nativeTouchHaptic: next }));
            },
          })
        }
        .width(COL_HAPTIC_W)
      }
      .width('100%')
      .padding({
        left: this.darkOverlay ? 0 : 14,
        right: this.darkOverlay ? 0 : 14,
        top: this.darkOverlay ? 7 : 9,
        bottom: this.darkOverlay ? 7 : 9,
      })
      .alignItems(VerticalAlign.Center)

      HairlineDivider({
        insetStart: this.darkOverlay ? 0 : 14,
        insetEnd: this.darkOverlay ? 0 : 14,
        darkOverlay: this.darkOverlay,
      })

      // Row 4: Keys & Wheel
      Row() {
        Text(Texts.feedbackFbRowKeysWheel(this.env.isChinese))
          .fontSize(this.darkOverlay ? 12.5 : 14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#FAFFFFFF' : this.palette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        this.buildDash(COL_RIPPLE_W)
        this.buildDash(COL_HOLD_W)
        Stack({ alignContent: Alignment.Center }) {
          HapticLevelPill({
            level: this.prefs.keyboardWheelHaptic,
            darkOverlay: this.darkOverlay,
            onCycle: (next: HapticLevel) => {
              this.onPreviewHaptic(next);
              this.onChange(this.prefs.copy({ keyboardWheelHaptic: next }));
            },
          })
        }
        .width(COL_HAPTIC_W)
      }
      .width('100%')
      .padding({
        left: this.darkOverlay ? 0 : 14,
        right: this.darkOverlay ? 0 : 14,
        top: this.darkOverlay ? 7 : 9,
        bottom: this.darkOverlay ? 7 : 9,
      })
      .alignItems(VerticalAlign.Center)

      HairlineDivider({
        insetStart: this.darkOverlay ? 0 : 14,
        insetEnd: this.darkOverlay ? 0 : 14,
        darkOverlay: this.darkOverlay,
      })

      // Row 5: UI Controls
      Row() {
        Text(Texts.feedbackFbRowUi(this.env.isChinese))
          .fontSize(this.darkOverlay ? 12.5 : 14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#FAFFFFFF' : this.palette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        this.buildDash(COL_RIPPLE_W)
        this.buildDash(COL_HOLD_W)
        Stack({ alignContent: Alignment.Center }) {
          HapticLevelPill({
            level: this.prefs.uiHaptic,
            darkOverlay: this.darkOverlay,
            onCycle: (next: HapticLevel) => {
              this.onPreviewHaptic(next);
              this.onChange(this.prefs.copy({ uiHaptic: next }));
            },
          })
        }
        .width(COL_HAPTIC_W)
      }
      .width('100%')
      .padding({
        left: this.darkOverlay ? 0 : 14,
        right: this.darkOverlay ? 0 : 14,
        top: this.darkOverlay ? 7 : 9,
        bottom: this.darkOverlay ? 4 : 10,
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }
}

@ComponentV2
struct FeedbackSwitchRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param checked: boolean = false;
  @Param darkOverlay: boolean = false;
  @Event onToggle: (next: boolean) => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  build() {
    Row({ space: this.darkOverlay ? 10 : 12 }) {
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(this.darkOverlay ? 12 : 13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#FAFFFFFF' : this.palette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.darkOverlay && this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(this.palette.label2)
            .lineHeight(15)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.darkOverlay) {
        L2GlassSwitch({
          checked: this.checked,
          onCheckedChange: (next: boolean) => {
            this.onToggle(next);
          },
          onHaptic: () => this.onHaptic(),
        })
      } else {
        RcSwitch({
          checked: this.checked,
          darkOverlay: false,
          onCheckedChange: (next: boolean) => {
            this.onToggle(next);
          },
          onHaptic: () => this.onHaptic(),
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: this.darkOverlay ? 40 : 48 })
    .padding({
      left: this.darkOverlay ? 0 : 14,
      right: this.darkOverlay ? 0 : 14,
      top: this.darkOverlay ? 6 : 8,
      bottom: this.darkOverlay ? 6 : 8,
    })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct FeedbackWheelToggles {
  @Param prefs: FeedbackPrefs = new FeedbackPrefs();
  @Param scrollSpeedPct: number = 100;
  @Param trackpadSensitivityPct: number = 100;
  @Param darkOverlay: boolean = false;
  @Event onChange: (next: FeedbackPrefs) => void = () => {};
  @Event onSetScrollSpeedPct: (pct: number) => void = () => {};
  @Event onSetTrackpadSensitivityPct: (pct: number) => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  build() {
    Column() {
      if (this.darkOverlay) {
        Text(!this.env.isChinese ? 'Helpers & Auto Keyboard' : '辅助控件与自动键盘')
          .fontSize(11)
          .fontWeight(600)
          .fontColor('#C2FFFFFF')
          .width('100%')
          .padding({ bottom: 2 })
        FeedbackMultiplierRow({
          title: Texts.feedbackFbScrollSpeedTitle(this.env.isChinese),
          pct: this.scrollSpeedPct,
          onSelect: (pct: number) => this.onSetScrollSpeedPct(pct),
          onHaptic: () => this.onHaptic(),
        })
        FeedbackMultiplierRow({
          title: Texts.feedbackFbTrackpadSensitivityTitle(this.env.isChinese),
          pct: this.trackpadSensitivityPct,
          onSelect: (pct: number) => this.onSetTrackpadSensitivityPct(pct),
          onHaptic: () => this.onHaptic(),
        })
        HairlineDivider({
          insetStart: 0,
          insetEnd: 0,
          darkOverlay: true,
        })
      }
      FeedbackSwitchRow({
        title: Texts.feedbackFbScrollWheelTitle(this.env.isChinese),
        subtitle: Texts.feedbackFbScrollWheelSubtitle(this.env.isChinese),
        checked: this.prefs.showScrollWheel,
        darkOverlay: this.darkOverlay,
        onToggle: (next: boolean) => {
          this.onChange(this.prefs.copy({ showScrollWheel: next }));
        },
        onHaptic: () => this.onHaptic(),
      })
      HairlineDivider({
        insetStart: this.darkOverlay ? 0 : 14,
        insetEnd: this.darkOverlay ? 0 : 14,
        darkOverlay: this.darkOverlay,
      })
      FeedbackSwitchRow({
        title: Texts.feedbackFbPanWheelTitle(this.env.isChinese),
        subtitle: Texts.feedbackFbPanWheelSubtitle(this.env.isChinese),
        checked: this.prefs.showPanWheel,
        darkOverlay: this.darkOverlay,
        onToggle: (next: boolean) => {
          this.onChange(this.prefs.copy({ showPanWheel: next }));
        },
        onHaptic: () => this.onHaptic(),
      })
      HairlineDivider({
        insetStart: this.darkOverlay ? 0 : 14,
        insetEnd: this.darkOverlay ? 0 : 14,
        darkOverlay: this.darkOverlay,
      })
      FeedbackSwitchRow({
        title: Texts.feedbackFbThreeFingerAutoImeTitle(this.env.isChinese),
        subtitle: Texts.feedbackFbThreeFingerAutoImeSubtitle(this.env.isChinese),
        checked: this.prefs.threeFingerAutoIme,
        darkOverlay: this.darkOverlay,
        onToggle: (next: boolean) => {
          this.onChange(this.prefs.copy({ threeFingerAutoIme: next }));
        },
        onHaptic: () => this.onHaptic(),
      })
      HairlineDivider({
        insetStart: this.darkOverlay ? 0 : 14,
        insetEnd: this.darkOverlay ? 0 : 14,
        darkOverlay: this.darkOverlay,
      })
      FeedbackSwitchRow({
        title: Texts.feedbackFbTapTextAutoImeTitle(this.env.isChinese),
        subtitle: Texts.feedbackFbTapTextAutoImeSubtitle(this.env.isChinese),
        checked: this.prefs.tapTextAutoIme,
        darkOverlay: this.darkOverlay,
        onToggle: (next: boolean) => {
          this.onChange(this.prefs.copy({ tapTextAutoIme: next }));
        },
        onHaptic: () => this.onHaptic(),
      })
    }
    .width('100%')
  }
}

@ComponentV2
export struct FeedbackAppearanceSection {
  @Param prefs: FeedbackPrefs = new FeedbackPrefs();
  @Param darkOverlay: boolean = false;
  @Event onChange: (next: FeedbackPrefs) => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  build() {
    Column() {
      Row() {
        Text(Texts.feedbackFbAppearanceCardTitle(this.env.isChinese))
          .fontSize(this.darkOverlay ? 11 : 12)
          .fontWeight(600)
          .fontColor(this.darkOverlay ? '#C2FFFFFF' : this.palette.label2)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({
        left: this.darkOverlay ? 0 : 14,
        right: this.darkOverlay ? 0 : 14,
        top: this.darkOverlay ? 0 : 10,
        bottom: this.darkOverlay ? 4 : 8,
      })
      .alignItems(VerticalAlign.Center)

      if (!this.darkOverlay) {
        HairlineDivider({ insetStart: 14, insetEnd: 14, darkOverlay: false })
      }
      FeedbackCapsuleSizeRow({
        selected: this.prefs.capsuleSize,
        darkOverlay: this.darkOverlay,
        onSelect: (next: CapsuleSize) => {
          this.onChange(this.prefs.copy({ capsuleSize: next }));
        },
        onHaptic: () => this.onHaptic(),
      })
      HairlineDivider({
        insetStart: this.darkOverlay ? 0 : 14,
        insetEnd: this.darkOverlay ? 0 : 14,
        darkOverlay: this.darkOverlay,
      })
      FeedbackPercentSliderRow({
        title: Texts.settingsGlassTranslucencyTitle(this.env.isChinese),
        value: this.prefs.glassTranslucency,
        darkOverlay: this.darkOverlay,
        onPreviewValue: (next: number) => {
          this.env.glassTranslucency = next;
        },
        onChangeValue: (next: number) => {
          this.onChange(this.prefs.copy({ glassTranslucency: next }));
        },
      })
      if (!this.darkOverlay) {
        HairlineDivider({ insetStart: 14, insetEnd: 14, darkOverlay: false })
      }
      FeedbackPercentSliderRow({
        title: Texts.settingsGlassBlurTitle(this.env.isChinese),
        value: this.prefs.glassBlur,
        darkOverlay: this.darkOverlay,
        onPreviewValue: (next: number) => {
          this.env.glassBlur = next;
        },
        onChangeValue: (next: number) => {
          this.onChange(this.prefs.copy({ glassBlur: next }));
        },
      })
    }
    .width('100%')
  }
}

@ComponentV2
struct FeedbackMultiplierRow {
  @Param title: string = '';
  @Param pct: number = 100;
  @Event onSelect: (pct: number) => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private trackWidth: number = 280;
  @Local private dragging: boolean = false;
  @Local private dragFraction: number = 0;
  private downX: number = 0;
  private downY: number = 0;
  private claimed: boolean = false;
  private gestureRejected: boolean = false;
  private lastSnappedPct: number = 100;

  private clampUnit(v: number): number {
    return Math.max(0, Math.min(1, v));
  }

  private fractionFromX(localX: number): number {
    const w: number = this.trackWidth > 0 ? this.trackWidth : 280;
    return this.clampUnit(localX / w);
  }

  private pctFromFraction(frac: number): number {
    const raw: number = MULTIPLIER_MIN_PCT + this.clampUnit(frac) * (MULTIPLIER_MAX_PCT - MULTIPLIER_MIN_PCT);
    const snapped: number = Math.round(raw / MULTIPLIER_STEP_PCT) * MULTIPLIER_STEP_PCT;
    return Math.max(MULTIPLIER_MIN_PCT, Math.min(MULTIPLIER_MAX_PCT, snapped));
  }

  @Computed
  get effectiveFraction(): number {
    if (this.dragging) {
      return this.clampUnit(this.dragFraction);
    }
    return this.clampUnit((this.pct - MULTIPLIER_MIN_PCT) / (MULTIPLIER_MAX_PCT - MULTIPLIER_MIN_PCT));
  }

  @Computed
  get shownPct(): number {
    if (this.dragging) {
      return this.pctFromFraction(this.dragFraction);
    }
    return Math.max(MULTIPLIER_MIN_PCT, Math.min(MULTIPLIER_MAX_PCT, Math.round(this.pct)));
  }

  @Computed
  get valueDisplay(): string {
    const p: number = this.shownPct;
    return `${(p / 100).toFixed(p % 10 === 0 ? 1 : 2)}x`;
  }

  @Builder
  private buildLabelLayer(labelColor: string, valueColor: string): void {
    Row({ space: 8 }) {
      Text(this.title)
        .fontSize(11.5)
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
    .height(34)
    .padding({ left: 13, right: 13 })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Start }) {
        this.buildLabelLayer('#E6FFFFFF', '#E6FFFFFF')

        if (this.effectiveFraction > 0.001) {
          Row() {
            this.buildLabelLayer('#FF141519', '#FF141519')
          }
          .width(`${this.effectiveFraction * 100}%`)
          .height(34)
          .backgroundColor('#FFFFFFFF')
          .borderRadius(RcRadii.pill)
          .clip(true)
          .hitTestBehavior(HitTestMode.None)
        }
      }
      .width('100%')
      .height(34)
      .borderRadius(RcRadii.pill)
      .clip(true)
      .backgroundColor('#5C000000')
      .border({ width: 0.5, color: '#21FFFFFF', radius: RcRadii.pill })
      .scale({ x: this.dragging ? 1.01 : 1, y: this.dragging ? 1.07 : 1 })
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
          this.lastSnappedPct = this.shownPct;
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
                const frac: number = this.fractionFromX(pt.x);
                this.dragFraction = frac;
                this.lastSnappedPct = this.pctFromFraction(frac);
                this.onHaptic();
              } else {
                this.gestureRejected = true;
              }
            }
          } else {
            event.stopPropagation();
            const frac: number = this.fractionFromX(pt.x);
            this.dragFraction = frac;
            const nextPct: number = this.pctFromFraction(frac);
            if (nextPct !== this.lastSnappedPct) {
              this.lastSnappedPct = nextPct;
              this.onHaptic();
            }
          }
        } else if (event.type === TouchType.Up) {
          if (this.claimed) {
            event.stopPropagation();
            const frac: number = this.fractionFromX(pt.x);
            const finalPct: number = this.pctFromFraction(frac);
            this.dragging = false;
            this.claimed = false;
            this.gestureRejected = false;
            this.onSelect(finalPct);
          } else if (!this.gestureRejected) {
            event.stopPropagation();
            const frac: number = this.fractionFromX(pt.x);
            const finalPct: number = this.pctFromFraction(frac);
            this.onHaptic();
            this.onSelect(finalPct);
          } else {
            this.gestureRejected = false;
          }
        } else if (event.type === TouchType.Cancel) {
          if (this.claimed) {
            const finalPct: number = this.pctFromFraction(this.dragFraction);
            this.dragging = false;
            this.claimed = false;
            this.onSelect(finalPct);
          }
          this.gestureRejected = false;
        }
      })
    }
    .width('100%')
    .padding({
      left: 0,
      right: 0,
      top: 4,
      bottom: 4,
    })
  }
}

@ComponentV2
struct FeedbackCapsuleSizeRow {
  @Param selected: CapsuleSize = CapsuleSize.MEDIUM;
  @Param darkOverlay: boolean = false;
  @Event onSelect: (next: CapsuleSize) => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Builder
  private buildSegment(size: CapsuleSize, label: string): void {
    Stack({ alignContent: Alignment.Center }) {
      Text(label)
        .fontSize(this.darkOverlay ? 10.5 : 12)
        .lineHeight(14)
        .fontWeight(this.selected === size ? 600 : FontWeight.Medium)
        .fontColor(this.selected === size ? '#FF141519' : (this.darkOverlay ? '#C2FFFFFF' : this.palette.label2))
        .textAlign(TextAlign.Center)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .height(22)
    .padding({ left: 2, right: 2 })
    .borderRadius(RcRadii.pill)
    .backgroundColor(this.selected === size ? '#FFFFFFFF' : '#00000000')
    .onClick(() => {
      if (this.selected === size) {
        return;
      }
      this.onHaptic();
      this.onSelect(size);
    })
  }

  build() {
    Row({ space: 10 }) {
      Text(Texts.feedbackFbCapsuleSizeShort(this.env.isChinese))
        .fontSize(this.darkOverlay ? 12 : 14)
        .lineHeight(this.darkOverlay ? 15 : 18)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.darkOverlay ? '#FAFFFFFF' : this.palette.label)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Row({ space: 2 }) {
        this.buildSegment(CapsuleSize.SMALL, Texts.feedbackFbCapsuleSizeSmall(this.env.isChinese))
        this.buildSegment(CapsuleSize.MEDIUM, Texts.feedbackFbCapsuleSizeMedium(this.env.isChinese))
        this.buildSegment(CapsuleSize.LARGE, Texts.feedbackFbCapsuleSizeLarge(this.env.isChinese))
      }
      .width(114)
      .height(28)
      .padding(3)
      .borderRadius(RcRadii.pill)
      .backgroundColor(this.darkOverlay ? '#4D000000' : this.palette.bgField)
      .border({ width: 0.5, color: this.darkOverlay ? '#1FFFFFFF' : this.palette.separator, radius: RcRadii.pill })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .constraintSize({ minHeight: this.darkOverlay ? 40 : 48 })
    .padding({
      left: this.darkOverlay ? 0 : 14,
      right: this.darkOverlay ? 0 : 14,
      top: this.darkOverlay ? 6 : 11,
      bottom: this.darkOverlay ? 6 : 11,
    })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
struct FeedbackPercentSliderRow {
  @Param title: string = '';
  @Param value: number = DEFAULT_GLASS_TRANSLUCENCY;
  @Param darkOverlay: boolean = false;
  @Event onPreviewValue: (next: number) => void = () => {};
  @Event onChangeValue: (next: number) => void = () => {};

  @Local private dragging: boolean = false;
  @Local private draggedValue: number = DEFAULT_GLASS_TRANSLUCENCY;
  @Local private trackWidthVp: number = 1;
  private env: WindowEnvStore = windowEnv;

  aboutToAppear(): void {
    this.draggedValue = this.value;
  }

  @Monitor('value')
  onValuePropChanged(): void {
    if (!this.dragging) {
      this.draggedValue = this.value;
    }
  }

  @Computed
  get displayValue(): number {
    return this.dragging ? this.draggedValue : this.value;
  }

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  private valueFromTouchX(x: number): number {
    const w: number = Math.max(1, this.trackWidthVp);
    const frac: number = Math.max(0, Math.min(1, x / w));
    return Math.max(0, Math.min(100, Math.round(frac * 100)));
  }

  build() {
    Column({ space: this.darkOverlay ? 5 : 4 }) {
      Row({ space: 12 }) {
        Text(this.title)
          .fontSize(this.darkOverlay ? 11.5 : 14)
          .lineHeight(this.darkOverlay ? 14 : 18)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? '#FAFFFFFF' : this.palette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(`${Math.round(this.displayValue)}%`)
          .fontSize(this.darkOverlay ? 11 : 12)
          .fontWeight(600)
          .fontColor(this.darkOverlay ? '#C2FFFFFF' : this.palette.label2)
          .maxLines(1)
      }
      .width('100%')
      .padding({ left: this.darkOverlay ? 2 : 0, right: this.darkOverlay ? 2 : 0 })
      .alignItems(VerticalAlign.Center)

      if (this.darkOverlay) {
        Stack({ alignContent: Alignment.Start }) {
          if (this.trackWidthVp > 1 && this.displayValue > 0) {
            Column()
              .width(Math.max(0, Math.min(this.trackWidthVp, this.trackWidthVp * (this.displayValue / 100))))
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
        .border({ width: 0.5, color: '#1FFFFFFF', radius: RcRadii.pill })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
          if (w > 0 && Math.abs(w - this.trackWidthVp) > 0.5) {
            this.trackWidthVp = w;
          }
        })
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down || event.type === TouchType.Move) {
            const x: number = event.touches.length > 0 ? event.touches[0].x : 0;
            const next: number = this.valueFromTouchX(x);
            this.dragging = true;
            if (next !== this.draggedValue) {
              this.draggedValue = next;
              this.onPreviewValue(next);
            }
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            if (this.dragging) {
              const committed: number = this.draggedValue;
              this.dragging = false;
              this.onChangeValue(committed);
            }
          }
        })
      } else {
        Slider({
          value: this.displayValue,
          min: 0,
          max: 100,
          step: 1,
          style: SliderStyle.OutSet,
        })
          .width('100%')
          .trackThickness(4)
          .blockColor('#FFFFFFFF')
          .selectedColor(this.palette.accent)
          .trackColor(this.palette.separator)
          .onChange((val: number, mode: SliderChangeMode) => {
            const rounded: number = Math.max(0, Math.min(100, Math.round(val)));
            if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
              this.dragging = true;
              if (rounded !== this.draggedValue) {
                this.draggedValue = rounded;
                this.onPreviewValue(rounded);
              }
            } else {
              this.dragging = false;
              this.draggedValue = rounded;
              this.onChangeValue(rounded);
            }
          })
      }
    }
    .width('100%')
    .padding({
      left: this.darkOverlay ? 0 : 14,
      right: this.darkOverlay ? 0 : 14,
      top: this.darkOverlay ? 6 : 10,
      bottom: this.darkOverlay ? 2 : 8,
    })
  }
}

@ComponentV2
export struct FeedbackMatrixFooter {
  @Param prefs: FeedbackPrefs = new FeedbackPrefs();
  @Param darkOverlay: boolean = false;
  @Param showReset: boolean = false;
  @Event onReset: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Computed
  get isModified(): boolean {
    return !isDefaultFeedbackPrefs(this.prefs);
  }

  build() {
    Column({ space: 8 }) {
      if (this.prefs.hasHoldCueWarning()) {
        Row() {
          Text(Texts.feedbackFbHoldCueWarning(this.env.isChinese))
            .fontSize(12)
            .fontColor(this.palette.warnText)
            .lineHeight(17)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .borderRadius(12)
        .backgroundColor(this.palette.warnTint)
      }

      Row({ space: 10 }) {
        Text(Texts.feedbackFbNativeNote(this.env.isChinese))
          .fontSize(12)
          .fontColor(this.palette.label3)
          .lineHeight(17)
          .layoutWeight(1)

        if (this.showReset && this.isModified) {
          LiquidRowPillButton({
            text: Texts.feedbackFbResetDefault(this.env.isChinese),
            pillStyle: PillButtonStyle.Secondary,
            darkOverlay: this.darkOverlay,
            onAction: () => {
              this.onReset();
            },
            onHaptic: () => this.onHaptic(),
          })
        }
      }
      .width('100%')
      .padding({ left: 4, right: 4 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }
}

@ComponentV2
export struct FeedbackMatrix {
  @Param prefs: FeedbackPrefs = new FeedbackPrefs();
  @Param scrollSpeedPct: number = 100;
  @Param trackpadSensitivityPct: number = 100;
  @Param darkOverlay: boolean = false;
  @Param isDualColumn: boolean = false;
  @Event onChange: (next: FeedbackPrefs) => void = () => {};
  @Event onSetScrollSpeedPct: (pct: number) => void = () => {};
  @Event onSetTrackpadSensitivityPct: (pct: number) => void = () => {};
  @Event onPreviewHaptic: (level: HapticLevel) => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Builder
  private buildDarkLeftCard(): void {
    L2GlassCard({ contentSpacing: 8 }) {
      FeedbackMatrixTable({
        prefs: this.prefs,
        darkOverlay: true,
        onChange: (next: FeedbackPrefs) => this.onChange(next),
        onPreviewHaptic: (level: HapticLevel) => this.onPreviewHaptic(level),
        onHaptic: () => this.onHaptic(),
      })

      if (this.prefs.hasHoldCueWarning()) {
        Row() {
          Text(Texts.feedbackFbHoldCueWarning(this.env.isChinese))
            .fontSize(10.5)
            .lineHeight(14)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFE08A')
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .borderRadius(12)
        .backgroundColor('#24FFD166')
        .border({ width: 0.5, color: '#57FFD166', radius: 12 })
      }
    }
  }

  @Builder
  private buildDarkRightCards(): void {
    Column({ space: this.isDualColumn ? 12 : 10 }) {
      L2GlassCard({ contentSpacing: 4 }) {
        FeedbackWheelToggles({
          prefs: this.prefs,
          scrollSpeedPct: this.scrollSpeedPct,
          trackpadSensitivityPct: this.trackpadSensitivityPct,
          darkOverlay: true,
          onChange: (next: FeedbackPrefs) => this.onChange(next),
          onSetScrollSpeedPct: (pct: number) => this.onSetScrollSpeedPct(pct),
          onSetTrackpadSensitivityPct: (pct: number) => this.onSetTrackpadSensitivityPct(pct),
          onHaptic: () => this.onHaptic(),
        })
      }

      L2GlassCard({ contentSpacing: 4 }) {
        FeedbackAppearanceSection({
          prefs: this.prefs,
          darkOverlay: true,
          onChange: (next: FeedbackPrefs) => this.onChange(next),
          onHaptic: () => this.onHaptic(),
        })
      }
    }
    .width('100%')
  }

  build() {
    if (this.darkOverlay) {
      if (this.isDualColumn) {
        Row({ space: 12 }) {
          Column() {
            this.buildDarkLeftCard()
          }
          .layoutWeight(58)

          Column() {
            this.buildDarkRightCards()
          }
          .layoutWeight(42)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        Column({ space: 10 }) {
          this.buildDarkLeftCard()
          this.buildDarkRightCards()
        }
        .width('100%')
      }
    } else if (this.isDualColumn) {
      Column({ space: 8 }) {
        Row({ space: 10 }) {
          Column() {
            LiquidGlassGroup({ cornerRadius: RcRadii.card, darkOverlay: false }) {
              FeedbackMatrixTable({
                prefs: this.prefs,
                darkOverlay: false,
                onChange: (next: FeedbackPrefs) => this.onChange(next),
                onPreviewHaptic: (level: HapticLevel) => this.onPreviewHaptic(level),
                onHaptic: () => this.onHaptic(),
              })
            }
          }
          .layoutWeight(58)

          Column({ space: 10 }) {
            LiquidGlassGroup({ cornerRadius: RcRadii.card, darkOverlay: false }) {
              FeedbackWheelToggles({
                prefs: this.prefs,
                darkOverlay: false,
                onChange: (next: FeedbackPrefs) => this.onChange(next),
                onHaptic: () => this.onHaptic(),
              })
            }

            LiquidGlassGroup({ cornerRadius: RcRadii.card, darkOverlay: false }) {
              FeedbackAppearanceSection({
                prefs: this.prefs,
                darkOverlay: false,
                onChange: (next: FeedbackPrefs) => this.onChange(next),
                onHaptic: () => this.onHaptic(),
              })
            }
          }
          .layoutWeight(42)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        FeedbackMatrixFooter({
          prefs: this.prefs,
          darkOverlay: false,
          showReset: true,
          onReset: () => {
            this.onChange(new FeedbackPrefs());
          },
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
    } else {
      Column({ space: 10 }) {
        LiquidGlassGroup({ cornerRadius: RcRadii.card, darkOverlay: false }) {
          FeedbackMatrixTable({
            prefs: this.prefs,
            darkOverlay: false,
            onChange: (next: FeedbackPrefs) => this.onChange(next),
            onPreviewHaptic: (level: HapticLevel) => this.onPreviewHaptic(level),
            onHaptic: () => this.onHaptic(),
          })
          HairlineDivider({ insetStart: 14, insetEnd: 14, darkOverlay: false })
          FeedbackWheelToggles({
            prefs: this.prefs,
            darkOverlay: false,
            onChange: (next: FeedbackPrefs) => this.onChange(next),
            onHaptic: () => this.onHaptic(),
          })
        }

        LiquidGlassGroup({ cornerRadius: RcRadii.card, darkOverlay: false }) {
          FeedbackAppearanceSection({
            prefs: this.prefs,
            darkOverlay: false,
            onChange: (next: FeedbackPrefs) => this.onChange(next),
            onHaptic: () => this.onHaptic(),
          })
        }

        FeedbackMatrixFooter({
          prefs: this.prefs,
          darkOverlay: false,
          showReset: true,
          onReset: () => {
            this.onChange(new FeedbackPrefs());
          },
          onHaptic: () => this.onHaptic(),
        })
      }
      .width('100%')
    }
  }
}
