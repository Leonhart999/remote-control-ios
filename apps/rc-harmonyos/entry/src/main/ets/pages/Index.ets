import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { display, window } from '@kit.ArkUI';
import * as core from 'libentry.so';
import {
  defaultFeedbackPrefs,
  EasyTierRoom,
  encodeEasyTierRoom,
  FeedbackPrefs,
  FileTransferJob,
  isEasyTierRoomCode,
  Lobby,
  normalizeEasyTierRoom,
  parseEasyTierRoomJson,
  parseFileTransfers,
  parsePendingOffer,
  PendingFileOffer,
  ReceivedTextItem,
  Relay,
  TouchMode,
  UnlockVaultMeta,
} from '../Remote';
import {
  acceptPendingFiles,
  cleanupReceivedDir,
  cleanupStaleTransferDirs,
  clearUpload,
  declinePendingFiles,
  EasyTierRoomStore,
  exportReceivedFile,
  initSecureCore,
  NetworkWatcher,
  pickAndSendDocuments,
  pickAndSendPhotos,
  sendFileTextToPeer,
  UnlockVault,
} from '../Services';
import {
  DarkRcPalette,
  RcColorPalette,
  RcRadius,
  RcShadow,
  resolvePalette,
  surfaceCardBg,
  ThemeMode,
} from '../Theme';
import {
  bannerTransition,
  easeMicro,
  MOTION_FAST_MS,
  pageForwardTransition,
  pageLobbyTransition,
} from '../Motion';
import { AppLanguage, countDevicesText, localizeNativeMessage, RcStrings, resolveStrings } from '../Strings';
import { scanPairingQr, submitPairingCode } from '../UiHelpers';
import { AmbientBackdrop, StatusDot } from '../components/AmbientBackdrop';
import { DeviceModel, DeviceRow } from '../components/DeviceRow';
import { AddDeviceSheet } from '../components/AddDeviceSheet';
import { IncomingOfferCard, ReceivedTextBanner, SendTextSheet, TransferProgressList } from '../components/FileActions';
import { SettingsView } from '../components/SettingsView';
import { TransferTask } from '../TransferTask';
import { ShareSheet } from '../components/ShareSheet';
import { AudioRoute } from '../AudioRoute';
import { Session } from '../components/Session';

PersistentStorage.persistProp('liveGlass', true);
PersistentStorage.persistProp('verifyUnlock', false);
PersistentStorage.persistProp('themeMode', 'system');
PersistentStorage.persistProp('appLanguage', 'system');
PersistentStorage.persistProp('customDeviceName', '');
PersistentStorage.persistProp('relayOnly', false);
PersistentStorage.persistProp('defaultTouchMode', 'trackpad');
PersistentStorage.persistProp('feedbackPrefsJson', '');
PersistentStorage.persistProp('autoClipboardSync', true);
PersistentStorage.persistProp('etRoomCode', '');
PersistentStorage.persistProp('etEnabled', false);

@Entry
@Component
struct Index {
  @StorageProp('systemDark') @Watch('syncSystemBars') private systemDark: boolean = false;
  @StorageProp('systemEn') private systemEn: boolean = false;
  @StorageProp('liveGlass') private liveGlass: boolean = true;
  @StorageProp('rcSafeTop') private safeTop: number = 0;
  @StorageProp('rcSafeBottom') private safeBottom: number = 0;
  @StorageProp('rcSafeLeft') private safeLeft: number = 0;
  @StorageProp('rcSafeRight') private safeRight: number = 0;
  @StorageLink('themeMode') @Watch('syncSystemBars') private themeMode: ThemeMode = 'system';
  @StorageLink('appLanguage') private appLanguage: AppLanguage = 'system';
  @StorageLink('customDeviceName') private customDeviceName: string = '';
  @StorageLink('relayOnly') private relayOnly: boolean = false;
  @StorageLink('defaultTouchMode') private defaultTouchMode: TouchMode = 'trackpad';
  @StorageLink('feedbackPrefsJson') private feedbackPrefsJson: string = '';
  @StorageLink('autoClipboardSync') private autoClipboardSync: boolean = true;
  @StorageLink('etRoomCode') private legacyEtRoomCode: string = '';
  @StorageLink('etEnabled') private etEnabled: boolean = false;
  private etRoomCode: string = '';
  private barSyncEpoch: number = 0;
  private settingsBackHandler: (() => boolean) | null = null;
  private sessionBackHandler: (() => boolean) | null = null;

  @StorageLink('incomingShare') @Watch('onShareChanged') private inbox: string = '';

  private onShareChanged(): void {
    if (this.inbox && this.pendingLobbyJson) {
      try { this.updateLobby(this.pendingLobbyJson); } catch { this.notice = this.s().lobbyUpdateError; }
    }
  }
  private transferTask: TransferTask = new TransferTask();
  private live: boolean = false;
  private pip: boolean = false;
  @State private ready: boolean = false;
  @State private starting: boolean = false;
  @State private initError: string = '';
  @State private notice: string = '';
  @State private activeDevices: DeviceModel[] = [];
  @State private offlineDevices: DeviceModel[] = [];
  @State private relays: Relay[] = [];
  @State private deviceId: string = '';
  @State private session: string = '';
  @State private sessionHostId: string = '';
  @State private refreshing: boolean = false;
  @State private visible: boolean = true;
  @State private showAddSheet: boolean = false;
  @State private showSettings: boolean = false;
  @State private scrolled: boolean = false;
  @State private isWide: boolean = false;

