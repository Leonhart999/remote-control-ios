import { display, window } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import * as core from 'libentry.so';
import {
  AudioState,
  ClipboardDeduper,
  CursorShapeMeta,
  defaultAudioState,
  defaultFeedbackPrefs,
  defaultQualityPrefs,
  defaultVdisplayPref,
  FeedbackPrefs,
  FullscreenOrientation,
  GDRIVER_UNKNOWN,
  HINT_ELEVATED,
  HINT_MAC_PERMISSION,
  HINT_RDP,
  keepCardOrder,
  LiveStats,
  Monitor,
  normalizePhoneDisplaySpec,
  parseAudioState,
  parseMonitors,
  parseVdisplayPref,
  parseWindows,
  PhoneDisplaySpec,
  QualityPrefs,
  RunningWindowItem,
  TouchMode,
  VdisplayPref,
  VDRIVER_NOT_INSTALLED,
} from '../Remote';
import {
  decodePngPixelMap,
  decodeRgbaPixelMap,
  readLocalClipboardText,
  triggerHaptic,
  UnlockVault,
  writeLocalClipboardPng,
  writeLocalClipboardText,
} from '../Services';
import { localizeNativeMessage, RcStrings, stringsFor } from '../Strings';
import { DarkRcPalette } from '../Theme';
import { copyPlainText } from '../UiHelpers';
import { StatusDot } from './AmbientBackdrop';
import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { PreviewWindow } from '../PreviewWindow';
import { tableHeight } from '../PlatformPolicy';
import { FoldPad } from './FoldPad';
import { InputWindow } from '../InputWindow';
import { LocalAuth } from '../LocalAuth';
import { Desktop, VideoSurface } from './Desktop';
import { HubView } from './HubView';
import { KeyBar } from './KeyBar';
import { AutoIme, ImeAction } from '../Keyboard';
import { SessionControlCenter } from './SessionControlCenter';
import { VirtualGamepadOverlay } from './VirtualGamepadOverlay';
import { VirtualKbmOverlay } from './VirtualKbmOverlay';

PersistentStorage.persistProp('autoImeOnTap', true);

@Component
export struct Session {
  hostId: string = '';
  hostName: string = '';
  @Prop @Watch('onVisibleChange') visible: boolean = true;
  @Prop @Watch('onCover') covered: boolean = false;
  onConnected: (active: boolean) => void = () => {};
  onPip: (active: boolean) => void = () => {};
  private surface: VideoSurface = new VideoSurface();
  private preview: PreviewWindow = new PreviewWindow();
  @State private pip: boolean = false;
  @State private lowerHeight: number = 0;
  @State private hinge: number = 0;
  private areaWidth: number = 0;
  @State private areaHeight: number = 0;
  private areaY: number = 0;
  private foldChanged = (): void => { this.syncFold(); };
  @State private micState: number = 0;
  @State private authorizing: boolean = false;
  private micEpoch: number = 0;
  private micPoll: number = 0;
  @Prop isEn: boolean = false;
  @Prop defaultTouchMode: TouchMode = 'trackpad';
  @Prop feedbackPrefs: FeedbackPrefs = defaultFeedbackPrefs();
  @Prop autoClipboardSync: boolean = true;
  @Prop relayOnly: boolean = false;

  onRelayOnlyChange: (enabled: boolean) => void = () => {};
  onAutoClipboardSyncChange: (enabled: boolean) => void = () => {};
  onFilePendingUpdate: (json: string) => void = () => {};
  onFileTransfersUpdate: (json: string) => void = () => {};
  onOpenSendFiles: () => void = () => {};
  onOpenSendPhotos: () => void = () => {};
  onOpenSendText: () => void = () => {};
  close: (message: string) => void = () => {};
  lobbyChanged: (json: string) => void = () => {};
  registerBackHandler: (fn: (() => boolean) | null) => void = () => {};

  @State private viewMode: 'hub' | 'fullscreen' = 'hub';
  @State private status: string = '';
  @State private notice: string = '';
  @State private connected: boolean = false;
  @State private hasPicture: boolean = false;
  @State private aspect: number = 16 / 9;
  @State private cursorX: number = -1;
  @State private cursorY: number = -1;
  @State private cursorHidden: boolean = false;
  @State private cursorUseId: number = 0;
  @State private cursorRevision: number = 0;
  @State private monitors: Monitor[] = [];
  @State private currentMonitor: number = 0;
  @State private windows: RunningWindowItem[] = [];
  @State private assetRevision: number = 0;
  @State private audio: AudioState = defaultAudioState();
  @State private vdisplayPref: VdisplayPref = defaultVdisplayPref();
  @State private quality: QualityPrefs = defaultQualityPrefs();
  @State private stats: LiveStats = { fps: 0, kbps: 0, rttMs: 0, pathKind: '' };
  @State private hintCode: number = 0;
  @State private hostMac: boolean = false;
  @State private vdriverStatus: number = VDRIVER_NOT_INSTALLED;
  @State private vdriverError: string = '';
  @State private privacyScreen: boolean = false;
  @State private privacyAllowed: boolean = true;
  @State private hostSupportsMultiTouch: boolean = false;
  @State private nativeMultiTouch: boolean = false;
  @State private relativeMouse: boolean = false;
  @State private gamepadDriverStatus: number = GDRIVER_UNKNOWN;

  // Controls & Overlays
  @State private touchMode: TouchMode = 'trackpad';
  @State private orientation: FullscreenOrientation = 'auto';
  @State private showKeyBar: boolean = false;
  @State private showIme: boolean = false;
  @StorageLink('autoImeOnTap') private autoImeOnTap: boolean = true;
  @State private imeSupported: boolean = false;
  @State private keyboardRelease: number = 0;
  private autoIme: AutoIme = new AutoIme();
  private fullKeyboard: boolean = false;
  private modifiersHeld: boolean = false;
  @State private showControlCenter: boolean = false;
  @State private showVirtualGamepad: boolean = false;
  @State private showVirtualKbm: boolean = false;
  @State private incomingClipboard: string = '';

  // Lock / Unlock
  @State private remoteLocked: boolean = false;
  @State private canRemoteUnlock: boolean = false;
  @State private unlockDismissed: boolean = false;
  @State private unlockSecret: string = '';
  @State private unlockIsPin: boolean = true;
  @State private unlockRemember: boolean = false;
  @State private unlockAuto: boolean = false;

  @State private phoneSpec: PhoneDisplaySpec = { width: 1920, height: 1080, hz: 60 };

