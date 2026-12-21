import * as core from 'libentry.so';
import { drawerTransition } from '../Motion';
import {
  AudioState,
  audioStatusSummary,
  FullscreenOrientation,
  GDRIVER_INSTALLED,
  GDRIVER_INSTALLING,
  GDRIVER_UNKNOWN,
  Monitor,
  monitorShortRes,
  QualityPrefs,
  SCAN_ALT,
  SCAN_CTRL,
  SCAN_DELETE,
  SCAN_ESC,
  TouchMode,
  VdisplayPref,
} from '../Remote';
import { RcStrings, stringsFor } from '../Strings';
import { DarkRcPalette, RcRadius, surfaceCardBg } from '../Theme';

@Component
struct ControlCenterChip {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  @Prop valueIndex: number = -1;
  onTap: (index: number) => void = () => {};

  build() {
    Button(this.label)
      .height(32)
      .constraintSize({ minWidth: 44 })
      .fontSize(12)
      .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.selected ? DarkRcPalette.onPrimary : DarkRcPalette.label)
      .backgroundColor(this.selected ? DarkRcPalette.accent : DarkRcPalette.navBtnBg)
      .borderRadius(RcRadius.pill)
      .padding({ left: 12, right: 12 })
      .responseRegion({ x: 0, y: -6, width: '100%', height: 44 })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => { this.onTap(this.valueIndex); })
  }
}

@Component
export struct SessionControlCenter {
  @Prop hostId: string = '';
  @Prop isEn: boolean = false;
  @Prop hostMac: boolean = false;
  @Prop monitors: Monitor[] = [];
  @Prop currentMonitor: number = 0;
  @Prop quality: QualityPrefs = { resPreset: 0, fpsPreset: 0, mbpsPreset: 0, yuv444: false, showStatsHud: false };
  @Prop relayOnly: boolean = false;
  @Prop audio: AudioState = {
    enabled: true,
    volume: 100,
    lastNonzeroVol: 100,
    channels: 2,
    lossless: false,
    activeRateHz: 48000,
    hostVolume: 100,
    hostLastNonzeroVol: 100,
  };
  @Prop privacyScreen: boolean = false;
  @Prop privacyAllowed: boolean = true;
  @Prop vdisplayPref: VdisplayPref = {
    lastDisplayId: '',
    hasAuto: false,
    autoMode: true,
    customW: 1920,
    customH: 1080,
    customHz: 60,
    autoPrivacy: false,
    lockOnDisconnect: false,
    rememberMonitorDpi: false,
    monitorDpi: {},
  };
  @Prop touchMode: TouchMode = 'trackpad';
  @Prop nativeMultiTouch: boolean = false;
  @Prop hostSupportsMultiTouch: boolean = false;
  @Prop orientation: FullscreenOrientation = 'auto';
  @Prop virtualGamepadOpen: boolean = false;
  @Prop virtualKbmOpen: boolean = false;
  @Prop gamepadDriverStatus: number = -1;
  @Prop gamepadDriverError: string = '';
  @Prop encoder: string = '';
  @Prop streamFps: number = 0;
  @Prop maxKbps: number = 0;
  @Prop routeRelayOnly: boolean = false;
  @Prop autoClipboardSync: boolean = true;
  @StorageProp('liveGlass') private liveGlass: boolean = true;
  @StorageProp('rcSafeTop') private safeTop: number = 0;
  @StorageProp('rcSafeBottom') private safeBottom: number = 0;
  @StorageProp('rcSafeRight') private safeRight: number = 0;
  @Prop pipAvailable: boolean = false;
  @Prop micState: number = 0;
  @Prop micAuthorizing: boolean = false;
  onMic: () => void = () => {};
  onStartPip: () => void = () => {};