  // File Transfer & Vault state
  @State private pendingOffers: PendingFileOffer[] = [];
  @State private transferJobs: FileTransferJob[] = [];
  @State private receivedTexts: ReceivedTextItem[] = [];
  @State private sendTextTargetId: string = '';
  @State private sendTextTargetName: string = '';
  @State private vaultEntries: UnlockVaultMeta[] = [];
  @State private feedbackPrefs: FeedbackPrefs = defaultFeedbackPrefs();
  @State private etAvailable: boolean = false;
  @State private etRoomJson: string = '';
  @State private deviceNameLookup: Record<string, string> = {};

  private pollTimer: number = -1;
  private scanTimer: number = -1;
  private lastBackPress: number = 0;
  private disposed: boolean = false;
  private scanningQr: boolean = false;
  private lastLobbyJson: string = '';
  private pendingLobbyJson: string = '';
  private scroller: Scroller = new Scroller();
  private deviceModels: Map<string, DeviceModel> = new Map<string, DeviceModel>();
  private networkWatcher: NetworkWatcher = new NetworkWatcher();
  private seenTextJobs: Set<string> = new Set<string>();
  private textReceipts: Map<string, string> = new Map<string, string>();
  private savedPaths: Map<string, string[]> = new Map<string, string[]>();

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

  private cardBlurStyle(): BlurStyle {
    return this.liveGlass ? BlurStyle.COMPONENT_ULTRA_THIN : BlurStyle.NONE;
  }

  private blurColorMode(): ThemeColorMode {
    return this.isDarkMode() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT;
  }

  private sheetPalette(forceDark: boolean): RcColorPalette {
    return forceDark ? DarkRcPalette : this.c();
  }

  private sessionSheetLightFallback(): boolean {
    return this.session.length > 0 && !this.isDarkMode();
  }

  private effectiveDeviceName(): string {
    if (this.customDeviceName && this.customDeviceName.trim().length > 0) {
      return this.customDeviceName.trim();
    }
    return deviceInfo.marketName || deviceInfo.productModel || 'HarmonyOS';
  }

  private loadFeedbackPrefs(): void {
    const base = defaultFeedbackPrefs();
    if (!this.feedbackPrefsJson) {
      this.feedbackPrefs = base;
      return;
    }
    try {
      const parsed = JSON.parse(this.feedbackPrefsJson) as Partial<FeedbackPrefs>;
      this.feedbackPrefs = {
        trackpadRipple: parsed.trackpadRipple !== undefined ? parsed.trackpadRipple : base.trackpadRipple,
        trackpadHoldRing: parsed.trackpadHoldRing !== undefined ? parsed.trackpadHoldRing : base.trackpadHoldRing,
        trackpadHaptic: parsed.trackpadHaptic || base.trackpadHaptic,
        directRipple: parsed.directRipple !== undefined ? parsed.directRipple : base.directRipple,
        directHoldRing: parsed.directHoldRing !== undefined ? parsed.directHoldRing : base.directHoldRing,
        directHaptic: parsed.directHaptic || base.directHaptic,
        nativeTouchHaptic: parsed.nativeTouchHaptic || base.nativeTouchHaptic,
        keyboardWheelHaptic: parsed.keyboardWheelHaptic || base.keyboardWheelHaptic,
        uiHaptic: parsed.uiHaptic || base.uiHaptic,
        showScrollWheel: parsed.showScrollWheel !== undefined ? parsed.showScrollWheel : base.showScrollWheel,
        showPanWheel: parsed.showPanWheel !== undefined ? parsed.showPanWheel : base.showPanWheel,
        threeFingerAutoIme: parsed.threeFingerAutoIme !== undefined ? parsed.threeFingerAutoIme : base.threeFingerAutoIme,
      };
    } catch {
      this.feedbackPrefs = base;
    }
  }

  private saveFeedbackPrefs(next: FeedbackPrefs): void {
    this.feedbackPrefs = next;
    try {
      this.feedbackPrefsJson = JSON.stringify(next);
    } catch {
      // Ignore serialization failures
    }
  }

  private vaultRevision: number = 0;
  private audioRoute: AudioRoute = new AudioRoute();

  private vaultError(): void {
    if (this.disposed) return;
    const msg = this.isEnglish() ? 'Secure storage unavailable. Check your device lock.' : '安全存储不可用，请检查设备锁。';
    this.notice = msg;
    try { this.getUIContext().getPromptAction().showToast({ message: msg }); } catch {}
  }

  private async refreshVaultEntries(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const revision = ++this.vaultRevision;
    try {
      const entries = await UnlockVault.listMeta(context);
      if (!this.disposed && revision === this.vaultRevision) this.vaultEntries = entries;
    } catch {
      if (revision === this.vaultRevision) this.vaultError();
    }
  }