  private appIcons: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private windowThumbs: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private cursorBitmaps: Map<number, image.PixelMap> = new Map<number, image.PixelMap>();
  private cursorMetas: Map<number, CursorShapeMeta> = new Map<number, CursorShapeMeta>();
  private cursorDecodeSeq: Map<number, number> = new Map<number, number>();
  private appIconDecodeSeq: Map<string, number> = new Map<string, number>();
  private windowThumbDecodeSeq: Map<string, number> = new Map<string, number>();
  private pixelDecodeCounter: number = 0;
  private clipDeduper: ClipboardDeduper = new ClipboardDeduper();
  private latestStats: LiveStats = { fps: 0, kbps: 0, rttMs: 0, pathKind: '' };
  private autoUnlockAttempted: boolean = false;
  @StorageProp('liveGlass') private liveGlass: boolean = true;
  @StorageProp('verifyUnlock') private verifyUnlock: boolean = false;
  private localAuth: LocalAuth = new LocalAuth();
  private localAuthInFlight: boolean = false;
  private sessionWindow: InputWindow = new InputWindow();
  @State private focused: boolean = true;
  private unlockEpoch: number = 0;
  private keepScreenEpoch: number = 0;
  private orientEpoch: number = 0;
  private closing: boolean = false;
  private pendingSave: string = '';
  private pendingPin: boolean = false;
  private pendingAuto: boolean = false;
  private saveExpiry: number = -1;
  @State private submitting: boolean = false;
  private disposed: boolean = false;
  private timer: number = -1;
  private noticeTimer: number = -1;
  private assetRevTimer: number = -1;

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  aboutToAppear(): void {
    this.touchMode = this.defaultTouchMode;
    this.clipDeduper.enabled = this.autoClipboardSync;
    this.status = this.s().sessionConnecting;
    this.loadPhoneSpec();
    this.sessionWindow.watch(this.getUIContext().getWindowName(), (active: boolean) => {
      if (this.disposed) return;
      this.focused = active;
      if (active) return;
      this.resetKeyboard();
      if (!this.localAuthInFlight) {
        this.clearPendingUnlock();
        this.unlockSecret = '';
      }
      if (!this.authorizing) this.stopMic();
      core.release();
    });
    this.registerBackHandler(() => this.handleBackPress());
    try { if (display.isFoldable()) display.on('foldStatusChange', this.foldChanged); } catch {}
    this.setKeepScreenOn(true);
    core.setWatchWindows(2);
    this.syncPolling();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.registerBackHandler(null);
    this.sessionWindow.close();
    this.stopMic();
    this.preview.close();
    try { display.off('foldStatusChange', this.foldChanged); } catch {}
    this.localAuth.cancel();
    this.unlockEpoch++;
    this.clearPendingUnlock();
    this.unlockSecret = '';
    clearInterval(this.timer);
    clearTimeout(this.noticeTimer);
    clearTimeout(this.assetRevTimer);
    this.assetRevTimer = -1;
    core.setWatchWindows(0);
    this.setKeepScreenOn(false);
    this.applyOrientation('auto', true);
    this.releasePixelMaps();
    this.incomingClipboard = '';
  }

  private requestClose(message: string): void {
    if (this.closing || this.disposed) return;
    this.closing = true;
    this.close(message);
  }

  private handleBackPress(): boolean {
    if (this.showControlCenter) {
      this.showControlCenter = false;
      return true;
    }
    if (this.remoteLocked && this.canRemoteUnlock && !this.unlockDismissed) {
      this.dismissUnlock();
      return true;
    }
    if (this.showVirtualGamepad) {
      this.showVirtualGamepad = false;
      return true;
    }
    if (this.showVirtualKbm) {
      this.showVirtualKbm = false;
      return true;
    }
    if (this.showKeyBar || this.showIme) {
      this.resetKeyboard();
      return true;
    }
    if (this.viewMode === 'fullscreen') {
      this.backToHub();
      return true;
    }
    return false;
  }

  private onCover(): void {
    if (this.covered) {
      this.resetKeyboard();
      this.stopMic();
      this.localAuth.cancel();
      this.unlockEpoch++;
      this.clearPendingUnlock();
      this.unlockSecret = '';
      this.preview.close();
      core.release();
    }
  }

  private stopMic(): void {
    this.micEpoch++;
    this.authorizing = false;
    core.stopMicrophone();
    this.micState = 0;
  }

