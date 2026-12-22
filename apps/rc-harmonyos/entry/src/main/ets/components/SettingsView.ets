import { LocalAuth } from '../LocalAuth';
import { deviceInfo } from '@kit.BasicServicesKit';
import { connection } from '@kit.NetworkKit';
import * as core from 'libentry.so';
import {
  defaultEasyTierPublicUrls,
  defaultFeedbackPrefs,
  EASYTIER_PUBLIC_PEERS,
  EasyTierPublicPeer,
  EasyTierRoom,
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
import { collapseTransition, easeMicro, MOTION_FAST_MS } from '../Motion';
import { triggerHaptic } from '../Services';
import { paletteFor, RcColorPalette, RcRadius, RcShadow, surfaceCardBg, ThemeMode } from '../Theme';
import { AppLanguage, RcStrings, stringsFor } from '../Strings';
import { copyPlainText } from '../UiHelpers';
import { StatusDot } from './AmbientBackdrop';

const APP_VERSION = '0.5.1';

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
struct VaultEntryRow {
  @Prop entry: UnlockVaultMeta = { hostId: '', isPin: false, autoUnlock: false, updatedAt: 0 };
  @Prop displayName: string = '';
  @Prop showDivider: boolean = false;
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  onToggleAuto: (hostId: string, autoUnlock: boolean) => void = () => {};
  onRemove: (hostId: string) => void = () => {};

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  build() {
    Column() {
      if (this.showDivider) {
        Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
      }
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.displayName)
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c().label)
            .maxLines(1)
          Text(`${this.entry.isPin ? this.s().autoUnlockPin : this.s().autoUnlockPassword} · ${this.s().autoUnlockAutoLabel}`)
            .fontSize(12)
            .fontColor(this.c().label2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.entry.autoUnlock })
          .selectedColor(this.c().green)
          .onChange((on: boolean) => { this.onToggleAuto(this.entry.hostId, on); })

        Button(this.s().autoUnlockClear)
          .height(28)
          .constraintSize({ minWidth: 44 })
          .fontSize(12)
          .fontColor(this.c().redText)
          .backgroundColor(this.c().redTint)
          .borderRadius(14)
          .padding({ left: 10, right: 10 })
          .responseRegion({ x: 0, y: -8, width: '100%', height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.onRemove(this.entry.hostId); })
      }
      .width('100%')
      .padding({ left: 16, right: 14, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
    }
  }
}

@Component
struct RelayItemRow {
  @Prop relay: Relay = { url: '', host: '', primary: false };
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  onSelect: (url: string) => void = () => {};
  onRemove: (relay: Relay) => void = () => {};

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  build() {
    Column() {
      Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
      Row({ space: 10 }) {
        Text(this.relay.host)
          .fontSize(14.5)
          .fontColor(this.c().label)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.relay.primary) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(16)
            .fontColor([this.c().greenText])
        }
        Button(this.s().relayRemove)
          .height(28)
          .constraintSize({ minWidth: 44 })
          .fontSize(12.5)
          .fontColor(this.c().redText)
          .backgroundColor(this.c().redTint)
          .borderRadius(14)
          .padding({ left: 10, right: 10 })
          .responseRegion({ x: 0, y: -8, width: '100%', height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.onRemove(this.relay); })
      }
      .width('100%')
      .constraintSize({ minHeight: 50 })
      .padding({ left: 16, right: 14 })
      .alignItems(VerticalAlign.Center)
      .hoverEffect(HoverEffect.Highlight)
      .stateStyles({
        normal: { .backgroundColor(Color.Transparent) },
        pressed: { .backgroundColor(this.c().rowPressed) },
      })
      .onClick(() => { this.onSelect(this.relay.url); })
    }
  }
}

@Component
struct DiagItemRow {
  @Prop item: NetworkCheckItem = { id: '', level: 'info', title: '', value: '', detail: '' };
  @Prop isDark: boolean = false;

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private dotColor(): string {
    if (this.item.level === 'ok' || this.item.level === 'pass') return this.c().green;
    if (this.item.level === 'warn' || this.item.level === 'info') return this.c().warn;
    return this.c().red;
  }

  build() {
    Row({ space: 8 }) {
      StatusDot({ dotColor: this.dotColor(), breathing: false })
      Column({ space: 2 }) {
        Text(this.item.value ? `${this.item.title} · ${this.item.value}` : this.item.title)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().label)
        if (this.item.detail.length > 0) {
          Text(this.item.detail)
            .fontSize(12)
            .fontColor(this.c().label2)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }
}

@Component
struct PublicPeerRow {
  @Prop peer: EasyTierPublicPeer = { url: '', labelZh: '', labelEn: '' };
  @Prop selected: boolean = false;
  @Prop showDivider: boolean = false;
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  onToggle: (url: string, isOn: boolean) => void = () => {};

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  build() {
    Column() {
      if (this.showDivider) {
        Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 14 })
      }
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(this.isEn ? this.peer.labelEn : this.peer.labelZh)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c().label)
          Text(this.peer.url)
            .fontSize(12)
            .fontFamily('monospace')
            .fontColor(this.c().label2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.selected })
          .selectedColor(this.c().green)
          .onChange((isOn: boolean) => { this.onToggle(this.peer.url, isOn); })
      }
      .width('100%')
      .padding({ left: 14, right: 12, top: 8, bottom: 8 })
      .alignItems(VerticalAlign.Center)
    }
  }
}

