import { MobileUiStrings as Texts } from './ui/MobileUiSpec';
import { bundleManager, common, Want } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { inputDevice, KeyCode } from '@kit.InputKit';
import {
  applyThemeMode,
  getActiveAbilityContext,
  getActiveWindow,
  OrientationMode,
  setPreferredOrientation,
  setSystemBarVisible,
  syncSystemBarAppearance,
} from '../entryability/EntryAbility';
import { ExternalMouseState } from './input/MouseMath';
import { VirtualKbmHapticsPlayer } from './input/VirtualKbmHaptics';
import {
  AppLayer,
  backLeavesAtOnce,
  DeviceItem,
  EasyTierRoom,
  FullscreenOrientation,
  HapticLevel,
  RunningWindowItem,
  SessionPhase,
  TouchMode,
} from './model/Models';
import { getPrefsStoreSync } from './state/AppPrefs';
import { liveStatsStore } from './state/LiveStatsStore';
import { peerLine } from './state/EasyTierPrefs';
import { rcAppStore, RcAppStore } from './state/RcAppStore';
import { windowEnv, WindowEnvStore } from './state/WindowEnvStore';
import { InputDeviceCaps, InputDevices, InputDeviceScan } from './ui/KeyboardCatalog';
import { FloatingGlass, LiquidRowPillButton } from './ui/DesignSystem';
import { DevicesScreen } from './ui/DevicesScreen';
import {
  FileShareTarget,
  IncomingTextBanner,
  ReceivedFileItem,
  ReceivedTextItem,
  TextPreviewSheet,
} from './ui/FileActions';
import { FullscreenScreen } from './ui/FullscreenScreen';
import { createGlassBackdrop, GlassBackdrop } from './ui/GlassBackdrop';
import { HubScreen } from './ui/HubScreen';
import { MotionTransitions } from './ui/Motion';
import { QrScannerScreen } from './ui/QrScannerScreen';
import { SettingsScreen } from './ui/SettingsScreen';
import { DarkRcPalette, getRcPalette, RcPalette, RcRadii } from './ui/Theme';
import { CreateVirtualDisplayOverlay } from './ui/VirtualDisplayUi';
import {
  ReleaseNotesPayload,
  ReleaseNotesPrefs,
  ReleaseNotesStore,
} from './update/ReleaseNotesStore';

const RELEASE_NOTES_STORE_NAME: string = 'rc_release_notes';
const HUB_DOUBLE_BACK_WINDOW_MS: number = 2500;

let activeBackPressHandler: (() => boolean) | null = null;
let activePageShowHandler: (() => void) | null = null;
let activePageHideHandler: (() => void) | null = null;

/**
 * Forward synchronous `onBackPress(): boolean` from the thin V1 `pages/Index.ets` shell.
 */
export function handleAppRootBackPress(): boolean {
  if (activeBackPressHandler !== null) {
    return activeBackPressHandler();
  }
  return false;
}

/**
 * Forward `onPageShow()` from `pages/Index.ets` without duplicating `EntryAbility.onForeground()`.
 */
export function onAppRootPageShow(): void {
  AppStorage.setOrCreate<boolean>('rcPageVisible', true);
  windowEnv.syncFromStorage({ pageVisible: true });
  if (activePageShowHandler !== null) {
    activePageShowHandler();
  }
}

/**
 * Forward `onPageHide()` from `pages/Index.ets` without duplicating `EntryAbility.onBackground()`.
 */
export function onAppRootPageHide(): void {
  AppStorage.setOrCreate<boolean>('rcPageVisible', false);
  windowEnv.syncFromStorage({ pageVisible: false });
  if (activePageHideHandler !== null) {
    activePageHideHandler();
  }
}

function isLiveSessionPhase(phase: SessionPhase): boolean {
  return phase === SessionPhase.Connecting ||
    phase === SessionPhase.WaitingConsent ||
    phase === SessionPhase.Connected ||
    phase === SessionPhase.Paused;
}

function readReleaseNotesPrefs(ctx: common.UIAbilityContext | undefined): ReleaseNotesPrefs {
  const result = new ReleaseNotesPrefs();
  if (ctx === undefined) {
    return result;
  }
  try {
    const store = getPrefsStoreSync(ctx, RELEASE_NOTES_STORE_NAME);
    result.lastSeenCode = Number(store.getSync('last_seen_code', 0)) || 0;
    result.pendingCode = Number(store.getSync('pending_code', 0)) || 0;
    const pv = store.getSync('pending_version', '');
    result.pendingVersion = typeof pv === 'string' ? pv : '';
    const pn = store.getSync('pending_notes', '');
    result.pendingNotes = typeof pn === 'string' ? pn : '';
    result.cachedCode = Number(store.getSync('cached_code', 0)) || 0;
    const cn = store.getSync('cached_notes', '');
    result.cachedNotes = typeof cn === 'string' ? cn : '';
  } catch {
    // Use defaults if preferences cannot be read.
  }
  return result;
}

function writeReleaseNotesPrefs(ctx: common.UIAbilityContext | undefined, prefs: ReleaseNotesPrefs): void {
  if (ctx === undefined) {
    return;
  }
  try {
    const store = getPrefsStoreSync(ctx, RELEASE_NOTES_STORE_NAME);
    store.putSync('last_seen_code', prefs.lastSeenCode);
    store.putSync('pending_code', prefs.pendingCode);
    store.putSync('pending_version', prefs.pendingVersion);
    store.putSync('pending_notes', prefs.pendingNotes);
    store.putSync('cached_code', prefs.cachedCode);
    store.putSync('cached_notes', prefs.cachedNotes);
    store.flush().catch(() => {});
  } catch {
    // Ignore persistence errors.
  }
}

