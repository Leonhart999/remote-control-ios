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
import { Desktop } from './Desktop';
import { HubView } from './HubView';
import { KeyBar } from './KeyBar';
import { SessionControlCenter } from './SessionControlCenter';
import { VirtualGamepadOverlay } from './VirtualGamepadOverlay';
import { VirtualKbmOverlay } from './VirtualKbmOverlay';

@Component
export struct Session {
  hostId: string = '';
  hostName: string = '';
  @Prop @Watch('onVisibleChange') visible: boolean = true;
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
  @State private unlockRemember: boolean = true;
  @State private unlockAuto: boolean = false;

  @State private phoneSpec: PhoneDisplaySpec = { width: 1920, height: 1080, hz: 60 };

  private appIcons: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private windowThumbs: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private cursorBitmaps: Map<number, image.PixelMap> = new Map<number, image.PixelMap>();
  private cursorMetas: Map<number, CursorShapeMeta> = new Map<number, CursorShapeMeta>();
  private clipDeduper: ClipboardDeduper = new ClipboardDeduper();
  private latestStats: LiveStats = { fps: 0, kbps: 0, rttMs: 0, pathKind: '' };
  private autoUnlockAttempted: boolean = false;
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
    this.setKeepScreenOn(true);
    core.setWatchWindows(2);
    this.syncPolling();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    clearInterval(this.timer);
    clearTimeout(this.noticeTimer);
    clearTimeout(this.assetRevTimer);
    this.assetRevTimer = -1;
    core.setWatchWindows(0);
    this.setKeepScreenOn(false);
    this.applyOrientation('auto');
    this.releasePixelMaps();
    this.incomingClipboard = '';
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

  private releasePixelMaps(): void {
    this.appIcons.forEach((pm: image.PixelMap) => { pm.release().catch(() => {}); });
    this.appIcons.clear();
    this.windowThumbs.forEach((pm: image.PixelMap) => { pm.release().catch(() => {}); });
    this.windowThumbs.clear();
    this.cursorBitmaps.forEach((pm: image.PixelMap) => { pm.release().catch(() => {}); });
    this.cursorBitmaps.clear();
    this.cursorMetas.clear();
  }

  private onVisibleChange(): void {
    if (!this.visible) {
      core.release();
    } else if (this.connected && this.autoClipboardSync) {
      this.pushLocalClipboard(false);
    }
    this.syncPolling();
  }

  private syncPolling(): void {
    clearInterval(this.timer);
    this.timer = -1;
    if (!this.visible) return;
    this.refresh();
    this.timer = setInterval(() => { this.refresh(); }, 40);
  }