@Component
export struct SettingsView {
  private auth: LocalAuth = new LocalAuth();
  @Prop @Watch('visibilityChanged') visible: boolean = true;
  private visibilityChanged(): void {
    if (!this.visible) this.auth.cancel();
  }
  @State private verifying: boolean = false;
  private closed: boolean = false;
  private async updateVerification(): Promise<void> {
    if (this.verifying || !this.visible) return;
    this.verifying = true;
    const next = !this.verifyUnlock;
    const ok = await this.auth.confirm(this.isEn);
    if (this.closed) return;
    this.verifying = false;
    if (!this.visible) return;
    if (ok) this.verifyUnlock = next;
    else {
      try { this.getUIContext().getPromptAction().showToast({ message: this.isEn ? 'Verification not completed' : '未完成身份验证' }); } catch {}
    }
  }
  @StorageLink('liveGlass') private liveGlass: boolean = true;
  @StorageLink('verifyUnlock') private verifyUnlock: boolean = false;
  @StorageProp('rcSafeTop') private safeTop: number = 0;
  @StorageProp('rcSafeBottom') private safeBottom: number = 0;
  @StorageProp('rcSafeLeft') private safeLeft: number = 0;
  @StorageProp('rcSafeRight') private safeRight: number = 0;
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  @Prop isWide: boolean = false;
  @Prop themeMode: ThemeMode = 'system';
  @Prop appLanguage: AppLanguage = 'system';
  @Prop deviceName: string = '';
  @Prop deviceId: string = '';
  @Prop relays: Relay[] = [];
  @Prop relayOnly: boolean = false;
  @Prop defaultTouchMode: TouchMode = 'trackpad';
  @Prop feedbackPrefs: FeedbackPrefs = defaultFeedbackPrefs();
  @Prop vaultEntries: UnlockVaultMeta[] = [];
  @Prop etAvailable: boolean = false;
  @Prop etEnabled: boolean = false;
  @Prop @Watch('syncEtDraftFromProp') etRoomJson: string = '';
  @Prop deviceNameLookup: Record<string, string> = {};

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
  onEasyTierSave: (room: EasyTierRoom, enable: boolean) => boolean = () => false;
  onEasyTierScanQr: () => void = () => {};
  registerBackHandler: (fn: (() => boolean) | null) => void = () => {};

  @State private scrolled: boolean = false;
  @State private editingName: boolean = false;
  @State private nameDraft: string = '';
  @State private copiedTarget: '' | 'id' | 'report' = '';
  @State private diagRunning: boolean = false;
  @State private diagError: string = '';
  @State private diagItems: NetworkCheckItem[] = [];
  @State private diagReportText: string = '';
  @State private diagRunId: number = 0;
  @State private showGuide: boolean = false;
  @State private etExpanded: boolean = false;
  @State private etShowNodesSheet: boolean = false;
  @State private etNameDraft: string = '';
  @State private etPasswordDraft: string = '';
  @State private etSelectedPublic: string[] = defaultEasyTierPublicUrls();
  @State private etCustomPeersDraft: string = '';
  @State private etFormError: string = '';
  @State private etShowSaved: boolean = false;
  @State private etToggleGen: number = 0;
  private scroller: Scroller = new Scroller();
  private copyTimer: number = -1;
  private etSavedTimer: number = -1;

  aboutToAppear(): void {
    this.syncEtDraftFromProp();
    this.registerBackHandler(() => {
      if (this.etShowNodesSheet) {
        this.etShowNodesSheet = false;
        return true;
      }
      if (this.showGuide) {
        this.showGuide = false;
        return true;
      }
      return false;
    });
  }

  aboutToDisappear(): void {
    this.closed = true;
    this.registerBackHandler(null);
    this.auth.cancel();
    clearTimeout(this.copyTimer);
    clearTimeout(this.etSavedTimer);
  }

  private syncEtDraftFromProp(): void {
    const presetUrls = defaultEasyTierPublicUrls();
    if (!this.etRoomJson) {
      this.etNameDraft = '';
      this.etPasswordDraft = '';
      this.etSelectedPublic = presetUrls;
      this.etCustomPeersDraft = '';
      this.etFormError = '';
      return;
    }
    try {
      const parsed = JSON.parse(this.etRoomJson) as EasyTierRoom;
      this.etNameDraft = parsed.name || '';
      this.etPasswordDraft = parsed.password || '';
      const peers = Array.isArray(parsed.peers) ? parsed.peers : [];
      const selected: string[] = [];
      const custom: string[] = [];
      for (let i = 0; i < peers.length; i++) {
        const u = peers[i];
        if (presetUrls.includes(u)) {
          if (!selected.includes(u)) selected.push(u);
        } else if (u.trim().length > 0) {
          custom.push(u.trim());
        }
      }
      this.etSelectedPublic = selected;
      this.etCustomPeersDraft = custom.join('\n');
      this.etFormError = '';
    } catch {
      // Keep existing draft on malformed JSON
    }
  }