  private async changeVault(hostId: string, auto?: boolean): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    if (!ctx) return;
    try {
      const ok = auto === undefined ? await UnlockVault.remove(ctx, hostId) : await UnlockVault.setAuto(ctx, hostId, auto);
      if (!ok) this.vaultError();
    } catch { this.vaultError(); }
    if (!this.disposed) await this.refreshVaultEntries();
  }

  private syncDeviceNameLookup(): void {
    const next: Record<string, string> = {};
    let changed = false;
    let count = 0;
    this.deviceModels.forEach((m: DeviceModel, id: string) => {
      const name = m.name || m.short_id;
      next[id] = name;
      count++;
      if (this.deviceNameLookup[id] !== name) {
        changed = true;
      }
    });
    if (!changed && Object.keys(this.deviceNameLookup).length !== count) {
      changed = true;
    }
    if (changed) {
      this.deviceNameLookup = next;
    }
  }

  private shareInboxKey(raw: string): string {
    if (!raw) return 'share:empty';
    if (raw.startsWith('loading:')) return 'share:loading';
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>;
      if (parsed && parsed['generation'] !== undefined) {
        return `share:gen:${parsed['generation']}`;
      }
    } catch {
      // Fall back to stable non-JSON key
    }
    return `share:raw:${raw.length}`;
  }

  private peerName(peerId: string): string {
    const m = this.deviceModels.get(peerId);
    if (m) return m.name || m.short_id;
    return peerId.slice(0, 8);
  }

  aboutToAppear(): void {
    this.loadFeedbackPrefs();
    this.syncSystemBars();
    this.initialize();
  }

  private syncSystemBars(): void {
    let context: common.Context | undefined = undefined;
    try {
      context = this.getUIContext().getHostContext();
    } catch {
      return;
    }
    if (!context) return;
    const epoch = ++this.barSyncEpoch;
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
      if (this.disposed || epoch !== this.barSyncEpoch) return;
      win.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        statusBarContentColor: dark ? '#F5F5F7' : '#1D1D1F',
        navigationBarColor: '#00000000',
        navigationBarContentColor: dark ? '#F5F5F7' : '#1D1D1F',
      }).catch(() => {});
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
      const error = await initSecureCore(context, deviceInfo.deviceType === 'tablet');
      if (this.disposed) return;
      this.initError = error ? localizeNativeMessage(this.s(), error) : '';
      this.ready = !error;
      if (this.ready) {
        this.refreshVaultEntries();
        core.setRelayOnly(this.relayOnly);
        core.setDeviceName(this.effectiveDeviceName());
        await this.loadEasyTierRoomCode(context);
        if (this.disposed) return;
        this.syncEasyTierOnInit();
        cleanupStaleTransferDirs(context, new Set<string>(this.transferJobs.map((j: FileTransferJob) => j.id))).catch(() => {});
        core.foreground(this.visible);
        this.transferTask.attach(context as common.UIAbilityContext, () => {
          if (this.visible) {
            try { this.getUIContext().getPromptAction().showToast({ message: this.isEnglish() ?
              'Background transfer unavailable. Keep this app open.' : '无法申请后台传输，请保持应用在前台。' }); } catch {}
          }
        }, () => {
          if (this.visible || this.pip || this.disposed) return;
          const activity = core.pollActivity();
          if (activity.ended) this.live = false;
          activity.fileTransfers?.forEach((json: string) => this.handleFileTransfers(json));
          if (activity.ended) this.updateTask();
        });
        this.audioRoute.start();
        this.networkWatcher.start();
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
    if (this.session && !this.inbox) {
      this.pendingLobbyJson = json;
      return;
    }
    this.pendingLobbyJson = '';
    if (json !== this.lastLobbyJson) this.applyLobbyJson(json);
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
      if (!d.id || seen.has(d.id)) {
        continue;
      }
      seen.add(d.id);
      const isOffline = d.status === 'offline' && d.ask !== 'in';
      let model = this.deviceModels.get(d.id);
      const wasOffline = model ? (model.status === 'offline' && model.ask !== 'in') : isOffline;
      if (!model || wasOffline !== isOffline) {
        model = new DeviceModel(d);
        this.deviceModels.set(d.id, model);
      }
      if (isOffline) {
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
    this.syncDeviceNameLookup();
  }

  private handleFilePending(json: string): void {
    try {
      const parsed = parsePendingOffer(json, Date.now());
      if (!parsed) return;
      const filtered = this.pendingOffers.filter((o: PendingFileOffer) => o.peer !== parsed.peer);
      if (parsed.count > 0) {
        filtered.push(parsed);
      }
      this.pendingOffers = filtered;
    } catch {
      // Ignore malformed pending payload
    }
  }

  private updateTask(): void {
    const active = this.transferJobs.some((j: FileTransferJob) => j.state === 'queued' || j.state === 'running');
    this.transferTask.update(this.live, active, this.visible || this.pip);
  }

  private setPreview(active: boolean): void {
    if (this.disposed || !this.session || this.pip === active) return;
    this.pip = active;
    if (!this.visible) core.foreground(active);
    this.updateTask();
  }

  private handleFileTransfers(json: string): void {
    try {
      const parsed = parseFileTransfers(json);
      const others = this.transferJobs.filter((j: FileTransferJob) => j.peer !== parsed.peer ||
        ((j.state === 'completed' || j.state === 'failed' || j.state === 'canceled') && !parsed.jobs.some(n => n.id === j.id)));
      const merged = others.concat(parsed.jobs);
      this.transferJobs = merged.filter((j: FileTransferJob, i: number) => i >= merged.length - 40 ||
        j.paths.length > 0 || j.state === 'running' || j.state === 'queued');
      this.updateTask();

      for (let i = 0; i < parsed.jobs.length; i++) {
        const job = parsed.jobs[i];
        if (job.state === 'completed' || job.state === 'failed' || job.state === 'canceled') clearUpload(job.id);
        if (job.texts.length > 0 && !this.seenTextJobs.has(job.id)) {
          this.seenTextJobs.add(job.id);
          if (job.textIds.length) this.textReceipts.set(job.id, JSON.stringify({ peer: job.peer, id: job.id, texts: job.textIds }));
          const item: ReceivedTextItem = {
            id: job.id,
            peer: job.peer,
            peerName: this.peerName(job.peer),
            text: job.texts.join('\n'),
            receivedAtMs: Date.now(),
          };
          this.receivedTexts = [item].concat(this.receivedTexts);
        }
      }
    } catch {
      // Ignore malformed transfers payload
    }
  }

  private acceptOffer(offer: PendingFileOffer): void {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const textOnly = offer.textCount > 0 && offer.textCount === offer.count;
    if (!acceptPendingFiles(context, offer.peer, offer.batch, textOnly)) return;
    this.pendingOffers = this.pendingOffers.filter((o: PendingFileOffer) => !(o.peer === offer.peer && o.batch === offer.batch));
  }

  private declineOffer(offer: PendingFileOffer): void {
    if (!declinePendingFiles(offer.peer, offer.batch)) return;
    this.pendingOffers = this.pendingOffers.filter((o: PendingFileOffer) => !(o.peer === offer.peer && o.batch === offer.batch));
  }

  private async sendFilesToPeer(peerId: string): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !peerId) return;
    await pickAndSendDocuments(context, peerId);
  }

  private async sendPhotosToPeer(peerId: string): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !peerId) return;
    await pickAndSendPhotos(context, peerId);
  }

  private async exportJobFile(path: string): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !path) return;
    const ok = await exportReceivedFile(context, path);
    if (this.disposed) return;
    if (ok) {
      this.notice = this.s().fileTransferDone;
      const job = this.transferJobs.find((j: FileTransferJob) => j.paths.includes(path));
      if (job) {
        const paths: string[] = this.savedPaths.get(job.id) || [];
        if (!paths.includes(path)) paths.push(path);
        this.savedPaths.set(job.id, paths);
        if (paths.length === job.paths.length) this.finishFiles(job.id);
      }
    }
  }

  private finishFiles(id: string): void {
    const job = this.transferJobs.find((j: FileTransferJob) => j.id === id);
    if (job && job.paths.length > 0) {
      const paths: string[] = this.savedPaths.get(id) || [];
      if (!core.acceptFiles(JSON.stringify({ peer: job.peer, id: id, paths: paths }))) return;
      this.savedPaths.delete(id);
    }
    this.transferJobs = this.transferJobs.filter((j: FileTransferJob) => j.id !== id);
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx) cleanupReceivedDir(ctx, id).catch(() => {});
    } catch {
      // Ignore unavailable context during teardown
    }
  }

  private finishText(id: string): void {
    const receipt = this.textReceipts.get(id);
    if (receipt && !core.acceptFiles(receipt)) return;
    this.textReceipts.delete(id);
    this.receivedTexts = this.receivedTexts.filter((t: ReceivedTextItem) => t.id !== id);
  }

  private pollLobby(): void {
    const update = core.poll();
    if (!update) return;
    try {
      if (update.devices) this.updateLobby(update.devices);
      update.filePending?.forEach((json: string) => this.handleFilePending(json));
      update.fileTransfers?.forEach((json: string) => this.handleFileTransfers(json));
      if (update.notice) this.notice = localizeNativeMessage(this.s(), update.notice);
    } catch {
      this.notice = this.s().lobbyUpdateError;
    }
  }

  onPageShow(): void {
    this.visible = true;
    this.updateTask();
    if (this.ready) {
      this.audioRoute.refresh();
      core.foreground(true);
      this.networkWatcher.refreshNetworkInfo(true);
    }
    this.startPolling();
  }

  onPageHide(): void {
    this.visible = false;
    clearInterval(this.pollTimer);
    if (this.ready && !this.pip) core.foreground(false);
    this.updateTask();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    clearInterval(this.pollTimer);
    clearTimeout(this.scanTimer);
    this.networkWatcher.stop();
    this.audioRoute.stop();
    this.transferTask.dispose();
    if (this.session) core.disconnect();
  }

  onBackPress(): boolean {
    if (this.inbox) { this.inbox = ''; return true; }
    if (this.sendTextTargetId.length > 0) {
      this.sendTextTargetId = '';
      return true;
    }
    if (this.showAddSheet) {
      this.showAddSheet = false;
      return true;
    }
    if (this.showSettings) {
      if (this.settingsBackHandler && this.settingsBackHandler()) return true;
      this.showSettings = false;
      this.scrolled = false;
      return true;
    }
    if (!this.session) return false;
    if (this.sessionBackHandler && this.sessionBackHandler()) return true;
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
    this.networkWatcher.refreshNetworkInfo(false);
    core.scan();
    clearTimeout(this.scanTimer);
    this.scanTimer = setTimeout(() => { this.refreshing = false; }, 1200);
  }

  private async loadEasyTierRoomCode(context: common.Context): Promise<void> {
    let code = await EasyTierRoomStore.load(context);
    if (!code && this.legacyEtRoomCode) {
      if (await EasyTierRoomStore.save(context, this.legacyEtRoomCode)) {
        code = this.legacyEtRoomCode;
        this.legacyEtRoomCode = '';
      } else {
        code = this.legacyEtRoomCode;
      }
    } else if (code && this.legacyEtRoomCode) {
      this.legacyEtRoomCode = '';
    }
    this.etRoomCode = code;
  }

  private persistEasyTierRoomCode(code: string): void {
    this.etRoomCode = code;
    this.legacyEtRoomCode = '';
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx) EasyTierRoomStore.save(ctx, code).catch(() => {});
    } catch {
      // Ignore unavailable context
    }
  }

  private syncEasyTierOnInit(): void {
    this.etAvailable = core.easyTierAvailable();
    const decoded = this.etRoomCode ? parseEasyTierRoomJson(core.decodeRoom(this.etRoomCode)) : null;
    this.etRoomJson = decoded ? JSON.stringify(decoded) : '';
    const active = this.etEnabled && this.etAvailable && decoded !== null;
    if (this.etEnabled !== active) {
      this.etEnabled = active;
    }
    core.setEasyTier(active ? this.etRoomCode : '');
  }

  private saveEasyTierRoom(room: EasyTierRoom, enable: boolean): boolean {
    if (!this.ready) return false;
    const norm = normalizeEasyTierRoom(room);
    const code = encodeEasyTierRoom(norm);
    const valid = parseEasyTierRoomJson(core.decodeRoom(code)) !== null;
    if (!enable) {
      if (!core.setEasyTier('')) return false;
      if (valid) {
        this.persistEasyTierRoomCode(code);
        this.etRoomJson = JSON.stringify(norm);
      }
      this.etEnabled = false;
      return true;
    }
    if (!valid || !this.etAvailable) return false;
    if (!core.setEasyTier(code)) return false;
    this.persistEasyTierRoomCode(code);
    this.etRoomJson = JSON.stringify(norm);
    this.etEnabled = true;
    return true;
  }

  private promptImportEasyTierRoom(code: string): void {
    const str = this.s();
    const room = parseEasyTierRoomJson(core.decodeRoom(code));
    if (!room) {
      this.notice = str.etInvalidRoomNotice;
      return;
    }
    if (!this.etAvailable) {
      this.notice = str.etUnavailableNotice;
      return;
    }
    this.getUIContext().showAlertDialog({
      title: str.etImportTitle,
      message: `${str.etImportMsgPrefix}${room.name}\n${str.etNodesSelectedPrefix}${room.peers.length}${str.etNodesSelectedSuffix}`,
      primaryButton: { value: str.cancel, action: () => {} },
      secondaryButton: {
        value: str.etImportConfirm,
        action: () => {
          if (this.saveEasyTierRoom(room, true)) {
            this.notice = str.etImportedNotice;
          }
        },
      },
    });
  }

  private async scanEasyTierQr(): Promise<void> {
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
      if (isEasyTierRoomCode(scan.candidate)) {
        this.promptImportEasyTierRoom(scan.candidate);
      } else {
        this.notice = this.s().etInvalidRoomNotice;
      }
    } finally {
      this.scanningQr = false;
    }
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
      if (isEasyTierRoomCode(scan.candidate)) {
        this.promptImportEasyTierRoom(scan.candidate);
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
    let hz = 60;
    try {
      const screen = display.getDefaultDisplaySync();
      width = screen.width;
      height = screen.height;
      hz = screen.refreshRate || 60;
    } catch {
      // Fallback initial resolution
    }
    const error = core.connect(device.id, width, height, this.relayOnly, 0, hz, 2, '');
    if (error) {
      this.notice = localizeNativeMessage(this.s(), error);
      return;
    }
    clearInterval(this.pollTimer);
    this.sessionHostId = device.id;
    this.session = device.name || device.short_id;
    this.syncSystemBars();
  }

  private disconnect(reason: string): void {
    core.disconnect();
    this.session = '';
    this.sessionHostId = '';
    this.live = false;
    this.pip = false;
    if (!this.visible) core.foreground(false);
    this.updateTask();
    this.syncSystemBars();
    this.refreshVaultEntries();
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
        .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
        .hoverEffect(HoverEffect.Highlight)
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
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(18)
            .fontColor([this.c().label])
        }
        .id('open-settings')
        .width(36)
        .height(36)
        .backgroundColor(this.c().navBtnBg)
        .border({ width: 0.5, color: this.c().rimHi })
        .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          this.refreshVaultEntries();
          this.showSettings = true;
        })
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
    .padding({ top: this.safeTop, left: this.safeLeft, right: this.safeRight })
    .backgroundColor(this.scrolled ? (this.liveGlass ? this.c().navStuckGlass : this.c().navStuck) : Color.Transparent)
    .backgroundBlurStyle(this.scrolled && this.liveGlass ? BlurStyle.COMPONENT_REGULAR : BlurStyle.NONE, {
      colorMode: this.blurColorMode(),
    })
    .animation({ duration: MOTION_FAST_MS, curve: easeMicro() })
  }

  @Builder
  sectionHeader(title: () => string, countText: () => string) {
    Row() {
      Text(title())
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.c().label2)
      Blank()
      Text(countText())
        .fontSize(12.5)
        .fontColor(this.c().label3)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 8 })
  }

  @Builder
  deviceSection(offline: boolean) {
    this.sectionHeader(
      () => offline ? this.s().offlineComputers : this.s().availableComputers,
      () => countDevicesText(this.s(), (offline ? this.offlineDevices : this.activeDevices).length)
    )
    if (this.isWide) {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
        ForEach(offline ? this.offlineDevices : this.activeDevices, (device: DeviceModel) => {
          Column() {
            DeviceRow({
              device: device,
              isDark: this.isDarkMode(),
              isEn: this.isEnglish(),
              isOfflineGroup: offline,
              showDivider: false,
              onConnect: (target: DeviceModel) => { this.connect(target); },
              onConfirmRemove: (target: DeviceModel) => {
                this.confirmRemove(target.name || target.short_id, () => { core.forget(target.id); this.changeVault(target.id); });
              },
              onSendFiles: (target: DeviceModel) => { this.sendFilesToPeer(target.id); },
              onSendPhotos: (target: DeviceModel) => { this.sendPhotosToPeer(target.id); },
              onSendText: (target: DeviceModel) => {
                this.sendTextTargetId = target.id;
                this.sendTextTargetName = target.name || target.short_id;
              },
            })
          }
          .width('49%')
          .margin({ bottom: 12 })
          .backgroundColor(surfaceCardBg(this.c(), this.liveGlass, offline))
          .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
          .borderRadius(RcRadius.card)
          .border({ width: 0.75, color: offline ? this.c().rimLo : this.c().rimHi })
          .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
          .clip(true)
        }, (device: DeviceModel) => (offline ? 'off:' : 'on:') + device.id)
      }
      .width('100%')
    } else {
      Column() {
        ForEach(offline ? this.offlineDevices : this.activeDevices, (device: DeviceModel) => {
          DeviceRow({
            device: device,
            isDark: this.isDarkMode(),
            isEn: this.isEnglish(),
            isOfflineGroup: offline,
            showDivider: true,
            onConnect: (target: DeviceModel) => { this.connect(target); },
            onConfirmRemove: (target: DeviceModel) => {
              this.confirmRemove(target.name || target.short_id, () => { core.forget(target.id); this.changeVault(target.id); });
            },
            onSendFiles: (target: DeviceModel) => { this.sendFilesToPeer(target.id); },
            onSendPhotos: (target: DeviceModel) => { this.sendPhotosToPeer(target.id); },
            onSendText: (target: DeviceModel) => {
              this.sendTextTargetId = target.id;
              this.sendTextTargetName = target.name || target.short_id;
            },
          })
        }, (device: DeviceModel) => (offline ? 'off:' : 'on:') + device.id)
      }
      .width('100%')
      .backgroundColor(surfaceCardBg(this.c(), this.liveGlass, offline))
      .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
      .borderRadius(RcRadius.cardLarge)
      .border({ width: 0.75, color: offline ? this.c().rimLo : this.c().rimHi })
      .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
      .clip(true)
    }
  }

  @Builder
  fileTransferBanners(darkOverlay: boolean) {
    Column({ space: 8 }) {
      ForEach(this.pendingOffers, (offer: PendingFileOffer) => {
        IncomingOfferCard({
          offer: offer,
          peerName: this.peerName(offer.peer),
          isDark: darkOverlay ? true : this.isDarkMode(),
          isEn: this.isEnglish(),
          onAccept: (o: PendingFileOffer) => { this.acceptOffer(o); },
          onDecline: (o: PendingFileOffer) => { this.declineOffer(o); },
        })
      }, (offer: PendingFileOffer) => `${offer.peer}:${offer.batch}`)

      ForEach(this.receivedTexts, (item: ReceivedTextItem) => {
        ReceivedTextBanner({
          item: item,
          isDark: darkOverlay ? true : this.isDarkMode(),
          isEn: this.isEnglish(),
          onCopied: () => { this.notice = this.s().copied; this.finishText(item.id); },
          onDismiss: () => { this.finishText(item.id); },
        })
      }, (item: ReceivedTextItem) => item.id)

      if (this.transferJobs.length > 0) {
        TransferProgressList({
          jobs: this.transferJobs,
          isDark: darkOverlay ? true : this.isDarkMode(),
          isEn: this.isEnglish(),
          onExportFile: (path: string) => { this.exportJobFile(path); },
          onDismissJob: (id: string) => { this.finishFiles(id); },
        })
      }
    }
    .width('100%')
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
                .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => { this.initialize(); })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(16)
            .margin({ top: 8, bottom: 8 })
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.card)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
            .transition(bannerTransition())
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
              .responseRegion({ x: -10, y: -10, width: 44, height: 44 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => { this.notice = ''; })
            }
            .width('100%')
            .padding({ left: 14, right: 10, top: 10, bottom: 10 })
            .margin({ top: 6, bottom: 6 })
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.banner)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
            .alignItems(VerticalAlign.Center)
            .transition(bannerTransition())
          }

          if (this.pendingOffers.length > 0 || this.transferJobs.length > 0 || this.receivedTexts.length > 0) {
            Column() {
              this.fileTransferBanners(false)
            }
            .width('100%')
            .margin({ top: 6, bottom: 6 })
          }

          if (this.activeDevices.length === 0 && this.offlineDevices.length === 0 && this.initError.length === 0) {
            this.sectionHeader(() => this.s().availableComputers, () => countDevicesText(this.s(), 0))
            Row({ space: 10 }) {
              StatusDot({ dotColor: this.c().green, breathing: true })
              Text(this.s().scanningLanEmpty)
                .fontSize(14.5)
                .fontColor(this.c().label2)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 18, right: 18, top: 20, bottom: 20 })
            .backgroundColor(surfaceCardBg(this.c(), this.liveGlass))
            .backgroundBlurStyle(this.cardBlurStyle(), { colorMode: this.blurColorMode() })
            .borderRadius(RcRadius.cardLarge)
            .border({ width: 0.75, color: this.c().rimHi })
            .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
            .alignItems(VerticalAlign.Center)
          }

          if (this.activeDevices.length > 0) {
            this.deviceSection(false)
          }

          if (this.offlineDevices.length > 0) {
            this.deviceSection(true)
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
        .padding({ left: 16 + this.safeLeft, right: 16 + this.safeRight, top: 4, bottom: 24 + this.safeBottom })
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

  @Builder
  addDeviceSheetBuilder() {
    AddDeviceSheet({
      isDark: this.isDarkMode(),
      isEn: this.isEnglish(),
      onDismiss: () => { this.showAddSheet = false; },
      onRoomCode: (code: string) => { this.promptImportEasyTierRoom(code); },
    })
  }

  @Builder
  sendTextSheetBuilder() {
    SendTextSheet({
      targetName: this.sendTextTargetName,
      isDark: this.session.length > 0 ? true : this.isDarkMode(),
      isEn: this.isEnglish(),
      onSend: (text: string): boolean => sendFileTextToPeer(this.sendTextTargetId, text),
      onDismiss: () => {
        this.sendTextTargetId = '';
        this.sendTextTargetName = '';
      },
    })
  }

  @Builder
  shareSheetBuilder() {
    ForEach([this.inbox], (_value: string) => {
      ShareSheet({
        inbox: $inbox,
        peers: this.activeDevices,
        en: this.isEnglish(),
        dark: !!this.session || this.isDarkMode(),
      })
    }, (value: string) => this.shareInboxKey(value))
  }

  build() {
    Stack() {
      if (this.session) {
        Session({
          hostId: this.sessionHostId,
          hostName: this.session,
          visible: this.visible,
          covered: this.inbox.length > 0 || this.sendTextTargetId.length > 0,
          onConnected: (active: boolean) => { this.live = active; this.updateTask(); },
          onPip: (active: boolean) => { this.setPreview(active); },
          isEn: this.isEnglish(),
          defaultTouchMode: this.defaultTouchMode,
          feedbackPrefs: this.feedbackPrefs,
          autoClipboardSync: this.autoClipboardSync,
          relayOnly: this.relayOnly,
          onRelayOnlyChange: (enabled: boolean) => {
            this.relayOnly = enabled;
            if (this.ready) core.setRelayOnly(enabled);
          },
          onAutoClipboardSyncChange: (enabled: boolean) => { this.autoClipboardSync = enabled; },
          onFilePendingUpdate: (json: string) => { this.handleFilePending(json); },
          onFileTransfersUpdate: (json: string) => { this.handleFileTransfers(json); },
          onOpenSendFiles: () => { this.sendFilesToPeer(this.sessionHostId); },
          onOpenSendPhotos: () => { this.sendPhotosToPeer(this.sessionHostId); },
          onOpenSendText: () => {
            this.sendTextTargetId = this.sessionHostId;
            this.sendTextTargetName = this.session;
          },
          close: (msg: string) => { this.disconnect(msg); },
          lobbyChanged: (json: string) => { this.updateLobby(json); },
          registerBackHandler: (fn: (() => boolean) | null) => { this.sessionBackHandler = fn; },
        })

        if (this.pendingOffers.length > 0 || this.receivedTexts.length > 0 || this.transferJobs.length > 0) {
          Scroll() {
            this.fileTransferBanners(true)
          }
          .width('92%')
          .constraintSize({ maxWidth: 420, maxHeight: '40%' })
          .position({ x: '4%', y: 56 + this.safeTop })
          .transition(bannerTransition())
        }
      } else {
        AmbientBackdrop({ isDark: this.isDarkMode() })

        if (this.showSettings) {
          Column() {
            SettingsView({
              visible: this.visible && !this.inbox,
              isDark: this.isDarkMode(),
              isEn: this.isEnglish(),
              isWide: this.isWide,
              themeMode: this.themeMode,
              appLanguage: this.appLanguage,
              deviceName: this.effectiveDeviceName(),
              deviceId: this.deviceId,
              relays: this.relays,
              relayOnly: this.relayOnly,
              defaultTouchMode: this.defaultTouchMode,
              feedbackPrefs: this.feedbackPrefs,
              vaultEntries: this.vaultEntries,
              etAvailable: this.etAvailable,
              etEnabled: this.etEnabled,
              etRoomJson: this.etRoomJson,
              deviceNameLookup: this.deviceNameLookup,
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
              onDefaultTouchModeChange: (mode: TouchMode) => { this.defaultTouchMode = mode; },
              onFeedbackPrefsChange: (prefs: FeedbackPrefs) => { this.saveFeedbackPrefs(prefs); },
              onVaultToggleAuto: (hostId: string, autoUnlock: boolean) => { this.changeVault(hostId, autoUnlock); },
              onVaultRemove: (hostId: string) => { this.changeVault(hostId); },
              onEasyTierSave: (room: EasyTierRoom, enable: boolean): boolean => {
                return this.saveEasyTierRoom(room, enable);
              },
              onEasyTierScanQr: () => {
                this.scanEasyTierQr();
              },
              registerBackHandler: (fn: (() => boolean) | null) => { this.settingsBackHandler = fn; },
            })
          }
          .width('100%')
          .height('100%')
          .transition(pageForwardTransition())
        } else {
          Column() {
            this.topBar()
            this.devicesBody()
          }
          .width('100%')
          .height('100%')
          .transition(pageLobbyTransition())
        }
      }

      // Native bindSheet anchor for AddDeviceSheet
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showAddSheet && !this.showSettings && !this.session, this.addDeviceSheetBuilder(), {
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
            this.showAddSheet = false;
            action.dismiss();
          },
          onDisappear: () => { this.showAddSheet = false; },
        })

      // Native bindSheet anchor for SendTextSheet
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.sendTextTargetId.length > 0, this.sendTextSheetBuilder(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          maskColor: this.sheetPalette(this.session.length > 0).sheetBackdrop,
          blurStyle: (this.liveGlass && !this.sessionSheetLightFallback()) ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE,
          backgroundColor: this.sessionSheetLightFallback()
            ? DarkRcPalette.sheetBg
            : (this.liveGlass
              ? this.sheetPalette(this.session.length > 0).bgBannerGlass
              : this.sheetPalette(this.session.length > 0).sheetBg),
          radius: {
            topLeft: RcRadius.sheet,
            topRight: RcRadius.sheet,
            bottomLeft: this.isWide ? RcRadius.sheet : 0,
            bottomRight: this.isWide ? RcRadius.sheet : 0,
          },
          preferType: this.isWide ? SheetType.CENTER : SheetType.BOTTOM,
          onWillDismiss: (action: DismissSheetAction) => {
            this.sendTextTargetId = '';
            this.sendTextTargetName = '';
            action.dismiss();
          },
          onDisappear: () => {
            this.sendTextTargetId = '';
            this.sendTextTargetName = '';
          },
        })

      // Native bindSheet anchor for ShareSheet
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.inbox.length > 0 && this.ready, this.shareSheetBuilder(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          maskColor: this.sheetPalette(this.session.length > 0).sheetBackdrop,
          blurStyle: (this.liveGlass && !this.sessionSheetLightFallback()) ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE,
          backgroundColor: this.sessionSheetLightFallback()
            ? DarkRcPalette.sheetBg
            : (this.liveGlass
              ? this.sheetPalette(this.session.length > 0).bgBannerGlass
              : this.sheetPalette(this.session.length > 0).sheetBg),
          radius: {
            topLeft: RcRadius.sheet,
            topRight: RcRadius.sheet,
            bottomLeft: this.isWide ? RcRadius.sheet : 0,
            bottomRight: this.isWide ? RcRadius.sheet : 0,
          },
          preferType: this.isWide ? SheetType.CENTER : SheetType.BOTTOM,
          onWillDismiss: (action: DismissSheetAction) => {
            this.inbox = '';
            action.dismiss();
          },
          onDisappear: () => { this.inbox = ''; },
        })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.session ? DarkRcPalette.bg : this.c().bg)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      this.isWide = Number(newVal.width) >= 600;
    })
  }
}
