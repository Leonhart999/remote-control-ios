import { MobileUiStrings as Texts } from './MobileUiSpec';
import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { customScan, detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { LiquidSheetButton, RcSymbols } from './DesignSystem';
import { MotionParams, MotionTransitions, SCALE_PRESS_BUTTON } from './Motion';
import { extractValidRcCode } from './QrCodeExtract';
import { easyTierRooms } from '../state/RcAppStore';
import type { EasyTierRoom } from '../model/Models';
import { DarkRcPalette, RcPalette, RcRadii } from './Theme';

enum ScanVisualState {
  Idle = 0,
  Locked = 1,
  Invalid = 2,
}

enum ScanHintKind {
  Align = 0,
  Recognized = 1,
  NoQrInPhoto = 2,
  InvalidCode = 3,
}

const SYMBOL_FLASH_ON: Resource = $r('sys.symbol.flashlight_on');
const SYMBOL_FLASH_OFF: Resource = $r('sys.symbol.flashlight_off');
const SYMBOL_PHOTO: Resource = $r('sys.symbol.picture');
const CAMERA_PERMISSION: Permissions = 'ohos.permission.CAMERA';

function appendRoundedRectSubpath(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  radius: number,
): void {
  const r: number = Math.max(0, Math.min(radius, Math.min(w, h) / 2));
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  if (r > 0) {
    ctx.arc(x + w - r, y + r, r, -Math.PI / 2, 0, false);
  }
  ctx.lineTo(x + w, y + h - r);
  if (r > 0) {
    ctx.arc(x + w - r, y + h - r, r, 0, Math.PI / 2, false);
  }
  ctx.lineTo(x + r, y + h);
  if (r > 0) {
    ctx.arc(x + r, y + h - r, r, Math.PI / 2, Math.PI, false);
  }
  ctx.lineTo(x, y + r);
  if (r > 0) {
    ctx.arc(x + r, y + r, r, Math.PI, Math.PI * 1.5, false);
  }
  ctx.closePath();
}

@ComponentV2
export struct QrScannerScreen {
  @Param open: boolean = true;
  @Param useInlinePaste: boolean = false;
  @Event onDecodedCode: (code: string, room: EasyTierRoom | null) => void = () => {};
  @Event onSwitchToPaste: () => void = () => {};
  @Event onClose: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private hasCameraPerm: boolean = false;
  @Local private torchOn: boolean = false;
  @Local private hasTorch: boolean = true;
  @Local private scanState: ScanVisualState = ScanVisualState.Idle;
  @Local private hintKind: ScanHintKind = ScanHintKind.Align;
  @Local private shakeOffsetVp: number = 0;
  @Local private closePressed: boolean = false;
  @Local private torchPressed: boolean = false;
  @Local private grantPressed: boolean = false;
  @Local private photoPressed: boolean = false;
  @Local private pastePressed: boolean = false;
  @Local private showInlinePasteModal: boolean = false;
  @Local private manualInput: string = '';

  private env: WindowEnvStore = windowEnv;
  private xComponentController: XComponentController = new XComponentController();
  private maskSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private maskCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.maskSettings);
  private maskReady: boolean = false;
  private vfSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private vfCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.vfSettings);
  private vfReady: boolean = false;
  private beamSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private beamCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.beamSettings);
  private beamReady: boolean = false;

  private closing: boolean = false;
  private cameraInitialized: boolean = false;
  private cameraRunning: boolean = false;
  private requestedPermOnce: boolean = false;
  private surfaceId: string = '';
  private lastBadRaw: string = '';
  private lastBadAtMs: number = 0;
  private decodeTimer: number = -1;
  private invalidTimer: number = -1;
  private shakeTimers: Array<number> = [];
  private beamTimer: number = -1;
  private beamStartMs: number = 0;
  private systemScanBusy: boolean = false;

  @Computed
  get palette(): RcPalette {
    return DarkRcPalette;
  }

  @Computed
  get isLandscape(): boolean {
    return this.env.windowWidthVp > this.env.windowHeightVp;
  }

  @Computed
  get vfSizeVp(): number {
    return this.isLandscape ? 196 : 234;
  }

  @Computed
  get vfCornerVp(): number {
    return this.isLandscape ? 24 : 28;
  }

  @Computed
  get vfCenterShiftVp(): number {
    return this.isLandscape ? 0 : -26;
  }

  @Computed
  get hintMessage(): string {
    switch (this.hintKind) {
      case ScanHintKind.Recognized:
        return Texts.scannerScannerRecognized(this.env.isChinese);
      case ScanHintKind.NoQrInPhoto:
        return Texts.scannerScannerNoQrInPhoto(this.env.isChinese);
      case ScanHintKind.InvalidCode:
        return Texts.scannerScannerInvalidCode(this.env.isChinese);
      default:
        return Texts.scannerScannerAlignHint(this.env.isChinese);
    }
  }

  @Computed
  get pillBg(): string {
    switch (this.scanState) {
      case ScanVisualState.Locked:
        return '#C718482A';
      case ScanVisualState.Invalid:
        return '#D14E340E';
      default:
        return '#A8181C26';
    }
  }

  @Computed
  get pillBorder(): string {
    switch (this.scanState) {
      case ScanVisualState.Locked:
        return '#7334C759';
      case ScanVisualState.Invalid:
        return '#73FFB340';
      default:
        return '#2EFFFFFF';
    }
  }

  @Computed
  get pillFg(): string {
    switch (this.scanState) {
      case ScanVisualState.Locked:
        return '#FFA7F3D0';
      case ScanVisualState.Invalid:
        return '#FFFDE68A';
      default:
        return '#EBFFFFFF';
    }
  }

  aboutToAppear(): void {
    if (this.open) {
      this.activateScanner();
    }
  }

  aboutToDisappear(): void {
    this.teardownScanner();
  }

  @Monitor('open')
  onOpenChanged(): void {
    if (this.open) {
      this.activateScanner();
    } else {
      this.teardownScanner();
    }
  }

  @Monitor('scanState', 'shakeOffsetVp', 'isLandscape')
  onVisualStateChanged(): void {
    this.drawMask();
    this.drawViewfinder();
    if (this.scanState === ScanVisualState.Locked) {
      this.stopBeamLoop();
    } else if (this.hasCameraPerm && this.open) {
      this.startBeamLoop();
    }
  }

  private activateScanner(): void {
    this.closing = false;
    this.scanState = ScanVisualState.Idle;
    this.hintKind = ScanHintKind.Align;
    this.shakeOffsetVp = 0;
    this.showInlinePasteModal = false;
    this.manualInput = '';
    this.torchOn = false;
    this.hasCameraPerm = this.checkCameraPermission();
    if (this.hasCameraPerm) {
      this.startBeamLoop();
    } else if (!this.requestedPermOnce) {
      this.requestedPermOnce = true;
      this.requestCameraPermission(false);
    }
  }

  private teardownScanner(): void {
    this.closing = true;
    this.clearTimers();
    this.stopBeamLoop();
    this.stopAndReleaseCustomScan();
    this.requestedPermOnce = false;
    this.torchOn = false;
    this.showInlinePasteModal = false;
  }

  private dismiss(action: () => void): void {
    if (this.closing) {
      return;
    }
    this.closing = true;
    this.clearTimers();
    this.stopBeamLoop();
    this.stopAndReleaseCustomScan();
    action();
  }

  private clearTimers(): void {
    if (this.decodeTimer >= 0) {
      clearTimeout(this.decodeTimer);
      this.decodeTimer = -1;
    }
    if (this.invalidTimer >= 0) {
      clearTimeout(this.invalidTimer);
      this.invalidTimer = -1;
    }
    for (let i = 0; i < this.shakeTimers.length; i++) {
      clearTimeout(this.shakeTimers[i]);
    }
    this.shakeTimers = [];
  }

  private checkCameraPermission(): boolean {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION,
      );
      const tokenId: number = info.appInfo.accessTokenId;
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const status: abilityAccessCtrl.GrantStatus = atManager.checkAccessTokenSync(tokenId, CAMERA_PERMISSION);
      return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch {
      return false;
    }
  }

  private async requestCameraPermission(fallbackToSystemScan: boolean): Promise<void> {
    const hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (hostContext === undefined) {
      return;
    }
    let granted: boolean = this.checkCameraPermission();
    if (!granted) {
      try {
        const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
        const result = await atManager.requestPermissionsFromUser(hostContext, [CAMERA_PERMISSION]);
        granted = result.authResults.length > 0 && result.authResults[0] === 0;
      } catch {
        granted = false;
      }
    }
    if (this.closing) {
      return;
    }
    this.hasCameraPerm = granted;
    if (granted) {
      this.startBeamLoop();
    } else if (fallbackToSystemScan) {
      await this.launchSystemScanFallback();
    }
  }

  private async launchSystemScanFallback(): Promise<void> {
    if (this.systemScanBusy || this.closing) {
      return;
    }
    this.systemScanBusy = true;
    try {
      const hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (hostContext === undefined) {
        return;
      }
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true,
      };
      const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(hostContext, options);
      if (this.closing) {
        return;
      }
      this.handleQrCandidate(result.originalValue, false);
    } catch {
      if (!this.closing) {
        this.dismiss(() => this.onClose());
      }
    } finally {
      this.systemScanBusy = false;
    }
  }

  private onCameraSurfaceReady(): void {
    if (this.closing || !this.hasCameraPerm) {
      return;
    }
    try {
      this.surfaceId = this.xComponentController.getXComponentSurfaceId();
    } catch {
      return;
    }
    if (this.surfaceId.length === 0) {
      return;
    }
    this.startCustomScan();
  }

  private startCustomScan(): void {
    if (this.closing || this.cameraRunning || this.surfaceId.length === 0) {
      return;
    }
    try {
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: false,
      };
      if (!this.cameraInitialized) {
        customScan.init(options);
        this.cameraInitialized = true;
      }
      const viewControl: customScan.ViewControl = {
        width: Math.max(320, Math.round(this.env.windowWidthVp)),
        height: Math.max(320, Math.round(this.env.windowHeightVp)),
        surfaceId: this.surfaceId,
      };
      this.cameraRunning = true;
      customScan.start(
        viewControl,
        (err: BusinessError, data: Array<scanBarcode.ScanResult>) => {
          if (this.closing || this.scanState === ScanVisualState.Locked) {
            return;
          }
          if (err !== undefined && err !== null && err.code !== 0) {
            return;
          }
          if (data !== undefined && data.length > 0) {
            const first: scanBarcode.ScanResult = data[0];
            this.handleQrCandidate(first.originalValue, false);
          }
        },
      );
      this.startBeamLoop();
    } catch {
      this.cameraRunning = false;
      this.hasCameraPerm = false;
    }
  }

  private stopAndReleaseCustomScan(): void {
    if (this.cameraRunning) {
      try {
        if (this.torchOn) {
          customScan.closeFlashLight();
        }
      } catch {
        // Ignore flashlight shutdown errors.
      }
      this.cameraRunning = false;
      try {
        customScan.stop().then(() => {
          if (this.cameraInitialized) {
            this.cameraInitialized = false;
            customScan.release().catch(() => {});
          }
        }).catch(() => {
          if (this.cameraInitialized) {
            this.cameraInitialized = false;
            customScan.release().catch(() => {});
          }
        });
      } catch {
        // Ignore stop errors.
      }
    } else if (this.cameraInitialized) {
      this.cameraInitialized = false;
      try {
        customScan.release().catch(() => {});
      } catch {
        // Ignore release errors.
      }
    }
  }

  private toggleTorch(): void {
    if (!this.cameraRunning) {
      return;
    }
    const next: boolean = !this.torchOn;
    try {
      if (next) {
        customScan.openFlashLight();
      } else {
        customScan.closeFlashLight();
      }
      this.torchOn = next;
    } catch {
      this.hasTorch = false;
      this.torchOn = false;
    }
  }

  private handleQrCandidate(rawText: string | null | undefined, fromAlbum: boolean): void {
    if (this.closing || this.scanState === ScanVisualState.Locked) {
      return;
    }
    let room: EasyTierRoom | null = null;
    const valid = extractValidRcCode(rawText, (code: string): boolean => {
      room = easyTierRooms.decode(code);
      return room !== null;
    });
    if (valid !== null) {
      if (this.invalidTimer >= 0) {
        clearTimeout(this.invalidTimer);
        this.invalidTimer = -1;
      }
      this.scanState = ScanVisualState.Locked;
      this.hintKind = ScanHintKind.Recognized;
      this.shakeOffsetVp = 0;
      this.onHaptic();
      if (this.decodeTimer >= 0) {
        clearTimeout(this.decodeTimer);
      }
      this.decodeTimer = setTimeout(() => {
        this.decodeTimer = -1;
        if (!this.closing) {
          this.dismiss(() => this.onDecodedCode(valid, room));
        }
      }, 220);
      return;
    }

    const normalizedRaw: string = rawText !== null && rawText !== undefined ? rawText : '';
    const now: number = Date.now();
    if (!fromAlbum && normalizedRaw === this.lastBadRaw && now - this.lastBadAtMs < 2200) {
      this.scheduleRescan();
      return;
    }
    this.lastBadRaw = normalizedRaw;
    this.lastBadAtMs = now;
    this.scanState = ScanVisualState.Invalid;
    this.hintKind = fromAlbum && normalizedRaw.trim().length === 0
      ? ScanHintKind.NoQrInPhoto
      : ScanHintKind.InvalidCode;
    this.onHaptic();
    this.triggerShake();

    if (this.invalidTimer >= 0) {
      clearTimeout(this.invalidTimer);
    }
    this.invalidTimer = setTimeout(() => {
      this.invalidTimer = -1;
      if (!this.closing && this.scanState === ScanVisualState.Invalid) {
        this.scanState = ScanVisualState.Idle;
        this.hintKind = ScanHintKind.Align;
        this.scheduleRescan();
      }
    }, 1900);
  }

  private scheduleRescan(): void {
    if (!this.cameraRunning || this.closing || this.scanState === ScanVisualState.Locked) {
      return;
    }
    try {
      customScan.rescan();
    } catch {
      // Ignore rescan error if camera paused.
    }
  }

  private triggerShake(): void {
    for (let i = 0; i < this.shakeTimers.length; i++) {
      clearTimeout(this.shakeTimers[i]);
    }
    this.shakeTimers = [];
    const step = (target: number, duration: number): void => {
      try {
        this.getUIContext().animateTo({ duration: duration, curve: Curve.FastOutSlowIn }, () => {
          this.shakeOffsetVp = target;
        });
      } catch {
        this.shakeOffsetVp = target;
      }
    };
    this.shakeOffsetVp = 0;
    step(-14, 55);
    this.shakeTimers.push(setTimeout(() => step(14, 80), 55));
    this.shakeTimers.push(setTimeout(() => step(-7, 65), 135));
    this.shakeTimers.push(setTimeout(() => step(0, 55), 200));
  }

  private async pickFromPhotos(): Promise<void> {
    if (this.closing || this.scanState === ScanVisualState.Locked) {
      return;
    }
    try {
      const picker = new photoAccessHelper.PhotoViewPicker();
      const opts = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = 1;
      const result: photoAccessHelper.PhotoSelectResult = await picker.select(opts);
      if (this.closing || result.photoUris.length === 0) {
        return;
      }
      const uri: string = result.photoUris[0];
      const inputImage: detectBarcode.InputImage = { uri: uri };
      const scanOpts: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: false,
      };
      const results: Array<scanBarcode.ScanResult> = await detectBarcode.decode(inputImage, scanOpts);
      if (this.closing) {
        return;
      }
      const raw: string | undefined = results.length > 0 ? results[0].originalValue : undefined;
      this.handleQrCandidate(raw, true);
    } catch {
      if (!this.closing) {
        this.handleQrCandidate(undefined, true);
      }
    }
  }

  private async pasteFromClipboardInline(): Promise<void> {
    try {
      const sysBoard = pasteboard.getSystemPasteboard();
      const data = await sysBoard.getData();
      const text = data.getPrimaryText();
      if (text !== undefined && text.trim().length > 0) {
        this.manualInput = text.trim();
        this.handleQrCandidate(this.manualInput, false);
      }
    } catch {
      // Clipboard unavailable.
    }
  }

  private submitInlineManual(): void {
    this.handleQrCandidate(this.manualInput, false);
  }

  private startBeamLoop(): void {
    if (this.beamTimer >= 0 || this.scanState === ScanVisualState.Locked) {
      return;
    }
    this.beamStartMs = Date.now();
    this.beamTimer = setInterval(() => {
      this.drawBeam();
    }, 33);
  }

  private stopBeamLoop(): void {
    if (this.beamTimer >= 0) {
      clearInterval(this.beamTimer);
      this.beamTimer = -1;
    }
    if (this.beamReady) {
      const w: number = this.beamCtx.width;
      const h: number = this.beamCtx.height;
      if (w > 0 && h > 0) {
        this.beamCtx.clearRect(0, 0, w, h);
      }
    }
  }

  private drawMask(): void {
    if (!this.maskReady) {
      return;
    }
    const w: number = this.maskCtx.width;
    const h: number = this.maskCtx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.maskCtx;
    ctx.clearRect(0, 0, w, h);
    const scale: number = this.scanState === ScanVisualState.Locked ? 0.91 : 1.0;
    const side: number = this.vfSizeVp * scale;
    const r: number = this.vfCornerVp * scale;
    const left: number = (w - side) * 0.5 + this.shakeOffsetVp;
    const top: number = (h - side) * 0.5 + this.vfCenterShiftVp;

    ctx.beginPath();
    ctx.rect(0, 0, w, h);
    appendRoundedRectSubpath(ctx, left, top, side, side, r);
    ctx.fillStyle = 'rgba(5, 7, 12, 0.57)';
    ctx.fill('evenodd');
  }

  private drawViewfinder(): void {
    if (!this.vfReady) {
      return;
    }
    const w: number = this.vfCtx.width;
    const h: number = this.vfCtx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.vfCtx;
    ctx.clearRect(0, 0, w, h);

    const r: number = this.vfCornerVp;
    const arm: number = 30;
    const inset: number = 2;
    const rw: number = w - inset * 2;
    const rh: number = h - inset * 2;

    // Subtle inner glass frame
    ctx.beginPath();
    appendRoundedRectSubpath(ctx, inset, inset, rw, rh, r);
    ctx.strokeStyle = this.scanState === ScanVisualState.Locked
      ? '#30D158'
      : (this.scanState === ScanVisualState.Invalid ? '#FFB340' : 'rgba(255, 255, 255, 0.18)');
    ctx.lineWidth = this.scanState === ScanVisualState.Idle ? 1.0 : 2.0;
    ctx.stroke();

    // 4 rounded L-brackets
    ctx.strokeStyle = this.scanState === ScanVisualState.Locked
      ? '#30D158'
      : (this.scanState === ScanVisualState.Invalid ? '#FFB340' : 'rgba(255, 255, 255, 0.94)');
    ctx.lineWidth = 3.5;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';

    const x0: number = inset;
    const y0: number = inset;
    const x1: number = w - inset;
    const y1: number = h - inset;

    ctx.beginPath();
    // Top-left
    ctx.moveTo(x0, y0 + arm);
    ctx.lineTo(x0, y0 + r);
    ctx.arc(x0 + r, y0 + r, r, Math.PI, Math.PI * 1.5, false);
    ctx.lineTo(x0 + arm, y0);
    // Top-right
    ctx.moveTo(x1 - arm, y0);
    ctx.lineTo(x1 - r, y0);
    ctx.arc(x1 - r, y0 + r, r, -Math.PI / 2, 0, false);
    ctx.lineTo(x1, y0 + arm);
    // Bottom-left
    ctx.moveTo(x0, y1 - arm);
    ctx.lineTo(x0, y1 - r);
    ctx.arc(x0 + r, y1 - r, r, Math.PI, Math.PI * 0.5, true);
    ctx.lineTo(x0 + arm, y1);
    // Bottom-right
    ctx.moveTo(x1 - arm, y1);
    ctx.lineTo(x1 - r, y1);
    ctx.arc(x1 - r, y1 - r, r, Math.PI * 0.5, 0, true);
    ctx.lineTo(x1, y1 - arm);
    ctx.stroke();
  }

  private drawBeam(): void {
    if (!this.beamReady || this.scanState === ScanVisualState.Locked) {
      return;
    }
    const w: number = this.beamCtx.width;
    const h: number = this.beamCtx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.beamCtx;
    ctx.clearRect(0, 0, w, h);

    const elapsed: number = (Date.now() - this.beamStartMs) % 2300;
    const tRaw: number = elapsed / 2300;
    // Smooth ease-in-out
    const progress: number = tRaw < 0.5
      ? 2 * tRaw * tRaw
      : 1 - Math.pow(-2 * tRaw + 2, 2) / 2;

    const padX: number = 16;
    const padY: number = 18;
    const beamW: number = Math.max(0, w - padX * 2);
    const travelH: number = Math.max(0, h - padY * 2);
    if (beamW <= 0 || travelH <= 0) {
      return;
    }
    let edgeAlpha: number = 1.0;
    if (progress < 0.12) {
      edgeAlpha = progress / 0.12;
    } else if (progress > 0.88) {
      edgeAlpha = (1.0 - progress) / 0.12;
    }
    edgeAlpha = Math.max(0, Math.min(1, edgeAlpha));
    if (edgeAlpha <= 0) {
      return;
    }

    const y: number = padY + travelH * progress;
    ctx.save();
    ctx.globalAlpha = edgeAlpha;

    const haloGrad: CanvasGradient = ctx.createLinearGradient(padX, 0, w - padX, 0);
    haloGrad.addColorStop(0.0, 'rgba(56, 189, 248, 0.0)');
    haloGrad.addColorStop(0.25, 'rgba(56, 189, 248, 0.38)');
    haloGrad.addColorStop(0.5, 'rgba(255, 255, 255, 0.55)');
    haloGrad.addColorStop(0.75, 'rgba(56, 189, 248, 0.38)');
    haloGrad.addColorStop(1.0, 'rgba(56, 189, 248, 0.0)');
    ctx.fillStyle = haloGrad;
    ctx.fillRect(padX, y - 5, beamW, 10);

    const coreGrad: CanvasGradient = ctx.createLinearGradient(padX, 0, w - padX, 0);
    coreGrad.addColorStop(0.0, 'rgba(110, 210, 255, 0.0)');
    coreGrad.addColorStop(0.25, 'rgba(110, 210, 255, 0.95)');
    coreGrad.addColorStop(0.5, 'rgba(255, 255, 255, 1.0)');
    coreGrad.addColorStop(0.75, 'rgba(110, 210, 255, 0.95)');
    coreGrad.addColorStop(1.0, 'rgba(110, 210, 255, 0.0)');
    ctx.fillStyle = coreGrad;
    ctx.fillRect(padX, y - 1, beamW, 2);

    ctx.restore();
  }

  @Builder
  private buildScannerDockPill(
    label: string,
    symbol: Resource,
    fullWidth: boolean,
    pressed: boolean,
    onTouchChange: (isDown: boolean) => void,
    onAction: () => void,
  ): void {
    Row({ space: 7 }) {
      SymbolGlyph(symbol)
        .fontSize(16)
        .fontColor(['#FFFFFFFF'])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .hitTestBehavior(HitTestMode.None)
      Text(label)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFFFF')
        .maxLines(1)
        .hitTestBehavior(HitTestMode.None)
    }
    .constraintSize({ minWidth: fullWidth ? 132 : 0 })
    .height(38)
    .padding({ left: 15, right: 15 })
    .borderRadius(19)
    .clip(true)
    .backgroundColor('#1AFFFFFF')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .scale({
      x: pressed ? 0.95 : 1.0,
      y: pressed ? 0.95 : 1.0,
    })
    .animation(MotionParams.liquidPress(pressed))
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        onTouchChange(true);
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        onTouchChange(false);
      }
    })
    .onClick(() => {
      this.onHaptic();
      onAction();
    })
  }

  @Builder
  private buildTopBar(): void {
    Row() {
      // Left: 38vp dark-glass Close button
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(RcSymbols.CLOSE)
          .fontSize(19)
          .fontColor(['#FFFFFFFF'])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .hitTestBehavior(HitTestMode.None)
      }
      .width(38)
      .height(38)
      .borderRadius(19)
      .clip(true)
      .backgroundColor('#9E1C202A')
      .border({ width: 0.8, color: '#33FFFFFF', radius: 19 })
      .shadow({ radius: 12, color: '#8C000000', offsetX: 0, offsetY: 2 })
      .accessibilityText(Texts.commonClose(this.env.isChinese))
      .scale({
        x: this.closePressed ? SCALE_PRESS_BUTTON : 1.0,
        y: this.closePressed ? SCALE_PRESS_BUTTON : 1.0,
      })
      .animation(MotionParams.liquidPress(this.closePressed))
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.closePressed = true;
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.closePressed = false;
        }
      })
      .onClick(() => {
        this.onHaptic();
        this.dismiss(() => this.onClose());
      })

      Text(Texts.scannerScannerTitle(this.env.isChinese))
        .fontSize(16.5)
        .fontWeight(600)
        .fontColor('#FFFFFFFF')
        .letterSpacing(-0.2)
        .textAlign(TextAlign.Center)
        .layoutWeight(1)

      // Right: 38vp dark-glass Torch button (or symmetric 38vp spacer)
      if (this.hasCameraPerm && this.hasTorch) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.torchOn ? SYMBOL_FLASH_ON : SYMBOL_FLASH_OFF)
            .fontSize(18)
            .fontColor([this.torchOn ? '#FF16181E' : '#FFFFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
            .hitTestBehavior(HitTestMode.None)
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .clip(true)
        .backgroundColor(this.torchOn ? '#E0FFD60A' : '#9E1C202A')
        .border({ width: 0.8, color: this.torchOn ? '#66FFFFFF' : '#33FFFFFF', radius: 19 })
        .shadow({ radius: 12, color: '#8C000000', offsetX: 0, offsetY: 2 })
        .accessibilityText(Texts.scannerScannerTorch(this.env.isChinese))
        .scale({
          x: this.torchPressed ? SCALE_PRESS_BUTTON : 1.0,
          y: this.torchPressed ? SCALE_PRESS_BUTTON : 1.0,
        })
        .animation(MotionParams.liquidPress(this.torchPressed))
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.torchPressed = true;
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.torchPressed = false;
          }
        })
        .onClick(() => {
          this.onHaptic();
          this.toggleTorch();
        })
      } else {
        Column().width(38).height(38)
      }
    }
    .width('100%')
    .padding({
      left: this.env.safeLeft + 16,
      right: this.env.safeRight + 16,
      top: this.env.safeTop + 12,
      bottom: 12,
    })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private buildActionDock(): void {
    Column() {
      if (this.isLandscape) {
        Column({ space: 8 }) {
          this.buildScannerDockPill(
            Texts.scannerScannerPhotoPicker(this.env.isChinese),
            SYMBOL_PHOTO,
            true,
            this.photoPressed,
            (down: boolean) => {
              this.photoPressed = down;
            },
            () => {
              this.pickFromPhotos();
            },
          )
          this.buildScannerDockPill(
            Texts.scannerScannerSwitchPaste(this.env.isChinese),
            RcSymbols.KEYBOARD,
            true,
            this.pastePressed,
            (down: boolean) => {
              this.pastePressed = down;
            },
            () => {
              if (this.useInlinePaste) {
                this.showInlinePasteModal = true;
              } else {
                this.dismiss(() => this.onSwitchToPaste());
              }
            },
          )
        }
        .alignItems(HorizontalAlign.Center)
      } else {
        Row({ space: 10 }) {
          this.buildScannerDockPill(
            Texts.scannerScannerPhotoPicker(this.env.isChinese),
            SYMBOL_PHOTO,
            false,
            this.photoPressed,
            (down: boolean) => {
              this.photoPressed = down;
            },
            () => {
              this.pickFromPhotos();
            },
          )
          this.buildScannerDockPill(
            Texts.scannerScannerSwitchPaste(this.env.isChinese),
            RcSymbols.KEYBOARD,
            false,
            this.pastePressed,
            (down: boolean) => {
              this.pastePressed = down;
            },
            () => {
              if (this.useInlinePaste) {
                this.showInlinePasteModal = true;
              } else {
                this.dismiss(() => this.onSwitchToPaste());
              }
            },
          )
        }
        .alignItems(VerticalAlign.Center)
      }
    }
    .padding({ left: 10, right: 10, top: 7, bottom: 7 })
    .borderRadius(this.isLandscape ? 20 : 26)
    .clip(true)
    .backgroundColor('#AD1A1E28')
    .border({ width: 0.8, color: '#2EFFFFFF', radius: this.isLandscape ? 20 : 26 })
    .shadow({ radius: 20, color: '#A6000000', offsetX: 0, offsetY: 6 })
    .margin(
      this.isLandscape
        ? { right: this.env.safeRight + 20 }
        : { bottom: this.env.safeBottom + 28 },
    )
  }

  @Builder
  private buildInlinePasteOverlay(): void {
    if (this.useInlinePaste && this.showInlinePasteModal) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#8F000000')
        .transition(MotionTransitions.fade(180))
        .onClick(() => {
          this.showInlinePasteModal = false;
        })

      Stack({ alignContent: Alignment.Bottom }) {
        Column({ space: 12 }) {
          Row() {
            Text(Texts.scannerScannerSwitchPaste(this.env.isChinese))
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.label)
              .layoutWeight(1)
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(RcSymbols.CLOSE)
                .fontSize(14)
                .fontColor([this.palette.label2])
                .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                .hitTestBehavior(HitTestMode.None)
            }
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.palette.bgField)
            .onClick(() => {
              this.onHaptic();
              this.showInlinePasteModal = false;
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          TextInput({
            text: this.manualInput,
            placeholder: Texts.devicesPastePlaceholder(this.env.isChinese),
          })
            .id('rcQrManualInput')
            .fontSize(14.5)
            .fontColor(this.palette.label)
            .placeholderColor(this.palette.label3)
            .caretColor(this.palette.accent)
            .backgroundColor('#1EFFFFFF')
            .borderRadius(14)
            .border({ width: 0.8, color: '#2EFFFFFF', radius: 14 })
            .height(46)
            .width('100%')
            .onChange((val: string) => {
              this.manualInput = val;
              if (this.scanState === ScanVisualState.Invalid) {
                this.scanState = ScanVisualState.Idle;
                this.hintKind = ScanHintKind.Align;
              }
            })
            .onSubmit(() => {
              this.submitInlineManual();
            })

          Row({ space: 10 }) {
            Column() {
              PasteButton({
                icon: PasteIconStyle.LINES,
                text: PasteDescription.PASTE,
                buttonType: ButtonType.Normal,
              })
                .width('100%')
                .height(46)
                .borderRadius(RcRadii.button)
                .backgroundColor(this.palette.bgField)
                .fontColor(this.palette.label)
                .iconColor(this.palette.label)
                .fontSize(15)
                .iconSize(16)
                .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                  if (result === PasteButtonOnClickResult.SUCCESS) {
                    this.onHaptic();
                    this.pasteFromClipboardInline();
                  }
                })
            }
            .layoutWeight(1)

            Column() {
              LiquidSheetButton({
                text: Texts.devicesBtnAdd(this.env.isChinese),
                primary: true,
                isEnabled: this.manualInput.trim().length > 0,
                darkOverlay: true,
                onAction: () => {
                  this.submitInlineManual();
                },
                onHaptic: () => this.onHaptic(),
              })
            }
            .layoutWeight(1)
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: 460 })
        .padding(18)
        .borderRadius(26)
        .backgroundColor('#E6161822')
        .border({ width: 0.9, color: '#33FFFFFF', radius: 26 })
        .margin({
          left: 12 + this.env.safeLeft,
          right: 12 + this.env.safeRight,
          bottom: this.env.safeBottom + 14,
        })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
      .transition(MotionTransitions.sheet())
    }
  }

  build() {
    if (this.open) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.hasCameraPerm) {
          // Live embedded camera preview via ScanKit customScan + XComponent
          XComponent({
            id: 'rcQrScannerXComponent',
            type: XComponentType.SURFACE,
            controller: this.xComponentController,
          })
            .onLoad(() => {
              this.onCameraSurfaceReady();
            })
            .width('100%')
            .height('100%')

          // Translucent dark surround with crisp rounded cutout
          Canvas(this.maskCtx)
            .width('100%')
            .height('100%')
            .hitTestBehavior(HitTestMode.None)
            .focusable(false)
            .onReady(() => {
              this.maskReady = true;
              this.drawMask();
            })
            .onAreaChange(() => {
              this.drawMask();
            })

          // Viewfinder brackets, cyan scan beam, and green lock-on badge
          Stack({ alignContent: Alignment.Center }) {
            Canvas(this.vfCtx)
              .width(this.vfSizeVp)
              .height(this.vfSizeVp)
              .hitTestBehavior(HitTestMode.None)
              .focusable(false)
              .onReady(() => {
                this.vfReady = true;
                this.drawViewfinder();
              })
              .onAreaChange(() => {
                this.drawViewfinder();
              })

            if (this.scanState !== ScanVisualState.Locked) {
              Canvas(this.beamCtx)
                .width(this.vfSizeVp)
                .height(this.vfSizeVp)
                .hitTestBehavior(HitTestMode.None)
                .focusable(false)
                .onReady(() => {
                  this.beamReady = true;
                  this.drawBeam();
                })
            }

            if (this.scanState === ScanVisualState.Locked) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(RcSymbols.CHECK)
                  .fontSize(28)
                  .fontColor(['#FFFFFFFF'])
                  .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                  .hitTestBehavior(HitTestMode.None)
              }
              .width(58)
              .height(58)
              .borderRadius(29)
              .clip(true)
              .linearGradient({
                angle: 135,
                colors: [
                  ['#FF34C759', 0.0],
                  ['#FF20A944', 1.0],
                ],
              })
              .shadow({ radius: 18, color: '#8C30D158', offsetX: 0, offsetY: 4 })
              .transition(MotionTransitions.pill())
            }
          }
          .width(this.vfSizeVp)
          .height(this.vfSizeVp)
          .offset({ x: this.shakeOffsetVp, y: this.vfCenterShiftVp })
          .scale({
            x: this.scanState === ScanVisualState.Locked ? 0.91 : 1.0,
            y: this.scanState === ScanVisualState.Locked ? 0.91 : 1.0,
          })
          .animation(MotionParams.liquidPress(this.scanState === ScanVisualState.Locked))
          .hitTestBehavior(HitTestMode.None)
        } else {
          // Camera permission fallback (offers one-tap grant / system scan + direct Photo Picker in dock)
          Column({ space: 12 }) {
            Text(Texts.scannerScannerPermTitle(this.env.isChinese))
              .fontSize(15.5)
              .fontWeight(600)
              .fontColor('#FFFFFFFF')
              .textAlign(TextAlign.Center)

            Text(Texts.scannerScannerPermSubtitle(this.env.isChinese))
              .fontSize(13)
              .fontColor('#A6EBEBF5')
              .textAlign(TextAlign.Center)
              .lineHeight(19)

            Stack({ alignContent: Alignment.Center }) {
              Text(Texts.scannerScannerPermGrant(this.env.isChinese))
                .fontSize(14)
                .fontWeight(600)
                .fontColor('#FF141519')
            }
            .height(40)
            .padding({ left: 20, right: 20 })
            .margin({ top: 4 })
            .borderRadius(RcRadii.pill)
            .clip(true)
            .backgroundColor('#FFFFFFFF')
            .scale({
              x: this.grantPressed ? 0.94 : 1.0,
              y: this.grantPressed ? 0.94 : 1.0,
            })
            .animation(MotionParams.liquidPress(this.grantPressed))
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.grantPressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.grantPressed = false;
              }
            })
            .onClick(() => {
              this.onHaptic();
              this.requestCameraPermission(true);
            })
          }
          .width('100%')
          .height('100%')
          .padding({ left: 32, right: 32 })
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .radialGradient({
            center: ['50%', '50%'],
            radius: '80%',
            colors: [
              ['#FF1A2233', 0.0],
              ['#FF07090E', 1.0],
            ],
          })
        }

        // Status hint pill (shown whenever camera is active OR album/manual feedback is non-idle)
        if (this.hasCameraPerm || this.hintKind !== ScanHintKind.Align) {
          Row({ space: 6 }) {
            if (this.scanState === ScanVisualState.Locked) {
              SymbolGlyph(RcSymbols.CHECK)
                .fontSize(14)
                .fontColor([this.pillFg])
                .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                .hitTestBehavior(HitTestMode.None)
            }
            Text(this.hintMessage)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pillFg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .borderRadius(RcRadii.pill)
          .clip(true)
          .backgroundColor(this.pillBg)
          .border({ width: 0.8, color: this.pillBorder, radius: RcRadii.pill })
          .offset({
            x: this.shakeOffsetVp,
            y: this.hasCameraPerm
              ? this.vfCenterShiftVp + this.vfSizeVp / 2 + 34
              : 112,
          })
          .hitTestBehavior(HitTestMode.None)
        }

        // Top floating Liquid Glass bar: Close / Title / Torch
        Stack({ alignContent: Alignment.Top }) {
          this.buildTopBar()
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)

        // Bottom (or right-side in landscape) Liquid Glass action dock
        Stack({ alignContent: this.isLandscape ? Alignment.End : Alignment.Bottom }) {
          this.buildActionDock()
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)

        // Optional inline paste overlay (only when useInlinePaste === true)
        this.buildInlinePasteOverlay()
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#FF07090E')
    }
  }
}