@ComponentV2
export struct AppRoot {
  private readonly store: RcAppStore = rcAppStore;
  private readonly env: WindowEnvStore = windowEnv;
  private readonly onWindowEvent = (event: window.WindowEventType): void => {
    if (event === window.WindowEventType.WINDOW_ACTIVE) {
      this.store.onWindowFocusChanged(this.env.pageVisible);
    } else if (event === window.WindowEventType.WINDOW_INACTIVE || event === window.WindowEventType.WINDOW_HIDDEN) {
      this.store.onWindowFocusChanged(false);
    }
  };
  private readonly overlayBackdrop: GlassBackdrop = createGlassBackdrop(true, 28, 1.85);
  private readonly hapticsPlayer: VirtualKbmHapticsPlayer = new VirtualKbmHapticsPlayer();
  private readonly externalMouseState: ExternalMouseState = new ExternalMouseState(300);

  @Local private settingsOpen: boolean = false;
  @Local private qrScannerOpen: boolean = false;
  @Local private pendingEasyTierRoom: EasyTierRoom | null = null;
  @Local private inputDevices: InputDevices = new Map<number, InputDeviceCaps>();
  @Local private openAddSheetNonce: number = 0;
  @Local private showOnboardingGuide: boolean = false;
  @Local private postUpdateNotes: ReleaseNotesPayload | null = null;
  @Local private appVersion: string = '1.2.3';
  @Local private appVersionCode: number = 123;
  @Local private hubInheritedLandscape: boolean = false;

  private prevLayer: AppLayer = AppLayer.Devices;
  private lastRequestedOrientation: OrientationMode = 'auto';
  private lastKeepScreenOn: boolean = false;
  private lastHubBackMs: number = 0;
  private lastMouseSecondaryOrBackMs: number = 0;
  private pendingCreateVirtualCount: number = -1;
  private releaseNotesPrefs: ReleaseNotesPrefs = new ReleaseNotesPrefs();
  private fullscreenBackHandler: (() => boolean) | null = null;
  private settingsBackHandler: (() => boolean) | null = null;
  private devicesBackHandler: (() => boolean) | null = null;

  private readonly keyboardScan: InputDeviceScan = new InputDeviceScan();
  private deviceListenerRegistered: boolean = false;
  private readonly onInputDeviceChange = (_event: inputDevice.DeviceListener): void => {
    if (this.deviceListenerRegistered) {
      this.refreshHardwareKeyboard();
    }
  };

  private readonly boundBackHandler: () => boolean = (): boolean => this.handleBackPress();
  private readonly boundPageShowHandler: () => void = (): void => this.handlePageShow();
  private readonly boundPageHideHandler: () => void = (): void => this.handlePageHide();

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  @Computed
  get isFullscreenLayer(): boolean {
    return this.store.layer === AppLayer.Fullscreen;
  }

  @Computed
  get isLandscape(): boolean {
    return this.env.windowWidthVp > this.env.windowHeightVp;
  }

  @Computed
  get toastBottomPadVp(): number {
    // Keep the bottom toast clear of the portrait bottom-centered scroll wheel (32vp bottom + 100vp tall).
    const portraitWheelVisible: boolean =
      this.isFullscreenLayer &&
      !this.isLandscape &&
      this.store.feedbackPrefs.showScrollWheel &&
      this.store.sessionPhase === SessionPhase.Connected &&
      !this.store.virtualGamepadOpen &&
      !this.store.virtualKbmOpen &&
      !(this.store.touchMode === TouchMode.Direct && this.store.nativeMultiTouch && this.store.hostSupportsMultiTouch);
    return this.env.safeBottom + (portraitWheelVisible ? 144 : 26);
  }

  @Computed
  get incomingAskDevice(): DeviceItem | null {
    if (this.store.layer === AppLayer.Devices) {
      return null;
    }
    const list: DeviceItem[] = this.store.devices;
    for (let i = 0; i < list.length; i++) {
      if (list[i].ask === 'in') {
        return list[i];
      }
    }
    return null;
  }

  @Computed
  get activeDevicesReleaseNotes(): ReleaseNotesPayload | null {
    if (this.store.layer !== AppLayer.Devices || this.settingsOpen || this.qrScannerOpen) {
      return null;
    }
    return this.postUpdateNotes;
  }