  onClose: () => void = () => {};
  onFeedback: (message: string) => void = () => {};
  onSelectMonitor: (index: number) => void = () => {};
  onQualityChange: (next: QualityPrefs) => void = () => {};
  onRelayOnlyChange: (enabled: boolean) => void = () => {};
  onTouchModeChange: (mode: TouchMode) => void = () => {};
  onNativeMultiTouchChange: (enabled: boolean) => void = () => {};
  onOrientationChange: (orient: FullscreenOrientation) => void = () => {};
  onToggleVirtualGamepad: () => void = () => {};
  onToggleVirtualKbm: () => void = () => {};
  onAutoClipboardSyncChange: (enabled: boolean) => void = () => {};
  onPushClipboardNow: () => void = () => {};

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private streamSummary(): string {
    const parts: string[] = [];
    if (this.encoder.length > 0) parts.push(this.encoder);
    if (this.streamFps > 0) parts.push(`${this.streamFps} fps`);
    if (this.maxKbps > 0) parts.push(`${(this.maxKbps / 1000).toFixed(0)} Mbps`);
    if (this.routeRelayOnly) parts.push(this.s().ccRelayOnlyActive);
    return parts.join(' · ');
  }

  private activeMonitor(): Monitor | null {
    for (let i = 0; i < this.monitors.length; i++) {
      if (this.monitors[i].index === this.currentMonitor) return this.monitors[i];
    }
    return this.monitors.length > 0 ? this.monitors[0] : null;
  }

  private updateQuality(res: number, fps: number, mbps: number, yuv444: boolean, hud: boolean): void {
    this.onQualityChange({
      resPreset: res,
      fpsPreset: fps,
      mbpsPreset: mbps,
      yuv444: yuv444,
      showStatsHud: hud,
    });
  }

  private sendSecureAttention(): void {
    if (this.hostMac) {
      core.key(SCAN_ALT, true);
      core.key(SCAN_CTRL, true);
      core.key(SCAN_ESC, true);
      core.key(SCAN_ESC, false);
      core.key(SCAN_CTRL, false);
      core.key(SCAN_ALT, false);
      this.onFeedback(this.s().ccMacForceQuitSent);
    } else {
      core.key(SCAN_CTRL, true);
      core.key(SCAN_ALT, true);
      core.key(SCAN_DELETE, true);
      core.key(SCAN_DELETE, false);
      core.key(SCAN_ALT, false);
      core.key(SCAN_CTRL, false);
      this.onFeedback(this.s().ccSecureAttentionSent);
    }
  }

  @Builder
  sectionTitle(title: () => string) {
    Text(title())
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(DarkRcPalette.label2)
      .width('100%')
      .padding({ top: 10, bottom: 4 })
  }

  @Builder
  presetChip(label: () => string, selected: () => boolean, onTap: () => void) {
    ControlCenterChip({
      label: label(),
      selected: selected(),
      onTap: onTap,
    })
  }