  private buildEasyTierDraft(): EasyTierRoom {
    const peers: string[] = [];
    for (let i = 0; i < EASYTIER_PUBLIC_PEERS.length; i++) {
      const url = EASYTIER_PUBLIC_PEERS[i].url;
      if (this.etSelectedPublic.includes(url)) {
        peers.push(url);
      }
    }
    const parts = this.etCustomPeersDraft.split(/\s+/);
    for (let i = 0; i < parts.length; i++) {
      const p = parts[i].trim();
      if (p.length > 0 && !peers.includes(p)) {
        peers.push(p);
      }
    }
    return {
      name: this.etNameDraft,
      password: this.etPasswordDraft,
      peers: peers,
    };
  }

  private etTotalPeerCount(): number {
    const seen = new Set<string>();
    for (let i = 0; i < this.etSelectedPublic.length; i++) {
      const u = this.etSelectedPublic[i].trim();
      if (u.length > 0) seen.add(u);
    }
    const parts = this.etCustomPeersDraft.split(/\s+/);
    for (let i = 0; i < parts.length; i++) {
      const p = parts[i].trim();
      if (p.length > 0) seen.add(p);
    }
    return seen.size;
  }

  private etSubtitleText(): string {
    const str = this.s();
    if (!this.etAvailable) return str.etSubtitleUnavailable;
    if (this.etEnabled) {
      return this.etNameDraft.trim().length > 0 ? this.etNameDraft.trim() : str.etSubtitleOn;
    }
    return str.etSubtitleOff;
  }

  private etSubtitleColor(): string {
    if (!this.etAvailable) return this.c().warnText;
    if (this.etEnabled) return this.c().greenText;
    return this.c().label2;
  }

  private togglePublicPeer(url: string, wantSelected?: boolean): void {
    const currentlySelected = this.etSelectedPublic.includes(url);
    const nextSelected = wantSelected !== undefined ? wantSelected : !currentlySelected;
    if (nextSelected === currentlySelected) return;
    if (!nextSelected) {
      this.etSelectedPublic = this.etSelectedPublic.filter((u: string) => u !== url);
    } else {
      this.etSelectedPublic = this.etSelectedPublic.concat([url]);
    }
    this.etFormError = '';
  }

  private handleEasyTierToggle(enable: boolean): void {
    if (!this.etAvailable || enable === this.etEnabled) return;
    if (enable && (this.etNameDraft.trim().length === 0 || this.etPasswordDraft.length === 0)) {
      this.etExpanded = true;
      this.etFormError = this.s().etFormNeedRoom;
      this.etToggleGen += 1;
      return;
    }
    const ok = this.onEasyTierSave(this.buildEasyTierDraft(), enable);
    this.etFormError = ok ? '' : this.s().etFormInvalid;
    if (!ok) {
      this.etToggleGen += 1;
    }
  }

  private handleEasyTierSave(): void {
    const ok = this.onEasyTierSave(this.buildEasyTierDraft(), this.etEnabled);
    if (ok) {
      this.etFormError = '';
      this.etShowSaved = true;
      clearTimeout(this.etSavedTimer);
      this.etSavedTimer = setTimeout(() => { this.etShowSaved = false; }, 1500);
    } else {
      this.etFormError = this.s().etFormInvalid;
    }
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
    if (!(await copyPlainText(text)) || this.closed) return;
    this.copiedTarget = target;
    clearTimeout(this.copyTimer);
    this.copyTimer = setTimeout(() => {
      if (!this.closed) this.copiedTarget = '';
    }, 2000);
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

  private sectionTitle(section: 'device' | 'appearance' | 'touch' | 'vault' | 'relay' | 'network' | 'plugins' | 'guide' | 'about'): string {
    const str = this.s();
    if (section === 'device') return str.secThisDevice;
    if (section === 'appearance') return str.secAppearance;
    if (section === 'touch') return str.secTouchFeedback;
    if (section === 'vault') return str.secAutoUnlock;
    if (section === 'relay') return str.secPrimaryRelay;
    if (section === 'network') return str.secNetwork;
    if (section === 'plugins') return str.secPlugins;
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

  private cardBlurStyle(): BlurStyle {
    return this.liveGlass ? BlurStyle.COMPONENT_ULTRA_THIN : BlurStyle.NONE;
  }

  private blurColorMode(): ThemeColorMode {
    return this.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT;
  }

  @Builder
  sectionHeader(section: 'device' | 'appearance' | 'touch' | 'vault' | 'relay' | 'network' | 'plugins' | 'guide' | 'about') {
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
      .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
      .hoverEffect(HoverEffect.Highlight)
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
      .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => { this.onLanguageChange(lang); })
  }

  @Builder
  touchModeSegment(mode: TouchMode) {
    Text(mode === 'trackpad' ? this.s().touchTrackpad : this.s().touchDirect)
      .layoutWeight(1)
      .height(30)
      .textAlign(TextAlign.Center)
      .fontSize(13)
      .fontWeight(this.defaultTouchMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.defaultTouchMode === mode ? this.c().label : this.c().label2)
      .backgroundColor(this.defaultTouchMode === mode ? this.c().segThumb : Color.Transparent)
      .borderRadius(9)
      .border(this.defaultTouchMode === mode ? { width: 0.5, color: this.c().segThumbBorder } : undefined)
      .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => { this.onDefaultTouchModeChange(mode); })
  }