  @Computed
  get virtualDisplayCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.store.monitors.length; i++) {
      if (this.store.monitors[i].isVirtual) {
        count++;
      }
    }
    return count;
  }

  @Computed
  get pendingEasyTierBody(): string {
    const room: EasyTierRoom | null = this.pendingEasyTierRoom;
    if (room === null) {
      return '';
    }
    const details = [room.name, ...room.peers.map(peerLine)].join('\n');
    if (room.relay_peer == null) { return details; }
    const relay = peerLine(room.relay_peer);
    return this.env.isChinese
      ? `直连失败时，允许以下自建节点中转此房间的流量？\n${relay}\n\n${details}`
      : `Allow this self-hosted node to relay room traffic if direct connection fails?\n${relay}\n\n${details}`;
  }

  aboutToAppear(): void {
    activeBackPressHandler = this.boundBackHandler;
    activePageShowHandler = this.boundPageShowHandler;
    activePageHideHandler = this.boundPageHideHandler;

    this.env.syncFromStorage({ pageVisible: true });
    const ctx = getActiveAbilityContext();
    this.store.ensureInitialized(ctx);
    const win = getActiveWindow();
    win?.on('windowEvent', this.onWindowEvent);
    this.store.onWindowFocusChanged(win?.isFocused() === true);
    this.syncPhoneDisplaySpec();
    this.loadVersionAndReleaseNotes(ctx);

    this.prevLayer = this.store.layer;
    applyThemeMode(this.store.themeMode);
    this.env.syncFromStorage();
    this.syncWindowChrome();

    try {
      inputDevice.on('change', this.onInputDeviceChange);
      this.deviceListenerRegistered = true;
    } catch {
      // Enumeration on page show remains available without hotplug notifications.
    }
    this.refreshHardwareKeyboard();
  }

  aboutToDisappear(): void {
    getActiveWindow()?.off('windowEvent', this.onWindowEvent);
    this.store.onWindowFocusChanged(false);
    this.keyboardScan.invalidate();
    if (this.deviceListenerRegistered) {
      this.deviceListenerRegistered = false;
      try {
        inputDevice.off('change', this.onInputDeviceChange);
      } catch {
        // Continue page teardown if the input service is unavailable.
      }
    }
    if (activeBackPressHandler === this.boundBackHandler) {
      activeBackPressHandler = null;
    }
    if (activePageShowHandler === this.boundPageShowHandler) {
      activePageShowHandler = null;
    }
    if (activePageHideHandler === this.boundPageHideHandler) {
      activePageHideHandler = null;
    }
    this.externalMouseState.releaseAll((button: number, down: boolean): void => {
      this.store.sendMouseButton(button, down);
    });
    this.fullscreenBackHandler = null;
    this.settingsBackHandler = null;
    this.devicesBackHandler = null;
    this.setKeepScreenOn(false);
  }

  @Monitor('store.monitors', 'store.createDisplayOpen', 'store.vdisplayError')
  onVirtualDisplayCreateStateChanged(): void {
    if (!this.store.createDisplayOpen || this.store.vdisplayError !== null) {
      this.pendingCreateVirtualCount = -1;
      return;
    }
    if (this.pendingCreateVirtualCount >= 0 && this.virtualDisplayCount > this.pendingCreateVirtualCount) {
      this.pendingCreateVirtualCount = -1;
      this.store.closeCreateDisplay();
    }
  }

  @Monitor('store.layer', 'store.fullscreenOrientation')
  onLayerOrOrientationChanged(): void {
    const nextLayer: AppLayer = this.store.layer;
    const cameFromFullscreen: boolean = this.prevLayer === AppLayer.Fullscreen;
    if (nextLayer !== this.prevLayer) {
      this.prevLayer = nextLayer;
    }

    if (nextLayer !== AppLayer.Devices) {
      this.settingsOpen = false;
      this.qrScannerOpen = false;
      this.dismissPendingEasyTierRoom();
    }
    if (nextLayer !== AppLayer.Fullscreen) {
      this.externalMouseState.releaseAll((button: number, down: boolean): void => {
        this.store.sendMouseButton(button, down);
      });
    }

    switch (nextLayer) {
      case AppLayer.Devices: {
        this.hubInheritedLandscape = false;
        this.lastHubBackMs = 0;
        this.applyOrientation('auto');
        break;
      }
      case AppLayer.Hub: {
        const shouldInheritLandscape: boolean = cameFromFullscreen &&
          this.isLandscape &&
          (this.lastRequestedOrientation === 'landscape' ||
            this.store.fullscreenOrientation === FullscreenOrientation.Landscape);
        if (shouldInheritLandscape) {
          this.hubInheritedLandscape = true;
          this.applyOrientation('landscape');
        } else if (!this.hubInheritedLandscape) {
          this.applyOrientation('auto');
        }
        break;
      }
      case AppLayer.Fullscreen: {
        this.hubInheritedLandscape = false;
        this.applyOrientation(this.store.fullscreenOrientation);
        break;
      }
    }

    this.syncWindowChrome();
  }

  private refreshHardwareKeyboard(): void {
    this.keyboardScan.refresh(() => inputDevice.getDeviceList(), (id: number): InputDeviceCaps => {
      const info = inputDevice.getDeviceInfoSync(id);
      return {
        keyboardType: inputDevice.getKeyboardTypeSync(id),
        hasKeyboardSource: info.sources.includes('keyboard'),
        hasJoystickSource: info.sources.includes('joystick'),
        isVirtual: deviceInfo.sdkApiVersion >= 23 && info.isVirtual === true,
      };
    }, (devices: InputDevices): void => {
      const gamepad = this.store.getGamepadController();
      this.inputDevices.forEach((old: InputDeviceCaps, id: number): void => {
        if (gamepad !== null && old.hasJoystickSource && !old.isVirtual) {
          const next = devices.get(id);
          if (next === undefined || next.isVirtual || !next.hasJoystickSource) {
            gamepad.onDeviceRemoved(id);
          }
        }
      });
      this.inputDevices = devices;
    });
  }

  @Monitor('store.sessionPhase', 'env.isDark', 'qrScannerOpen', 'store.themeMode')
  onChromeDependenciesChanged(): void {
    this.syncWindowChrome();
  }

  @Monitor('env.windowWidthVp', 'env.windowHeightVp')
  onWindowMetricsChanged(): void {
    this.syncPhoneDisplaySpec();
    this.syncWindowChrome();
  }

  private handlePageShow(): void {
    this.refreshHardwareKeyboard();
    this.store.onWindowFocusChanged(getActiveWindow()?.isFocused() === true);
    this.syncPhoneDisplaySpec();
    this.syncWindowChrome();
  }

  private handlePageHide(): void {
    this.store.onWindowFocusChanged(false);
    if (this.store.layer === AppLayer.Fullscreen) {
      this.externalMouseState.releaseAll((button: number, down: boolean): void => {
        this.store.sendMouseButton(button, down);
      });
      this.store.releaseAll();
    }
  }

  private syncPhoneDisplaySpec(): void {
    try {
      const def = display.getDefaultDisplaySync();
      const w = def.width > 0 ? def.width : Math.round(this.env.windowWidthVp * 3);
      const h = def.height > 0 ? def.height : Math.round(this.env.windowHeightVp * 3);
      const hz = def.refreshRate > 0 ? def.refreshRate : 60;
      this.store.updatePhoneDisplaySpec(w, h, hz);
    } catch {
      const w = Math.max(1, Math.round(this.env.windowWidthVp * 3));
      const h = Math.max(1, Math.round(this.env.windowHeightVp * 3));
      this.store.updatePhoneDisplaySpec(w, h, 60);
    }
  }

  private loadVersionAndReleaseNotes(ctx: common.UIAbilityContext | undefined): void {
    let firstInstallTimeMs: number = 0;
    let lastUpdateTimeMs: number = 0;
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.versionName && info.versionName.length > 0) {
        this.appVersion = info.versionName;
      }
      if (info.versionCode > 0) {
        this.appVersionCode = info.versionCode;
      }
      firstInstallTimeMs = info.installTime ?? 0;
      lastUpdateTimeMs = info.updateTime ?? 0;
    } catch {
      // Keep default version metadata if bundle query fails.
    }

    this.releaseNotesPrefs = readReleaseNotesPrefs(ctx);
    const pending = ReleaseNotesStore.pendingOnLaunch(
      this.releaseNotesPrefs,
      this.appVersion,
      this.appVersionCode,
      this.env.effectiveLang === 'en',
      firstInstallTimeMs,
      lastUpdateTimeMs,
    );
    writeReleaseNotesPrefs(ctx, this.releaseNotesPrefs);
    this.postUpdateNotes = pending;
  }

  private dismissPostUpdateNotes(): void {
    const ctx = getActiveAbilityContext();
    ReleaseNotesStore.markSeen(this.releaseNotesPrefs, this.appVersionCode);
    writeReleaseNotesPrefs(ctx, this.releaseNotesPrefs);
    this.postUpdateNotes = null;
  }

  private applyOrientation(mode: OrientationMode): void {
    this.lastRequestedOrientation = mode;
    setPreferredOrientation(mode);
  }

  private syncWindowChrome(): void {
    const isFull: boolean = this.store.layer === AppLayer.Fullscreen;
    const isLandscape: boolean = this.env.windowWidthVp > this.env.windowHeightVp;
    if (isFull) {
      setSystemBarVisible(false);
    } else if (isLandscape) {
      this.setStatusBarHiddenOnly();
    } else {
      setSystemBarVisible(true);
    }
    syncSystemBarAppearance(this.env.isDark || this.qrScannerOpen || isFull);

    const keepOn: boolean = this.store.layer !== AppLayer.Devices && isLiveSessionPhase(this.store.sessionPhase);
    this.setKeepScreenOn(keepOn);
  }

  private setStatusBarHiddenOnly(): void {
    const win = getActiveWindow();
    if (win === undefined) {
      return;
    }
    const bars: Array<'status' | 'navigation'> = ['navigation'];
    try {
      win.setWindowSystemBarEnable(bars).catch(() => {});
    } catch {
      // Ignore system bar errors.
    }
  }

  private setKeepScreenOn(on: boolean): void {
    if (this.lastKeepScreenOn === on) {
      return;
    }
    this.lastKeepScreenOn = on;
    const win = getActiveWindow();
    if (win === undefined) {
      return;
    }
    try {
      win.setWindowKeepScreenOn(on).catch(() => {});
    } catch {
      // Ignore keep-screen-on errors.
    }
  }

  private triggerUiHaptic(): void {
    const level: HapticLevel = this.store.feedbackPrefs.uiHaptic;
    if (level !== HapticLevel.OFF) {
      this.hapticsPlayer.play(level);
    }
  }

  private openSettings(): void {
    if (this.settingsOpen) {
      return;
    }
    try {
      this.getUIContext().animateTo({ duration: 220, curve: Curve.FastOutSlowIn }, () => {
        this.settingsOpen = true;
      });
    } catch {
      this.settingsOpen = true;
    }
  }

  private closeSettings(): void {
    if (!this.settingsOpen) {
      return;
    }
    try {
      this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
        this.settingsOpen = false;
      });
    } catch {
      this.settingsOpen = false;
    }
  }

  private handleConnectDevice(device: DeviceItem): void {
    this.syncPhoneDisplaySpec();
    this.hubInheritedLandscape = false;
    this.lastHubBackMs = 0;
    this.store.connectDevice(device);
  }

  private handleEnterFullscreen(win?: RunningWindowItem | null): void {
    this.hubInheritedLandscape = false;
    this.store.enterFullscreen(win);
  }

  private handleExitFullscreenToHub(): void {
    this.store.exitFullscreen();
  }

  private handleDisconnectToDevices(): void {
    this.hubInheritedLandscape = false;
    this.lastHubBackMs = 0;
    this.store.disconnectSession();
    this.applyOrientation('auto');
  }

  private handleToggleOrientation(): void {
    if (this.store.layer === AppLayer.Hub && this.hubInheritedLandscape) {
      this.hubInheritedLandscape = false;
      this.applyOrientation('auto');
      return;
    }
    const nextPref: FullscreenOrientation = this.isLandscape
      ? FullscreenOrientation.Portrait
      : FullscreenOrientation.Landscape;
    if (this.store.layer === AppLayer.Fullscreen) {
      this.store.setFullscreenOrientation(nextPref);
    }
    this.applyOrientation(nextPref);
  }

  private dismissPendingEasyTierRoom(): void {
    this.pendingEasyTierRoom = null;
  }

  private async confirmPendingEasyTierRoom(): Promise<void> {
    const room = this.pendingEasyTierRoom;
    this.dismissPendingEasyTierRoom();
    if (room === null) {
      return;
    }
    if (await this.store.setEasyTier(room, true)) {
      this.store.showToast(Texts.commonSavedTick(this.env.isChinese));
    } else {
      this.store.showToast(
        !this.env.isChinese ? 'Could not save the EasyTier room.' : '无法保存 EasyTier 房间。',
      );
    }
  }

  private handleRootMouseEvent(event: MouseEvent): void {
    if (this.store.layer !== AppLayer.Fullscreen && this.store.layer !== AppLayer.Hub) {
      return;
    }
    if (event.button === MouseButton.Right || event.button === MouseButton.Back) {
      const nowMs: number = Date.now();
      this.lastMouseSecondaryOrBackMs = nowMs;
      this.externalMouseState.recordSecondaryOrBackMotion(nowMs);
    } else if (event.button === MouseButton.Forward) {
      this.externalMouseState.recordForwardMotion(Date.now());
    }
  }

  private handleRootKeyEvent(event: KeyEvent): void {
    if (!this.store.desktopInputActive) {
      return;
    }
    if (
      event.keyCode === KeyCode.KEYCODE_G &&
      typeof event.getModifierKeyState === 'function' &&
      event.getModifierKeyState(['Ctrl', 'Alt', 'Shift'])
    ) {
      if (event.type === KeyType.Down) {
        this.store.showToast(
          !this.env.isChinese
            ? 'Mouse capture unavailable in this window; switch to fullscreen and retry'
            : '当前窗口未获鼠标捕获，请切回全屏重试',
        );
      }
      event.stopPropagation();
      return;
    }
    if (
      event.keySource !== KeySource.Keyboard &&
      (event.type === KeyType.Down || event.type === KeyType.Up)
    ) {
      const isDown: boolean = event.type === KeyType.Down;
      const nowMs: number = Date.now();
      if (event.keyCode === KeyCode.KEYCODE_BACK && nowMs - this.lastMouseSecondaryOrBackMs <= 300) {
        this.externalMouseState.handleMouseBackKey(
          isDown,
          false,
          nowMs,
          (button: number, down: boolean): void => this.store.sendMouseButton(button, down),
        );
        event.stopPropagation();
      } else if (event.keyCode === KeyCode.KEYCODE_FORWARD) {
        this.externalMouseState.handleMouseForwardKey(
          isDown,
          false,
          nowMs,
          (button: number, down: boolean): void => this.store.sendMouseButton(button, down),
        );
        event.stopPropagation();
      }
    }
  }

  private async handleDecodedQrCode(code: string, room: EasyTierRoom | null): Promise<void> {
    this.qrScannerOpen = false;
    if (room !== null) {
      this.pendingEasyTierRoom = room;
    } else {
      try {
        await this.store.pasteCode(code);
        const feedback = this.store.pasteFeedback;
        if (feedback !== null && !feedback.ok) {
          this.store.showToast(feedback.message);
        }
      } catch {
        this.store.showToast(Texts.devicesPasteParseError(this.env.isChinese));
      }
    }
  }

  private openExternalLink(item: ReceivedTextItem): void {
    const ctx = getActiveAbilityContext();
    if (ctx === undefined) {
      this.store.showToast(Texts.filesTextActionFailed(this.env.isChinese));
      return;
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: item.text.trim(),
    };
    ctx.startAbility(want)
      .then(() => {
        this.store.dismissReceivedText(item);
      })
      .catch(() => {
        this.store.showToast(Texts.filesTextActionFailed(this.env.isChinese));
      });
  }

  private openReceivedFile(file: ReceivedFileItem): void {
    const ctx = getActiveAbilityContext();
    if (ctx === undefined || file.uri.length === 0) {
      return;
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      uri: file.uri,
    };
    ctx.startAbility(want).catch((error: Error) => {
      this.store.showToast(Texts.filesFileOpenFailed(this.env.isChinese, error.message));
    });
  }

  private handleBackPress(): boolean {
    if (this.qrScannerOpen) {
      this.qrScannerOpen = false;
      return true;
    }
    if (this.pendingEasyTierRoom !== null) {
      this.dismissPendingEasyTierRoom();
      return true;
    }
    if (this.store.previewTextItem !== null) {
      this.store.closeTextPreview();
      return true;
    }
    if (this.store.sendTextTarget !== null) {
      this.store.closeSendTextDialog();
      return true;
    }
    if (this.store.sharedItems !== null) {
      this.store.clearSharedItems();
      return true;
    }
    if (this.store.createDisplayOpen) {
      if (this.store.createDisplayForNoDisplay) {
        this.store.dismissNoDisplay();
      } else {
        this.store.closeCreateDisplay();
      }
      return true;
    }
    if (this.activeDevicesReleaseNotes !== null) {
      this.dismissPostUpdateNotes();
      return true;
    }
    if (this.showOnboardingGuide && this.store.layer === AppLayer.Devices && !this.settingsOpen) {
      this.showOnboardingGuide = false;
      return true;
    }
    if (this.settingsOpen && this.store.layer === AppLayer.Devices) {
      if (this.settingsBackHandler !== null && this.settingsBackHandler()) {
        return true;
      }
      this.closeSettings();
      return true;
    }

    if (
      (this.store.layer === AppLayer.Fullscreen || this.store.layer === AppLayer.Hub) &&
      Date.now() - this.lastMouseSecondaryOrBackMs <= 300
    ) {
      return true;
    }

    if (this.store.layer === AppLayer.Fullscreen) {
      if (this.fullscreenBackHandler !== null) {
        return this.fullscreenBackHandler();
      }
      this.handleExitFullscreenToHub();
      return true;
    }

    if (this.store.layer === AppLayer.Hub) {
      if (backLeavesAtOnce(this.store.sessionPhase)) {
        this.lastHubBackMs = 0;
        this.handleDisconnectToDevices();
        return true;
      }
      const now: number = Date.now();
      if (now - this.lastHubBackMs <= HUB_DOUBLE_BACK_WINDOW_MS) {
        this.lastHubBackMs = 0;
        this.handleDisconnectToDevices();
      } else {
        this.lastHubBackMs = now;
        this.store.showToast(Texts.toastToastBackAgain(this.env.isChinese));
      }
      return true;
    }

    if (this.store.layer === AppLayer.Devices && this.devicesBackHandler !== null) {
      return this.devicesBackHandler();
    }

    return false;
  }

  private layerTransition(): TransitionEffect {
    const appear: TransitionEffect = TransitionEffect.OPACITY
      .animation({ duration: 160, curve: Curve.EaseOut });
    const disappear: TransitionEffect = TransitionEffect.OPACITY
      .animation({ duration: 120, curve: Curve.EaseOut });
    return TransitionEffect.asymmetric(appear, disappear);
  }

  @Builder
  private buildIncomingAskBanner(): void {
    if (this.incomingAskDevice !== null) {
      Column() {
        FloatingGlass({
          cornerRadius: 22,
          darkOverlay: this.isFullscreenLayer,
          elevation: 14,
          backdrop: this.overlayBackdrop,
        }) {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text(Texts.devicesIncomingAskTitle(this.env.isChinese,
                this.incomingAskDevice.name.length > 0
                  ? this.incomingAskDevice.name
                  : this.incomingAskDevice.id,
              ))
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isFullscreenLayer ? DarkRcPalette.label : this.palette.label)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')

              Text(Texts.devicesIncomingAskSubtitle(this.env.isChinese))
                .fontSize(11.5)
                .fontColor(this.isFullscreenLayer ? DarkRcPalette.label2 : this.palette.label2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            LiquidRowPillButton({
              text: Texts.devicesRememberDecline(this.env.isChinese),
              primary: false,
              darkOverlay: this.isFullscreenLayer,
              onAction: () => {
                const req = this.incomingAskDevice;
                if (req !== null) {
                  this.store.refuseRemember(req.id);
                }
              },
              onHaptic: () => this.triggerUiHaptic(),
            })

            LiquidRowPillButton({
              text: Texts.devicesRememberAccept(this.env.isChinese),
              primary: true,
              darkOverlay: this.isFullscreenLayer,
              onAction: () => {
                const req = this.incomingAskDevice;
                if (req !== null) {
                  this.store.agreeRemember(req.id);
                }
              },
              onHaptic: () => this.triggerUiHaptic(),
            })
          }
          .width('100%')
          .padding({ left: 15, right: 10, top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 420 })
      .padding({
        left: 14 + this.env.safeLeft,
        right: 14 + this.env.safeRight,
        top: this.env.safeTop + (this.isFullscreenLayer ? 50 : 0) + 10,
      })
      .transition(MotionTransitions.popover())
    }
  }

  @Builder
  private buildSessionOverlays(): void {
    if (this.store.layer !== AppLayer.Devices) {
      // Incoming pairing request banner
      this.buildIncomingAskBanner()

      // Incoming text banner (yields to incoming pairing request banner)
      if (this.incomingAskDevice === null && this.store.incomingTextBanner !== null) {
        Column() {
          IncomingTextBanner({
            item: this.store.incomingTextBanner,
            devices: this.store.devices,
            darkOverlay: this.isFullscreenLayer,
            onPreview: (item: ReceivedTextItem) => {
              this.store.openTextPreview(item);
            },
            onAction: (item: ReceivedTextItem) => {
              if (item.isLink) {
                this.openExternalLink(item);
              } else if (this.store.copyReceivedText(item)) {
                this.store.showToast(Texts.settingsCopiedTick(this.env.isChinese));
              }
            },
            onDismiss: (item: ReceivedTextItem) => {
              this.store.dismissReceivedText(item);
            },
            onHaptic: () => this.triggerUiHaptic(),
          })
        }
        .width('100%')
        .padding({
          left: 14 + this.env.safeLeft,
          right: 14 + this.env.safeRight,
          top: this.env.safeTop + (this.isFullscreenLayer ? 50 : 0) + 10,
        })
        .alignItems(HorizontalAlign.Center)
      }

      // Create Virtual Display overlay
      CreateVirtualDisplayOverlay({
        open: this.store.createDisplayOpen,
        forNoDisplay: this.store.createDisplayForNoDisplay,
        vdriverStatus: this.store.vdriverStatus,
        vdriverError: this.store.vdriverError,
        pref: this.store.vdisplayPref,
        phoneSpec: this.store.phoneSpec,
        errorMessage: this.store.vdisplayError,
        darkOverlay: this.isFullscreenLayer,
        backdrop: this.overlayBackdrop,
        onInstallDriver: () => {
          this.store.installVirtualDisplayDriver();
        },
        onCreate: (autoMode: boolean, width: number, height: number, hz: number) => {
          this.pendingCreateVirtualCount = this.virtualDisplayCount;
          this.store.createVirtualDisplay(autoMode, width, height, hz, autoMode, autoMode);
        },
        onDismiss: () => {
          this.pendingCreateVirtualCount = -1;
          if (this.store.createDisplayForNoDisplay) {
            this.store.dismissNoDisplay();
          } else {
            this.store.closeCreateDisplay();
          }
        },
        onHaptic: () => this.triggerUiHaptic(),
      })

      // File share target sheet
      FileShareTarget({
        shared: this.store.sharedItems,
        devices: this.store.devices,
        localDeviceId: this.store.localDeviceId,
        initError: this.store.initError,
        darkOverlay: this.isFullscreenLayer,
        backdrop: this.overlayBackdrop,
        onSendText: (deviceId: string, text: string) => {
          this.store.sendTextToPeer(deviceId, text);
        },
        onSendFiles: (deviceId: string, files: string[]) => {
          this.store.sendFilesToPeer(deviceId, files);
        },
        onTriggerScan: () => {
          this.store.triggerScan();
        },
        onDismiss: () => {
          this.store.clearSharedItems();
        },
        onHaptic: () => this.triggerUiHaptic(),
      })

      // Text preview sheet
      TextPreviewSheet({
        item: this.store.previewTextItem,
        devices: this.store.devices,
        darkOverlay: this.isFullscreenLayer,
        onCopy: (item: ReceivedTextItem) => {
          if (this.store.copyReceivedText(item)) {
            this.store.showToast(Texts.settingsCopiedTick(this.env.isChinese));
          }
        },
        onOpenLink: (item: ReceivedTextItem) => {
          this.openExternalLink(item);
        },
        onDismiss: () => {
          this.store.closeTextPreview();
        },
        onHaptic: () => this.triggerUiHaptic(),
      })
    }
  }

  @Builder
  private buildPendingEasyTierDialog(): void {
    if (this.pendingEasyTierRoom !== null) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.palette.sheetBackdrop)
          .onClick(() => {
            this.dismissPendingEasyTierRoom();
          })

        Column() {
          FloatingGlass({
            cornerRadius: 24,
            darkOverlay: false,
            elevation: 16,
            backdrop: this.overlayBackdrop,
          }) {
            Column({ space: 12 }) {
              Text(!this.env.isChinese ? 'Import EasyTier room?' : '导入 EasyTier 房间？')
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.label)
                .width('100%')

              Scroll() {
                Text(this.pendingEasyTierBody)
                  .fontSize(13.5)
                  .fontColor(this.palette.label2)
                  .lineHeight(20)
                  .width('100%')
              }
              .constraintSize({ maxHeight: this.env.windowHeightVp * 0.45 })

              Row({ space: 10 }) {
                Blank()
                LiquidRowPillButton({
                  text: Texts.commonCancel(this.env.isChinese),
                  primary: false,
                  darkOverlay: false,
                  onAction: () => {
                    this.dismissPendingEasyTierRoom();
                  },
                  onHaptic: () => this.triggerUiHaptic(),
                })
                LiquidRowPillButton({
                  text: !this.env.isChinese ? 'Import' : '导入',
                  primary: true,
                  darkOverlay: false,
                  onAction: () => {
                    this.confirmPendingEasyTierRoom();
                  },
                  onHaptic: () => this.triggerUiHaptic(),
                })
              }
              .width('100%')
              .padding({ top: 4 })
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding(20)
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 360 })
        .padding({ left: 24, right: 24 })
        .transition(MotionTransitions.popover())
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private buildToastOverlay(): void {
    if (this.store.toastMessage !== null && this.store.toastMessage.length > 0) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          FloatingGlass({
            cornerRadius: RcRadii.pill,
            darkOverlay: this.isFullscreenLayer,
            elevation: 10,
            backdrop: this.overlayBackdrop,
          }) {
            Text(this.store.toastMessage)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.isFullscreenLayer ? DarkRcPalette.label : this.palette.label)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 18, right: 18, top: 10, bottom: 10 })
              .hitTestBehavior(HitTestMode.None)
          }
        }
        .padding({ left: 24, right: 24, bottom: this.toastBottomPadVp })
        .hitTestBehavior(HitTestMode.None)
        .transition(MotionTransitions.pill())
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // Layer 0: Devices (Lobby) + Settings & QR Scanner overlays
      if (this.store.layer === AppLayer.Devices) {
        Stack({ alignContent: Alignment.Top }) {
          DevicesScreen({
            releaseNotesPayload: this.activeDevicesReleaseNotes,
            showOnboardingGuide: this.showOnboardingGuide,
            useInternalQrScanner: false,
            openAddSheetNonce: this.openAddSheetNonce,
            onOpenSettings: () => this.openSettings(),
            onOpenQrScanner: () => {
              this.qrScannerOpen = true;
            },
            onRegisterBackHandler: (handler: (() => boolean) | null) => {
              this.devicesBackHandler = handler;
            },
            onConnectDevice: (device: DeviceItem) => this.handleConnectDevice(device),
            onDismissOnboarding: () => {
              this.showOnboardingGuide = false;
            },
            onDismissReleaseNotes: () => this.dismissPostUpdateNotes(),
            onOpenFile: (file: ReceivedFileItem) => this.openReceivedFile(file),
            onOpenLink: (item: ReceivedTextItem) => this.openExternalLink(item),
            onHaptic: () => this.triggerUiHaptic(),
          })

          if (this.settingsOpen) {
            Stack() {
              SettingsScreen({
                appVersion: this.appVersion,
                showQrScanner: this.qrScannerOpen,
                onConfirmRelayRoom: (room: EasyTierRoom) => { this.pendingEasyTierRoom = room; },
                onQrScannerChange: (open: boolean) => {
                  this.qrScannerOpen = open;
                },
                appVersionCode: this.appVersionCode,
                onBack: () => this.closeSettings(),
                onRegisterBackHandler: (handler: (() => boolean) | null) => {
                  this.settingsBackHandler = handler;
                },
                onHaptic: () => this.triggerUiHaptic(),
              })
            }
            .width('100%')
            .height('100%')
            .transition(
              TransitionEffect.OPACITY
                .animation({ duration: 180, curve: Curve.EaseInOut })
                .combine(
                  TransitionEffect.translate({ x: 120 })
                    .animation({ duration: 240, curve: Curve.FastOutSlowIn }),
                ),
            )
          }

          if (this.qrScannerOpen && !this.settingsOpen) {
            Stack() {
              QrScannerScreen({
                open: true,
                onDecodedCode: (code: string, room: EasyTierRoom | null) => this.handleDecodedQrCode(code, room),
                onSwitchToPaste: () => {
                  this.qrScannerOpen = false;
                  this.openAddSheetNonce += 1;
                },
                onClose: () => {
                  this.qrScannerOpen = false;
                },
                onHaptic: () => this.triggerUiHaptic(),
              })
            }
            .width('100%')
            .height('100%')
            .transition(MotionTransitions.fade(180))
          }
        }
        .width('100%')
        .height('100%')
        .transition(this.layerTransition())
      }

      // Layer 1: Hub
      if (this.store.layer === AppLayer.Hub) {
        Stack() {
          HubScreen({
            store: this.store,
            stats: liveStatsStore,
            env: this.env,
            occluded: this.store.createDisplayOpen ||
              this.store.previewTextItem !== null ||
              this.store.sharedItems !== null,
            onBack: () => this.handleDisconnectToDevices(),
            onEnterFullscreen: (win?: RunningWindowItem | null) => this.handleEnterFullscreen(win),
            onToggleOrientation: () => this.handleToggleOrientation(),
            onHaptic: () => this.triggerUiHaptic(),
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.layerTransition())
      }

      // Layer 2: Fullscreen
      if (this.store.layer === AppLayer.Fullscreen) {
        Stack() {
          FullscreenScreen({
            hostWindow: getActiveWindow(),
            inputDevices: this.inputDevices,
            appModalVisible: this.store.createDisplayOpen || this.store.sharedItems !== null ||
              this.store.previewTextItem !== null || this.incomingAskDevice !== null,
            backdrop: this.overlayBackdrop,
            onExitToHub: () => this.handleExitFullscreenToHub(),
            onDisconnect: () => this.handleDisconnectToDevices(),
            onToggleOrientation: () => this.handleToggleOrientation(),
            onRegisterBackHandler: (handler: (() => boolean) | null) => {
              this.fullscreenBackHandler = handler;
            },
          })
        }
        .width('100%')
        .height('100%')
        .transition(this.layerTransition())
      }

      // Session-layer overlays (Hub & Fullscreen)
      this.buildSessionOverlays()

      // EasyTier QR import confirmation dialog
      this.buildPendingEasyTierDialog()

      // Floating Liquid Glass Toast
      this.buildToastOverlay()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.isFullscreenLayer ? '#FF000000' : this.palette.bg)
    .onMouse((event: MouseEvent): void => {
      this.handleRootMouseEvent(event);
    })
    .onKeyEvent((event: KeyEvent): void => {
      this.handleRootKeyEvent(event);
    })
  }
}
