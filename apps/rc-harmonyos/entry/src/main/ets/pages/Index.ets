import { ConfigurationConstant } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { display, window } from '@kit.ArkUI';
import * as core from 'libentry.so';
import { Lobby, Relay } from '../Remote';
import { RcColorPalette, resolvePalette, ThemeMode } from '../Theme';
import { AppLanguage, countDevicesText, localizeNativeMessage, RcStrings, resolveStrings } from '../Strings';
import { scanPairingQr, submitPairingCode } from '../UiHelpers';
import { AmbientBackdrop, StatusDot } from '../components/AmbientBackdrop';
import { DeviceModel, DeviceRow } from '../components/DeviceRow';
import { AddDeviceSheet } from '../components/AddDeviceSheet';
import { SettingsView } from '../components/SettingsView';
import { Session } from '../components/Session';

PersistentStorage.persistProp('themeMode', 'system');
PersistentStorage.persistProp('appLanguage', 'system');
PersistentStorage.persistProp('customDeviceName', '');
PersistentStorage.persistProp('relayOnly', false);

@Entry
@Component
struct Index {
  @StorageProp('systemDark') @Watch('syncSystemBars') private systemDark: boolean = false;
  @StorageProp('systemEn') private systemEn: boolean = false;
  @StorageLink('themeMode') @Watch('syncSystemBars') private themeMode: ThemeMode = 'system';
  @StorageLink('appLanguage') private appLanguage: AppLanguage = 'system';
  @StorageLink('customDeviceName') private customDeviceName: string = '';
  @StorageLink('relayOnly') private relayOnly: boolean = false;

  @State private ready: boolean = false;
  @State private starting: boolean = false;
  @State private initError: string = '';
  @State private notice: string = '';
  @State private activeDevices: DeviceModel[] = [];
  @State private offlineDevices: DeviceModel[] = [];
  @State private relays: Relay[] = [];
  @State private deviceId: string = '';
  @State private session: string = '';
  @State private refreshing: boolean = false;
  @State private visible: boolean = true;
  @State private showAddSheet: boolean = false;
  @State private showSettings: boolean = false;
  @State private scrolled: boolean = false;
  @State private isWide: boolean = false;

  private pollTimer: number = -1;
  private scanTimer: number = -1;
  private lastBackPress: number = 0;
  private disposed: boolean = false;
  private scanningQr: boolean = false;
  private lastLobbyJson: string = '';
  private pendingLobbyJson: string = '';
  private scroller: Scroller = new Scroller();
  private deviceModels: Map<string, DeviceModel> = new Map<string, DeviceModel>();

  private isDarkMode(): boolean {
    return resolvePalette(this.themeMode, this.systemDark).isDark;
  }

  private isEnglish(): boolean {
    return resolveStrings(this.appLanguage, this.systemEn).isEn;
  }

  private c(): RcColorPalette {
    return resolvePalette(this.themeMode, this.systemDark);
  }

  private s(): RcStrings {
    return resolveStrings(this.appLanguage, this.systemEn);
  }

  private effectiveDeviceName(): string {
    if (this.customDeviceName && this.customDeviceName.trim().length > 0) {
      return this.customDeviceName.trim();
    }
    return deviceInfo.marketName || deviceInfo.productModel || 'HarmonyOS';
  }

  aboutToAppear(): void {
    this.syncSystemBars();
    this.initialize();
  }

