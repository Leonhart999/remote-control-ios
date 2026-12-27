import { MobileUiStrings as Texts } from './MobileUiSpec';
import {
  CapsuleSize,
  DEFAULT_GLASS_TRANSLUCENCY,
  FeedbackPrefs,
  HapticLevel,
  hapticLevelNext,
} from '../model/Models';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import {
  HairlineDivider,
  RcSwitch,
} from './DesignSystem';
import {
  DARK_OVERLAY_TEXT_MUTED,
  DARK_OVERLAY_TEXT_PRIMARY,
  DARK_OVERLAY_TEXT_SECONDARY,
  GLASS_ACTIVE_PILL_BG,
  GLASS_ACTIVE_PILL_INK,
  GlassRimDrawModifier,
} from './OhosGlassEffect';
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

function extractGestureLocalX(event: GestureEvent): number | null {
  if (event.fingerList && event.fingerList.length > 0) {
    const finger: FingerInfo = event.fingerList[0];
    if (finger !== undefined && finger !== null && Number.isFinite(finger.localX)) {
      return finger.localX;
    }
  }
  return null;
}

@ComponentV2
struct L2GlassCard {
  @Param contentSpacing: number = 8;
  @BuilderParam content: () => void = this.defaultEmptyBuilder;

  private rimModifier: GlassRimDrawModifier = new GlassRimDrawModifier(
    L2_CARD_RADIUS,
    L2_CARD_RIM_WIDTH,
    L2_SPECULAR_RIM_STOPS,
  );

  @Builder
  private defaultEmptyBuilder(): void {
  }