  build() {
    Stack({ alignContent: Alignment.End }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(DarkRcPalette.sheetBackdrop)
        .onClick(() => { this.onClose(); })

      Column() {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(this.s().ccTitle)
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(DarkRcPalette.label)
            if (this.streamSummary().length > 0) {
              Text(this.streamSummary())
                .fontSize(11.5)
                .fontColor(DarkRcPalette.label2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(13)
              .fontColor([DarkRcPalette.label2])
          }
          .id('close-control-center')
          .width(32)
          .height(32)
          .backgroundColor(DarkRcPalette.navBtnBg)
          .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.onClose(); })
        }
        .width('100%')
        .padding({ left: 18, right: 16 + this.safeRight, top: 14 + this.safeTop, bottom: 10 })

        Divider().strokeWidth(0.5).color(DarkRcPalette.separator)

        Scroll() {
          Column({ space: 10 }) {
            // 1. Display & Scale
            this.sectionTitle(() => this.s().ccDisplaySection)
            if (this.pipAvailable) {
              Button(this.isEn ? 'Picture in picture' : '画中画预览')
                .id('start-pip')
                .width('100%')
                .height(40)
                .fontSize(14)
                .borderRadius(RcRadius.input)
                .backgroundColor(DarkRcPalette.navBtnBg)
                .fontColor(DarkRcPalette.label)
                .responseRegion({ x: 0, y: -2, width: '100%', height: 44 })
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => { this.onStartPip(); })
            }
            if (this.monitors.length > 0) {
              Scroll() {
                Row({ space: 6 }) {
                  ForEach(this.monitors, (m: Monitor) => {
                    ControlCenterChip({
                      label: `${m.name || ('Display ' + (m.index + 1))} ${monitorShortRes(m.width, m.height)}`,
                      selected: m.index === this.currentMonitor,
                      valueIndex: m.index,
                      onTap: (index: number) => { this.onSelectMonitor(index); },
                    })
                  }, (m: Monitor) => m.id || ('mon:' + m.index))
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }

            if (this.activeMonitor() !== null && (this.activeMonitor() as Monitor).dpiSteps.length > 0) {
              Column({ space: 6 }) {
                Text(`${this.s().ccDpiScale} (${(this.activeMonitor() as Monitor).dpiPercent}%)`)
                  .fontSize(12.5)
                  .fontColor(DarkRcPalette.label)
                  .width('100%')
                Scroll() {
                  Row({ space: 6 }) {
                    ForEach((this.activeMonitor() as Monitor).dpiSteps, (step: number) => {
                      ControlCenterChip({
                        label: `${step}%`,
                        selected: (this.activeMonitor() as Monitor).dpiPercent === step,
                        onTap: () => {
                          const mon = this.activeMonitor();
                          if (mon && mon.id) core.setMonitorDpi(mon.id, step);
                        },
                      })
                    }, (step: number) => `dpi:${step}`)
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')

                Row() {
                  Text(this.s().ccRememberDpi)
                    .fontSize(13)
                    .fontColor(DarkRcPalette.label)
                    .layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.vdisplayPref.rememberMonitorDpi })
                    .selectedColor(DarkRcPalette.green)
                    .onChange((on: boolean) => { core.setRememberMonitorDpi(this.hostId, on); })
                }
                .width('100%')
              }
              .width('100%')
              .padding(10)
              .backgroundColor(surfaceCardBg(DarkRcPalette, this.liveGlass, true))
              .borderRadius(RcRadius.banner)
            }

            Button(this.s().ccRequestKeyframe)
              .width('100%')
              .height(38)
              .fontSize(12.5)
              .fontColor(DarkRcPalette.label)
              .backgroundColor(DarkRcPalette.navBtnBg)
              .borderRadius(RcRadius.input)
              .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                core.requestKeyframe();
                this.onFeedback(this.s().ccKeyframeRequested);
              })

            // 2. Quality & FPS
            this.sectionTitle(() => this.s().ccQualitySection)
            Column({ space: 8 }) {
              Text(this.s().ccResLabel).fontSize(12).fontColor(DarkRcPalette.label2).width('100%')
              Scroll() {
                Row({ space: 6 }) {
                  this.presetChip(() => this.s().ccResAuto, () => this.quality.resPreset === 0, () => {
                    this.updateQuality(0, this.quality.fpsPreset, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => this.s().ccResNative, () => this.quality.resPreset === 1, () => {
                    this.updateQuality(1, this.quality.fpsPreset, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '1440p', () => this.quality.resPreset === 1440, () => {
                    this.updateQuality(1440, this.quality.fpsPreset, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '1080p', () => this.quality.resPreset === 1080, () => {
                    this.updateQuality(1080, this.quality.fpsPreset, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '720p', () => this.quality.resPreset === 720, () => {
                    this.updateQuality(720, this.quality.fpsPreset, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')

              Text(this.s().ccFpsLabel).fontSize(12).fontColor(DarkRcPalette.label2).width('100%')
              Scroll() {
                Row({ space: 6 }) {
                  this.presetChip(() => this.s().ccFpsAuto, () => this.quality.fpsPreset === 0, () => {
                    this.updateQuality(this.quality.resPreset, 0, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '30', () => this.quality.fpsPreset === 30, () => {
                    this.updateQuality(this.quality.resPreset, 30, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '60', () => this.quality.fpsPreset === 60, () => {
                    this.updateQuality(this.quality.resPreset, 60, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '90', () => this.quality.fpsPreset === 90, () => {
                    this.updateQuality(this.quality.resPreset, 90, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '120', () => this.quality.fpsPreset === 120, () => {
                    this.updateQuality(this.quality.resPreset, 120, this.quality.mbpsPreset, this.quality.yuv444, this.quality.showStatsHud);
                  })
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')

              Text(this.s().ccBitrateLabel).fontSize(12).fontColor(DarkRcPalette.label2).width('100%')
              Scroll() {
                Row({ space: 6 }) {
                  this.presetChip(() => this.s().ccBitrateAuto, () => this.quality.mbpsPreset === 0, () => {
                    this.updateQuality(this.quality.resPreset, this.quality.fpsPreset, 0, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '5M', () => this.quality.mbpsPreset === 5, () => {
                    this.updateQuality(this.quality.resPreset, this.quality.fpsPreset, 5, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '10M', () => this.quality.mbpsPreset === 10, () => {
                    this.updateQuality(this.quality.resPreset, this.quality.fpsPreset, 10, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '20M', () => this.quality.mbpsPreset === 20, () => {
                    this.updateQuality(this.quality.resPreset, this.quality.fpsPreset, 20, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '40M', () => this.quality.mbpsPreset === 40, () => {
                    this.updateQuality(this.quality.resPreset, this.quality.fpsPreset, 40, this.quality.yuv444, this.quality.showStatsHud);
                  })
                  this.presetChip(() => '80M', () => this.quality.mbpsPreset === 80, () => {
                    this.updateQuality(this.quality.resPreset, this.quality.fpsPreset, 80, this.quality.yuv444, this.quality.showStatsHud);
                  })
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')

              Row() {
                Text(this.s().ccYuv444).fontSize(13).fontColor(DarkRcPalette.label).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.quality.yuv444 })
                  .selectedColor(DarkRcPalette.green)
                  .onChange((on: boolean) => {
                    this.updateQuality(this.quality.resPreset, this.quality.fpsPreset, this.quality.mbpsPreset, on, this.quality.showStatsHud);
                  })
              }
              .width('100%')

              Row() {
                Text(this.s().relayOnlyTitle).fontSize(13).fontColor(DarkRcPalette.label).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.relayOnly })
                  .selectedColor(DarkRcPalette.green)
                  .onChange((on: boolean) => { this.onRelayOnlyChange(on); })
              }
              .width('100%')

              Row() {
                Text(this.s().ccStatsHud).fontSize(13).fontColor(DarkRcPalette.label).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.quality.showStatsHud })
                  .selectedColor(DarkRcPalette.green)
                  .onChange((on: boolean) => {
                    this.updateQuality(this.quality.resPreset, this.quality.fpsPreset, this.quality.mbpsPreset, this.quality.yuv444, on);
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(12)
            .backgroundColor(surfaceCardBg(DarkRcPalette, this.liveGlass, true))
            .borderRadius(RcRadius.banner)

            // 3. Audio
            this.sectionTitle(() => this.s().ccAudioSection)
            Column({ space: 8 }) {
              Text(audioStatusSummary(this.audio, this.isEn))
                .fontSize(12)
                .fontColor(DarkRcPalette.label2)
                .width('100%')

              Row({ space: 8 }) {
                Text(this.s().ccLocalAudio).fontSize(13).fontColor(DarkRcPalette.label).width(78)
                Slider({ value: this.audio.enabled ? this.audio.volume : 0, min: 0, max: 100, step: 1 })
                  .layoutWeight(1)
                  .selectedColor(DarkRcPalette.green)
                  .onChange((val: number, mode: SliderChangeMode) => {
                    core.setAudioVolume(Math.round(val), mode === SliderChangeMode.End || mode === SliderChangeMode.Click);
                  })
                Button(this.audio.enabled ? this.s().sessionMute : this.s().sessionUnmute)
                  .height(30)
                  .constraintSize({ minWidth: 44 })
                  .fontSize(11.5)
                  .fontColor(DarkRcPalette.label)
                  .backgroundColor(DarkRcPalette.navBtnBg)
                  .borderRadius(RcRadius.pill)
                  .padding({ left: 10, right: 10 })
                  .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
                  .onClick(() => { core.toggleAudio(); })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Row({ space: 8 }) {
                Text(this.s().ccHostAudio).fontSize(13).fontColor(DarkRcPalette.label).width(78)
                Slider({ value: this.audio.hostVolume, min: 0, max: 100, step: 1 })
                  .layoutWeight(1)
                  .selectedColor(DarkRcPalette.accent)
                  .onChange((val: number, mode: SliderChangeMode) => {
                    core.setHostAudioVolume(Math.round(val), mode === SliderChangeMode.End || mode === SliderChangeMode.Click);
                  })
                Button(this.audio.hostVolume > 0 ? this.s().sessionMute : this.s().sessionUnmute)
                  .height(30)
                  .constraintSize({ minWidth: 44 })
                  .fontSize(11.5)
                  .fontColor(DarkRcPalette.label)
                  .backgroundColor(DarkRcPalette.navBtnBg)
                  .borderRadius(RcRadius.pill)
                  .padding({ left: 10, right: 10 })
                  .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
                  .onClick(() => { core.toggleHostAudioMute(); })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Button(this.micAuthorizing ? (this.isEn ? 'Cancel permission request' : '取消麦克风请求') :
                this.micState === 2 ? (this.isEn ? 'Waiting for computer · Cancel' : '正在等待电脑确认 · 取消') :
                this.micState === 3 ? (this.isEn ? 'Mic live · Stop' : '麦克风传输中 · 停止') :
                (this.isEn ? 'Send microphone to computer' : '将麦克风声音发送到电脑'))
                .id('toggle-microphone').width('100%').height(40).fontSize(14)
                .borderRadius(RcRadius.input)
                .responseRegion({ x: 0, y: -2, width: '100%', height: 44 })
                .backgroundColor(this.micState >= 2 ? '#C52236' : '#2C3B4C').fontColor(Color.White)
                .enabled(this.micState > 0 || this.micAuthorizing).onClick(() => { this.onMic(); })
              if (this.micState === 0) {
                Text(this.isEn ? 'Select a microphone output on a compatible host first.' : '请先在支持麦克风的主机上指定接收音频的输出设备。')
                  .fontColor(DarkRcPalette.label2).fontSize(12).width('100%')
              }
              Scroll() {
                Row({ space: 8 }) {
                  this.presetChip(() => this.s().ccStereoAudio, () => this.audio.channels !== 1, () => {
                    core.setAudioOptions(this.audio.lossless, 2);
                  })
                  this.presetChip(() => this.s().ccMonoAudio, () => this.audio.channels === 1, () => {
                    core.setAudioOptions(this.audio.lossless, 1);
                  })
                  this.presetChip(() => this.s().ccLosslessAudio, () => this.audio.lossless, () => {
                    core.setAudioOptions(!this.audio.lossless, this.audio.channels);
                  })
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }
            .width('100%')
            .padding(12)
            .backgroundColor(surfaceCardBg(DarkRcPalette, this.liveGlass, true))
            .borderRadius(RcRadius.banner)

            // 4. Privacy & Security
            this.sectionTitle(() => this.s().ccSecuritySection)
            Column({ space: 8 }) {
              if (!this.hostMac && this.privacyAllowed) {
                Row() {
                  Text(this.s().ccPrivacyScreen).fontSize(13).fontColor(DarkRcPalette.label).layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.privacyScreen })
                    .selectedColor(DarkRcPalette.green)
                    .onChange((on: boolean) => { core.setPrivacyScreen(on); })
                }
                .width('100%')

                Row() {
                  Text(this.s().ccAutoPrivacy).fontSize(13).fontColor(DarkRcPalette.label).layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.vdisplayPref.autoPrivacy })
                    .selectedColor(DarkRcPalette.green)
                    .onChange((on: boolean) => { core.setAutoPrivacy(this.hostId, on); })
                }
                .width('100%')
              }

              Row() {
                Text(this.s().ccLockOnDisconnect).fontSize(13).fontColor(DarkRcPalette.label).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.vdisplayPref.lockOnDisconnect })
                  .selectedColor(DarkRcPalette.green)
                  .onChange((on: boolean) => { core.setLockOnDisconnect(this.hostId, on); })
              }
              .width('100%')

              Button(this.hostMac ? this.s().ccMacForceQuit : this.s().ccCtrlAltDel)
                .width('100%')
                .height(38)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(DarkRcPalette.redText)
                .backgroundColor(DarkRcPalette.redTint)
                .borderRadius(RcRadius.input)
                .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => { this.sendSecureAttention(); })
            }
            .width('100%')
            .padding(12)
            .backgroundColor(surfaceCardBg(DarkRcPalette, this.liveGlass, true))
            .borderRadius(RcRadius.banner)

            // 5. Touch & Orientation
            this.sectionTitle(() => this.s().ccInputSection)
            Column({ space: 8 }) {
              Row({ space: 8 }) {
                this.presetChip(() => this.s().touchTrackpad, () => this.touchMode === 'trackpad', () => {
                  this.onTouchModeChange('trackpad');
                })
                this.presetChip(() => this.s().touchDirect, () => this.touchMode === 'direct', () => {
                  this.onTouchModeChange('direct');
                })
              }
              .width('100%')

              if (this.hostSupportsMultiTouch) {
                Row() {
                  Text(this.s().ccNativeTouch).fontSize(13).fontColor(DarkRcPalette.label).layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.nativeMultiTouch })
                    .selectedColor(DarkRcPalette.green)
                    .onChange((on: boolean) => { this.onNativeMultiTouchChange(on); })
                }
                .width('100%')
              }

              Text(this.s().ccOrientation).fontSize(12).fontColor(DarkRcPalette.label2).width('100%')
              Row({ space: 6 }) {
                this.presetChip(() => this.s().ccOrientAuto, () => this.orientation === 'auto', () => {
                  this.onOrientationChange('auto');
                })
                this.presetChip(() => this.s().ccOrientLandscape, () => this.orientation === 'landscape', () => {
                  this.onOrientationChange('landscape');
                })
                this.presetChip(() => this.s().ccOrientPortrait, () => this.orientation === 'portrait', () => {
                  this.onOrientationChange('portrait');
                })
              }
              .width('100%')
            }
            .width('100%')
            .padding(12)
            .backgroundColor(surfaceCardBg(DarkRcPalette, this.liveGlass, true))
            .borderRadius(RcRadius.banner)

            // 6. Peripherals & Clipboard
            this.sectionTitle(() => this.s().ccPeripheralsSection)
            Column({ space: 8 }) {
              Row({ space: 8 }) {
                this.presetChip(() => this.s().ccVirtualGamepad, () => this.virtualGamepadOpen, () => {
                  this.onToggleVirtualGamepad();
                })
                this.presetChip(() => this.s().ccVirtualKbm, () => this.virtualKbmOpen, () => {
                  this.onToggleVirtualKbm();
                })
              }
              .width('100%')

              if (!this.hostMac && this.gamepadDriverStatus !== GDRIVER_INSTALLED && this.gamepadDriverStatus !== GDRIVER_UNKNOWN) {
                Button(this.gamepadDriverStatus === GDRIVER_INSTALLING
                  ? this.s().ccGamepadDriverInstalling
                  : this.s().ccInstallGamepadDriver)
                  .width('100%')
                  .height(38)
                  .fontSize(12.5)
                  .fontColor(DarkRcPalette.onPrimary)
                  .backgroundColor(DarkRcPalette.warn)
                  .borderRadius(RcRadius.input)
                  .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
                  .enabled(this.gamepadDriverStatus !== GDRIVER_INSTALLING)
                  .onClick(() => {
                    core.installGamepadDriver();
                    this.onFeedback(this.s().ccGamepadDriverInstallSent);
                  })
              }
              if (this.gamepadDriverError.length > 0) {
                Text(this.gamepadDriverError)
                  .fontSize(12)
                  .fontColor(DarkRcPalette.redText)
                  .width('100%')
              }

              Row() {
                Text(this.s().ccAutoClipboardSync).fontSize(13).fontColor(DarkRcPalette.label).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.autoClipboardSync })
                  .selectedColor(DarkRcPalette.green)
                  .onChange((on: boolean) => { this.onAutoClipboardSyncChange(on); })
              }
              .width('100%')

              Button(this.s().ccSendClipboardNow)
                .width('100%')
                .height(38)
                .fontSize(12.5)
                .fontColor(DarkRcPalette.label)
                .backgroundColor(DarkRcPalette.navBtnBg)
                .borderRadius(RcRadius.input)
                .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => { this.onPushClipboardNow(); })
            }
            .width('100%')
            .padding(12)
            .backgroundColor(surfaceCardBg(DarkRcPalette, this.liveGlass, true))
            .borderRadius(RcRadius.banner)
          }
          .width('100%')
          .padding({ left: 16, right: 16 + this.safeRight, top: 8, bottom: 28 + this.safeBottom })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
      }
      .width('86%')
      .constraintSize({ maxWidth: 380 })
      .height('100%')
      .backgroundBlurStyle(this.liveGlass ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE, { colorMode: ThemeColorMode.DARK })
      .backgroundColor(this.liveGlass ? '#CF161822' : '#FF161822')
      .border({ width: { left: 0.75 }, color: DarkRcPalette.sheetBorder })
      .transition(drawerTransition(TransitionEdge.END))
    }
    .width('100%')
    .height('100%')
  }
}
