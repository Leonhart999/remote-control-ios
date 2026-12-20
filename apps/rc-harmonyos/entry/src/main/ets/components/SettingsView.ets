import { deviceInfo } from '@kit.BasicServicesKit';
import { connection } from '@kit.NetworkKit';
import * as core from 'libentry.so';
import {
  defaultFeedbackPrefs,
  FeedbackPrefs,
  HapticLevel,
  hasHoldCueWarning,
  NetworkCheckItem,
  NetworkCheckReport,
  nextHapticLevel,
  Relay,
  TouchMode,
  UnlockVaultMeta,
} from '../Remote';
import { triggerHaptic } from '../Services';
import { paletteFor, RcColorPalette, ThemeMode } from '../Theme';
import { AppLanguage, RcStrings, stringsFor } from '../Strings';
import { copyPlainText } from '../UiHelpers';
import { StatusDot } from './AmbientBackdrop';

const APP_VERSION = '0.2.0';

interface NetInfoSnapshot {
  transport: string;
  has_vpn: boolean;
  has_internet: boolean;
  local_v4: string[];
  local_v6: string[];
  device_model: string;
  android_version: string;
  app_version: string;
  lang: string;
}

@Component
export struct SettingsView {
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  @Prop themeMode: ThemeMode = 'system';
  @Prop appLanguage: AppLanguage = 'system';
  @Prop deviceName: string = '';
  @Prop deviceId: string = '';
  @Prop relays: Relay[] = [];
  @Prop relayOnly: boolean = false;
  @Prop defaultTouchMode: TouchMode = 'trackpad';
  @Prop feedbackPrefs: FeedbackPrefs = defaultFeedbackPrefs();
  @Prop vaultEntries: UnlockVaultMeta[] = [];
  deviceNameLookup: Record<string, string> = {};

  onBack: () => void = () => {};
  onThemeChange: (mode: ThemeMode) => void = () => {};
  onLanguageChange: (lang: AppLanguage) => void = () => {};
  onDeviceNameChange: (name: string) => void = () => {};
  onRelayOnlyChange: (enabled: boolean) => void = () => {};
  onConfirmRemoveRelay: (relay: Relay) => void = () => {};
  onDefaultTouchModeChange: (mode: TouchMode) => void = () => {};
  onFeedbackPrefsChange: (prefs: FeedbackPrefs) => void = () => {};
  onVaultToggleAuto: (hostId: string, autoUnlock: boolean) => void = () => {};
  onVaultRemove: (hostId: string) => void = () => {};

  @State private editingName: boolean = false;
  @State private nameDraft: string = '';
  @State private copiedTarget: '' | 'id' | 'report' = '';
  @State private diagRunning: boolean = false;
  @State private diagError: string = '';
  @State private diagItems: NetworkCheckItem[] = [];
  @State private diagReportText: string = '';
  @State private diagRunId: number = 0;
  @State private showGuide: boolean = false;
  private copyTimer: number = -1;

  aboutToDisappear(): void {
    clearTimeout(this.copyTimer);
  }

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private hasPrimaryRelay(): boolean {
    for (let i = 0; i < this.relays.length; i++) {
      if (this.relays[i].primary) return true;
    }
    return false;
  }

  private async copyWithFeedback(text: string, target: 'id' | 'report'): Promise<void> {
    if (!(await copyPlainText(text))) return;
    this.copiedTarget = target;
    clearTimeout(this.copyTimer);
    this.copyTimer = setTimeout(() => { this.copiedTarget = ''; }, 2000);
  }