  build() {
    Column({ space: this.contentSpacing }) {
      this.content()
    }
    .width('100%')
    .padding({ left: 13, right: 13, top: 11, bottom: 11 })
    .borderRadius(L2_CARD_RADIUS)
    .clip(true)
    .linearGradient({
      angle: 135,
      colors: [
        ['#1AFFFFFF', 0.0],
        ['#11FFFFFF', 1.0],
      ],
    })
    .drawModifier(this.rimModifier)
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
        .backgroundColor('#FFFFFFFF')
        .translate({ x: this.checked ? 16 : 0 })
        .animation({ curve: MotionCurves.switchSpring() })
        .hitTestBehavior(HitTestMode.None)
        .focusable(false)
    }
    .width(38)
    .height(22)
    .padding(2)
    .borderRadius(RcRadii.pill)
    .backgroundColor(this.checked ? '#66FFFFFF' : '#6B000000')
    .border(
      this.checked
        ? { width: 0, color: '#00000000' }
        : { width: 0.5, color: '#38FFFFFF', radius: RcRadii.pill },
    )
    .animation({ duration: 180, curve: Curve.EaseInOut })
    .onClick(() => {
      this.onHaptic();
      this.onCheckedChange(!this.checked);
    })
  }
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
            ? (this.isEnabled ? GLASS_ACTIVE_PILL_INK : '#E0FFFFFF')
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
        ? (this.isEnabled ? GLASS_ACTIVE_PILL_BG : '#52000000')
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
            ? (this.isActive ? GLASS_ACTIVE_PILL_INK : '#E0FFFFFF')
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
        ? (this.isActive ? GLASS_ACTIVE_PILL_BG : '#52000000')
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
      .fontColor(this.darkOverlay ? DARK_OVERLAY_TEXT_MUTED : this.palette.label3)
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
          .fontColor(this.darkOverlay ? DARK_OVERLAY_TEXT_SECONDARY : this.palette.label3)
          .layoutWeight(1)
        Text(Texts.feedbackFbColRipple(this.env.isChinese))
          .fontSize(this.darkOverlay ? 11 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? DARK_OVERLAY_TEXT_SECONDARY : this.palette.label3)
          .textAlign(TextAlign.Center)
          .width(COL_RIPPLE_W)
        Text(Texts.feedbackFbColHoldRing(this.env.isChinese))
          .fontSize(this.darkOverlay ? 11 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? DARK_OVERLAY_TEXT_SECONDARY : this.palette.label3)
          .textAlign(TextAlign.Center)
          .width(COL_HOLD_W)
        Text(Texts.feedbackFbColHaptic(this.env.isChinese))
          .fontSize(this.darkOverlay ? 11 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.darkOverlay ? DARK_OVERLAY_TEXT_SECONDARY : this.palette.label3)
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
          .fontColor(DARK_OVERLAY_TEXT_SECONDARY)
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
          .fontColor(this.darkOverlay ? DARK_OVERLAY_TEXT_SECONDARY : this.palette.label2)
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
  private originPct: number = 100;
  private lastSnappedPct: number = 100;

  private clampUnit(v: number): number {
    return Math.max(0, Math.min(1, v));
  }

  private fractionFromPct(pct: number): number {
    return this.clampUnit((pct - MULTIPLIER_MIN_PCT) / (MULTIPLIER_MAX_PCT - MULTIPLIER_MIN_PCT));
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
    return this.fractionFromPct(this.pct);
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
        this.buildLabelLayer(DARK_OVERLAY_TEXT_PRIMARY, DARK_OVERLAY_TEXT_PRIMARY)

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
      .animation({ duration: 140, curve: Curve.EaseOut })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
        if (w > 10 && Math.abs(w - this.trackWidth) > 0.5) {
          this.trackWidth = w;
        }
      })
      .gesture(
        GestureGroup(
          GestureMode.Exclusive,
          PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 4 })
            .onActionStart((event: GestureEvent) => {
              this.originPct = this.pct;
              this.dragging = true;
              const localX: number | null = extractGestureLocalX(event);
              const frac: number = localX !== null ? this.fractionFromX(localX) : this.fractionFromPct(this.originPct);
              this.dragFraction = frac;
              this.lastSnappedPct = this.pctFromFraction(frac);
              this.onHaptic();
            })
            .onActionUpdate((event: GestureEvent) => {
              if (!this.dragging) {
                return;
              }
              const localX: number | null = extractGestureLocalX(event);
              if (localX === null) {
                return;
              }
              const frac: number = this.fractionFromX(localX);
              this.dragFraction = frac;
              const nextPct: number = this.pctFromFraction(frac);
              if (nextPct !== this.lastSnappedPct) {
                this.lastSnappedPct = nextPct;
                this.onHaptic();
              }
            })
            .onActionEnd((event: GestureEvent) => {
              if (!this.dragging) {
                return;
              }
              const localX: number | null = extractGestureLocalX(event);
              const finalFrac: number = localX !== null ? this.fractionFromX(localX) : this.dragFraction;
              const finalPct: number = this.pctFromFraction(finalFrac);
              this.dragging = false;
              this.onSelect(finalPct);
            })
            .onActionCancel(() => {
              this.dragging = false;
              this.dragFraction = this.fractionFromPct(this.originPct);
              this.lastSnappedPct = this.originPct;
            }),
          TapGesture({ count: 1 })
            .onAction((event: GestureEvent) => {
              const localX: number | null = extractGestureLocalX(event);
              if (localX === null) {
                return;
              }
              const finalPct: number = this.pctFromFraction(this.fractionFromX(localX));
              this.onHaptic();
              this.onSelect(finalPct);
            }),
        ),
      )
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
        .fontColor(this.selected === size ? '#FF141519' : (this.darkOverlay ? DARK_OVERLAY_TEXT_SECONDARY : this.palette.label2))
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
  @Local private trackWidthVp: number = 280;
  private originValue: number = DEFAULT_GLASS_TRANSLUCENCY;

  aboutToAppear(): void {
    this.draggedValue = this.value;
    this.originValue = this.value;
  }

  @Monitor('value')
  onValuePropChanged(): void {
    if (!this.dragging) {
      this.draggedValue = this.value;
      this.originValue = this.value;
    }
  }

  @Computed
  get displayValue(): number {
    return Math.max(0, Math.min(100, Math.round(this.dragging ? this.draggedValue : this.value)));
  }

  private valueFromLocalX(x: number): number {
    const w: number = this.trackWidthVp > 0 ? this.trackWidthVp : 280;
    const frac: number = Math.max(0, Math.min(1, x / w));
    return Math.max(0, Math.min(100, Math.round(frac * 100)));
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

      Text(`${this.displayValue}%`)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(valueColor)
        .fontFamily('monospace')
        .maxLines(1)
    }
    .width(this.trackWidthVp > 0 ? this.trackWidthVp : '100%')
    .height(34)
    .padding({ left: 13, right: 13 })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Start }) {
        this.buildLabelLayer(DARK_OVERLAY_TEXT_PRIMARY, DARK_OVERLAY_TEXT_PRIMARY)

        if (this.displayValue > 0) {
          Row() {
            this.buildLabelLayer('#FF141519', '#FF141519')
          }
          .width(`${this.displayValue}%`)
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
      .animation({ duration: 140, curve: Curve.EaseOut })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
        if (w > 10 && Math.abs(w - this.trackWidthVp) > 0.5) {
          this.trackWidthVp = w;
        }
      })
      .gesture(
        GestureGroup(
          GestureMode.Exclusive,
          PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 4 })
            .onActionStart((event: GestureEvent) => {
              this.originValue = this.value;
              this.dragging = true;
              const localX: number | null = extractGestureLocalX(event);
              const next: number = localX !== null ? this.valueFromLocalX(localX) : this.originValue;
              this.draggedValue = next;
              this.onPreviewValue(next);
            })
            .onActionUpdate((event: GestureEvent) => {
              if (!this.dragging) {
                return;
              }
              const localX: number | null = extractGestureLocalX(event);
              if (localX === null) {
                return;
              }
              const next: number = this.valueFromLocalX(localX);
              if (next !== this.draggedValue) {
                this.draggedValue = next;
                this.onPreviewValue(next);
              }
            })
            .onActionEnd((event: GestureEvent) => {
              if (!this.dragging) {
                return;
              }
              const localX: number | null = extractGestureLocalX(event);
              const committed: number = localX !== null ? this.valueFromLocalX(localX) : this.draggedValue;
              this.dragging = false;
              this.draggedValue = committed;
              this.onPreviewValue(committed);
              this.onChangeValue(committed);
            })
            .onActionCancel(() => {
              if (this.dragging) {
                this.dragging = false;
                this.draggedValue = this.originValue;
                this.onPreviewValue(this.originValue);
              }
            }),
          TapGesture({ count: 1 })
            .onAction((event: GestureEvent) => {
              const localX: number | null = extractGestureLocalX(event);
              if (localX === null) {
                return;
              }
              const next: number = this.valueFromLocalX(localX);
              this.draggedValue = next;
              this.onPreviewValue(next);
              this.onChangeValue(next);
            }),
        ),
      )
    }
    .width('100%')
    .padding({
      left: this.darkOverlay ? 0 : 14,
      right: this.darkOverlay ? 0 : 14,
      top: 4,
      bottom: 4,
    })
  }
}

@ComponentV2
export struct FeedbackMatrix {
  @Param prefs: FeedbackPrefs = new FeedbackPrefs();
  @Param scrollSpeedPct: number = 100;
  @Param trackpadSensitivityPct: number = 100;
  @Param darkOverlay: boolean = true;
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
  }
}