  private async toggleMic(): Promise<void> {
    if (this.micState >= 2 || this.authorizing) { this.stopMic(); return; }
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!ctx || this.micState !== 1 || !this.visible || !this.focused || !this.hasPicture || this.pip || this.remoteLocked || this.covered) return;
    this.authorizing = true;
    const epoch = ++this.micEpoch;
    const captureEpoch = AppStorage.get<number>('captureEpoch') || 0;
    try {
      const result = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(ctx, ['ohos.permission.MICROPHONE']);
      if (epoch !== this.micEpoch || this.disposed || !this.connected || !this.hasPicture || !this.visible || this.remoteLocked ||
        captureEpoch !== (AppStorage.get<number>('captureEpoch') || 0) ||
        this.viewMode !== 'fullscreen' || this.pip || this.covered) return;
      if (result.authResults[0] !== 0 || !this.focused || !core.requestMicrophone()) throw new Error('unavailable');
      this.micState = 2;
    } catch {
      if (epoch === this.micEpoch) this.showNotice(this.isEn ? 'Microphone unavailable or permission denied' : '麦克风不可用或未授权');
    } finally { if (epoch === this.micEpoch) this.authorizing = false; }
  }

  private syncFold(): void {
    let lower = 0;
    let gap = 0;
    try {
      if (display.isFoldable() && display.getFoldStatus() === display.FoldStatus.FOLD_STATUS_HALF_FOLDED) {
        const screen = display.getDefaultDisplaySync();
        const rects = display.getCurrentFoldCreaseRegion().creaseRects;
        const density = screen.densityPixels;
        if (rects.length === 1 && density > 0 && Math.abs(this.areaHeight - screen.height / density) < 90) {
          const rect = rects[0];
          gap = Math.ceil(rect.height / density);
          lower = tableHeight(this.areaHeight, this.areaWidth, rect.top / density - this.areaY, rect.width / density, gap);
        }
      }
    } catch {}
    if ((lower > 0) !== (this.lowerHeight > 0)) {
      this.resetKeyboard();
      if (this.viewMode === 'fullscreen') core.release();
    }
    this.lowerHeight = lower;
    this.hinge = lower ? gap : 0;
  }

  private startPip(): void {
    const ctx = this.getUIContext().getHostContext();
    if (!ctx || !this.visible || !this.hasPicture || !this.connected || this.remoteLocked || this.covered) return;
    this.stopMic();
    this.resetKeyboard();
    this.showControlCenter = false;
    core.release();
    this.preview.start(ctx, this.surface, this.aspect, (active: boolean) => {
      if (this.disposed) return;
      if (active) {
        this.stopMic();
        this.resetKeyboard();
        this.showControlCenter = false;
        core.release();
      }
      this.pip = active;
      this.onPip(active);
      if (!this.visible) this.syncPolling();
    }, () => { if (!this.disposed) this.showNotice(this.isEn ? 'Picture in picture unavailable' : '画中画暂不可用'); });
  }

  private inputAllowed(): boolean {
    return this.visible && this.focused && this.connected && this.hasPicture && !this.pip && !this.covered && !this.showControlCenter &&
      !(this.remoteLocked && this.canRemoteUnlock && !this.unlockDismissed);
  }

  private resetKeyboard(): void {
    this.autoIme.reset();
    this.fullKeyboard = false;
    this.modifiersHeld = false;
    this.showIme = false;
    this.showKeyBar = false;
  }

  private canProbeIme(): boolean {
    return !this.disposed && this.viewMode === 'fullscreen' && this.inputAllowed() && this.imeSupported &&
      this.autoImeOnTap && !this.remoteLocked && !this.privacyScreen && !this.relativeMouse && !this.hostMac &&
      !this.showVirtualGamepad && !this.showVirtualKbm && !this.fullKeyboard && !this.modifiersHeld;
  }

  private tapUp(): void {
    const seq = this.autoIme.tap(Date.now(), this.canProbeIme(), this.showIme);
    if (seq) core.imeTapUp(seq);
    else core.button(0, false);
  }

  private applyIme(action: ImeAction): void {
    if (action === 'none') return;
    this.showIme = action === 'open';
    if (action === 'open') this.showKeyBar = true;
    if (action === 'close') this.showKeyBar = false;
  }

  private toggleIme(): void {
    this.autoIme.manual();
    this.showKeyBar = true;
    this.showIme = !this.showIme;
  }

  private scheduleAssetRevision(): void {
    if (this.disposed || this.assetRevTimer !== -1) return;
    this.assetRevTimer = setTimeout(() => {
      this.assetRevTimer = -1;
      if (!this.disposed) {
        this.assetRevision += 1;
      }
    }, 32);
  }

  private syncStatsIfChanged(next: LiveStats): void {
    if (
      this.stats.fps !== next.fps ||
      this.stats.kbps !== next.kbps ||
      this.stats.rttMs !== next.rttMs ||
      this.stats.pathKind !== next.pathKind
    ) {
      this.stats = next;
    }
  }

  private loadPhoneSpec(): void {
    try {
      const d = display.getDefaultDisplaySync();
      this.phoneSpec = normalizePhoneDisplaySpec(d.width, d.height, d.refreshRate || 60);
    } catch {
      this.phoneSpec = { width: 1920, height: 1080, hz: 60 };
    }
  }

  private deferReleasePixelMap(pm: image.PixelMap): void {
    setTimeout(() => { pm.release().catch(() => {}); }, 150);
  }

  private releasePixelMaps(): void {
    this.appIcons.forEach((pm: image.PixelMap) => { pm.release().catch(() => {}); });
    this.appIcons.clear();
    this.appIconDecodeSeq.clear();
    this.windowThumbs.forEach((pm: image.PixelMap) => { pm.release().catch(() => {}); });
    this.windowThumbs.clear();
    this.windowThumbDecodeSeq.clear();
    this.cursorBitmaps.forEach((pm: image.PixelMap) => { pm.release().catch(() => {}); });
    this.cursorBitmaps.clear();
    this.cursorDecodeSeq.clear();
    this.cursorMetas.clear();
  }

  private onVisibleChange(): void {
    if (!this.visible) {
      this.resetKeyboard();
      this.stopMic();
      this.unlockEpoch++;
      this.localAuth.cancel();
      this.clearPendingUnlock();
      this.unlockSecret = '';
      core.release();
    } else if (this.connected && !this.covered && !this.pip && this.autoClipboardSync) {
      this.pushLocalClipboard(false);
    }
    this.syncPolling();
  }

  private syncPolling(): void {
    clearInterval(this.timer);
    this.timer = -1;
    if (this.disposed || (!this.visible && !this.pip)) return;
    this.timer = setInterval(() => { this.refresh(); }, this.visible ? 40 : 250);
    this.refresh();
  }

  private setKeepScreenOn(keepOn: boolean): void {
    const epoch = ++this.keepScreenEpoch;
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) return;
      window.getLastWindow(context).then((win: window.Window) => {
        if (epoch !== this.keepScreenEpoch) return;
        win.setWindowKeepScreenOn(keepOn).catch(() => {});
      }).catch(() => {});
    } catch {
      // Ignore unavailable window
    }
  }

  private applyOrientation(orient: FullscreenOrientation, forceUnspecified: boolean = false): void {
    const epoch = ++this.orientEpoch;
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) return;
      let target = window.Orientation.UNSPECIFIED;
      if (!forceUnspecified) {
        if (orient === 'landscape') target = window.Orientation.AUTO_ROTATION_LANDSCAPE;
        else if (orient === 'portrait') target = window.Orientation.AUTO_ROTATION_PORTRAIT;
        else if (this.viewMode === 'fullscreen') target = window.Orientation.AUTO_ROTATION;
      }
      window.getLastWindow(context).then((win: window.Window) => {
        if (epoch !== this.orientEpoch) return;
        win.setPreferredOrientation(target).catch(() => {});
      }).catch(() => {});
    } catch {
      // Ignore unsupported orientation change
    }
  }

  private showNotice(text: string): void {
    clearTimeout(this.noticeTimer);
    this.notice = localizeNativeMessage(this.s(), text);
    this.noticeTimer = setTimeout(() => { this.notice = ''; }, 3500);
  }

  private enterFullscreen(): void {
    triggerHaptic(this.feedbackPrefs.uiHaptic, false);
    core.confirmInitialDisplay();
    core.setWatchWindows(0);
    this.viewMode = 'fullscreen';
    if (this.quality.showStatsHud) {
      this.syncStatsIfChanged(this.latestStats);
    }
    this.applyOrientation(this.orientation);
    if (this.autoClipboardSync) {
      this.pushLocalClipboard(false);
    }
  }

  private backToHub(): void {
    this.preview.close();
    this.stopMic();
    triggerHaptic(this.feedbackPrefs.uiHaptic, false);
    core.release();
    this.showControlCenter = false;
    this.resetKeyboard();
    this.showVirtualGamepad = false;
    this.showVirtualKbm = false;
    this.viewMode = 'hub';
    core.setWatchWindows(2);
    this.applyOrientation('auto');
  }

  private applyQuality(next: QualityPrefs): void {
    this.quality = next;
    if (next.showStatsHud) {
      this.syncStatsIfChanged(this.latestStats);
    }
    const shortSide = next.resPreset <= 1 ? 0 : next.resPreset;
    const fitW = next.resPreset === 1 ? 0 : this.phoneSpec.width;
    const fitH = next.resPreset === 1 ? 0 : this.phoneSpec.height;
    const autoFps = next.fpsPreset === 0;
    const fps = autoFps ? this.phoneSpec.hz : next.fpsPreset;
    const kbps = next.mbpsPreset > 0 ? next.mbpsPreset * 1000 : 0;
    core.setQuality(fitW, fitH, shortSide, fps, kbps, next.yuv444, autoFps);
  }

  private canSyncClipboard(): boolean {
    return !this.disposed && this.visible && this.focused && !this.pip && !this.covered && !this.remoteLocked && this.connected;
  }

  private async pushLocalClipboard(manual: boolean): Promise<void> {
    if (!this.canSyncClipboard()) return;
    const text = await readLocalClipboardText();
    if (!this.canSyncClipboard()) return;
    if (!text) {
      if (manual) this.showNotice(this.isEn ? 'Clipboard empty or unavailable' : '剪贴板为空或不可读');
      return;
    }
    const key = `txt:${text}`;
    if (this.clipDeduper.shouldSendLocal(key, manual)) {
      core.clipboard(text);
      if (manual) this.showNotice(this.s().sessionCopyToPcBtn);
    }
  }

  private async copyIncomingClipboard(): Promise<void> {
    const text = this.incomingClipboard;
    if (!text) return;
    if (await copyPlainText(text)) {
      if (text === this.incomingClipboard) this.incomingClipboard = '';
      this.showNotice(this.s().sessionCopiedRemote);
    } else {
      this.showNotice(this.s().sessionCopyFailed);
    }
  }

  private handleLockState(locked: boolean, canUnlock: boolean): void {
    if (locked) { this.stopMic(); this.preview.close(); }
    const wasLocked = this.remoteLocked;
    if (this.remoteLocked !== locked) {
      this.resetKeyboard();
      this.remoteLocked = locked;
    }
    if (this.canRemoteUnlock !== canUnlock) this.canRemoteUnlock = canUnlock;
    if (!locked || !canUnlock) {
      this.unlockEpoch++;
      this.unlockSecret = '';
      this.localAuth.cancel();
      this.autoUnlockAttempted = false;
      if (this.unlockDismissed) this.unlockDismissed = false;
      return;
    }
    if (!wasLocked) {
      this.unlockDismissed = false;
      this.unlockRemember = false;
      this.unlockAuto = false;
    }
    if (this.visible && this.focused && !this.covered && !this.pip && !this.autoUnlockAttempted && !this.unlockDismissed && !this.submitting) {
      this.autoUnlockAttempted = true;
      this.trySavedUnlock(++this.unlockEpoch);
    }
  }

  private async trySavedUnlock(epoch: number): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    const host = this.hostId;
    if (!ctx || !host) return;
    try {
      if (this.verifyUnlock) {
        const meta = await UnlockVault.listMeta(ctx);
        if (!meta.some(item => item.hostId === host && item.autoUnlock) || epoch !== this.unlockEpoch || this.disposed ||
          !this.visible || !this.focused || this.covered || this.pip || this.unlockDismissed || this.unlockSecret) return;
        this.localAuthInFlight = true;
        let confirmed = false;
        try {
          confirmed = await this.localAuth.confirm(this.isEn);
        } finally {
          this.localAuthInFlight = false;
        }
        if (!confirmed || epoch !== this.unlockEpoch || this.disposed) return;
        const deadline = Date.now() + 800;
        while (!this.focused && !this.disposed && this.visible && !this.covered && epoch === this.unlockEpoch && Date.now() < deadline) {
          await new Promise<void>((resolve) => { setTimeout(() => { resolve(); }, 40); });
        }
      }
      if (epoch !== this.unlockEpoch || this.disposed) return;
      const saved = await UnlockVault.get(ctx, host);
      if (!saved || this.disposed || !this.visible || !this.focused || this.covered || this.pip || !this.connected || !this.remoteLocked || !this.canRemoteUnlock ||
        epoch !== this.unlockEpoch || this.hostId !== host || this.unlockDismissed || this.unlockSecret || this.submitting) return;
      this.unlockIsPin = saved.isPin;
      if (saved.autoUnlock && saved.secret) {
        this.awaitUnlockResult();
        core.sendUnlock(saved.secret, saved.isPin, true);
      }
    } catch {
      if (!this.disposed && epoch === this.unlockEpoch) this.showNotice(this.isEn ? 'Enter credentials manually' : '请手动输入解锁凭据');
    }
  }

  private clearPendingUnlock(): void {
    clearTimeout(this.saveExpiry);
    this.submitting = false;
    this.pendingSave = '';
  }

  private awaitUnlockResult(): void {
    this.submitting = true;
    this.saveExpiry = setTimeout(() => this.clearPendingUnlock(), 15000);
  }

  private async finishUnlock(ok: boolean): Promise<void> {
    const secret = this.pendingSave;
    this.clearPendingUnlock();
    if (!secret || !ok || this.disposed || !this.visible || !this.connected || this.covered || this.pip) return;
    const ctx = this.getUIContext().getHostContext();
    try {
      if (ctx && await UnlockVault.save(ctx, this.hostId, secret, this.pendingPin, this.pendingAuto)) return;
    } catch {}
    if (!this.disposed) this.showNotice(this.isEn ? 'Could not save credentials' : '未能保存解锁凭据');
  }

  private dismissUnlock(): void {
    this.unlockEpoch++;
    this.unlockDismissed = true;
    this.unlockSecret = '';
    this.localAuth.cancel();
    this.clearPendingUnlock();
  }

  private submitUnlock(): void {
    const secret = this.unlockSecret;
    if (!secret || !this.hostId || this.submitting || !this.connected || !this.visible || !this.focused || !this.remoteLocked ||
      !this.canRemoteUnlock || this.pip || this.covered || this.disposed) return;
    this.unlockEpoch++;
    this.localAuth.cancel();
    this.pendingSave = this.unlockRemember ? secret : '';
    this.pendingPin = this.unlockIsPin;
    this.pendingAuto = this.unlockAuto;
    this.awaitUnlockResult();
    core.sendUnlock(secret, this.unlockIsPin, false);
    this.unlockSecret = '';
  }

  private refresh(): void {
    if (this.visible && this.focused && this.hasPicture && !this.pip && this.connected && this.viewMode === 'fullscreen' &&
      !this.remoteLocked && !this.covered && (this.micState >= 2 || ++this.micPoll % 6 === 0)) {
      const state = core.microphoneStatus();
      if (state < 0) this.showNotice(this.isEn ? 'Remote microphone stopped' : '远端麦克风已停止');
      if (this.micState !== state) this.micState = Math.max(0, state);
    }
    const update = core.poll();
    if (!update) return;
    try {
      if (update.devices) this.lobbyChanged(update.devices);
      update.filePending?.forEach((json: string) => this.onFilePendingUpdate(json));
      update.fileTransfers?.forEach((json: string) => this.onFileTransfersUpdate(json));

      if (update.state === 'error' || update.state === 'disconnected') {
        this.resetKeyboard();
        clearInterval(this.timer);
        this.requestClose(update.message || this.s().sessionDisconnected);
        return;
      }
      if (this.hasPicture && !update.hasPicture) {
        this.resetKeyboard();
        this.stopMic();
        core.release();
      }
      if (this.hasPicture !== update.hasPicture) {
        this.hasPicture = update.hasPicture;
      }

      if (update.state) {
        const nextConnected = update.state === 'connected';
        if (!nextConnected) {
          this.resetKeyboard();
          this.stopMic();
          this.preview.close();
          this.unlockEpoch++;
          this.localAuth.cancel();
          this.clearPendingUnlock();
          this.unlockSecret = '';
          core.release();
        }
        if (this.connected !== nextConnected) {
          this.connected = nextConnected;
          this.onConnected(nextConnected);
        }
        const nextStatus = update.message
          ? localizeNativeMessage(this.s(), update.message)
          : (nextConnected ? '' : update.state);
        if (this.status !== nextStatus) {
          this.status = nextStatus;
        }
      }

      if (update.width && update.height) {
        this.preview.resize(update.width, update.height);
        const nextAspect = update.width / update.height;
        if (this.aspect !== nextAspect) {
          this.aspect = nextAspect;
        }
      }

      if (update.cursorX !== undefined && update.cursorY !== undefined) {
        if (this.cursorX !== update.cursorX) this.cursorX = update.cursorX;
        if (this.cursorY !== update.cursorY) this.cursorY = update.cursorY;
      }
      if (update.cursorHidden !== undefined && this.cursorHidden !== update.cursorHidden) {
        this.cursorHidden = update.cursorHidden;
      }
      if (update.cursorUse !== undefined && this.cursorUseId !== update.cursorUse) {
        this.cursorUseId = update.cursorUse;
      }

      if (update.cursorShapes && update.cursorShapes.length > 0) {
        for (let i = 0; i < update.cursorShapes.length; i++) {
          const shape = update.cursorShapes[i];
          const meta: CursorShapeMeta = {
            id: shape.id,
            width: shape.width,
            height: shape.height,
            dispW: shape.dispW,
            dispH: shape.dispH,
            hotX: shape.hotX,
            hotY: shape.hotY,
          };
          this.cursorMetas.set(shape.id, meta);
          const seq = ++this.pixelDecodeCounter;
          this.cursorDecodeSeq.set(shape.id, seq);
          decodeRgbaPixelMap(shape.rgba, shape.width, shape.height).then((pm: image.PixelMap | null) => {
            if (!pm) return;
            if (this.disposed || this.cursorDecodeSeq.get(shape.id) !== seq) {
              pm.release().catch(() => {});
              return;
            }
            const prev = this.cursorBitmaps.get(shape.id);
            if (prev) this.deferReleasePixelMap(prev);
            this.cursorBitmaps.delete(shape.id);
            this.cursorBitmaps.set(shape.id, pm);
            while (this.cursorBitmaps.size > 48) {
              let evicted = false;
              const iter = this.cursorBitmaps.keys();
              let next = iter.next();
              while (!next.done) {
                const k = next.value;
                if (k !== this.cursorUseId && k !== shape.id) {
                  const old = this.cursorBitmaps.get(k);
                  this.cursorBitmaps.delete(k);
                  this.cursorMetas.delete(k);
                  this.cursorDecodeSeq.delete(k);
                  if (old) this.deferReleasePixelMap(old);
                  evicted = true;
                  break;
                }
                next = iter.next();
              }
              if (!evicted) break;
            }
            this.cursorRevision += 1;
          });
        }
      }

      if (update.monitors) {
        this.monitors = parseMonitors(update.monitors);
        const nextMonitor = update.current ?? 0;
        if (this.currentMonitor !== nextMonitor) {
          this.resetKeyboard();
          this.currentMonitor = nextMonitor;
        }
      }
      if (update.windows) {
        const parsed = parseWindows(update.windows);
        const shown = this.windows.map((w: RunningWindowItem) => w.hwnd);
        this.windows = keepCardOrder(shown, parsed);
        const activeHwnds = new Set<string>(this.windows.map((w: RunningWindowItem) => w.hwnd));
        const staleThumbs: string[] = [];
        this.windowThumbs.forEach((_pm: image.PixelMap, hwnd: string) => {
          if (!activeHwnds.has(hwnd)) staleThumbs.push(hwnd);
        });
        for (let i = 0; i < staleThumbs.length; i++) {
          const hwnd = staleThumbs[i];
          const old = this.windowThumbs.get(hwnd);
          this.windowThumbs.delete(hwnd);
          this.windowThumbDecodeSeq.delete(hwnd);
          if (old) this.deferReleasePixelMap(old);
        }
        const staleSeqs: string[] = [];
        this.windowThumbDecodeSeq.forEach((_s: number, hwnd: string) => {
          if (!activeHwnds.has(hwnd)) staleSeqs.push(hwnd);
        });
        for (let i = 0; i < staleSeqs.length; i++) {
          this.windowThumbDecodeSeq.delete(staleSeqs[i]);
        }
      }
      if (update.appIcons && update.appIcons.length > 0) {
        for (let i = 0; i < update.appIcons.length; i++) {
          const icon = update.appIcons[i];
          const seq = ++this.pixelDecodeCounter;
          this.appIconDecodeSeq.set(icon.key, seq);
          decodePngPixelMap(icon.png).then((pm: image.PixelMap | null) => {
            if (!pm) return;
            if (this.disposed || this.appIconDecodeSeq.get(icon.key) !== seq) {
              pm.release().catch(() => {});
              return;
            }
            const prev = this.appIcons.get(icon.key);
            if (prev) this.deferReleasePixelMap(prev);
            this.appIcons.delete(icon.key);
            this.appIcons.set(icon.key, pm);
            while (this.appIcons.size > 64) {
              const first = this.appIcons.keys().next();
              if (first.done || first.value === icon.key) break;
              const old = this.appIcons.get(first.value);
              this.appIcons.delete(first.value);
              this.appIconDecodeSeq.delete(first.value);
              if (old) this.deferReleasePixelMap(old);
            }
            this.scheduleAssetRevision();
          });
        }
      }
      if (update.windowThumbs && update.windowThumbs.length > 0) {
        for (let i = 0; i < update.windowThumbs.length; i++) {
          const thumb = update.windowThumbs[i];
          const seq = ++this.pixelDecodeCounter;
          this.windowThumbDecodeSeq.set(thumb.hwnd, seq);
          decodePngPixelMap(thumb.png).then((pm: image.PixelMap | null) => {
            if (!pm) return;
            if (this.disposed || this.windowThumbDecodeSeq.get(thumb.hwnd) !== seq) {
              pm.release().catch(() => {});
              return;
            }
            const prev = this.windowThumbs.get(thumb.hwnd);
            if (prev) this.deferReleasePixelMap(prev);
            this.windowThumbs.delete(thumb.hwnd);
            this.windowThumbs.set(thumb.hwnd, pm);
            while (this.windowThumbs.size > 48) {
              const first = this.windowThumbs.keys().next();
              if (first.done || first.value === thumb.hwnd) break;
              const old = this.windowThumbs.get(first.value);
              this.windowThumbs.delete(first.value);
              this.windowThumbDecodeSeq.delete(first.value);
              if (old) this.deferReleasePixelMap(old);
            }
            this.scheduleAssetRevision();
          });
        }
      }

      if (update.stats) {
        const nextStats: LiveStats = {
          fps: update.stats.fps,
          kbps: update.stats.kbps,
          rttMs: update.stats.rttMs,
          pathKind: update.stats.pathKind,
        };
        this.latestStats = nextStats;
        if (this.quality.showStatsHud && this.viewMode === 'fullscreen' && this.connected) {
          this.syncStatsIfChanged(nextStats);
        }
      }
      if (update.hint && this.hintCode !== update.hint.code) {
        this.hintCode = update.hint.code;
      }
      if (update.audio) this.audio = parseAudioState(update.audio);
      if (update.vdisplayPref) this.vdisplayPref = parseVdisplayPref(update.vdisplayPref);
      if (update.vdriverStatus) {
        if (this.vdriverStatus !== update.vdriverStatus.status) {
          this.vdriverStatus = update.vdriverStatus.status;
        }
        if (this.vdriverError !== update.vdriverStatus.error) {
          this.vdriverError = update.vdriverStatus.error;
        }
      }
      if (update.vdisplayError) this.showNotice(update.vdisplayError);
      if (update.privacyScreen) {
        if (this.privacyScreen !== update.privacyScreen.on) {
          this.privacyScreen = update.privacyScreen.on;
        }
        if (this.privacyAllowed !== update.privacyScreen.allowed) {
          this.privacyAllowed = update.privacyScreen.allowed;
        }
        if (update.privacyScreen.error) this.showNotice(update.privacyScreen.error);
      }
      if (update.hostMac !== undefined && this.hostMac !== update.hostMac) {
        this.hostMac = update.hostMac;
      }
      if (update.touchCapability !== undefined && this.hostSupportsMultiTouch !== update.touchCapability) {
        this.hostSupportsMultiTouch = update.touchCapability;
      }
      if (update.relativeMouse !== undefined && this.relativeMouse !== update.relativeMouse) {
        this.relativeMouse = update.relativeMouse;
      }
      if (update.gamepadDriver && this.gamepadDriverStatus !== update.gamepadDriver.status) {
        this.gamepadDriverStatus = update.gamepadDriver.status;
      }
      if (update.gamepadRumble) {
        const strength = Math.max(update.gamepadRumble.largeMotor, update.gamepadRumble.smallMotor);
        if (strength > 15) {
          triggerHaptic(strength > 140 ? 'strong' : 'medium', strength > 180);
        }
      }
      if (update.lockState) {
        this.handleLockState(update.lockState.locked, update.lockState.canUnlock);
      }
      if (update.imeSupported !== undefined) this.imeSupported = update.imeSupported;
      if (update.imeTarget?.seq === 0) {
        this.resetKeyboard();
      } else if (this.fullKeyboard || this.modifiersHeld) {
        this.autoIme.cancelTap();
      } else if (!this.canProbeIme()) {
        this.applyIme(this.autoIme.reset());
      } else if (update.imeTarget) {
        this.applyIme(this.autoIme.receive(update.imeTarget.seq, update.imeTarget.field, Date.now(), this.showKeyBar));
      }
      if (update.unlockResult) {
        // 主机报告原本就已解锁时，没有验证本次凭据，不能覆盖保险库。
        this.finishUnlock(update.unlockResult.ok && update.unlockResult.reason === 0);
        if (update.unlockResult.ok) {
          this.showNotice(this.s().unlockSuccess);
        } else {
          this.showNotice(this.s().unlockFailed);
        }
      }

      if (this.canSyncClipboard() && update.clipboard) {
        const key = `txt:${update.clipboard}`;
        if (this.autoClipboardSync && this.clipDeduper.shouldAcceptRemote(key)) {
          writeLocalClipboardText(update.clipboard);
        } else if (!this.autoClipboardSync && this.incomingClipboard !== update.clipboard) {
          this.incomingClipboard = update.clipboard;
        }
      }
      if (this.canSyncClipboard() && update.clipboardImage && update.clipboardImage.byteLength > 0 && this.autoClipboardSync) {
        const imgKey = `img:${update.clipboardImage.byteLength}`;
        if (this.clipDeduper.shouldAcceptRemote(imgKey)) {
          writeLocalClipboardPng(update.clipboardImage);
        }
      }
      if (update.notice) this.showNotice(update.notice);
    } catch {
      this.showNotice(this.s().sessionUpdateError);
    }
  }

  private hintMessage(): string {
    if (this.hintCode === HINT_RDP) return this.s().hintRdp;
    if (this.hintCode === HINT_MAC_PERMISSION) return this.s().hintMacPermission;
    if (this.hintCode === HINT_ELEVATED) return this.s().hintElevated;
    return '';
  }

  @Builder
  keyboardPanel() {
    KeyBar({
      startExpanded: this.lowerHeight > 0,
      panelHeight: this.lowerHeight || this.areaHeight,
      isEn: this.isEn,
      hostMac: this.hostMac,
      connected: this.inputAllowed(),
      hasPicture: this.hasPicture,
      showIme: this.showIme,
      releaseRevision: this.keyboardRelease,
      imeSupported: this.imeSupported,
      autoImeOnTap: this.autoImeOnTap,
      onToggleIme: () => { this.toggleIme(); },
      onToggleAutoIme: () => {
        this.autoImeOnTap = !this.autoImeOnTap;
        this.applyIme(this.autoIme.reset());
      },
      onDismissIme: () => { this.applyIme(this.autoIme.dismiss()); },
      onManual: () => { this.autoIme.manual(); },
      onModifiers: (held: boolean) => { this.modifiersHeld = held; },
      onFullKeyboard: (open: boolean) => {
        this.fullKeyboard = open;
        if (open) this.showIme = false;
      },
      onHaptic: () => { triggerHaptic(this.feedbackPrefs.keyboardWheelHaptic, false); },
    })
  }

  @Builder
  fullscreenTopBar() {
    Row({ space: 6 }) {
      Button(this.s().sessionBackToHub)
        .height(30)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor('#F5F5F7')
        .backgroundColor('#24FFFFFF')
        .borderRadius(15)
        .padding({ left: 10, right: 10 })
        .onClick(() => { this.backToHub(); })

      Row({ space: 6 }) {
        StatusDot({
          dotColor: this.connected && this.hasPicture ? DarkRcPalette.green : DarkRcPalette.warn,
          breathing: !this.connected,
        })
        Text(this.hostName)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#F5F5F7')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)

      if (this.incomingClipboard.length > 0) {
        Button(this.s().sessionCopyRemote)
          .height(30)
          .fontSize(11.5)
          .fontColor('#141519')
          .backgroundColor('#30D158')
          .borderRadius(15)
          .padding({ left: 10, right: 10 })
          .onClick(() => { this.copyIncomingClipboard(); })
      }

      Button(this.touchMode === 'trackpad' ? this.s().touchTrackpad : this.s().touchDirect)
        .height(30)
        .fontSize(11.5)
        .fontColor('#F5F5F7')
        .backgroundColor('#24FFFFFF')
        .borderRadius(15)
        .padding({ left: 9, right: 9 })
        .onClick(() => {
          triggerHaptic(this.feedbackPrefs.uiHaptic, false);
          this.touchMode = this.touchMode === 'trackpad' ? 'direct' : 'trackpad';
        })

      Button(this.s().sessionKeyboard)
        .height(30)
        .fontSize(11.5)
        .fontColor(this.showKeyBar ? '#141519' : '#F5F5F7')
        .backgroundColor(this.showKeyBar ? '#F5F5F7' : '#24FFFFFF')
        .borderRadius(15)
        .padding({ left: 9, right: 9 })
        .onClick(() => {
          triggerHaptic(this.feedbackPrefs.uiHaptic, false);
          this.autoIme.manual();
          this.showKeyBar = !this.showKeyBar;
          if (!this.showKeyBar) this.showIme = false;
        })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
          .fontSize(15)
          .fontColor(['#F5F5F7'])
      }
      .id('open-control-center')
      .width(30)
      .height(30)
      .backgroundColor('#24FFFFFF')
      .onClick(() => {
        triggerHaptic(this.feedbackPrefs.uiHaptic, false);
        this.resetKeyboard();
        this.showControlCenter = true;
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(12)
          .fontColor(['#FF6961'])
      }
      .id('disconnect')
      .width(30)
      .height(30)
      .backgroundColor('#33FF453A')
      .onClick(() => { this.requestClose(''); })
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .backgroundBlurStyle(this.liveGlass ? BlurStyle.COMPONENT_REGULAR : BlurStyle.NONE, { colorMode: ThemeColorMode.DARK })
    .backgroundColor(this.liveGlass ? '#AA12141C' : '#FF12141C')
    .border({ width: { bottom: 0.5 }, color: '#22FFFFFF' })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  unlockModal() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#A6000000')
        .onClick(() => { this.dismissUnlock(); })

      Column({ space: 12 }) {
        Row() {
          Text(this.s().unlockTitle)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor('#F5F5F7')
            .layoutWeight(1)
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(12)
              .fontColor([DarkRcPalette.label2])
          }
          .width(28)
          .height(28)
          .backgroundColor('#1FFFFFFF')
          .onClick(() => { this.dismissUnlock(); })
        }
        .width('100%')

        Row({ space: 8 }) {
          Button(this.s().unlockPinMode)
            .layoutWeight(1)
            .height(34)
            .fontSize(13)
            .fontColor(this.unlockIsPin ? '#141519' : '#F5F5F7')
            .backgroundColor(this.unlockIsPin ? '#F5F5F7' : '#1FFFFFFF')
            .borderRadius(12)
            .onClick(() => { this.unlockIsPin = true; })

          Button(this.s().unlockPasswordMode)
            .layoutWeight(1)
            .height(34)
            .fontSize(13)
            .fontColor(!this.unlockIsPin ? '#141519' : '#F5F5F7')
            .backgroundColor(!this.unlockIsPin ? '#F5F5F7' : '#1FFFFFFF')
            .borderRadius(12)
            .onClick(() => { this.unlockIsPin = false; })
        }
        .width('100%')

        TextInput({ text: this.unlockSecret, placeholder: this.s().unlockPlaceholder })
          .width('100%')
          .height(42)
          .type(this.unlockIsPin ? InputType.NUMBER_PASSWORD : InputType.Password)
          .fontSize(15)
          .fontColor('#F5F5F7')
          .placeholderColor('#70EBEBF5')
          .backgroundColor('#1EFFFFFF')
          .borderRadius(12)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => { this.unlockSecret = v; })
          .onSubmit(() => { this.submitUnlock(); })

        Row() {
          Text(this.s().unlockRemember).fontSize(13).fontColor('#F5F5F7').layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.unlockRemember })
            .selectedColor(DarkRcPalette.green)
            .onChange((on: boolean) => { this.unlockRemember = on; })
        }
        .width('100%')

        if (this.unlockRemember) {
          Row() {
            Text(this.s().unlockAuto).fontSize(13).fontColor('#F5F5F7').layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.unlockAuto })
              .selectedColor(DarkRcPalette.green)
              .onChange((on: boolean) => { this.unlockAuto = on; })
          }
          .width('100%')
        }

        Button(this.s().unlockSubmit)
          .width('100%')
          .height(42)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#141519')
          .backgroundColor('#30D158')
          .borderRadius(21)
          .enabled(!this.submitting && this.unlockSecret.length > 0)
          .onClick(() => { this.submitUnlock(); })
      }
      .width('88%')
      .constraintSize({ maxWidth: 380 })
      .padding(20)
      .backgroundColor('#F21A1C26')
      .borderRadius(22)
      .border({ width: 0.75, color: '#33FFFFFF' })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      if (this.viewMode === 'hub') {
        HubView({
          hostId: this.hostId,
          hostName: this.hostName,
          isEn: this.isEn,
          connected: this.connected,
          hasPicture: this.hasPicture,
          statusText: this.notice || this.status,
          aspect: this.aspect,
          monitors: this.monitors,
          currentMonitor: this.currentMonitor,
          windows: this.windows,
          hostMac: this.hostMac,
          vdriverStatus: this.vdriverStatus,
          vdriverError: this.vdriverError,
          hintCode: this.hintCode,
          privacyScreen: this.privacyScreen,
          remoteLocked: this.remoteLocked,
          phoneSpec: this.phoneSpec,
          assetRevision: this.assetRevision,
          appIcons: this.appIcons,
          windowThumbs: this.windowThumbs,
          onDisconnect: () => { this.requestClose(''); },
          onEnterFullscreen: () => { this.enterFullscreen(); },
          onSelectMonitor: (index: number) => {
            core.release();
            core.monitor(index);
          },
          onFocusWindow: (win: RunningWindowItem) => {
            core.focusWindow(win.hwnd);
            this.enterFullscreen();
          },
          onMoveWindowToMonitor: (hwnd: string, monIdx: number) => {
            core.moveWindowToMonitor(hwnd, monIdx);
          },
          onOpenSendFiles: () => { this.onOpenSendFiles(); },
          onOpenSendPhotos: () => { this.onOpenSendPhotos(); },
          onOpenSendText: () => { this.onOpenSendText(); },
        })
      } else {
        Column() {
          this.fullscreenTopBar()

          if (this.notice.length > 0 || this.status.length > 0 || (this.connected && !this.hasPicture)) {
            Text(this.notice || this.status || this.s().sessionWaitingVideo)
              .fontColor('#D6DCE8')
              .fontSize(12.5)
              .maxLines(2)
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ left: 12, right: 12, top: 5, bottom: 5 })
              .backgroundColor('#B30E1018')
          }

          if (this.hintMessage().length > 0) {
            Text(this.hintMessage())
              .fontColor(DarkRcPalette.warnText)
              .fontSize(12)
              .maxLines(2)
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ left: 12, right: 12, top: 5, bottom: 5 })
              .backgroundColor('#33FFAA32')
          }

          Stack({ alignContent: Alignment.TopStart }) {
            Desktop({
              controller: this.surface,
              aspect: this.aspect,
              cursorX: this.cursorX,
              cursorY: this.cursorY,
              cursorHidden: this.cursorHidden,
              cursorUseId: this.cursorUseId,
              cursorRevision: this.cursorRevision,
              cursorBitmaps: this.cursorBitmaps,
              cursorMetas: this.cursorMetas,
              interactive: this.inputAllowed() && !this.showVirtualGamepad && !this.showVirtualKbm,
              touchMode: this.touchMode,
              nativeMultiTouch: this.nativeMultiTouch,
              relativeMouse: this.relativeMouse,
              feedbackPrefs: this.feedbackPrefs,
              isEn: this.isEn,
              imeOpen: this.showIme,
              onTapUp: () => { this.tapUp(); },
              onCancelImeTap: () => { this.autoIme.cancelTap(); },
              onInputReleased: () => {
                this.autoIme.cancelTap();
                if (this.modifiersHeld && !this.disposed) {
                  this.modifiersHeld = false;
                  this.keyboardRelease++;
                }
              },
              onToggleIme: () => { this.toggleIme(); },
            })

            if (this.pip) {
              Button(this.isEn ? 'Return from picture in picture' : '退出画中画')
                .margin(16).onClick(() => { this.preview.close(); })
            }
            if (this.micState >= 2) {
              Button(this.micState === 3 ? (this.isEn ? 'Mic live · Stop' : '麦克风传输中 · 停止') : (this.isEn ? 'Connecting mic · Cancel' : '正在连接麦克风 · 取消'))
                .id('stop-microphone').zIndex(5).height(40).fontSize(14).fontColor(Color.White)
                .backgroundColor('#C52236').margin({ left: 10, top: this.quality.showStatsHud ? 42 : 10 })
                .onClick(() => { this.stopMic(); })
            }
            if (this.quality.showStatsHud && this.connected) {
              Text(`${this.stats.fps} fps · ${(this.stats.kbps / 1000).toFixed(1)} Mbps · ${this.stats.rttMs} ms · ${this.stats.pathKind || '—'}`)
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor('#E6F5F5F7')
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .margin({ left: 8, top: 8 })
                .backgroundColor('#99000000')
                .borderRadius(8)
                .hitTestBehavior(HitTestMode.None)
            }

            if (this.showVirtualGamepad && this.inputAllowed()) {
              VirtualGamepadOverlay({
                onClose: () => { this.showVirtualGamepad = false; },
              })
            }

            if (this.showVirtualKbm) {
              VirtualKbmOverlay({
                active: this.inputAllowed() && !this.remoteLocked && !this.showIme,
                isEn: this.isEn,
                onClose: () => { this.showVirtualKbm = false; },
              })
            }
          }
          .layoutWeight(1)
          .width('100%')

          if (this.lowerHeight > 0 && !this.pip && !this.showIme) {
            Blank().height(this.hinge).width('100%').backgroundColor('#05060A')
            Column() {
              if (this.showKeyBar) {
                Scroll() {
                  this.keyboardPanel()
                }.width('100%').height('100%')
              } else if (this.inputAllowed() && !this.showVirtualKbm && !this.showVirtualGamepad) {
                FoldPad({
                  en: this.isEn, cursorX: this.cursorX, cursorY: this.cursorY,
                  relativeMouse: this.relativeMouse,
                  onDown: () => { this.autoIme.cancelTap(); }, onTapUp: () => { this.tapUp(); },
                })
              }
            }.height(this.lowerHeight).width('100%').backgroundColor('#11141C')
          } else if (this.showKeyBar && !this.pip) {
            this.keyboardPanel()
          }
        }
        .width('100%')
        .height('100%')
      }

      if (this.showControlCenter) {
        SessionControlCenter({
          pipAvailable: this.hasPicture && this.preview.supported() && !this.remoteLocked && !this.pip,
          onStartPip: () => { this.startPip(); },
          micState: this.micState,
          micAuthorizing: this.authorizing,
          onMic: () => { this.toggleMic(); },
          hostId: this.hostId,
          isEn: this.isEn,
          hostMac: this.hostMac,
          monitors: this.monitors,
          currentMonitor: this.currentMonitor,
          quality: this.quality,
          relayOnly: this.relayOnly,
          audio: this.audio,
          privacyScreen: this.privacyScreen,
          privacyAllowed: this.privacyAllowed,
          vdisplayPref: this.vdisplayPref,
          touchMode: this.touchMode,
          nativeMultiTouch: this.nativeMultiTouch,
          hostSupportsMultiTouch: this.hostSupportsMultiTouch,
          orientation: this.orientation,
          virtualGamepadOpen: this.showVirtualGamepad,
          virtualKbmOpen: this.showVirtualKbm,
          gamepadDriverStatus: this.gamepadDriverStatus,
          autoClipboardSync: this.autoClipboardSync,
          onClose: () => { this.showControlCenter = false; },
          onSelectMonitor: (index: number) => {
            core.release();
            core.monitor(index);
          },
          onQualityChange: (next: QualityPrefs) => { this.applyQuality(next); },
          onRelayOnlyChange: (enabled: boolean) => { this.onRelayOnlyChange(enabled); },
          onTouchModeChange: (mode: TouchMode) => { this.touchMode = mode; },
          onNativeMultiTouchChange: (enabled: boolean) => { this.nativeMultiTouch = enabled; },
          onOrientationChange: (orient: FullscreenOrientation) => {
            this.orientation = orient;
            this.applyOrientation(orient);
          },
          onToggleVirtualGamepad: () => {
            this.resetKeyboard();
            this.showVirtualKbm = false;
            this.showVirtualGamepad = !this.showVirtualGamepad;
            this.showControlCenter = false;
          },
          onToggleVirtualKbm: () => {
            this.resetKeyboard();
            this.showVirtualGamepad = false;
            this.showVirtualKbm = !this.showVirtualKbm;
            this.showControlCenter = false;
          },
          onAutoClipboardSyncChange: (enabled: boolean) => {
            this.clipDeduper.enabled = enabled;
            this.onAutoClipboardSyncChange(enabled);
          },
          onPushClipboardNow: () => { this.pushLocalClipboard(true); },
        })
      }

      if (this.remoteLocked && this.canRemoteUnlock && !this.unlockDismissed) {
        this.unlockModal()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#05060A')
    .onAreaChange((_old: Area, area: Area) => {
      this.areaHeight = Number(area.height);
      this.areaWidth = Number(area.width);
      this.areaY = Number(area.globalPosition.y);
      this.syncFold();
    })
  }
}