  private async collectNetInfoJson(): Promise<string> {
    const info: NetInfoSnapshot = {
      transport: 'other',
      has_vpn: false,
      has_internet: true,
      local_v4: [],
      local_v6: [],
      device_model: deviceInfo.marketName || deviceInfo.productModel || 'HarmonyOS',
      android_version: deviceInfo.osFullName || '',
      app_version: APP_VERSION,
      lang: this.isEn ? 'en' : 'zh',
    };
    try {
      const net = await connection.getDefaultNet();
      if (!net || net.netId === 0) {
        info.has_internet = false;
        info.transport = 'none';
        return JSON.stringify(info);
      }
      const capsPromise = connection.getNetCapabilities(net);
      const propsPromise = connection.getConnectionProperties(net);
      const caps = await capsPromise;
      const props = await propsPromise;
      const bearers = caps.bearerTypes || [];
      if (bearers.includes(connection.NetBearType.BEARER_WIFI)) {
        info.transport = 'wifi';
      } else if (bearers.includes(connection.NetBearType.BEARER_CELLULAR)) {
        info.transport = 'cellular';
      } else if (bearers.includes(connection.NetBearType.BEARER_ETHERNET)) {
        info.transport = 'ethernet';
      }
      if (bearers.includes(connection.NetBearType.BEARER_VPN)) {
        info.has_vpn = true;
      }
      const netCaps = caps.networkCap || [];
      info.has_internet = netCaps.includes(connection.NetCap.NET_CAPABILITY_INTERNET);
      const addrs = props.linkAddresses || [];
      for (let i = 0; i < addrs.length; i++) {
        const addr = addrs[i].address?.address || '';
        if (!addr) continue;
        if (addr.includes(':')) {
          info.local_v6.push(addr);
        } else {
          info.local_v4.push(addr);
        }
      }
      if (!info.has_vpn) {
        const allNets = await connection.getAllNets();
        for (let i = 0; i < allNets.length; i++) {
          if (allNets[i].netId === net.netId) continue;
          const otherCaps = await connection.getNetCapabilities(allNets[i]);
          if ((otherCaps.bearerTypes || []).includes(connection.NetBearType.BEARER_VPN)) {
            info.has_vpn = true;
            break;
          }
        }
      }
    } catch {
      // Keep optimistic fallback so native UDP/relay probes still run
    }
    return JSON.stringify(info);
  }

  private async runDiagnostics(): Promise<void> {
    if (this.diagRunning) return;
    this.diagRunning = true;
    this.diagError = '';
    try {
      const raw = await core.diagnose(await this.collectNetInfoJson(), 'HarmonyOS');
      const parsed = JSON.parse(raw) as NetworkCheckReport;
      const checks = parsed.checks || [];
      this.diagRunId += 1;
      if (!parsed.ok && checks.length === 0) {
        this.diagError = parsed.summary || this.s().netCheckParseError;
        this.diagItems = [];
        this.diagReportText = '';
      } else {
        this.diagItems = checks;
        this.diagReportText = parsed.plain_text || raw;
      }
    } catch {
      this.diagError = this.s().netCheckParseError;
    } finally {
      this.diagRunning = false;
    }
  }

  private diagDotColor(level: string): string {
    if (level === 'ok' || level === 'pass') return this.c().green;
    if (level === 'warn' || level === 'info') return this.c().warn;
    return this.c().red;
  }

  private commitName(): void {
    const trimmed = this.nameDraft.trim();
    this.editingName = false;
    if (trimmed.length > 0 && trimmed !== this.deviceName) {
      this.onDeviceNameChange(trimmed);
    }
  }

  private cloneFeedback(): FeedbackPrefs {
    const p = this.feedbackPrefs;
    return {
      trackpadRipple: p.trackpadRipple,
      trackpadHoldRing: p.trackpadHoldRing,
      trackpadHaptic: p.trackpadHaptic,
      directRipple: p.directRipple,
      directHoldRing: p.directHoldRing,
      directHaptic: p.directHaptic,
      nativeTouchHaptic: p.nativeTouchHaptic,
      keyboardWheelHaptic: p.keyboardWheelHaptic,
      uiHaptic: p.uiHaptic,
      showScrollWheel: p.showScrollWheel,
      showPanWheel: p.showPanWheel,
      threeFingerAutoIme: p.threeFingerAutoIme,
    };
  }

  private hapticLabel(level: HapticLevel): string {
    const str = this.s();
    if (level === 'light') return str.hapticLight;
    if (level === 'medium') return str.hapticMedium;
    if (level === 'strong') return str.hapticStrong;
    return str.hapticOff;
  }