  private setKeepScreenOn(keepOn: boolean): void {
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) return;
      window.getLastWindow(context).then((win: window.Window) => {
        win.setWindowKeepScreenOn(keepOn).catch(() => {});
      }).catch(() => {});
    } catch {
      // Ignore unavailable window
    }
  }

  private applyOrientation(orient: FullscreenOrientation): void {
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) return;
      let target = window.Orientation.UNSPECIFIED;
      if (orient === 'landscape') target = window.Orientation.AUTO_ROTATION_LANDSCAPE;
      else if (orient === 'portrait') target = window.Orientation.AUTO_ROTATION_PORTRAIT;
      else if (this.viewMode === 'fullscreen') target = window.Orientation.AUTO_ROTATION;
      window.getLastWindow(context).then((win: window.Window) => {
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
    triggerHaptic(this.feedbackPrefs.uiHaptic, false);
    core.release();
    this.showControlCenter = false;
    this.showKeyBar = false;
    this.showIme = false;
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

  private async pushLocalClipboard(manual: boolean): Promise<void> {
    const text = await readLocalClipboardText();
    if (!text) return;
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
    const wasLocked = this.remoteLocked;
    if (this.remoteLocked !== locked) this.remoteLocked = locked;
    if (this.canRemoteUnlock !== canUnlock) this.canRemoteUnlock = canUnlock;
    if (!locked) {
      this.autoUnlockAttempted = false;
      if (this.unlockDismissed) this.unlockDismissed = false;
      return;
    }
    if (!wasLocked && this.unlockDismissed) {
      this.unlockDismissed = false;
    }
    if (canUnlock && !this.autoUnlockAttempted) {
      const context = this.getUIContext().getHostContext();
      if (context && this.hostId) {
        const saved = UnlockVault.get(context, this.hostId);
        if (saved && saved.autoUnlock && saved.secret) {
          this.autoUnlockAttempted = true;
          core.sendUnlock(saved.secret, saved.isPin, true);
        } else if (saved) {
          this.unlockIsPin = saved.isPin;
          this.unlockAuto = saved.autoUnlock;
        }
      }
    }
  }

  private submitUnlock(): void {
    const secret = this.unlockSecret;
    if (!secret) return;
    const context = this.getUIContext().getHostContext();
    if (context && this.hostId && this.unlockRemember) {
      UnlockVault.save(context, this.hostId, secret, this.unlockIsPin, this.unlockAuto);
    }
    core.sendUnlock(secret, this.unlockIsPin, false);
    this.unlockSecret = '';
  }

  private refresh(): void {
    const update = core.poll();
    if (!update) return;
    try {
      if (update.devices) this.lobbyChanged(update.devices);
      if (update.filePending) this.onFilePendingUpdate(update.filePending);
      if (update.fileTransfers) this.onFileTransfersUpdate(update.fileTransfers);

      if (update.state === 'error' || update.state === 'disconnected') {
        clearInterval(this.timer);
        this.close(update.message || this.s().sessionDisconnected);
        return;
      }
      if (this.hasPicture && !update.hasPicture) core.release();
      if (this.hasPicture !== update.hasPicture) {
        this.hasPicture = update.hasPicture;
      }

      if (update.state) {
        const nextConnected = update.state === 'connected';
        if (!nextConnected) core.release();
        if (this.connected !== nextConnected) {
          this.connected = nextConnected;
        }
        const nextStatus = update.message
          ? localizeNativeMessage(this.s(), update.message)
          : (nextConnected ? '' : update.state);
        if (this.status !== nextStatus) {
          this.status = nextStatus;
        }
      }

      if (update.width && update.height) {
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
          decodeRgbaPixelMap(shape.rgba, shape.width, shape.height).then((pm: image.PixelMap | null) => {
            if (!pm) return;
            if (this.disposed) {
              pm.release().catch(() => {});
              return;
            }
            const prev = this.cursorBitmaps.get(shape.id);
            if (prev) prev.release().catch(() => {});
            this.cursorBitmaps.set(shape.id, pm);
            this.cursorRevision += 1;
          });
        }
      }

      if (update.monitors) {
        this.monitors = parseMonitors(update.monitors);
        const nextMonitor = update.current ?? 0;
        if (this.currentMonitor !== nextMonitor) {
          this.currentMonitor = nextMonitor;
        }
      }
      if (update.windows) {
        const parsed = parseWindows(update.windows);
        const shown = this.windows.map((w: RunningWindowItem) => w.hwnd);
        this.windows = keepCardOrder(shown, parsed);
      }
      if (update.appIcons && update.appIcons.length > 0) {
        for (let i = 0; i < update.appIcons.length; i++) {
          const icon = update.appIcons[i];
          decodePngPixelMap(icon.png).then((pm: image.PixelMap | null) => {
            if (!pm) return;
            if (this.disposed) {
              pm.release().catch(() => {});
              return;
            }
            const prev = this.appIcons.get(icon.key);
            if (prev) prev.release().catch(() => {});
            this.appIcons.set(icon.key, pm);
            this.scheduleAssetRevision();
          });
        }
      }
      if (update.windowThumbs && update.windowThumbs.length > 0) {
        for (let i = 0; i < update.windowThumbs.length; i++) {
          const thumb = update.windowThumbs[i];
          decodePngPixelMap(thumb.png).then((pm: image.PixelMap | null) => {
            if (!pm) return;
            if (this.disposed) {
              pm.release().catch(() => {});
              return;
            }
            const prev = this.windowThumbs.get(thumb.hwnd);
            if (prev) prev.release().catch(() => {});
            this.windowThumbs.set(thumb.hwnd, pm);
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
      if (update.unlockResult) {
        if (update.unlockResult.ok) {
          this.showNotice(this.s().unlockSuccess);
        } else {
          this.showNotice(this.s().unlockFailed);
        }
      }

      if (update.clipboard) {
        const key = `txt:${update.clipboard}`;
        if (this.autoClipboardSync && this.clipDeduper.shouldAcceptRemote(key)) {
          writeLocalClipboardText(update.clipboard);
        } else if (!this.autoClipboardSync && this.incomingClipboard !== update.clipboard) {
          this.incomingClipboard = update.clipboard;
        }
      }
      if (update.clipboardImage && update.clipboardImage.byteLength > 0 && this.autoClipboardSync) {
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
      .onClick(() => { this.close(''); })
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .backgroundColor('#CC12141C')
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
        .onClick(() => { this.unlockDismissed = true; })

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
          .onClick(() => { this.unlockDismissed = true; })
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
          .enabled(this.unlockSecret.length > 0)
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
          onDisconnect: () => { this.close(''); },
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
              aspect: this.aspect,
              cursorX: this.cursorX,
              cursorY: this.cursorY,
              cursorHidden: this.cursorHidden,
              cursorUseId: this.cursorUseId,
              cursorRevision: this.cursorRevision,
              cursorBitmaps: this.cursorBitmaps,
              cursorMetas: this.cursorMetas,
              interactive: this.connected && this.hasPicture && !this.showVirtualGamepad && !this.showVirtualKbm,
              touchMode: this.touchMode,
              nativeMultiTouch: this.nativeMultiTouch,
              relativeMouse: this.relativeMouse,
              feedbackPrefs: this.feedbackPrefs,
              isEn: this.isEn,
              onToggleIme: () => {
                this.showKeyBar = true;
                this.showIme = !this.showIme;
              },
            })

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

            if (this.showVirtualGamepad) {
              VirtualGamepadOverlay({
                onClose: () => { this.showVirtualGamepad = false; },
              })
            }

            if (this.showVirtualKbm) {
              VirtualKbmOverlay({
                isEn: this.isEn,
                onClose: () => { this.showVirtualKbm = false; },
              })
            }
          }
          .layoutWeight(1)
          .width('100%')

          if (this.showKeyBar) {
            KeyBar({
              isEn: this.isEn,
              hostMac: this.hostMac,
              connected: this.connected,
              hasPicture: this.hasPicture,
              showIme: this.showIme,
              onToggleIme: () => { this.showIme = !this.showIme; },
              onHaptic: () => { triggerHaptic(this.feedbackPrefs.keyboardWheelHaptic, false); },
            })
          }
        }
        .width('100%')
        .height('100%')
      }

      if (this.showControlCenter) {
        SessionControlCenter({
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
            this.showVirtualKbm = false;
            this.showVirtualGamepad = !this.showVirtualGamepad;
            this.showControlCenter = false;
          },
          onToggleVirtualKbm: () => {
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
  }
}