  @Builder
  switchRow(title: () => string, isOn: () => boolean, onToggle: (val: boolean) => void, padLeft: number, padRight: number) {
    Row() {
      Text(title())
        .fontSize(14.5)
        .fontColor(this.c().label)
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: isOn() })
        .selectedColor(this.c().green)
        .onChange((val: boolean) => { onToggle(val); })
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .padding({ left: padLeft, right: padRight })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  hapticCycleRow(title: () => string, level: () => HapticLevel, onNext: (next: HapticLevel) => void) {
    Row() {
      Text(title())
        .fontSize(14.5)
        .fontColor(this.c().label)
        .layoutWeight(1)
      Button(this.hapticLabel(level()))
        .height(28)
        .constraintSize({ minWidth: 44 })
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(level() === 'off' ? this.c().label2 : this.c().label)
        .backgroundColor(this.c().accentTint)
        .borderRadius(14)
        .border({ width: 0.5, color: this.c().chipBorder })
        .padding({ left: 12, right: 12 })
        .responseRegion({ x: 0, y: -8, width: '100%', height: 44 })
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          const next = nextHapticLevel(level());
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
    Scroll() {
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
          .width(32)
          .height(32)
          .backgroundColor(this.c().accentTint)
          .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.showGuide = false; })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.s().guideStep1).fontSize(14).fontColor(this.c().label).width('100%')
        Text(this.s().guideStep2).fontSize(14).fontColor(this.c().label).width('100%')
        Text(this.s().guideStep3).fontSize(14).fontColor(this.c().label).width('100%')