  private sectionTitle(section: 'device' | 'appearance' | 'touch' | 'vault' | 'relay' | 'network' | 'guide' | 'about'): string {
    const str = this.s();
    if (section === 'device') return str.secThisDevice;
    if (section === 'appearance') return str.secAppearance;
    if (section === 'touch') return str.secTouchFeedback;
    if (section === 'vault') return str.secAutoUnlock;
    if (section === 'relay') return str.secPrimaryRelay;
    if (section === 'network') return str.secNetwork;
    if (section === 'guide') return str.secGuide;
    return str.secAbout;
  }

  private themeLabel(mode: ThemeMode): string {
    const str = this.s();
    if (mode === 'light') return str.themeLight;
    if (mode === 'dark') return str.themeDark;
    return str.themeSystem;
  }

  private langLabel(lang: AppLanguage): string {
    const str = this.s();
    if (lang === 'zh') return str.langZh;
    if (lang === 'en') return str.langEn;
    return str.langSystem;
  }

  private vaultDisplayName(hostId: string): string {
    return this.deviceNameLookup[hostId] || hostId.slice(0, 10);
  }

  @Builder
  sectionHeader(section: 'device' | 'appearance' | 'touch' | 'vault' | 'relay' | 'network' | 'guide' | 'about') {
    Text(this.sectionTitle(section))
      .fontSize(12.5)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.c().label2)
      .width('100%')
      .padding({ left: 16, right: 16, top: 18, bottom: 8 })
  }

  @Builder
  themeSegmentButton(mode: ThemeMode) {
    Text(this.themeLabel(mode))
      .layoutWeight(1)
      .height(30)
      .textAlign(TextAlign.Center)
      .fontSize(13)
      .fontWeight(this.themeMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.themeMode === mode ? this.c().label : this.c().label2)
      .backgroundColor(this.themeMode === mode ? this.c().segThumb : Color.Transparent)
      .borderRadius(9)
      .border(this.themeMode === mode ? { width: 0.5, color: this.c().segThumbBorder } : undefined)
      .onClick(() => { this.onThemeChange(mode); })
  }

  @Builder
  langSegmentButton(lang: AppLanguage) {
    Text(this.langLabel(lang))
      .layoutWeight(1)
      .height(30)
      .textAlign(TextAlign.Center)
      .fontSize(13)
      .fontWeight(this.appLanguage === lang ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.appLanguage === lang ? this.c().label : this.c().label2)
      .backgroundColor(this.appLanguage === lang ? this.c().segThumb : Color.Transparent)
      .borderRadius(9)
      .border(this.appLanguage === lang ? { width: 0.5, color: this.c().segThumbBorder } : undefined)
      .onClick(() => { this.onLanguageChange(lang); })
  }

  @Builder
  touchModeSegment(mode: TouchMode, label: string) {
    Text(label)
      .layoutWeight(1)
      .height(30)
      .textAlign(TextAlign.Center)
      .fontSize(13)
      .fontWeight(this.defaultTouchMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.defaultTouchMode === mode ? this.c().label : this.c().label2)
      .backgroundColor(this.defaultTouchMode === mode ? this.c().segThumb : Color.Transparent)
      .borderRadius(9)
      .border(this.defaultTouchMode === mode ? { width: 0.5, color: this.c().segThumbBorder } : undefined)
      .onClick(() => { this.onDefaultTouchModeChange(mode); })
  }

  @Builder
  switchRow(title: string, isOn: boolean, onToggle: (val: boolean) => void) {
    Row() {
      Text(title)
        .fontSize(14.5)
        .fontColor(this.c().label)
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: isOn })
        .selectedColor(this.c().green)
        .onChange((val: boolean) => { onToggle(val); })
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .padding({ left: 16, right: 14 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  hapticCycleRow(title: string, level: HapticLevel, onNext: (next: HapticLevel) => void) {
    Row() {
      Text(title)
        .fontSize(14.5)
        .fontColor(this.c().label)
        .layoutWeight(1)
      Button(this.hapticLabel(level))
        .height(28)
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(level === 'off' ? this.c().label2 : this.c().label)
        .backgroundColor(this.c().accentTint)
        .borderRadius(14)
        .border({ width: 0.5, color: this.c().chipBorder })
        .padding({ left: 12, right: 12 })
        .onClick(() => {
          const next = nextHapticLevel(level);
          triggerHaptic(next, false);
          onNext(next);
        })
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .padding({ left: 16, right: 14 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  guideSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.c().sheetBackdrop)
        .onClick(() => { this.showGuide = false; })

      Column({ space: 12 }) {
        Row() {
          Text(this.s().guideTitle)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.c().label)
            .layoutWeight(1)
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(13)
              .fontColor([this.c().label2])
          }
          .width(30)
          .height(30)
          .backgroundColor(this.c().accentTint)
          .onClick(() => { this.showGuide = false; })
        }
        .width('100%')

        Text(this.s().guideStep1).fontSize(14).fontColor(this.c().label).width('100%')
        Text(this.s().guideStep2).fontSize(14).fontColor(this.c().label).width('100%')
        Text(this.s().guideStep3).fontSize(14).fontColor(this.c().label).width('100%')

        Button(this.s().done)
          .width('100%')
          .height(42)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().onPrimary)
          .backgroundColor(this.c().accent)
          .borderRadius(21)
          .margin({ top: 6 })
          .onClick(() => { this.showGuide = false; })
      }
      .width('100%')
      .constraintSize({ maxWidth: 560 })
      .padding({ left: 20, right: 20, top: 18, bottom: 28 })
      .backgroundColor(this.c().sheetBg)
      .borderRadius({ topLeft: 24, topRight: 24 })
      .border({ width: { top: 0.75 }, color: this.c().sheetBorder })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      Column() {
        Row({ space: 12 }) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(18)
              .fontColor([this.c().label])
          }
          .id('settings-back')
          .width(36)
          .height(36)
          .backgroundColor(this.c().navBtnBg)
          .border({ width: 0.5, color: this.c().rimHi })
          .onClick(() => { this.onBack(); })

          Text(this.s().settings)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.c().label)
            .layoutWeight(1)
        }
        .width('100%')
        .height(56)
        .padding({ left: 16, right: 16 })
        .alignItems(VerticalAlign.Center)

        Scroll() {
          Column() {
            // 1. This Device
            this.sectionHeader('device')
            Column() {
              if (this.editingName) {
                Row({ space: 8 }) {
                  TextInput({ text: this.nameDraft })
                    .layoutWeight(1)
                    .height(36)
                    .fontSize(14.5)
                    .fontColor(this.c().label)
                    .caretColor(this.c().accent)
                    .backgroundColor(this.c().bgField)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .maxLength(48)
                    .onChange((val: string) => { this.nameDraft = val; })
                    .onSubmit(() => { this.commitName(); })
                  Button(this.s().save)
                    .height(34)
                    .fontSize(13)
                    .fontColor(this.c().onPrimary)
                    .backgroundColor(this.c().accent)
                    .borderRadius(17)
                    .padding({ left: 14, right: 14 })
                    .onClick(() => { this.commitName(); })
                  Button(this.s().cancel)
                    .height(34)
                    .fontSize(13)
                    .fontColor(this.c().label2)
                    .backgroundColor(this.c().accentTint)
                    .borderRadius(17)
                    .padding({ left: 12, right: 12 })
                    .onClick(() => { this.editingName = false; })
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              } else {
                Row({ space: 10 }) {
                  Text(this.s().deviceNameLabel)
                    .fontSize(15)
                    .fontColor(this.c().label)
                  Blank()
                  Text(this.deviceName || 'HarmonyOS')
                    .fontSize(14.5)
                    .fontColor(this.c().label2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 180 })
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([this.c().label3])
                }
                .width('100%')
                .constraintSize({ minHeight: 50 })
                .padding({ left: 16, right: 14 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.nameDraft = this.deviceName;
                  this.editingName = true;
                })
              }

              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })

              Row({ space: 10 }) {
                Text(this.s().deviceIdLabel)
                  .fontSize(15)
                  .fontColor(this.c().label)
                Blank()
                if (this.copiedTarget === 'id') {
                  Text(`✓ ${this.s().copied}`)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.c().greenText)
                } else {
                  Text(this.deviceId || '—')
                    .fontSize(13)
                    .fontFamily('monospace')
                    .fontColor(this.c().label2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 200 })
                }
              }
              .width('100%')
              .constraintSize({ minHeight: 50 })
              .padding({ left: 16, right: 16 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => { this.copyWithFeedback(this.deviceId, 'id'); })
            }
            .width('100%')
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(20)
            .border({ width: 0.75, color: this.c().rimHi })

            // 2. Appearance & Language
            this.sectionHeader('appearance')
            Column({ space: 14 }) {
              Column({ space: 8 }) {
                Text(this.s().themeTitle)
                  .fontSize(15)
                  .fontColor(this.c().label)
                  .width('100%')
                Row({ space: 2 }) {
                  this.themeSegmentButton('system')
                  this.themeSegmentButton('light')
                  this.themeSegmentButton('dark')
                }
                .width('100%')
                .padding(3)
                .backgroundColor(this.c().segTrack)
                .borderRadius(12)
              }

              Divider().strokeWidth(0.5).color(this.c().separator)

              Column({ space: 8 }) {
                Text(this.s().langTitle)
                  .fontSize(15)
                  .fontColor(this.c().label)
                  .width('100%')
                Row({ space: 2 }) {
                  this.langSegmentButton('system')
                  this.langSegmentButton('zh')
                  this.langSegmentButton('en')
                }
                .width('100%')
                .padding(3)
                .backgroundColor(this.c().segTrack)
                .borderRadius(12)
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(20)
            .border({ width: 0.75, color: this.c().rimHi })

            // 3. Touch & Feedback Matrix
            this.sectionHeader('touch')
            Column() {
              Column({ space: 8 }) {
                Text(this.s().defaultTouchModeTitle)
                  .fontSize(15)
                  .fontColor(this.c().label)
                  .width('100%')
                Row({ space: 2 }) {
                  this.touchModeSegment('trackpad', this.s().touchTrackpad)
                  this.touchModeSegment('direct', this.s().touchDirect)
                }
                .width('100%')
                .padding(3)
                .backgroundColor(this.c().segTrack)
                .borderRadius(12)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 12 })

              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(this.s().feedbackTrackpadRipple, this.feedbackPrefs.trackpadRipple, (v: boolean) => {
                const next = this.cloneFeedback();
                next.trackpadRipple = v;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(this.s().feedbackTrackpadHoldRing, this.feedbackPrefs.trackpadHoldRing, (v: boolean) => {
                const next = this.cloneFeedback();
                next.trackpadHoldRing = v;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.hapticCycleRow(this.s().feedbackTrackpadHaptic, this.feedbackPrefs.trackpadHaptic, (lvl: HapticLevel) => {
                const next = this.cloneFeedback();
                next.trackpadHaptic = lvl;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(this.s().feedbackDirectRipple, this.feedbackPrefs.directRipple, (v: boolean) => {
                const next = this.cloneFeedback();
                next.directRipple = v;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(this.s().feedbackDirectHoldRing, this.feedbackPrefs.directHoldRing, (v: boolean) => {
                const next = this.cloneFeedback();
                next.directHoldRing = v;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.hapticCycleRow(this.s().feedbackDirectHaptic, this.feedbackPrefs.directHaptic, (lvl: HapticLevel) => {
                const next = this.cloneFeedback();
                next.directHaptic = lvl;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.hapticCycleRow(this.s().feedbackNativeTouchHaptic, this.feedbackPrefs.nativeTouchHaptic, (lvl: HapticLevel) => {
                const next = this.cloneFeedback();
                next.nativeTouchHaptic = lvl;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.hapticCycleRow(this.s().feedbackUiHaptic, this.feedbackPrefs.uiHaptic, (lvl: HapticLevel) => {
                const next = this.cloneFeedback();
                next.uiHaptic = lvl;
                next.keyboardWheelHaptic = lvl;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(this.s().feedbackScrollWheel, this.feedbackPrefs.showScrollWheel, (v: boolean) => {
                const next = this.cloneFeedback();
                next.showScrollWheel = v;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(this.s().feedbackPanWheel, this.feedbackPrefs.showPanWheel, (v: boolean) => {
                const next = this.cloneFeedback();
                next.showPanWheel = v;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(this.s().feedbackThreeFingerIme, this.feedbackPrefs.threeFingerAutoIme, (v: boolean) => {
                const next = this.cloneFeedback();
                next.threeFingerAutoIme = v;
                this.onFeedbackPrefsChange(next);
              })

              if (hasHoldCueWarning(this.feedbackPrefs)) {
                Text(this.s().feedbackHoldCueWarn)
                  .fontSize(12)
                  .fontColor(this.c().warnText)
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 6, bottom: 12 })
              }
            }
            .width('100%')
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(20)
            .border({ width: 0.75, color: this.c().rimHi })

            // 4. Auto-Unlock Vault
            this.sectionHeader('vault')
            Column() {
              if (this.vaultEntries.length === 0) {
                Text(this.s().autoUnlockEmpty)
                  .fontSize(13.5)
                  .fontColor(this.c().label2)
                  .width('100%')
                  .padding(16)
              } else {
                ForEach(this.vaultEntries, (entry: UnlockVaultMeta, idx: number) => {
                  Column() {
                    if (idx > 0) {
                      Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
                    }
                    Row({ space: 8 }) {
                      Column({ space: 2 }) {
                        Text(this.vaultDisplayName(entry.hostId))
                          .fontSize(14.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.c().label)
                          .maxLines(1)
                        Text(`${entry.isPin ? this.s().autoUnlockPin : this.s().autoUnlockPassword} · ${this.s().autoUnlockAutoLabel}`)
                          .fontSize(12)
                          .fontColor(this.c().label2)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Toggle({ type: ToggleType.Switch, isOn: entry.autoUnlock })
                        .selectedColor(this.c().green)
                        .onChange((on: boolean) => { this.onVaultToggleAuto(entry.hostId, on); })

                      Button(this.s().autoUnlockClear)
                        .height(28)
                        .fontSize(12)
                        .fontColor(this.c().redText)
                        .backgroundColor(this.c().redTint)
                        .borderRadius(14)
                        .padding({ left: 10, right: 10 })
                        .onClick(() => { this.onVaultRemove(entry.hostId); })
                    }
                    .width('100%')
                    .padding({ left: 16, right: 14, top: 10, bottom: 10 })
                    .alignItems(VerticalAlign.Center)
                  }
                }, (entry: UnlockVaultMeta) => `${entry.hostId}:${entry.autoUnlock}:${entry.updatedAt}`)
              }
            }
            .width('100%')
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(20)
            .border({ width: 0.75, color: this.c().rimHi })

            // 5. Primary Relay (conditional)
            if (this.relays.length > 0) {
              this.sectionHeader('relay')
              Column() {
                Row() {
                  Text(this.s().relayAuto)
                    .fontSize(15)
                    .fontColor(this.c().label)
                    .layoutWeight(1)
                  if (!this.hasPrimaryRelay()) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(16)
                      .fontColor([this.c().greenText])
                  }
                }
                .width('100%')
                .constraintSize({ minHeight: 50 })
                .padding({ left: 16, right: 16 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => { core.primaryRelay(''); })

                ForEach(this.relays, (relay: Relay) => {
                  Column() {
                    Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
                    Row({ space: 10 }) {
                      Text(relay.host)
                        .fontSize(14.5)
                        .fontColor(this.c().label)
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (relay.primary) {
                        SymbolGlyph($r('sys.symbol.checkmark'))
                          .fontSize(16)
                          .fontColor([this.c().greenText])
                      }
                      Button(this.s().relayRemove)
                        .height(28)
                        .fontSize(12.5)
                        .fontColor(this.c().redText)
                        .backgroundColor(this.c().redTint)
                        .borderRadius(14)
                        .padding({ left: 10, right: 10 })
                        .onClick(() => { this.onConfirmRemoveRelay(relay); })
                    }
                    .width('100%')
                    .constraintSize({ minHeight: 50 })
                    .padding({ left: 16, right: 14 })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => { core.primaryRelay(relay.url); })
                  }
                }, (relay: Relay) => `${relay.url}:${relay.primary}`)
              }
              .width('100%')
              .backgroundColor(this.c().bgGrouped)
              .borderRadius(20)
              .border({ width: 0.75, color: this.c().rimHi })
            }

            // 6. Network
            this.sectionHeader('network')
            Column() {
              Row({ space: 12 }) {
                Column({ space: 2 }) {
                  Text(this.s().relayOnlyTitle)
                    .fontSize(15)
                    .fontColor(this.c().label)
                  Text(this.s().relayOnlySub)
                    .fontSize(12.5)
                    .fontColor(this.c().label2)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.relayOnly })
                  .selectedColor(this.c().green)
                  .onChange((enabled: boolean) => { this.onRelayOnlyChange(enabled); })
              }
              .width('100%')
              .padding({ left: 16, right: 14, top: 12, bottom: 12 })
              .alignItems(VerticalAlign.Center)

              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })

              Column({ space: 10 }) {
                Row({ space: 10 }) {
                  Text(this.s().netCheckTitle)
                    .fontSize(15)
                    .fontColor(this.c().label)
                    .layoutWeight(1)

                  Button(this.diagRunning ? this.s().netCheckBusy : (this.diagItems.length > 0 ? this.s().netCheckRetest : this.s().netCheckStart))
                    .height(30)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.c().label)
                    .backgroundColor(this.c().accentTint)
                    .borderRadius(15)
                    .border({ width: 0.5, color: this.c().chipBorder })
                    .padding({ left: 12, right: 12 })
                    .enabled(!this.diagRunning)
                    .onClick(() => { this.runDiagnostics(); })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.diagRunning) {
                  Text(this.s().netCheckRunning)
                    .fontSize(12.5)
                    .fontColor(this.c().label2)
                    .width('100%')
                }
                if (this.diagError.length > 0) {
                  Text(`${this.s().netCheckFailedPrefix}${this.diagError}`)
                    .fontSize(12.5)
                    .fontColor(this.c().redText)
                    .width('100%')
                }
                if (this.diagItems.length > 0) {
                  Column({ space: 8 }) {
                    ForEach(this.diagItems, (item: NetworkCheckItem, idx: number) => {
                      Row({ space: 8 }) {
                        StatusDot({ dotColor: this.diagDotColor(item.level), breathing: false })
                        Column({ space: 2 }) {
                          Text(item.value ? `${item.title} · ${item.value}` : item.title)
                            .fontSize(13.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.c().label)
                          if (item.detail.length > 0) {
                            Text(item.detail)
                              .fontSize(12)
                              .fontColor(this.c().label2)
                          }
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Top)
                    }, (item: NetworkCheckItem, idx: number) => `${this.diagRunId}:${idx}:${item.id}:${item.level}`)

                    Button(this.copiedTarget === 'report' ? `✓ ${this.s().copied}` : this.s().netCheckCopyReport)
                      .width('100%')
                      .height(36)
                      .fontSize(13)
                      .fontColor(this.copiedTarget === 'report' ? this.c().greenText : this.c().label)
                      .backgroundColor(this.c().accentTint)
                      .borderRadius(12)
                      .onClick(() => { this.copyWithFeedback(this.diagReportText, 'report'); })
                  }
                  .width('100%')
                  .padding({ top: 4 })
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 14 })
            }
            .width('100%')
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(20)
            .border({ width: 0.75, color: this.c().rimHi })

            // 7. Quick Start Guide
            this.sectionHeader('guide')
            Row() {
              Text(this.s().guideOpen)
                .fontSize(15)
                .fontColor(this.c().label)
                .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(14)
                .fontColor([this.c().label3])
            }
            .width('100%')
            .constraintSize({ minHeight: 50 })
            .padding({ left: 16, right: 14 })
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(20)
            .border({ width: 0.75, color: this.c().rimHi })
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.showGuide = true; })

            // 8. About
            this.sectionHeader('about')
            Row() {
              Text('Remote Control')
                .fontSize(15)
                .fontColor(this.c().label)
                .layoutWeight(1)
              Text(`v${APP_VERSION}`)
                .fontSize(14)
                .fontColor(this.c().label2)
            }
            .width('100%')
            .constraintSize({ minHeight: 50 })
            .padding({ left: 16, right: 16 })
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(20)
            .border({ width: 0.75, color: this.c().rimHi })
          }
          .width('100%')
          .constraintSize({ maxWidth: 640 })
          .padding({ left: 16, right: 16, bottom: 32 })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      }
      .width('100%')
      .height('100%')

      if (this.showGuide) {
        this.guideSheet()
      }
    }
    .width('100%')
    .height('100%')
  }
}