  private syncSystemBars(): void {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    try {
      const appMode = this.themeMode === 'dark'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
        : (this.themeMode === 'light'
          ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
          : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      context.getApplicationContext().setColorMode(appMode);
    } catch {
      // Ignore color mode sync failures on unsupported targets
    }
    const dark = this.session.length > 0 || this.isDarkMode();
    window.getLastWindow(context).then((win: window.Window) => {
      win.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        statusBarContentColor: dark ? '#F5F5F7' : '#1D1D1F',
        navigationBarColor: '#00000000',
        navigationBarContentColor: dark ? '#F5F5F7' : '#1D1D1F',
      });
    }).catch(() => {});
  }

  private async initialize(): Promise<void> {
    if (this.starting) return;
    this.starting = true;
    this.initError = '';
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) throw new Error('Context unavailable');
      core.setLanguage(this.isEnglish() ? 'en' : 'zh');
      const error = await core.init(context.filesDir, deviceInfo.deviceType === 'tablet');
      if (this.disposed) return;
      this.initError = error ? localizeNativeMessage(this.s(), error) : '';
      this.ready = !error;
      if (this.ready) {
        core.setRelayOnly(this.relayOnly);
        core.setDeviceName(this.effectiveDeviceName());
        core.foreground(this.visible);
        this.startPolling();
      }
    } catch {
      this.initError = this.s().initFailedGeneric;
    } finally {
      this.starting = false;
    }
  }

  private startPolling(): void {
    clearInterval(this.pollTimer);
    if (!this.ready || this.session || !this.visible || this.disposed) return;
    this.pollLobby();
    this.pollTimer = setInterval(() => this.pollLobby(), 350);
  }

  private sameDeviceList(a: DeviceModel[], b: DeviceModel[]): boolean {
    if (a.length !== b.length) return false;
    for (let i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) return false;
    }
    return true;
  }

  private sameRelays(a: Relay[], b: Relay[]): boolean {
    if (a.length !== b.length) return false;
    for (let i = 0; i < a.length; i++) {
      if (a[i].url !== b[i].url || a[i].host !== b[i].host || a[i].primary !== b[i].primary) {
        return false;
      }
    }
    return true;
  }

  private updateLobby(json: string): void {
    if (json === this.lastLobbyJson) return;
    if (this.session) {
      this.pendingLobbyJson = json;
      return;
    }
    this.applyLobbyJson(json);
  }

  private applyLobbyJson(json: string): void {
    const lobby = JSON.parse(json) as Lobby;
    this.lastLobbyJson = json;
    const devices = lobby.devices || [];
    const relays = lobby.own_relays || [];
    if (!this.sameRelays(this.relays, relays)) {
      this.relays = relays;
    }
    if (lobby.device_id && lobby.device_id !== this.deviceId) {
      this.deviceId = lobby.device_id;
    }
    const seen = new Set<string>();
    const active: DeviceModel[] = [];
    const offline: DeviceModel[] = [];
    for (let i = 0; i < devices.length; i++) {
      const d = devices[i];
      seen.add(d.id);
      let model = this.deviceModels.get(d.id);
      if (!model) {
        model = new DeviceModel(d);
        this.deviceModels.set(d.id, model);
      }
      if (d.status === 'offline' && d.ask !== 'in') {
        model.apply(d, offline.length > 0);
        offline.push(model);
      } else {
        model.apply(d, active.length > 0);
        active.push(model);
      }
    }
    this.deviceModels.forEach((_val: DeviceModel, key: string) => {
      if (!seen.has(key)) {
        this.deviceModels.delete(key);
      }
    });
    if (!this.sameDeviceList(this.activeDevices, active)) {
      this.activeDevices = active;
    }
    if (!this.sameDeviceList(this.offlineDevices, offline)) {
      this.offlineDevices = offline;
    }
  }

  private pollLobby(): void {
    const update = core.poll();
    try {
      if (update.devices) this.updateLobby(update.devices);
      if (update.notice) this.notice = localizeNativeMessage(this.s(), update.notice);
    } catch {
      this.notice = this.s().lobbyUpdateError;
    }
  }

  onPageShow(): void {
    this.visible = true;
    if (this.ready) core.foreground(true);
    this.startPolling();
  }

  onPageHide(): void {
    this.visible = false;
    clearInterval(this.pollTimer);
    if (this.ready) core.foreground(false);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    clearInterval(this.pollTimer);
    clearTimeout(this.scanTimer);
    if (this.session) core.disconnect();
  }

  onBackPress(): boolean {
    if (this.showAddSheet) {
      this.showAddSheet = false;
      return true;
    }
    if (this.showSettings) {
      this.showSettings = false;
      this.scrolled = false;
      return true;
    }
    if (!this.session) return false;
    const now = Date.now();
    if (now - this.lastBackPress < 2000) {
      this.lastBackPress = 0;
      this.disconnect('');
      return true;
    }
    this.lastBackPress = now;
    try {
      this.getUIContext().getPromptAction().showToast({ message: this.s().sessionSwipeBackAgain });
    } catch {
      // Ignore unavailable toast
    }
    return true;
  }

  private triggerRefresh(): void {
    if (!this.ready) {
      this.refreshing = false;
      return;
    }
    this.notice = '';
    this.refreshing = true;
    core.scan();
    clearTimeout(this.scanTimer);
    this.scanTimer = setTimeout(() => { this.refreshing = false; }, 1200);
  }

  private async directScanQr(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.ready || this.scanningQr) return;
    this.scanningQr = true;
    try {
      const scan = await scanPairingQr(context, this.s());
      if (this.disposed || scan.cancelled) return;
      if (scan.error) {
        this.notice = scan.error;
        return;
      }
      const submit = await submitPairingCode(scan.candidate, this.s());
      if (!this.disposed) {
        this.notice = submit.message;
      }
    } finally {
      this.scanningQr = false;
    }
  }

  private connect(device: DeviceModel): void {
    if (this.session) return;
    let width = 1280;
    let height = 720;
    try {
      const screen = display.getDefaultDisplaySync();
      width = screen.width;
      height = screen.height;
    } catch {
      // Fallback initial resolution
    }
    const error = core.connect(device.id, width, height, this.relayOnly);
    if (error) {
      this.notice = localizeNativeMessage(this.s(), error);
      return;
    }
    clearInterval(this.pollTimer);
    this.session = device.name || device.short_id;
  }

  private disconnect(reason: string): void {
    core.disconnect();
    this.session = '';
    if (this.pendingLobbyJson) {
      const pending = this.pendingLobbyJson;
      this.pendingLobbyJson = '';
      try {
        if (pending !== this.lastLobbyJson) {
          this.applyLobbyJson(pending);
        }
      } catch {
        // Next poll will refresh lobby
      }
    }
    this.notice = reason ? localizeNativeMessage(this.s(), reason) : '';
    this.startPolling();
  }

  private confirmRemove(label: string, onConfirm: () => void): void {
    const str = this.s();
    this.getUIContext().showAlertDialog({
      title: `${str.removeConfirmTitlePrefix}${label}?`,
      message: str.removeConfirmMsg,
      primaryButton: { value: str.cancel, action: () => {} },
      secondaryButton: { value: str.confirm, action: onConfirm },
    });
  }

  @Builder
  gearGlyph() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width(15)
        .height(15)
        .borderRadius(8)
        .border({ width: 2.2, color: this.c().label, style: BorderStyle.Dashed })
      Column()
        .width(6)
        .height(6)
        .borderRadius(3)
        .border({ width: 1.6, color: this.c().label })
    }
    .width(18)
    .height(18)
  }

  @Builder
  topBar() {
    Column() {
      Row({ space: 10 }) {
        Text('Remote Control')
          .fontSize(21)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(-0.5)
          .fontColor(this.c().label)
          .layoutWeight(1)

        if (this.starting) {
          LoadingProgress()
            .width(24)
            .height(24)
            .color(this.c().label2)
        }

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor([this.c().label])
        }
        .id('add-device')
        .width(36)
        .height(36)
        .backgroundColor(this.c().navBtnBg)
        .border({ width: 0.5, color: this.c().rimHi })
        .enabled(this.ready)
        .gesture(
          GestureGroup(
            GestureMode.Exclusive,
            LongPressGesture({ repeat: false })
              .onAction(() => { this.directScanQr(); }),
            TapGesture()
              .onAction(() => { this.showAddSheet = true; })
          )
        )

        Button({ type: ButtonType.Circle }) {
          this.gearGlyph()
        }
        .id('open-settings')
        .width(36)
        .height(36)
        .backgroundColor(this.c().navBtnBg)
        .border({ width: 0.5, color: this.c().rimHi })
        .onClick(() => { this.showSettings = true; })
      }
      .width('100%')
      .height(56)
      .padding({ left: 20, right: 16 })
      .alignItems(VerticalAlign.Center)

      if (this.scrolled) {
        Divider().strokeWidth(0.5).color(this.c().separator)
      }
    }
    .width('100%')
    .backgroundColor(this.scrolled ? this.c().navStuck : Color.Transparent)
  }

  @Builder
  sectionHeader(title: string, countText: string) {
    Row() {
      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.c().label2)
      Blank()
      Text(countText)
        .fontSize(12.5)
        .fontColor(this.c().label3)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 8 })
  }

  @Builder
  deviceSection(title: string, items: DeviceModel[], offline: boolean) {
    this.sectionHeader(title, countDevicesText(this.s(), items.length))
    if (this.isWide) {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
        ForEach(items, (device: DeviceModel) => {
          Column() {
            DeviceRow({
              device: device,
              isDark: this.isDarkMode(),
              isEn: this.isEnglish(),
              isOfflineGroup: offline,
              showDivider: false,
              onConnect: (target: DeviceModel) => { this.connect(target); },
              onConfirmRemove: (target: DeviceModel) => {
                this.confirmRemove(target.name || target.short_id, () => { core.forget(target.id); });
              },
            })
          }
          .width('49%')
          .margin({ bottom: 12 })
          .backgroundColor(offline ? this.c().bgGroupedMuted : this.c().bgGrouped)
          .borderRadius(20)
          .border({ width: 0.75, color: offline ? this.c().rimLo : this.c().rimHi })
          .clip(true)
        }, (device: DeviceModel) => device.id)
      }
      .width('100%')
    } else {
      Column() {
        ForEach(items, (device: DeviceModel) => {
          DeviceRow({
            device: device,
            isDark: this.isDarkMode(),
            isEn: this.isEnglish(),
            isOfflineGroup: offline,
            showDivider: true,
            onConnect: (target: DeviceModel) => { this.connect(target); },
            onConfirmRemove: (target: DeviceModel) => {
              this.confirmRemove(target.name || target.short_id, () => { core.forget(target.id); });
            },
          })
        }, (device: DeviceModel) => device.id)
      }
      .width('100%')
      .backgroundColor(offline ? this.c().bgGroupedMuted : this.c().bgGrouped)
      .borderRadius(22)
      .border({ width: 0.75, color: offline ? this.c().rimLo : this.c().rimHi })
      .clip(true)
    }
  }

  @Builder
  devicesBody() {
    Refresh({ refreshing: $$this.refreshing }) {
      Scroll(this.scroller) {
        Column() {
          if (this.initError.length > 0 && !this.starting) {
            Column({ space: 10 }) {
              Text(`${this.s().initFailedPrefix}${this.initError}`)
                .fontSize(14)
                .fontColor(this.c().redText)
                .width('100%')
              Button(this.s().retry)
                .height(34)
                .fontSize(13.5)
                .fontColor(this.c().onPrimary)
                .backgroundColor(this.c().accent)
                .borderRadius(17)
                .padding({ left: 16, right: 16 })
                .onClick(() => { this.initialize(); })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(16)
            .margin({ top: 8, bottom: 8 })
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(20)
            .border({ width: 0.75, color: this.c().rimHi })
          }

          if (this.notice.length > 0) {
            Row({ space: 10 }) {
              Text(this.notice)
                .id('lobby-message')
                .fontSize(13.5)
                .fontColor(this.c().label)
                .layoutWeight(1)
                .maxLines(3)
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(11)
                  .fontColor([this.c().label2])
              }
              .width(24)
              .height(24)
              .backgroundColor(this.c().accentTint)
              .onClick(() => { this.notice = ''; })
            }
            .width('100%')
            .padding({ left: 14, right: 10, top: 10, bottom: 10 })
            .margin({ top: 6, bottom: 6 })
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(16)
            .border({ width: 0.75, color: this.c().rimHi })
            .alignItems(VerticalAlign.Center)
          }

          if (this.activeDevices.length === 0 && this.offlineDevices.length === 0 && this.initError.length === 0) {
            this.sectionHeader(this.s().availableComputers, countDevicesText(this.s(), 0))
            Row({ space: 10 }) {
              StatusDot({ dotColor: this.c().green, breathing: true })
              Text(this.s().scanningLanEmpty)
                .fontSize(14.5)
                .fontColor(this.c().label2)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 18, right: 18, top: 20, bottom: 20 })
            .backgroundColor(this.c().bgGrouped)
            .borderRadius(22)
            .border({ width: 0.75, color: this.c().rimHi })
            .alignItems(VerticalAlign.Center)
          }

          if (this.activeDevices.length > 0) {
            this.deviceSection(this.s().availableComputers, this.activeDevices, false)
          }

          if (this.offlineDevices.length > 0) {
            this.deviceSection(this.s().offlineComputers, this.offlineDevices, true)
          }

          Text(this.s().homeFootnote)
            .fontSize(12)
            .fontColor(this.c().label3)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ left: 16, right: 16, top: 24, bottom: 20 })
        }
        .width('100%')
        .constraintSize({ maxWidth: this.isWide ? 960 : 640 })
        .padding({ left: 16, right: 16, top: 4, bottom: 24 })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .onDidScroll(() => {
        const next = this.scroller.currentOffset().yOffset > 6;
        if (next !== this.scrolled) {
          this.scrolled = next;
        }
      })
    }
    .onRefreshing(() => { this.triggerRefresh(); })
    .layoutWeight(1)
    .width('100%')
  }

  build() {
    Stack() {
      if (this.session) {
        Session({
          hostName: this.session,
          visible: this.visible,
          isEn: this.isEnglish(),
          close: (msg: string) => { this.disconnect(msg); },
          lobbyChanged: (json: string) => { this.updateLobby(json); },
        })
      } else {
        AmbientBackdrop({ isDark: this.isDarkMode() })

        if (this.showSettings) {
          SettingsView({
            isDark: this.isDarkMode(),
            isEn: this.isEnglish(),
            themeMode: this.themeMode,
            appLanguage: this.appLanguage,
            deviceName: this.effectiveDeviceName(),
            deviceId: this.deviceId,
            relays: this.relays,
            relayOnly: this.relayOnly,
            onBack: () => {
              this.showSettings = false;
              this.scrolled = false;
            },
            onThemeChange: (mode: ThemeMode) => { this.themeMode = mode; },
            onLanguageChange: (lang: AppLanguage) => {
              this.appLanguage = lang;
              if (this.ready) {
                core.setLanguage(resolveStrings(lang, this.systemEn).isEn ? 'en' : 'zh');
              }
            },
            onDeviceNameChange: (name: string) => {
              this.customDeviceName = name;
              if (this.ready) {
                core.setDeviceName(name);
              }
            },
            onRelayOnlyChange: (enabled: boolean) => {
              this.relayOnly = enabled;
              if (this.ready) {
                core.setRelayOnly(enabled);
              }
            },
            onConfirmRemoveRelay: (relay: Relay) => {
              this.confirmRemove(relay.host, () => { core.removeRelay(relay.url); });
            },
          })
        } else {
          Column() {
            this.topBar()
            this.devicesBody()
          }
          .width('100%')
          .height('100%')
        }

        if (this.showAddSheet && !this.showSettings) {
          AddDeviceSheet({
            isDark: this.isDarkMode(),
            isEn: this.isEnglish(),
            onDismiss: () => { this.showAddSheet = false; },
          })
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.session ? '#05060A' : this.c().bg)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      this.isWide = Number(newVal.width) >= 600;
    })
  }
}