        Button(this.s().done)
          .width('100%')
          .height(44)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().onPrimary)
          .backgroundColor(this.c().accent)
          .borderRadius(22)
          .hoverEffect(HoverEffect.Highlight)
          .margin({ top: 6 })
          .onClick(() => { this.showGuide = false; })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 18 })
    }
    .width('100%')
    .scrollBar(BarState.Off)
  }

  build() {
    Stack() {
      Column() {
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
            .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
            .hoverEffect(HoverEffect.Highlight)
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

          if (this.scrolled) {
            Divider().strokeWidth(0.5).color(this.c().separator)
          }
        }
        .width('100%')
        .padding({ top: this.safeTop, left: this.safeLeft, right: this.safeRight })
        .backgroundColor(this.scrolled ? (this.liveGlass ? this.c().navStuckGlass : this.c().navStuck) : Color.Transparent)
        .backgroundBlurStyle(this.scrolled && this.liveGlass ? BlurStyle.COMPONENT_REGULAR : BlurStyle.NONE, {
          colorMode: this.blurColorMode(),
        })
        .animation({ duration: MOTION_FAST_MS, curve: easeMicro() })

        Scroll(this.scroller) {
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
                    .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
                    .hoverEffect(HoverEffect.Highlight)
                    .onClick(() => { this.commitName(); })
                  Button(this.s().cancel)
                    .height(34)
                    .fontSize(13)
                    .fontColor(this.c().label2)
                    .backgroundColor(this.c().accentTint)
                    .borderRadius(17)
                    .padding({ left: 12, right: 12 })
                    .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
                    .hoverEffect(HoverEffect.Highlight)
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
                    .fontSize(18)
                    .constraintSize({ minWidth: 12, minHeight: 12 })
                    .fontColor([this.c().label3])
                }
                .width('100%')
                .constraintSize({ minHeight: 50 })
                .padding({ left: 16, right: 14 })
                .alignItems(VerticalAlign.Center)
                .hoverEffect(HoverEffect.Highlight)
                .stateStyles({
                  normal: { .backgroundColor(Color.Transparent) },
                  pressed: { .backgroundColor(this.c().rowPressed) },
                })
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
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(13)
                      .fontWeight(FontWeight.Bold)
                      .fontColor([this.c().greenText])
                    Text(this.s().copied)
                      .fontSize(13.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.c().greenText)
                  }
                  .alignItems(VerticalAlign.Center)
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
              .hoverEffect(HoverEffect.Highlight)
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor(this.c().rowPressed) },
              })
              .onClick(() => { this.copyWithFeedback(this.deviceId, 'id'); })
            }
            .width('100%')
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.card)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
            .clip(true)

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
                .borderRadius(RcRadius.input)
              }

              Divider().strokeWidth(0.5).color(this.c().separator)

              this.switchRow(() => this.s().liveGlassTitle, () => this.liveGlass, (v: boolean) => {
                this.liveGlass = v;
              }, 0, 0)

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
                .borderRadius(RcRadius.input)
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.card)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
            .clip(true)

            // 3. Touch & Feedback Matrix
            this.sectionHeader('touch')
            Column() {
              Column({ space: 8 }) {
                Text(this.s().defaultTouchModeTitle)
                  .fontSize(15)
                  .fontColor(this.c().label)
                  .width('100%')
                Row({ space: 2 }) {
                  this.touchModeSegment('trackpad')
                  this.touchModeSegment('direct')
                }
                .width('100%')
                .padding(3)
                .backgroundColor(this.c().segTrack)
                .borderRadius(RcRadius.input)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 12 })

              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(() => this.s().feedbackTrackpadRipple, () => this.feedbackPrefs.trackpadRipple, (v: boolean) => {
                const next = this.cloneFeedback();
                next.trackpadRipple = v;
                this.onFeedbackPrefsChange(next);
              }, 16, 14)
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(() => this.s().feedbackTrackpadHoldRing, () => this.feedbackPrefs.trackpadHoldRing, (v: boolean) => {
                const next = this.cloneFeedback();
                next.trackpadHoldRing = v;
                this.onFeedbackPrefsChange(next);
              }, 16, 14)
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.hapticCycleRow(() => this.s().feedbackTrackpadHaptic, () => this.feedbackPrefs.trackpadHaptic, (lvl: HapticLevel) => {
                const next = this.cloneFeedback();
                next.trackpadHaptic = lvl;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(() => this.s().feedbackDirectRipple, () => this.feedbackPrefs.directRipple, (v: boolean) => {
                const next = this.cloneFeedback();
                next.directRipple = v;
                this.onFeedbackPrefsChange(next);
              }, 16, 14)
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(() => this.s().feedbackDirectHoldRing, () => this.feedbackPrefs.directHoldRing, (v: boolean) => {
                const next = this.cloneFeedback();
                next.directHoldRing = v;
                this.onFeedbackPrefsChange(next);
              }, 16, 14)
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.hapticCycleRow(() => this.s().feedbackDirectHaptic, () => this.feedbackPrefs.directHaptic, (lvl: HapticLevel) => {
                const next = this.cloneFeedback();
                next.directHaptic = lvl;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.hapticCycleRow(() => this.s().feedbackNativeTouchHaptic, () => this.feedbackPrefs.nativeTouchHaptic, (lvl: HapticLevel) => {
                const next = this.cloneFeedback();
                next.nativeTouchHaptic = lvl;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.hapticCycleRow(() => this.s().feedbackUiHaptic, () => this.feedbackPrefs.uiHaptic, (lvl: HapticLevel) => {
                const next = this.cloneFeedback();
                next.uiHaptic = lvl;
                next.keyboardWheelHaptic = lvl;
                this.onFeedbackPrefsChange(next);
              })
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(() => this.s().feedbackScrollWheel, () => this.feedbackPrefs.showScrollWheel, (v: boolean) => {
                const next = this.cloneFeedback();
                next.showScrollWheel = v;
                this.onFeedbackPrefsChange(next);
              }, 16, 14)
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(() => this.s().feedbackPanWheel, () => this.feedbackPrefs.showPanWheel, (v: boolean) => {
                const next = this.cloneFeedback();
                next.showPanWheel = v;
                this.onFeedbackPrefsChange(next);
              }, 16, 14)
              Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })
              this.switchRow(() => this.s().feedbackThreeFingerIme, () => this.feedbackPrefs.threeFingerAutoIme, (v: boolean) => {
                const next = this.cloneFeedback();
                next.threeFingerAutoIme = v;
                this.onFeedbackPrefsChange(next);
              }, 16, 14)

              if (hasHoldCueWarning(this.feedbackPrefs)) {
                Text(this.s().feedbackHoldCueWarn)
                  .fontSize(12)
                  .fontColor(this.c().warnText)
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 6, bottom: 12 })
              }
            }
            .width('100%')
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.card)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
            .clip(true)

            // 4. Auto-Unlock Vault
            this.sectionHeader('vault')
            Column() {
              Row({ space: 10 }) {
                Text(this.isEn ? 'Verify before auto-unlock' : '自动解锁前验证本机身份')
                  .fontColor(this.c().label).fontSize(14.5).layoutWeight(1)
                Button(this.verifying ? (this.isEn ? 'Verifying…' : '正在验证…') :
                  (this.verifyUnlock ? (this.isEn ? 'Disable' : '关闭验证') : (this.isEn ? 'Enable' : '启用验证')))
                  .id('verify-unlock').fontSize(13).height(36).enabled(!this.verifying)
                  .fontColor(this.c().accent).backgroundColor(this.c().accentTint)
                  .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
                  .hoverEffect(HoverEffect.Highlight)
                  .onClick(() => { this.updateVerification(); })
              }.width('100%').padding({ left: 16, right: 14, top: 10, bottom: 10 })
              if (this.vaultEntries.length === 0) {
                Text(this.s().autoUnlockEmpty)
                  .fontSize(13.5)
                  .fontColor(this.c().label2)
                  .width('100%')
                  .padding(16)
              } else {
                ForEach(this.vaultEntries, (entry: UnlockVaultMeta, idx: number) => {
                  VaultEntryRow({
                    entry: entry,
                    displayName: this.vaultDisplayName(entry.hostId),
                    showDivider: idx > 0,
                    isDark: this.isDark,
                    isEn: this.isEn,
                    onToggleAuto: (hostId: string, on: boolean) => { this.onVaultToggleAuto(hostId, on); },
                    onRemove: (hostId: string) => { this.onVaultRemove(hostId); },
                  })
                }, (entry: UnlockVaultMeta) => entry.hostId)
              }
            }
            .width('100%')
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.card)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
            .clip(true)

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
                .hoverEffect(HoverEffect.Highlight)
                .stateStyles({
                  normal: { .backgroundColor(Color.Transparent) },
                  pressed: { .backgroundColor(this.c().rowPressed) },
                })
                .onClick(() => { core.primaryRelay(''); })

                ForEach(this.relays, (relay: Relay) => {
                  RelayItemRow({
                    relay: relay,
                    isDark: this.isDark,
                    isEn: this.isEn,
                    onSelect: (url: string) => { core.primaryRelay(url); },
                    onRemove: (r: Relay) => { this.onConfirmRemoveRelay(r); },
                  })
                }, (relay: Relay) => relay.url)
              }
              .width('100%')
              .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
              .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
              .borderRadius(RcRadius.card)
              .border({ width: 0.75, color: this.c().rimHi })
              .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
              .clip(true)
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
                    .constraintSize({ minWidth: 44 })
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.c().label)
                    .backgroundColor(this.c().accentTint)
                    .borderRadius(RcRadius.pill)
                    .border({ width: 0.5, color: this.c().chipBorder })
                    .padding({ left: 12, right: 12 })
                    .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
                    .hoverEffect(HoverEffect.Highlight)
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
                    ForEach(this.diagItems, (item: NetworkCheckItem) => {
                      DiagItemRow({
                        item: item,
                        isDark: this.isDark,
                      })
                    }, (item: NetworkCheckItem) => `${this.diagRunId}:${item.id}`)

                    Button({ type: ButtonType.Normal }) {
                      Row({ space: 6 }) {
                        if (this.copiedTarget === 'report') {
                          SymbolGlyph($r('sys.symbol.checkmark'))
                            .fontSize(13)
                            .fontWeight(FontWeight.Bold)
                            .fontColor([this.c().greenText])
                        }
                        Text(this.copiedTarget === 'report' ? this.s().copied : this.s().netCheckCopyReport)
                          .fontSize(13)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.copiedTarget === 'report' ? this.c().greenText : this.c().label)
                      }
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                    }
                    .width('100%')
                    .height(38)
                    .backgroundColor(this.c().accentTint)
                    .borderRadius(RcRadius.input)
                    .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
                    .hoverEffect(HoverEffect.Highlight)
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
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.card)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
            .clip(true)

            // 6.5 Plugins (EasyTier)
            this.sectionHeader('plugins')
            this.easyTierCard()

            // 7. Quick Start Guide
            this.sectionHeader('guide')
            Row() {
              Text(this.s().guideOpen)
                .fontSize(15)
                .fontColor(this.c().label)
                .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(18)
                .constraintSize({ minWidth: 12, minHeight: 12 })
                .fontColor([this.c().label3])
            }
            .width('100%')
            .constraintSize({ minHeight: 50 })
            .padding({ left: 16, right: 14 })
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.card)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
            .alignItems(VerticalAlign.Center)
            .hoverEffect(HoverEffect.Highlight)
            .stateStyles({
              normal: { .backgroundColor(surfaceCardBg(this.c(), this.liveGlass)) },
              pressed: { .backgroundColor(this.c().rowPressed) },
            })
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
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.card)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
          }
          .width('100%')
          .constraintSize({ maxWidth: 640 })
          .padding({ left: 16 + this.safeLeft, right: 16 + this.safeRight, bottom: 32 + this.safeBottom })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .onDidScroll(() => {
          const next = this.scroller.currentOffset().yOffset > 6;
          if (next !== this.scrolled) {
            this.scrolled = next;
          }
        })
      }
      .width('100%')
      .height('100%')

      // Native bindSheet anchor for Quick Start Guide
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showGuide, this.guideSheet(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          maskColor: this.c().sheetBackdrop,
          blurStyle: this.liveGlass ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE,
          backgroundColor: this.liveGlass ? this.c().bgBannerGlass : this.c().sheetBg,
          radius: {
            topLeft: RcRadius.sheet,
            topRight: RcRadius.sheet,
            bottomLeft: this.isWide ? RcRadius.sheet : 0,
            bottomRight: this.isWide ? RcRadius.sheet : 0,
          },
          preferType: this.isWide ? SheetType.CENTER : SheetType.BOTTOM,
          onWillDismiss: (action: DismissSheetAction) => {
            this.showGuide = false;
            action.dismiss();
          },
          onDisappear: () => { this.showGuide = false; },
        })

      // Native bindSheet anchor for EasyTier Nodes selector
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.etShowNodesSheet, this.easyTierNodesSheet(), {
          height: SheetSize.LARGE,
          dragBar: true,
          showClose: false,
          maskColor: this.c().sheetBackdrop,
          blurStyle: this.liveGlass ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE,
          backgroundColor: this.liveGlass ? this.c().bgBannerGlass : this.c().sheetBg,
          radius: {
            topLeft: RcRadius.sheet,
            topRight: RcRadius.sheet,
            bottomLeft: this.isWide ? RcRadius.sheet : 0,
            bottomRight: this.isWide ? RcRadius.sheet : 0,
          },
          preferType: this.isWide ? SheetType.CENTER : SheetType.BOTTOM,
          onWillDismiss: (action: DismissSheetAction) => {
            this.etShowNodesSheet = false;
            action.dismiss();
          },
          onDisappear: () => { this.etShowNodesSheet = false; },
        })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  easyTierCard() {
    Column() {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text('EasyTier')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c().label)
          Text(this.etSubtitleText())
            .fontSize(12.5)
            .fontColor(this.etSubtitleColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.etAvailable) {
          SymbolGlyph(this.etExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
            .fontSize(18)
            .constraintSize({ minWidth: 12, minHeight: 12 })
            .fontColor([this.c().label3])
        }

        ForEach([this.etToggleGen], (_g: number) => {
          Toggle({ type: ToggleType.Switch, isOn: this.etEnabled })
            .selectedColor(this.c().green)
            .enabled(this.etAvailable)
            .onChange((enabled: boolean) => { this.handleEasyTierToggle(enabled); })
        }, (g: number) => `et-toggle-${g}`)
      }
      .id('easytier-row')
      .width('100%')
      .constraintSize({ minHeight: 54 })
      .padding({ left: 16, right: 14, top: 8, bottom: 8 })
      .alignItems(VerticalAlign.Center)
      .hoverEffect(this.etAvailable ? HoverEffect.Highlight : HoverEffect.None)
      .stateStyles({
        normal: { .backgroundColor(Color.Transparent) },
        pressed: { .backgroundColor(this.etAvailable ? this.c().rowPressed : Color.Transparent) },
      })
      .onClick(() => {
        if (this.etAvailable) {
          this.etExpanded = !this.etExpanded;
        }
      })

      if (this.etAvailable && this.etExpanded) {
        Column() {
          Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })

          Row({ space: 10 }) {
            Text(this.s().etRoomName)
              .fontSize(14)
              .fontColor(this.c().label2)
              .width(78)
            TextInput({ text: this.etNameDraft, placeholder: this.s().etRoomNamePlaceholder })
              .id('easytier-room-name')
              .layoutWeight(1)
              .height(38)
              .fontSize(14)
              .fontColor(this.c().label)
              .placeholderColor(this.c().label3)
              .caretColor(this.c().accent)
              .backgroundColor(this.c().bgField)
              .borderRadius(10)
              .padding({ left: 10, right: 10 })
              .onChange((val: string) => {
                this.etNameDraft = val;
                this.etFormError = '';
              })
          }
          .width('100%')
          .padding({ left: 16, right: 14, top: 10, bottom: 8 })
          .alignItems(VerticalAlign.Center)

          Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })

          Row({ space: 10 }) {
            Text(this.s().etRoomPassword)
              .fontSize(14)
              .fontColor(this.c().label2)
              .width(78)
            TextInput({ text: this.etPasswordDraft, placeholder: this.s().etRoomPasswordPlaceholder })
              .id('easytier-room-password')
              .layoutWeight(1)
              .height(38)
              .type(InputType.Password)
              .showPasswordIcon(true)
              .fontSize(14)
              .fontColor(this.c().label)
              .placeholderColor(this.c().label3)
              .caretColor(this.c().accent)
              .backgroundColor(this.c().bgField)
              .borderRadius(10)
              .padding({ left: 10, right: 10 })
              .onChange((val: string) => {
                this.etPasswordDraft = val;
                this.etFormError = '';
              })
          }
          .width('100%')
          .padding({ left: 16, right: 14, top: 8, bottom: 10 })
          .alignItems(VerticalAlign.Center)

          if (this.etFormError.length > 0) {
            Text(this.etFormError)
              .fontSize(12)
              .fontColor(this.c().redText)
              .width('100%')
              .padding({ left: 16, right: 16, bottom: 8 })
          }

          Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })

          Row({ space: 8 }) {
            Text(this.s().etAdvancedNodes)
              .fontSize(14.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c().label)
              .layoutWeight(1)
            Text(`${this.s().etNodesSelectedPrefix}${this.etTotalPeerCount()}${this.s().etNodesSelectedSuffix}`)
              .fontSize(13)
              .fontColor(this.c().label2)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(18)
              .constraintSize({ minWidth: 12, minHeight: 12 })
              .fontColor([this.c().label3])
          }
          .id('easytier-advanced-nodes')
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .padding({ left: 16, right: 14 })
          .alignItems(VerticalAlign.Center)
          .hoverEffect(HoverEffect.Highlight)
          .stateStyles({
            normal: { .backgroundColor(Color.Transparent) },
            pressed: { .backgroundColor(this.c().rowPressed) },
          })
          .onClick(() => { this.etShowNodesSheet = true; })

          Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 16 })

          Row({ space: 8 }) {
            Button(this.s().etScanQr)
              .id('easytier-scan-qr')
              .height(34)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c().label)
              .backgroundColor(this.c().accentTint)
              .borderRadius(17)
              .border({ width: 0.5, color: this.c().chipBorder })
              .padding({ left: 14, right: 14 })
              .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => { this.onEasyTierScanQr(); })

            Blank()

            if (this.etShowSaved) {
              Text(this.s().etSaved)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.c().greenText)
            }

            Button(this.s().save)
              .id('easytier-save')
              .height(34)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c().onPrimary)
              .backgroundColor(this.c().accent)
              .borderRadius(17)
              .padding({ left: 16, right: 16 })
              .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => { this.handleEasyTierSave(); })
          }
          .width('100%')
          .padding({ left: 16, right: 14, top: 10, bottom: 12 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .transition(collapseTransition())
      }
    }
    .width('100%')
    .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
    .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
    .borderRadius(RcRadius.card)
    .border({ width: 0.75, color: this.c().rimHi })
    .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
    .clip(true)
  }

  @Builder
  easyTierNodesSheet() {
    Scroll() {
      Column({ space: 12 }) {
        Row() {
          Text(this.s().etAdvancedNodes)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.c().label)
            .layoutWeight(1)

          Button(this.s().etResetNodes)
            .height(30)
            .constraintSize({ minWidth: 44 })
            .fontSize(12.5)
            .fontColor(this.c().label2)
            .backgroundColor(this.c().accentTint)
            .borderRadius(RcRadius.pill)
            .padding({ left: 12, right: 12 })
            .margin({ right: 8 })
            .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => {
              this.etSelectedPublic = defaultEasyTierPublicUrls();
              this.etCustomPeersDraft = '';
              this.etFormError = '';
            })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(13)
              .fontColor([this.c().label2])
          }
          .width(32)
          .height(32)
          .backgroundColor(this.c().accentTint)
          .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.etShowNodesSheet = false; })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.s().etPublicNodesTitle)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().label2)
          .width('100%')

        Column() {
          ForEach(EASYTIER_PUBLIC_PEERS, (peer: EasyTierPublicPeer, idx: number) => {
            PublicPeerRow({
              peer: peer,
              selected: this.etSelectedPublic.includes(peer.url),
              showDivider: idx > 0,
              isDark: this.isDark,
              isEn: this.isEn,
              onToggle: (url: string, isOn: boolean) => { this.togglePublicPeer(url, isOn); },
            })
          }, (peer: EasyTierPublicPeer) => peer.url)
        }
        .width('100%')
        .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
        .borderRadius(RcRadius.banner)
        .border({ width: 0.75, color: this.c().rimHi })

        Text(this.s().etCustomNodesTitle)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().label2)
          .width('100%')

        TextArea({ text: this.etCustomPeersDraft, placeholder: this.s().etCustomNodesPlaceholder })
          .width('100%')
          .height(84)
          .fontSize(13)
          .fontFamily('monospace')
          .fontColor(this.c().label)
          .placeholderColor(this.c().label3)
          .caretColor(this.c().accent)
          .backgroundColor(this.c().bgField)
          .borderRadius(RcRadius.input)
          .padding(10)
          .onChange((val: string) => {
            this.etCustomPeersDraft = val;
            this.etFormError = '';
          })

        Button(this.s().done)
          .width('100%')
          .height(44)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().onPrimary)
          .backgroundColor(this.c().accent)
          .borderRadius(22)
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.etShowNodesSheet = false; })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 18 })
    }
    .width('100%')
    .scrollBar(BarState.Off)
  }
}
