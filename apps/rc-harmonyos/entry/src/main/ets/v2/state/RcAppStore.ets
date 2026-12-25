import { common, Want } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { deviceInfo, pasteboard } from '@kit.BasicServicesKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  applyThemeMode,
  getActiveAbilityContext,
  setPreferredOrientation,
  setSystemBarVisible,
} from '../../entryability/EntryAbility';
import { RcNative } from '../nativebridge/RcNative';
import type { MediaStats } from 'libentry.so';
import {
  AppLanguage,
  AppLayer,
  AudioState,
  DeviceItem,
  EasyTierRoom,
  EasyTierState,
  FeedbackPrefs,
  FullscreenOrientation,
  GDRIVER_FAILED,
  GDRIVER_INSTALLED,
  GDRIVER_NOT_INSTALLED,
  GDRIVER_UNKNOWN,
  GamepadState,
  HINT_NO_DISPLAY,
  MonitorInfo,
  NETWORK_CHECK_IDLE,
  NETWORK_CHECK_RUNNING,
  normalizePhoneDisplaySpec,
  PhoneDisplaySpec,
  QualityPrefs,
  RunningWindowItem,
  SessionPhase,
  StreamMeta,
  ThemeMode,
  TouchMode,
  VdisplayPref,
  VDRIVER_INSTALLED,
  VDRIVER_NOT_INSTALLED,
} from '../model/Models';
import type {
  CursorGlyph,
  NetworkCheckPhase,
  NetworkCheckReport,
  OwnRelay,
  PasteFeedback,
  UnlockVaultMeta,
} from '../model/Models';
import {
  KBM_DEFAULT_PROFILE_ID,
  KbmBlankTapMode,
  KbmCameraMode,
  KbmControl,
  KbmGyroMode,
  KbmPillPositions,
  KbmProfile,
} from '../input/VirtualKbmModels';
import type { KbmImportResult, KbmPillPos } from '../input/VirtualKbmModels';
import { VirtualKbmCodec, VirtualKbmStore } from '../input/VirtualKbmStore';
import type { KeyValueStore, PreferenceValue } from '../input/VirtualKbmStore';
import { GamepadController } from '../input/GamepadController';
import { DockIconNormalizer } from '../ui/DockIconNormalizer';
import type { DockIconAsset } from '../ui/DockIconNormalizer';
import type {
  ReceivedFileItem,
  ReceivedTextItem,
  SharedTransferItems,
} from '../ui/FileActions';
import { stringsFor } from '../ui/AppStrings';
import { appPrefsStore, getPrefsStoreSync } from './AppPrefs';
import { restoreRoomCode } from './EasyTierPrefs';
import { openRoomCode, sealRoomCode } from './EasyTierVault';
import type { AppPrefsSnapshot } from './PrefsModel';
import { ClipboardPayload } from './ClipboardSyncLogic';
import { ClipboardSyncManager } from './ClipboardSyncManager';
import { filePicker } from './FilePicker';
import type { PickedFile } from './FilePicker';
import {
  activeTransferNotification,
  clearTransferCache,
  isTransferActive,
  isWebLink,
  transferFileName,
  validTransferText,
} from './FileTransfers';
import type { TransferCacheFs, TransferNotificationContent } from './FileTransfers';
import { hostCursorStore } from './HostCursorStore';
import { liveStatsStore } from './LiveStatsStore';
import {
  parseAppIconMeta,
  parseClipboardMeta,
  parseCursorShapeMeta,
  parseNativeEvent,
  parseNetworkCheckReport,
  parseWindowThumbMeta,
  reduceWindows,
} from './NativeEventMap';
import type {
  ParsedCursorShapeMeta,
  ParsedNativeEvent,
  TransferJobSnapshot,
} from './NativeEventMap';
import { NetworkWatcher } from './NetworkWatcher';
import { SessionService } from './SessionService';
import { UnlockVault } from './UnlockVault';
import { windowEnv } from './WindowEnvStore';

const LOG_DOMAIN: number = 0x0000;
const LOG_TAG: string = 'RcAppStore';
const KBM_PREFS_NAME: string = 'rc_virtual_kbm';
const DECODE_COALESCE_MS: number = 24;
const TOAST_AUTO_CLEAR_MS: number = 2600;
const WATCH_WINDOWS_OFF: number = 0;
const WATCH_WINDOWS_HUB: number = 2;
const HUB_PREVIEW_SHORT: number = 720;
const HUB_PREVIEW_FPS: number = 15;
const HUB_PREVIEW_KBPS: number = 1500;
const ENTER_FULLSCREEN_QUALITY_DELAY_MS: number = 180;
const EXIT_FULLSCREEN_QUALITY_DELAY_MS: number = 200;
const PRIVACY_TIMEOUT_MS: number = 15000;
const TRANSFER_PROGRESS_THROTTLE_MS: number = 1000;
const TRANSFER_DONE_NOTIFICATION_ID: number = 4202;
const INCOMING_TEXT_NOTIFICATION_ID: number = 4203;
const MAX_APP_ICONS: number = 128;
const MAX_WINDOW_THUMBS: number = 64;
const MAX_DEVICE_NAME_LEN: number = 32;
const MAX_REMOTE_DEVICE_NAME_LEN: number = 64;
const EASYTIER_CODE_PREFIX: string = 'rcet1:';
const EASYTIER_CODE_MAX_LEN: number = 512;
const EASYTIER_PORT_RE: RegExp = /^\d+$/;

export interface EasyTierPublicPeer {
  readonly labelZh: string;
  readonly labelEn: string;
  readonly url: string;
}

export const EASYTIER_PUBLIC_PEERS: ReadonlyArray<EasyTierPublicPeer> = [
  { labelZh: '浙江电信', labelEn: 'ZJ Telecom', url: 'tcp://ros.scpsl.com.cn:11010' },
  { labelZh: '张家口', labelEn: 'Zhangjiakou', url: 'tcp://boi.de5.net:11010' },
  { labelZh: '厦门唯爱', labelEn: 'Xiamen', url: 'tcp://easytier.weiai.org.cn:11010' },
  { labelZh: '海波', labelEn: 'Haibo', url: 'tcp://225284.xyz:11010' },
];

function dispatchControl(command: Record<string, string | number | boolean>): void {
  RcNative.dispatchJson(JSON.stringify(command));
}

interface EasyTierWirePayload {
  n: string;
  s: string;
  p: string[];
}

const etBase64Helper: util.Base64Helper = new util.Base64Helper();
const etTextEncoder: util.TextEncoder = new util.TextEncoder();
const etTextDecoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });

function normalizeEasyTierPeers(peers: ReadonlyArray<string>): string[] {
  const seen: Set<string> = new Set<string>();
  const out: string[] = [];
  for (let i = 0; i < peers.length; i++) {
    const trimmed: string = peers[i].trim();
    if (trimmed.length > 0 && !seen.has(trimmed)) {
      seen.add(trimmed);
      out.push(trimmed);
    }
  }
  return out;
}

function newTransferIdHex(): string {
  return util.generateRandomUUID(false).replace(/-/g, '').toLowerCase();
}

function isValidEasyTierPeer(peer: string): boolean {
  if (/\s/.test(peer)) {
    return false;
  }
  const sepIdx: number = peer.indexOf('://');
  if (sepIdx <= 0) {
    return false;
  }
  const scheme: string = peer.slice(0, sepIdx);
  let allowPath: boolean = false;
  if (scheme === 'tcp' || scheme === 'udp' || scheme === 'wg' || scheme === 'quic') {
    allowPath = false;
  } else if (scheme === 'ws' || scheme === 'wss') {
    allowPath = true;
  } else {
    return false;
  }
  const rest: string = peer.slice(sepIdx + 3);
  if (rest.length === 0 || /[?#@]/.test(rest)) {
    return false;
  }
  const slashIdx: number = rest.indexOf('/');
  let authority: string;
  if (slashIdx >= 0) {
    if (!allowPath) {
      return false;
    }
    authority = rest.slice(0, slashIdx);
  } else {
    authority = rest;
  }
  const colonIdx: number = authority.lastIndexOf(':');
  if (colonIdx <= 0 || colonIdx === authority.length - 1) {
    return false;
  }
  const host: string = authority.slice(0, colonIdx);
  const portStr: string = authority.slice(colonIdx + 1);
  if (!EASYTIER_PORT_RE.test(portStr)) {
    return false;
  }
  const port: number = Number(portStr);
  if (port < 1 || port > 65535) {
    return false;
  }
  if (host.startsWith('[')) {
    if (!host.endsWith(']')) {
      return false;
    }
    const inner: string = host.slice(1, host.length - 1);
    return inner.length > 0 && inner.indexOf(':') >= 0 && /^[0-9a-fA-F:.]+$/.test(inner);
  }
  return !/[:\[\]]/.test(host);
}

function areValidEasyTierPeers(peers: ReadonlyArray<string>): boolean {
  if (peers.length === 0) {
    return false;
  }
  for (let i = 0; i < peers.length; i++) {
    if (!isValidEasyTierPeer(peers[i])) {
      return false;
    }
  }
  return true;
}

export function encodeEasyTierRoom(room: EasyTierRoom): string {
  const payload: EasyTierWirePayload = {
    n: room.name.trim(),
    s: room.password,
    p: normalizeEasyTierPeers(room.peers),
  };
  const json: string = JSON.stringify(payload);
  const bytes: Uint8Array = etTextEncoder.encodeInto(json);
  const stdB64: string = etBase64Helper.encodeToStringSync(bytes);
  const urlB64: string = stdB64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
  return `${EASYTIER_CODE_PREFIX}${urlB64}`;
}

export function parseEasyTierCode(code: string): EasyTierRoom | null {
  const trimmed: string = code.trim();
  if (trimmed.length > EASYTIER_CODE_MAX_LEN || !trimmed.startsWith(EASYTIER_CODE_PREFIX)) {
    return null;
  }
  const b64url: string = trimmed.slice(EASYTIER_CODE_PREFIX.length);
  if (b64url.length === 0) {
    return null;
  }
  try {
    let stdB64: string = b64url.replace(/-/g, '+').replace(/_/g, '/');
    const rem: number = stdB64.length % 4;
    if (rem === 2) {
      stdB64 += '==';
    } else if (rem === 3) {
      stdB64 += '=';
    } else if (rem === 1) {
      return null;
    }
    const bytes: Uint8Array = etBase64Helper.decodeSync(stdB64);
    const jsonStr: string = etTextDecoder.decodeToString(bytes);
    const parsed: Record<string, Object> = JSON.parse(jsonStr) as Record<string, Object>;
    const rawName: Object | undefined = parsed['n'];
    const rawSecret: Object | undefined = parsed['s'];
    const rawPeers: Object | undefined = parsed['p'];
    if (typeof rawName !== 'string' || typeof rawSecret !== 'string' || !Array.isArray(rawPeers)) {
      return null;
    }
    const name: string = (rawName as string).trim();
    const secret: string = rawSecret as string;
    if (name.length === 0 || secret.length === 0) {
      return null;
    }
    const peerList: string[] = [];
    const arr: Object[] = rawPeers as Object[];
    for (let i = 0; i < arr.length; i++) {
      if (typeof arr[i] !== 'string') {
        return null;
      }
      peerList.push(arr[i] as string);
    }
    const cleanPeers: string[] = normalizeEasyTierPeers(peerList);
    if (!areValidEasyTierPeers(cleanPeers)) {
      return null;
    }
    return new EasyTierRoom(name, secret, cleanPeers);
  } catch {
    return null;
  }
}

interface PendingCursorDecode {
  readonly id: number;
  readonly glyph: CursorGlyph;
  readonly data: ArrayBuffer;
  readonly cursorGen: number;
}

interface PendingUnlockSave {
  readonly hostId: string;
  readonly secret: string;
  readonly isPin: boolean;
}

function resolveSessionVirtualKbmOpen(
  prevPhase: SessionPhase,
  nextPhase: SessionPhase,
  prevOpen: boolean,
  gamepadOpen: boolean,
  rememberedOpen: boolean,
): boolean {
  if (nextPhase !== SessionPhase.Connected && nextPhase !== SessionPhase.Paused) {
    return false;
  }
  if (gamepadOpen) {
    return false;
  }
  if (
    prevPhase !== SessionPhase.Connected &&
    prevPhase !== SessionPhase.Paused &&
    nextPhase === SessionPhase.Connected
  ) {
    return rememberedOpen;
  }
  return prevOpen;
}

class ArkDataKeyValueAdapter implements KeyValueStore {
  private readonly store: preferences.Preferences;

  constructor(store: preferences.Preferences) {
    this.store = store;
  }

  get(key: string): PreferenceValue | undefined {
    try {
      if (!this.store.hasSync(key)) {
        return undefined;
      }
      const val: preferences.ValueType = this.store.getSync(key, '');
      if (typeof val === 'string' || typeof val === 'number' || typeof val === 'boolean') {
        return val;
      }
      return undefined;
    } catch {
      return undefined;
    }
  }

  put(values: ReadonlyMap<string, PreferenceValue>): void {
    try {
      values.forEach((value: PreferenceValue, key: string): void => {
        this.store.putSync(key, value);
      });
      this.store.flush().catch(() => {});
    } catch {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '%{public}s', 'Failed to persist virtual KBM prefs.');
    }
  }
}

class OhosTransferCacheFs implements TransferCacheFs {
  join(base: string, name: string): string {
    return `${base}/${name}`;
  }

  normalize(path: string): string {
    return path.replace(/\/+/g, '/').replace(/\/$/, '');
  }

  isDirectory(path: string): boolean {
    try {
      if (!fileIo.accessSync(path)) {
        return false;
      }
      return fileIo.statSync(path).isDirectory();
    } catch {
      return false;
    }
  }

  listNames(dir: string): string[] {
    try {
      return fileIo.listFileSync(dir);
    } catch {
      return [];
    }
  }

  deleteRecursive(path: string): boolean {
    try {
      const stat: fileIo.Stat = fileIo.statSync(path);
      if (stat.isDirectory()) {
        fileIo.rmdirSync(path);
      } else {
        fileIo.unlinkSync(path);
      }
      return true;
    } catch {
      return false;
    }
  }
}

function releasePixelMapQuietly(pm: image.PixelMap | null | undefined): void {
  if (pm === null || pm === undefined) {
    return;
  }
  try {
    pm.release().catch(() => {});
  } catch {
    // Ignore already-freed PixelMap.
  }
}

function defaultModelName(): string {
  try {
    const name: string = deviceInfo.marketName || deviceInfo.productModel || 'HarmonyOS';
    return name.trim().length > 0 ? name.trim() : 'HarmonyOS';
  } catch {
    return 'HarmonyOS';
  }
}

/**
 * Primary ArkUI State Management V2 application store for Remote Control v2.
 * Sole owner of RcNative event/binary registration, surface ownership, session lifecycle,
 * coalesced PixelMap decoding, clipboard sync, gamepad/KBM state, and file transfers.
 *
 * All low-frequency RcUiState fields are exposed directly as top-level `@Trace` properties
 * so ArkUI V2 components subscribe with fine-grained property tracking.
 */
@ObservedV2
export class RcAppStore {
  // ---- Devices & identity ----
  @Trace devices: DeviceItem[] = [];
  @Trace localDeviceId: string = '';
  @Trace ownRelayCount: number = 0;
  @Trace ownRelays: OwnRelay[] = [];
  @Trace easyTier: EasyTierState = new EasyTierState();
  @Trace customName: string = '';
  @Trace modelName: string = defaultModelName();
  @Trace initError: string | null = null;
  @Trace proxyVpnActive: boolean = false;

  // ---- Navigation & session ----
  @Trace layer: AppLayer = AppLayer.Devices;
  @Trace activeDevice: DeviceItem | null = null;
  @Trace sessionPhase: SessionPhase = SessionPhase.Idle;
  @Trace sessionMessage: string = '';
  @Trace streamMeta: StreamMeta = new StreamMeta();
  @Trace hasFirstFrame: boolean = false;
  @Trace hintCode: number = 0;
  @Trace hintMessage: string = '';
  @Trace toastMessage: string | null = null;

  // ---- Quality, audio & display ----
  @Trace quality: QualityPrefs = new QualityPrefs();
  @Trace audio: AudioState = new AudioState();
  @Trace monitors: MonitorInfo[] = [];
  @Trace currentMonitorIndex: number = 0;
  @Trace windows: RunningWindowItem[] = [];
  @Trace activeWindow: RunningWindowItem | null = null;
  @Trace vdriverStatus: number = VDRIVER_NOT_INSTALLED;
  @Trace vdriverError: string = '';
  @Trace vdisplayError: string | null = null;
  @Trace vdisplayPref: VdisplayPref = new VdisplayPref();
  @Trace sessionMonitorDpi: Map<string, number> = new Map<string, number>();
  @Trace phoneSpec: PhoneDisplaySpec = new PhoneDisplaySpec();
  @Trace createDisplayOpen: boolean = false;
  @Trace createDisplayForNoDisplay: boolean = false;
  @Trace noDisplayDismissed: boolean = false;

  // ---- Input, gamepad & virtual KBM ----
  @Trace touchMode: TouchMode = TouchMode.Trackpad;
  @Trace nativeMultiTouch: boolean = false;
  @Trace hostSupportsMultiTouch: boolean = false;
  @Trace hostMac: boolean = false;
  @Trace hostLinux: boolean = false;
  @Trace fullscreenOrientation: FullscreenOrientation = FullscreenOrientation.Auto;
  @Trace remoteRelativeMouse: boolean = false;
  @Trace gamepadDriverStatus: number = GDRIVER_UNKNOWN;
  @Trace gamepadDriverError: string = '';
  @Trace gamepadDriverBannerDismissed: boolean = false;
  @Trace virtualGamepadOpen: boolean = false;
  @Trace physicalGamepadCount: number = 0;
  @Trace virtualKbmOpen: boolean = false;
  @Trace virtualKbmActiveProfileId: string = KBM_DEFAULT_PROFILE_ID;
  @Trace virtualKbmRiskNoticeAcknowledged: boolean = false;
  @Trace kbmProfiles: KbmProfile[] = [];
  @Trace kbmActiveProfile: KbmProfile | null = null;
  @Trace kbmPillPositions: KbmPillPositions = new KbmPillPositions();
  @Trace kbmUndoVisible: boolean = false;

  // ---- Privacy & remote unlock ----
  @Trace privacyScreen: boolean = false;
  @Trace privacyPhysical: boolean = false;
  @Trace privacyAllowed: boolean = false;
  @Trace privacyNotice: string = '';
  @Trace pendingPrivacy: boolean | null = null;
  @Trace remoteLocked: boolean = false;
  @Trace remoteCanUnlock: boolean = false;
  @Trace unlockBusy: boolean = false;
  @Trace unlockError: string | null = null;
  @Trace unlockVaultMeta: Map<string, UnlockVaultMeta> = new Map<string, UnlockVaultMeta>();

  // ---- Preferences, paste & diagnostics ----
  @Trace themeMode: ThemeMode = ThemeMode.System;
  @Trace appLanguage: AppLanguage = AppLanguage.System;
  @Trace feedbackPrefs: FeedbackPrefs = new FeedbackPrefs();
  @Trace clipboardSyncEnabled: boolean = true;
  @Trace pasteFeedback: PasteFeedback | null = null;
  @Trace pasteBusy: boolean = false;
  @Trace networkCheck: NetworkCheckPhase = NETWORK_CHECK_IDLE;

  // ---- Hub visual assets (decoded PixelMaps + revision counter) ----
  @Trace hubAssetsRevision: number = 0;
  readonly appIcons: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  readonly dockIcons: Map<string, DockIconAsset> = new Map<string, DockIconAsset>();
  readonly windowThumbs: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();

  // ---- File & text transfers ----
  @Trace fileTransfers: TransferJobSnapshot[] = [];
  @Trace receivedTexts: ReceivedTextItem[] = [];
  @Trace lastReceivedFile: ReceivedFileItem | null = null;
  @Trace sharedItems: SharedTransferItems | null = null;
  @Trace incomingTextBanner: ReceivedTextItem | null = null;
  @Trace previewTextItem: ReceivedTextItem | null = null;
  @Trace sendTextTarget: DeviceItem | null = null;
  private readonly seenTerminalTransfers: Map<string, string> = new Map<string, string>();
  private readonly lastTransferPhases: Map<string, string> = new Map<string, string>();
  private readonly dismissedTransferIds: Set<string> = new Set<string>();

  // ---- Internal runtime state ----
  private initialized: boolean = false;
  private savedRoomCode: string = '';
  private easyTierWork: Promise<boolean> = Promise.resolve(true);
  private activeSessionToken: number = 0;
  private nextSessionToken: number = 1;
  private sessionGeneration: number = 0;
  private surfaceOwnerLayer: AppLayer | null = null;
  private surfaceOwnerId: string = '';
  private inForeground: boolean = true;
  private toastTimer: number = -1;
  private kbmUndoTimer: number = -1;
  private decodeTimer: number = -1;
  private hubAssetsBumpTimer: number = -1;
  private deferredQualityTimer: number = -1;
  private deferredQualityAt: number = 0;
  private privacyTimeoutTimer: number = -1;
  private sessionStopTimer: number = -1;
  private lastTransferNotifMs: number = 0;
  private lastTransferNotifTitle: string = '';
  private textSeq: number = 0;
  private autoUnlockAttemptedToken: number = 0;
  private confirmedTouchMonitor: number = -1;
  private pendingUnlockSave: PendingUnlockSave | null = null;

  private readonly pendingAppIcons: Map<string, ArrayBuffer> = new Map<string, ArrayBuffer>();
  private readonly pendingWindowThumbs: Map<string, ArrayBuffer> = new Map<string, ArrayBuffer>();
  private readonly pendingCursorShapes: Map<number, PendingCursorDecode> = new Map<number, PendingCursorDecode>();

  private sessionService: SessionService | null = null;
  private networkWatcher: NetworkWatcher | null = null;
  private clipboardSync: ClipboardSyncManager | null = null;
  private kbmPrefs: preferences.Preferences | null = null;
  private kbmStore: VirtualKbmStore | null = null;
  private gamepadController: GamepadController | null = null;
  private imeTargetListener: ((seq: number, field: number) => void) | null = null;
  private systemKeyListener: ((keyCode: number, down: boolean) => void) | null = null;
  private virtualRumbleListener: ((largeMotor: number, smallMotor: number) => void) | null = null;
  private stopVirtualRumbleListener: (() => void) | null = null;
  private virtualKbmReleaseListener: (() => void) | null = null;

  get dpiMonitor(): MonitorInfo | null {
    if (this.sessionPhase !== SessionPhase.Connected) {
      return null;
    }
    if (this.currentMonitorIndex < 0 || this.currentMonitorIndex >= this.monitors.length) {
      return null;
    }
    const mon: MonitorInfo = this.monitors[this.currentMonitorIndex];
    return mon.id.length > 0 && mon.dpiSteps.length > 0 ? mon : null;
  }

  getActiveSessionToken(): number {
    return this.activeSessionToken;
  }

  getGamepadController(): GamepadController | null {
    return this.gamepadController;
  }

  setImeTargetListener(listener: ((seq: number, field: number) => void) | null): void {
    this.imeTargetListener = listener;
  }

  setSystemKeyListener(listener: ((keyCode: number, down: boolean) => void) | null): void {
    this.systemKeyListener = listener;
  }

  setVirtualRumbleListeners(
    onRumble: ((largeMotor: number, smallMotor: number) => void) | null,
    onStop: (() => void) | null,
  ): void {
    this.virtualRumbleListener = onRumble;
    this.stopVirtualRumbleListener = onStop;
  }

  setVirtualKbmReleaseListener(listener: (() => void) | null): void {
    this.virtualKbmReleaseListener = listener;
  }

  /**
   * Idempotent one-time bootstrap: loads preferences, vault metadata, KBM store,
   * clipboard/network/session/gamepad controllers, registers RcNative handlers,
   * and initializes the Rust core.
   */
  ensureInitialized(context?: common.UIAbilityContext): void {
    if (this.initialized) {
      return;
    }
    this.initialized = true;
    const ctx: common.UIAbilityContext | undefined = context ?? getActiveAbilityContext();

    appPrefsStore.initSync(ctx);
    windowEnv.syncFromStorage();
    const snap: AppPrefsSnapshot = appPrefsStore.get();

    this.themeMode = snap.themeMode;
    this.appLanguage = snap.language;
    this.customName = snap.deviceName;
    this.touchMode = snap.touchMode;
    this.fullscreenOrientation = snap.fullscreenOrientation;
    this.nativeMultiTouch = snap.nativeMultiTouch;
    this.clipboardSyncEnabled = snap.clipboardSyncEnabled;
    this.quality = new QualityPrefs({ showStatsHud: snap.showStatsHud });
    this.feedbackPrefs = appPrefsStore.loadFeedbackPrefs();
    windowEnv.glassTranslucency = this.feedbackPrefs.glassTranslucency;
    windowEnv.glassBlur = this.feedbackPrefs.glassBlur;
    this.unlockVaultMeta = UnlockVault.listMeta(ctx);
    this.easyTier = new EasyTierState({ installed: true });

    this.initKbmStore(ctx, snap);
    this.initControllers(ctx);

    if (ctx) {
      clearTransferCache(ctx.cacheDir, new Set<string>(), new OhosTransferCacheFs());
      filePicker.cleanupStagedFiles(undefined, ctx);
    }

    RcNative.setEventHandler((eventJson: string): void => {
      this.handleNativeEventJson(eventJson);
    });
    RcNative.setBinaryHandler((kind: string, sessionToken: number, metaJson: string, data: ArrayBuffer): void => {
      this.handleNativeBinary(kind, sessionToken, metaJson, data);
    });

    const filesDir: string = ctx ? ctx.filesDir : '';
    const effectiveName: string = this.customName.length > 0 ? this.customName : this.modelName;
    try {
      const err: string = RcNative.init(filesDir, effectiveName);
      if (err && err.length > 0) {
        this.initError = err;
        hilog.error(LOG_DOMAIN, LOG_TAG, 'RcNative.init failed: %{public}s', err);
      } else {
        this.initError = null;
        RcNative.setSelfForm((deviceInfo.deviceType === 'tablet' || deviceInfo.deviceType === '2in1') ? 4 : 3);
        dispatchControl({ 'op': 'set_language', 'lang': windowEnv.effectiveLang });
        RcNative.setHevcSupported(RcNative.hasHevcHwDecoder());
        RcNative.setAudioEnabled(true);
      }
    } catch (e) {
      this.initError = String(e);
      hilog.error(LOG_DOMAIN, LOG_TAG, 'RcNative.init threw: %{public}s', this.initError);
    }
    this.easyTierWork = this.restoreEasyTier();
  }

  private initKbmStore(ctx: common.UIAbilityContext | undefined, snap: AppPrefsSnapshot): void {
    let kv: KeyValueStore | undefined = undefined;
    if (ctx) {
      try {
        const pref: preferences.Preferences = getPrefsStoreSync(ctx, KBM_PREFS_NAME);
        this.kbmPrefs = pref;
        kv = new ArkDataKeyValueAdapter(pref);
      } catch {
        this.kbmPrefs = null;
        kv = undefined;
      }
    }
    this.kbmStore = new VirtualKbmStore(kv);
    if (snap.virtualKbmRiskNoticeAcknowledged && !this.kbmStore.riskNoticeAcknowledged) {
      this.kbmStore.acknowledgeRiskNotice();
    }
    this.syncKbmStateFromStore();
  }

  private loadDeviceKbmOpen(deviceId: string): boolean {
    if (this.kbmPrefs === null || deviceId.length === 0) {
      return false;
    }
    try {
      const val: preferences.ValueType = this.kbmPrefs.getSync(`kbm_open_${deviceId}`, false);
      return val === true;
    } catch {
      return false;
    }
  }

  private saveDeviceKbmOpen(deviceId: string, open: boolean): void {
    if (this.kbmPrefs === null || deviceId.length === 0) {
      return;
    }
    try {
      this.kbmPrefs.putSync(`kbm_open_${deviceId}`, open);
      this.kbmPrefs.flush().catch(() => {});
    } catch {
      // Ignore persistence errors.
    }
  }

  private clearDeviceKbmOpen(deviceId: string): void {
    if (this.kbmPrefs === null || deviceId.length === 0) {
      return;
    }
    try {
      this.kbmPrefs.deleteSync(`kbm_open_${deviceId}`);
      this.kbmPrefs.flush().catch(() => {});
    } catch {
      // Ignore persistence errors.
    }
  }

  private releaseVirtualKbm(releaseKeys: boolean): void {
    if (this.virtualKbmReleaseListener !== null) {
      this.virtualKbmReleaseListener();
    }
    if (releaseKeys && this.virtualKbmOpen) {
      RcNative.releaseAll();
    }
  }

  private initControllers(ctx: common.UIAbilityContext | undefined): void {
    if (ctx) {
      this.sessionService = new SessionService(ctx);
    }
    this.networkWatcher = new NetworkWatcher((active: boolean): void => {
      this.proxyVpnActive = active;
    });
    this.networkWatcher.prime();
    this.networkWatcher.start();

    this.clipboardSync = new ClipboardSyncManager(
      (token: number): boolean => token === this.activeSessionToken && this.sessionPhase === SessionPhase.Connected,
      (token: number, payload: ClipboardPayload, _manual: boolean): void => {
        if (token !== this.activeSessionToken || this.sessionPhase !== SessionPhase.Connected) {
          return;
        }
        if (payload.text !== null) {
          RcNative.sendClipboardText(payload.text);
        } else if (payload.format === ClipboardPayload.PNG) {
          RcNative.sendClipboardImage(payload.bytes.slice().buffer);
        }
      },
      (): void => {
        this.showToast(stringsFor(windowEnv.effectiveLang).fsClipboardUnavailable);
      },
    );
    this.clipboardSync.enabled(this.clipboardSyncEnabled);

    this.gamepadController = new GamepadController({
      onSendState: (state: GamepadState): void => {
        if (this.sessionPhase === SessionPhase.Connected && this.gamepadDriverStatus !== GDRIVER_UNKNOWN) {
          RcNative.sendGamepadState(
            state.slot,
            state.activeMask,
            state.buttons,
            state.lt,
            state.rt,
            state.lx,
            state.ly,
            state.rx,
            state.ry,
          );
        }
      },
      onPhysicalCountChanged: (count: number): void => {
        if (this.physicalGamepadCount !== count) {
          this.physicalGamepadCount = count;
        }
      },
      onVirtualRumble: (largeMotor: number, smallMotor: number): void => {
        if (this.virtualRumbleListener !== null) {
          this.virtualRumbleListener(largeMotor, smallMotor);
        }
      },
      onStopVirtualRumble: (): void => {
        if (this.stopVirtualRumbleListener !== null) {
          this.stopVirtualRumbleListener();
        }
      },
    });
    this.gamepadController.start();
  }

  // ---- Lifecycle hooks ----

  onForeground(): void {
    this.inForeground = true;
    windowEnv.syncFromStorage({ pageVisible: true });
    if (this.initialized) {
      RcNative.onForeground();
      RcNative.setAudioEnabled(true);
      this.clipboardSync?.resume();
    }
  }

  onBackground(): void {
    this.inForeground = false;
    windowEnv.syncFromStorage({ pageVisible: false });
    if (this.initialized) {
      if (this.hostSupportsMultiTouch) {
        this.sendTouchFrame([]);
      }
      this.virtualGamepadOpen = false;
      this.gamepadController?.setVirtualActive(false);
      this.gamepadController?.disconnectAll();
      this.releaseVirtualKbm(true);
      RcNative.onBackground();
    }
  }

  onWindowFocusChanged(focused: boolean): void {
    this.clipboardSync?.focus(focused);
  }

  onDestroy(): void {
    this.clearDecodeTimer();
    this.clearHubAssetsBumpTimer();
    this.clearDeferredQualityTimer();
    this.clearPrivacyTimeoutTimer();
    this.clearSessionStopTimer();
    this.clearToastTimer();
    this.clearKbmUndoTimer();
    this.clipboardSync?.close();
    this.gamepadController?.stop();
    this.networkWatcher?.stop();
    this.sessionService?.stop();
    this.releaseAllHubAssets();
    hostCursorStore.reset();
    liveStatsStore.reset();
    RcNative.clearEventHandlers();
  }

  updatePhoneDisplaySpec(screenW: number, screenH: number, screenHz: number): void {
    const spec: PhoneDisplaySpec = normalizePhoneDisplaySpec(screenW, screenH, screenHz);
    if (spec.width !== this.phoneSpec.width || spec.height !== this.phoneSpec.height || spec.hz !== this.phoneSpec.hz) {
      this.phoneSpec = spec;
    }
  }

  // ---- Strict Surface Ownership ----

  attachSurface(layer: AppLayer, surfaceId: string): boolean {
    if (surfaceId.length === 0) {
      return false;
    }
    this.surfaceOwnerLayer = layer;
    this.surfaceOwnerId = surfaceId;
    return RcNative.attachSurface(surfaceId);
  }

  detachSurface(layer: AppLayer, surfaceId: string): void {
    if (this.surfaceOwnerLayer !== layer || this.surfaceOwnerId !== surfaceId) {
      return;
    }
    this.surfaceOwnerLayer = null;
    this.surfaceOwnerId = '';
    RcNative.detachSurface(surfaceId);
  }

  setSurfaceSize(surfaceId: string, width: number, height: number): void {
    if (this.surfaceOwnerId !== surfaceId || width <= 0 || height <= 0) {
      return;
    }
    RcNative.setSurfaceSize(surfaceId, Math.round(width), Math.round(height));
  }

  // ---- Native Event Dispatch ----

  private handleNativeEventJson(rawJson: string): void {
    const ev: ParsedNativeEvent | null = parseNativeEvent(rawJson);
    if (ev === null) {
      return;
    }
    switch (ev.kind) {
      case 'devicesUpdated': {
        this.localDeviceId = ev.payload.localDeviceId;
        this.ownRelayCount = ev.payload.ownRelayCount;
        this.ownRelays = ev.payload.ownRelays;
        const existingById: Map<string, DeviceItem> = new Map<string, DeviceItem>();
        for (let i = 0; i < this.devices.length; i++) {
          existingById.set(this.devices[i].id, this.devices[i]);
        }
        const merged: DeviceItem[] = [];
        for (let i = 0; i < ev.payload.devices.length; i++) {
          const incoming: DeviceItem = ev.payload.devices[i];
          const existing: DeviceItem | undefined = existingById.get(incoming.id);
          if (existing !== undefined) {
            existing.updateFrom(incoming);
            merged.push(existing);
          } else {
            merged.push(incoming);
          }
        }
        this.devices = merged;
        if (this.activeDevice !== null) {
          const activeId: string = this.activeDevice.id;
          for (let i = 0; i < merged.length; i++) {
            if (merged[i].id === activeId) {
              this.activeDevice = merged[i];
              break;
            }
          }
        }
        return;
      }
      case 'filePending': {
        this.handleIncomingText(ev.payload.peer, ev.payload.text);
        return;
      }
      case 'fileTransfersUpdated': {
        this.handleFileTransfersUpdated(ev.jobs);
        return;
      }
      default:
        break;
    }

    // Session-scoped events must match activeSessionToken (except 0/global notices).
    if (ev.sessionToken !== 0 && ev.sessionToken !== this.activeSessionToken) {
      return;
    }

    switch (ev.kind) {
      case 'sessionState': {
        const prevPhase: SessionPhase = this.sessionPhase;
        this.sessionPhase = ev.phase;
        this.sessionMessage = stringsFor(windowEnv.effectiveLang).localizeNativeMessage(ev.message);
        if (ev.phase !== SessionPhase.Connected) {
          this.hintCode = 0;
          this.hintMessage = '';
        }
        if (ev.phase === SessionPhase.Connecting) {
          this.hasFirstFrame = false;
        }

        if (
          (ev.phase === SessionPhase.Disconnected || ev.phase === SessionPhase.Error) &&
          this.layer === AppLayer.Fullscreen
        ) {
          this.layer = AppLayer.Hub;
          this.activeWindow = null;
          this.clearDeferredQualityTimer();
        }

        const resetGamepad: boolean = ev.phase !== SessionPhase.Connected && ev.phase !== SessionPhase.Paused;
        if (resetGamepad) {
          this.confirmedTouchMonitor = -1;
          this.hostSupportsMultiTouch = false;
          this.virtualGamepadOpen = false;
          this.gamepadDriverStatus = GDRIVER_UNKNOWN;
          this.gamepadDriverError = '';
          this.gamepadController?.setVirtualActive(false);
        }

        if (ev.phase === SessionPhase.Paused && this.hostSupportsMultiTouch) {
          this.sendTouchFrame([]);
        }

        if (ev.phase !== SessionPhase.Connected) {
          this.pendingPrivacy = null;
          this.clearPrivacyTimeoutTimer();
          this.remoteRelativeMouse = false;
          this.releaseVirtualKbm(false);
        }

        const devId: string = this.activeDevice !== null ? this.activeDevice.id : '';
        const rememberedKbm: boolean = devId.length > 0 ? this.loadDeviceKbmOpen(devId) : false;
        this.virtualKbmOpen = resolveSessionVirtualKbmOpen(
          prevPhase,
          ev.phase,
          this.virtualKbmOpen,
          this.virtualGamepadOpen,
          rememberedKbm,
        );

        if (ev.phase === SessionPhase.Connected) {
          this.clipboardSync?.session(this.activeSessionToken);
          this.clipboardSync?.resume();
          this.applyQualityToNative();
          RcNative.setWatchWindows(this.layer === AppLayer.Hub ? WATCH_WINDOWS_HUB : WATCH_WINDOWS_OFF);
        } else if (ev.phase === SessionPhase.Paused) {
          this.clipboardSync?.session(this.activeSessionToken);
        } else if (ev.phase === SessionPhase.Disconnected || ev.phase === SessionPhase.Error || ev.phase === SessionPhase.Idle) {
          this.clipboardSync?.session(null);
          this.gamepadController?.disconnectAll();
          liveStatsStore.reset();
        }

        this.maybeAutoOpenNoDisplay();
        this.syncSessionService();
        break;
      }
      case 'streamInfo': {
        this.streamMeta = new StreamMeta({
          width: Math.max(1, ev.meta.width),
          height: Math.max(1, ev.meta.height),
          encoder: ev.meta.encoder,
          fps: ev.meta.fps,
          maxKbps: ev.meta.maxKbps,
        });
        if (!this.hasFirstFrame && this.activeSessionToken !== 0) {
          const ms: MediaStats = RcNative.getMediaStats();
          if (ms.decodedFrames > 0) {
            this.hasFirstFrame = true;
          }
        }
        break;
      }
      case 'monitors': {
        const count: number = ev.monitors.length;
        this.monitors = ev.monitors.slice();
        this.currentMonitorIndex = count === 0 ? 0 : Math.max(0, Math.min(ev.currentIndex, count - 1));
        this.confirmedTouchMonitor = count === 0 ? -1 : this.currentMonitorIndex;
        break;
      }
      case 'windows': {
        const preserveOrder: boolean = this.layer === AppLayer.Hub;
        const updated = reduceWindows(this.windows, this.activeWindow, ev.windows, preserveOrder);
        this.windows = updated.windows;
        this.activeWindow = updated.activeWindow;
        const liveKeys: Set<string> = new Set<string>();
        for (let i = 0; i < updated.windows.length; i++) {
          liveKeys.add(updated.windows[i].id);
        }
        const pendingKeys: string[] = Array.from(this.pendingWindowThumbs.keys());
        for (let i = 0; i < pendingKeys.length; i++) {
          if (!liveKeys.has(pendingKeys[i])) {
            this.pendingWindowThumbs.delete(pendingKeys[i]);
          }
        }
        let removedThumb: boolean = false;
        const thumbKeys: string[] = Array.from(this.windowThumbs.keys());
        for (let i = 0; i < thumbKeys.length; i++) {
          const k: string = thumbKeys[i];
          if (!liveKeys.has(k)) {
            const oldPm: image.PixelMap | undefined = this.windowThumbs.get(k);
            this.windowThumbs.delete(k);
            if (oldPm !== undefined) {
              releasePixelMapQuietly(oldPm);
            }
            removedThumb = true;
          }
        }
        if (removedThumb) {
          this.scheduleHubAssetsBump();
        }
        break;
      }
      case 'stats': {
        liveStatsStore.apply(ev.stats);
        if (!this.hasFirstFrame && this.activeSessionToken !== 0) {
          if (RcNative.getMediaStats().decodedFrames > 0) {
            this.hasFirstFrame = true;
          }
        }
        break;
      }
      case 'hint': {
        this.hintCode = ev.code;
        this.hintMessage = stringsFor(windowEnv.effectiveLang).localizeNativeMessage(ev.message);
        if (ev.code !== HINT_NO_DISPLAY) {
          this.noDisplayDismissed = false;
          if (this.createDisplayForNoDisplay) {
            this.createDisplayOpen = false;
          }
          this.createDisplayForNoDisplay = false;
        } else {
          this.maybeAutoOpenNoDisplay();
        }
        break;
      }
      case 'notice': {
        if (ev.message.length > 0) {
          this.showToast(stringsFor(windowEnv.effectiveLang).localizeNativeMessage(ev.message));
        }
        break;
      }
      case 'cursorUse': {
        hostCursorStore.useCursor(ev.id);
        break;
      }
      case 'cursorHidden': {
        hostCursorStore.setCursorHidden();
        break;
      }
      case 'cursorMeta': {
        hostCursorStore.setCursorMeta(ev.cursorKind);
        break;
      }
      case 'cursorPos': {
        hostCursorStore.updatePosition(ev.visible, ev.x, ev.y);
        break;
      }
      case 'imeTarget': {
        if (this.imeTargetListener !== null) {
          this.imeTargetListener(ev.seq, ev.field);
        }
        break;
      }
      case 'systemKey': {
        if (this.systemKeyListener !== null) {
          this.systemKeyListener(ev.keyCode, ev.down);
        }
        break;
      }
      case 'relativeMouse': {
        this.remoteRelativeMouse = ev.active;
        if (ev.active) {
          hostCursorStore.hideHostCursor();
        }
        break;
      }
      case 'touchCapability': {
        this.hostSupportsMultiTouch = ev.supported;
        if (!ev.supported) {
          this.confirmedTouchMonitor = -1;
        }
        break;
      }
      case 'hostMac': {
        this.hostMac = ev.mac;
        if (this.activeDevice !== null) {
          appPrefsStore.saveHostMac(this.activeDevice.id, ev.mac);
        }
        break;
      }
      case 'hostLinux': {
        this.hostLinux = ev.linux;
        break;
      }
      case 'vdisplayError': {
        this.vdisplayError = ev.message.length > 0 ? ev.message : null;
        if (this.vdisplayError !== null && !this.createDisplayOpen) {
          this.showToast(stringsFor(windowEnv.effectiveLang).localizeNativeMessage(this.vdisplayError));
        }
        break;
      }
      case 'vdriverStatus': {
        this.vdriverStatus = ev.status;
        this.vdriverError = ev.error;
        this.maybeAutoOpenNoDisplay();
        break;
      }
      case 'vdisplayPref': {
        this.vdisplayPref = ev.pref;
        this.maybeAutoOpenNoDisplay();
        break;
      }
      case 'gamepadDriverStatus': {
        const prevStatus: number = this.gamepadDriverStatus;
        this.gamepadDriverStatus = ev.status;
        this.gamepadDriverError = ev.error;
        if (ev.status === GDRIVER_NOT_INSTALLED || ev.status === GDRIVER_FAILED) {
          this.gamepadDriverBannerDismissed = false;
        }
        const strings = stringsFor(windowEnv.effectiveLang);
        if (ev.status === GDRIVER_INSTALLED && prevStatus !== GDRIVER_UNKNOWN && prevStatus !== GDRIVER_INSTALLED) {
          this.showToast(strings.gamepadDriverInstalled);
        } else if (ev.status === GDRIVER_FAILED) {
          const msg: string = ev.error.length > 0
            ? `${strings.gamepadDriverFailed}: ${strings.localizeNativeMessage(ev.error)}`
            : strings.gamepadDriverFailed;
          this.showToast(msg);
        }
        break;
      }
      case 'gamepadRumble': {
        this.gamepadController?.onRumble(ev.slot, ev.largeMotor, ev.smallMotor);
        break;
      }
      case 'privacyScreenState': {
        this.clearPrivacyTimeoutTimer();
        this.privacyScreen = ev.on;
        this.privacyAllowed = ev.allowed;
        this.privacyPhysical = ev.on && ev.physical;
        this.privacyNotice = ev.error;
        this.pendingPrivacy = null;
        if (ev.allowed && this.activeDevice !== null) {
          RcNative.sendLockOnDisconnect(this.activeDevice.id, this.activeSessionToken, this.vdisplayPref.lockOnDisconnect);
        }
        break;
      }
      case 'lockState': {
        this.remoteLocked = ev.locked;
        this.remoteCanUnlock = ev.canUnlock;
        if (!ev.locked) {
          this.autoUnlockAttemptedToken = 0;
          this.unlockBusy = false;
          this.unlockError = null;
          this.pendingUnlockSave = null;
        } else if (ev.canUnlock) {
          this.maybeAutoUnlock();
        }
        break;
      }
      case 'unlockResult': {
        const strings = stringsFor(windowEnv.effectiveLang);
        this.unlockBusy = false;
        this.unlockError = ev.ok ? null : strings.unlockResultError(ev.reasonCode);
        const pending: PendingUnlockSave | null = this.pendingUnlockSave;
        this.pendingUnlockSave = null;
        if (ev.ok && pending !== null) {
          const existingAuto: boolean = this.unlockVaultMeta.get(pending.hostId)?.auto ?? false;
          UnlockVault.save(pending.hostId, pending.secret, pending.isPin, existingAuto)
            .then((saved: boolean): void => {
              if (saved) {
                this.unlockVaultMeta = UnlockVault.listMeta();
              }
            })
            .catch(() => {});
        } else if (!ev.ok && this.unlockError !== null) {
          this.showToast(this.unlockError);
        }
        break;
      }
      case 'routeChanged': {
        if (this.quality.relayOnly !== ev.relayOnly) {
          const next: QualityPrefs = new QualityPrefs({
            resPreset: this.quality.resPreset,
            fpsPreset: this.quality.fpsPreset,
            mbpsPreset: this.quality.mbpsPreset,
            relayOnly: ev.relayOnly,
            showStatsHud: this.quality.showStatsHud,
          });
          this.quality = next;
          if (this.activeDevice !== null) {
            appPrefsStore.saveDeviceQualityPrefs(this.activeDevice.id, next);
          }
        }
        break;
      }
      case 'audioState': {
        this.audio = ev.audio;
        break;
      }
      default:
        break;
    }
  }

  private handleNativeBinary(kind: string, sessionToken: number, metaJson: string, data: ArrayBuffer): void {
    if (sessionToken !== 0 && sessionToken !== this.activeSessionToken) {
      return;
    }
    if (kind === 'clipboard') {
      const meta = parseClipboardMeta(metaJson);
      if (meta !== null) {
        this.clipboardSync?.remote(sessionToken, meta.format, new Uint8Array(data));
      }
      return;
    }
    if (kind === 'appIcon') {
      const meta = parseAppIconMeta(metaJson);
      if (meta !== null && data.byteLength > 0) {
        this.pendingAppIcons.set(meta.appKey, data.slice(0));
        this.scheduleCoalescedDecode();
      }
      return;
    }
    if (kind === 'windowThumb') {
      const meta = parseWindowThumbMeta(metaJson);
      if (meta !== null && data.byteLength > 0) {
        if (this.pendingWindowThumbs.has(meta.hwndKey)) {
          this.pendingWindowThumbs.delete(meta.hwndKey);
        }
        this.pendingWindowThumbs.set(meta.hwndKey, data.slice(0));
        while (this.pendingWindowThumbs.size > MAX_WINDOW_THUMBS) {
          const oldestKey: string | undefined = this.pendingWindowThumbs.keys().next().value;
          if (oldestKey === undefined) {
            break;
          }
          this.pendingWindowThumbs.delete(oldestKey);
        }
        this.scheduleCoalescedDecode();
      }
      return;
    }
    if (kind === 'cursorShape') {
      const meta: ParsedCursorShapeMeta | null = parseCursorShapeMeta(metaJson);
      if (meta !== null && data.byteLength >= meta.glyph.width * meta.glyph.height * 4) {
        this.pendingCursorShapes.set(meta.id, {
          id: meta.id,
          glyph: meta.glyph,
          data: data.slice(0),
          cursorGen: hostCursorStore.getSessionGeneration(),
        });
        this.scheduleCoalescedDecode();
      }
    }
  }

  private scheduleCoalescedDecode(): void {
    if (this.decodeTimer >= 0) {
      return;
    }
    this.decodeTimer = setTimeout((): void => {
      this.decodeTimer = -1;
      this.drainPendingBinaryDecodes();
    }, DECODE_COALESCE_MS);
  }

  private clearDecodeTimer(): void {
    if (this.decodeTimer >= 0) {
      clearTimeout(this.decodeTimer);
      this.decodeTimer = -1;
    }
    this.pendingAppIcons.clear();
    this.pendingWindowThumbs.clear();
    this.pendingCursorShapes.clear();
  }

  private drainPendingBinaryDecodes(): void {
    const gen: number = this.sessionGeneration;

    if (this.pendingCursorShapes.size > 0) {
      const cursors: PendingCursorDecode[] = Array.from(this.pendingCursorShapes.values());
      this.pendingCursorShapes.clear();
      for (let i = 0; i < cursors.length; i++) {
        this.decodeCursorShapeAsync(cursors[i]);
      }
    }

    if (this.pendingAppIcons.size > 0) {
      const icons: Array<[string, ArrayBuffer]> = Array.from(this.pendingAppIcons.entries());
      this.pendingAppIcons.clear();
      for (let i = 0; i < icons.length; i++) {
        this.decodeAppIconAsync(gen, icons[i][0], icons[i][1]);
      }
    }

    if (this.pendingWindowThumbs.size > 0) {
      const thumbs: Array<[string, ArrayBuffer]> = Array.from(this.pendingWindowThumbs.entries());
      this.pendingWindowThumbs.clear();
      for (let i = 0; i < thumbs.length; i++) {
        this.decodeWindowThumbAsync(gen, thumbs[i][0], thumbs[i][1]);
      }
    }
  }

  private decodeCursorShapeAsync(item: PendingCursorDecode): void {
    const opts: image.InitializationOptions = {
      size: { width: item.glyph.width, height: item.glyph.height },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.UNPREMUL,
    };
    image.createPixelMap(item.data, opts)
      .then((pm: image.PixelMap): void => {
        hostCursorStore.putDecodedGlyph(item.cursorGen, item.id, item.glyph, pm);
      })
      .catch(() => {
        hilog.warn(LOG_DOMAIN, LOG_TAG, 'Failed to decode cursor glyph %{public}d', item.id);
      });
  }

  private scheduleHubAssetsBump(): void {
    if (this.hubAssetsBumpTimer >= 0) {
      return;
    }
    this.hubAssetsBumpTimer = setTimeout((): void => {
      this.hubAssetsBumpTimer = -1;
      this.hubAssetsRevision += 1;
    }, DECODE_COALESCE_MS);
  }

  private clearHubAssetsBumpTimer(): void {
    if (this.hubAssetsBumpTimer >= 0) {
      clearTimeout(this.hubAssetsBumpTimer);
      this.hubAssetsBumpTimer = -1;
    }
  }

  private decodeAppIconAsync(gen: number, appKey: string, data: ArrayBuffer): void {
    const src: image.ImageSource = image.createImageSource(data);
    src.createPixelMap({ desiredPixelFormat: image.PixelMapFormat.RGBA_8888 })
      .then(async (pm: image.PixelMap): Promise<void> => {
        if (gen !== this.sessionGeneration) {
          releasePixelMapQuietly(pm);
          return;
        }
        const dockAsset: DockIconAsset = await DockIconNormalizer.normalize(pm);
        if (gen !== this.sessionGeneration) {
          releasePixelMapQuietly(pm);
          if (dockAsset.bitmap !== pm) {
            releasePixelMapQuietly(dockAsset.bitmap);
          }
          return;
        }
        const prevApp: image.PixelMap | undefined = this.appIcons.get(appKey);
        const prevDock: DockIconAsset | undefined = this.dockIcons.get(appKey);
        if (prevApp !== undefined) {
          this.appIcons.delete(appKey);
        }
        if (prevDock !== undefined) {
          this.dockIcons.delete(appKey);
        }
        this.appIcons.set(appKey, pm);
        this.dockIcons.set(appKey, dockAsset);
        while (this.appIcons.size > MAX_APP_ICONS) {
          const oldestKey: string | undefined = this.appIcons.keys().next().value;
          if (oldestKey === undefined) {
            break;
          }
          const evictedApp: image.PixelMap | undefined = this.appIcons.get(oldestKey);
          const evictedDock: DockIconAsset | undefined = this.dockIcons.get(oldestKey);
          this.appIcons.delete(oldestKey);
          this.dockIcons.delete(oldestKey);
          if (evictedApp !== undefined) {
            releasePixelMapQuietly(evictedApp);
          }
          if (evictedDock !== undefined && evictedDock.bitmap !== evictedApp) {
            releasePixelMapQuietly(evictedDock.bitmap);
          }
        }
        this.scheduleHubAssetsBump();
        if (prevApp !== undefined && prevApp !== pm) {
          releasePixelMapQuietly(prevApp);
        }
        if (prevDock !== undefined && prevDock.bitmap !== dockAsset.bitmap && prevDock.bitmap !== prevApp) {
          releasePixelMapQuietly(prevDock.bitmap);
        }
      })
      .catch(() => {
        hilog.warn(LOG_DOMAIN, LOG_TAG, 'Failed to decode appIcon for %{public}s', appKey);
      })
      .finally((): void => {
        src.release().catch(() => {});
      });
  }

  private decodeWindowThumbAsync(gen: number, hwndKey: string, data: ArrayBuffer): void {
    const src: image.ImageSource = image.createImageSource(data);
    src.createPixelMap({ desiredPixelFormat: image.PixelMapFormat.RGBA_8888 })
      .then((pm: image.PixelMap): void => {
        if (gen !== this.sessionGeneration) {
          releasePixelMapQuietly(pm);
          return;
        }
        const prev: image.PixelMap | undefined = this.windowThumbs.get(hwndKey);
        if (prev !== undefined) {
          this.windowThumbs.delete(hwndKey);
        }
        this.windowThumbs.set(hwndKey, pm);
        while (this.windowThumbs.size > MAX_WINDOW_THUMBS) {
          const oldestKey: string | undefined = this.windowThumbs.keys().next().value;
          if (oldestKey === undefined) {
            break;
          }
          const evictedPm: image.PixelMap | undefined = this.windowThumbs.get(oldestKey);
          this.windowThumbs.delete(oldestKey);
          if (evictedPm !== undefined) {
            releasePixelMapQuietly(evictedPm);
          }
        }
        this.scheduleHubAssetsBump();
        if (prev !== undefined && prev !== pm) {
          releasePixelMapQuietly(prev);
        }
      })
      .catch(() => {
        hilog.warn(LOG_DOMAIN, LOG_TAG, 'Failed to decode windowThumb for %{public}s', hwndKey);
      })
      .finally((): void => {
        src.release().catch(() => {});
      });
  }

  private releaseAllHubAssets(): void {
    const released: Set<image.PixelMap> = new Set<image.PixelMap>();
    this.appIcons.forEach((pm: image.PixelMap): void => {
      released.add(pm);
    });
    this.dockIcons.forEach((asset: DockIconAsset): void => {
      released.add(asset.bitmap);
    });
    this.windowThumbs.forEach((pm: image.PixelMap): void => {
      released.add(pm);
    });
    this.appIcons.clear();
    this.dockIcons.clear();
    this.windowThumbs.clear();
    this.hubAssetsRevision += 1;
    released.forEach((pm: image.PixelMap): void => {
      releasePixelMapQuietly(pm);
    });
  }

  // ---- Session & Layer Actions ----

  connectDevice(device: DeviceItem, displayOverride: string = ''): void {
    this.ensureInitialized();
    this.resetSessionStateInternal();

    const token: number = this.nextSessionToken++;
    this.activeSessionToken = token;
    this.sessionGeneration += 1;

    const quality: QualityPrefs = appPrefsStore.loadDeviceQualityPrefs(device.id, this.quality.showStatsHud);
    const knownMac: boolean = appPrefsStore.loadHostMac(device.id);

    this.activeDevice = device;
    this.quality = quality;
    this.hostMac = knownMac;
    this.hostLinux = false;
    this.layer = AppLayer.Hub;
    this.sessionPhase = SessionPhase.Connecting;
    this.sessionMessage = '';

    const spec: PhoneDisplaySpec = this.phoneSpec;
    const err: string = RcNative.connect(
      device.id,
      3840,
      2160,
      60,
      quality.relayOnly,
      spec.width,
      spec.height,
      spec.hz,
      WATCH_WINDOWS_HUB,
      token,
      displayOverride,
    );
    if (err && err.length > 0) {
      this.sessionPhase = SessionPhase.Error;
      this.sessionMessage = stringsFor(windowEnv.effectiveLang).localizeNativeMessage(err);
    } else {
      RcNative.setQuality(0, 0, HUB_PREVIEW_SHORT, HUB_PREVIEW_FPS, HUB_PREVIEW_KBPS, false, false);
    }
    this.syncSessionService();
  }

  disconnectSession(): void {
    RcNative.disconnect();
    this.resetSessionStateInternal();
    this.layer = AppLayer.Devices;
  }

  enterFullscreen(windowItem?: RunningWindowItem | null): void {
    const prevActiveWindow: RunningWindowItem | null = this.activeWindow;
    if (windowItem !== undefined && windowItem !== null) {
      this.activeWindow = windowItem;
      RcNative.focusWindow(windowItem.id);
    } else {
      this.activeWindow = null;
      if (prevActiveWindow !== null) {
        RcNative.focusWindow('0');
      }
    }
    this.layer = AppLayer.Fullscreen;
    RcNative.setWatchWindows(WATCH_WINDOWS_OFF);
    this.deferLayerQuality(ENTER_FULLSCREEN_QUALITY_DELAY_MS);
  }

  exitFullscreen(): void {
    const prevActiveWindow: RunningWindowItem | null = this.activeWindow;
    this.releaseVirtualKbm(false);
    this.virtualGamepadOpen = false;
    this.virtualKbmOpen = false;
    this.gamepadController?.setVirtualActive(false);
    this.activeWindow = null;
    this.layer = AppLayer.Hub;
    RcNative.releaseAll();
    if (prevActiveWindow !== null) {
      RcNative.focusWindow('0');
    }
    RcNative.setWatchWindows(WATCH_WINDOWS_HUB);
    this.deferLayerQuality(EXIT_FULLSCREEN_QUALITY_DELAY_MS);
  }

  backToDevices(): void {
    this.disconnectSession();
  }

  confirmInitialDisplay(): boolean {
    if (this.activeSessionToken <= 0) {
      return false;
    }
    return RcNative.confirmInitialDisplay(this.activeSessionToken);
  }

  requestKeyframe(): void {
    RcNative.requestKeyframe();
  }

  fallbackToH264(): boolean {
    if (this.activeSessionToken <= 0) {
      return false;
    }
    return RcNative.fallbackToH264(this.activeSessionToken);
  }

  private resetSessionStateInternal(): void {
    this.activeSessionToken = 0;
    this.sessionGeneration += 1;
    this.clearDecodeTimer();
    this.clearHubAssetsBumpTimer();
    this.clearDeferredQualityTimer();
    this.clearPrivacyTimeoutTimer();
    this.confirmedTouchMonitor = -1;
    this.pendingUnlockSave = null;
    this.releaseAllHubAssets();
    hostCursorStore.reset();
    liveStatsStore.reset();
    this.clipboardSync?.session(null);
    this.gamepadController?.disconnectAll();

    this.activeDevice = null;
    this.sessionPhase = SessionPhase.Idle;
    this.sessionMessage = '';
    this.syncSessionService();
    this.monitors = [];
    this.currentMonitorIndex = 0;
    this.windows = [];
    this.activeWindow = null;
    this.vdriverStatus = VDRIVER_NOT_INSTALLED;
    this.vdriverError = '';
    this.vdisplayError = null;
    this.gamepadDriverStatus = GDRIVER_UNKNOWN;
    this.gamepadDriverError = '';
    this.gamepadDriverBannerDismissed = false;
    this.virtualGamepadOpen = false;
    this.virtualKbmOpen = false;
    this.physicalGamepadCount = 0;
    this.privacyScreen = false;
    this.privacyPhysical = false;
    this.privacyAllowed = false;
    this.privacyNotice = '';
    this.pendingPrivacy = null;
    this.remoteLocked = false;
    this.remoteCanUnlock = false;
    this.unlockBusy = false;
    this.unlockError = null;
    this.vdisplayPref = new VdisplayPref();
    this.sessionMonitorDpi = new Map<string, number>();
    this.createDisplayOpen = false;
    this.createDisplayForNoDisplay = false;
    this.noDisplayDismissed = false;
    this.hintCode = 0;
    this.hintMessage = '';
    this.hasFirstFrame = false;
    this.streamMeta = new StreamMeta();
    this.hostSupportsMultiTouch = false;
    this.hostMac = false;
    this.hostLinux = false;
    this.quality = new QualityPrefs({ showStatsHud: this.quality.showStatsHud });
    this.remoteRelativeMouse = false;
    this.autoUnlockAttemptedToken = 0;
  }

  // ---- Devices, Relay, Trust, Paste & Diagnostics ----

  triggerScan(): void {
    RcNative.triggerScan();
  }

  async pasteCode(rawCode: string): Promise<void> {
    const trimmed: string = rawCode.trim();
    const strings = stringsFor(windowEnv.effectiveLang);
    if (trimmed.length === 0) {
      this.pasteFeedback = { ok: false, message: strings.pasteEmptyError };
      return;
    }
    this.pasteBusy = true;
    try {
      const resultJson: string = await RcNative.pasteCode(trimmed);
      let ok: boolean = false;
      let message: string = strings.pasteParseError;
      if (resultJson && resultJson.length > 0) {
        try {
          const parsed: Record<string, Object> = JSON.parse(resultJson) as Record<string, Object>;
          ok = parsed['ok'] === true;
          if (typeof parsed['message'] === 'string' && (parsed['message'] as string).length > 0) {
            message = strings.localizeNativeMessage(parsed['message'] as string);
          }
        } catch {
          message = strings.localizeNativeMessage(resultJson);
        }
      }
      this.pasteFeedback = { ok, message };
    } finally {
      this.pasteBusy = false;
    }
  }

  clearPasteFeedback(): void {
    this.pasteFeedback = null;
  }

  renameDevice(idHex: string, newName: string): void {
    const cleaned: string = newName.replace(/[\t\r\n]/g, ' ').trim().slice(0, MAX_REMOTE_DEVICE_NAME_LEN);
    dispatchControl({ 'op': 'rename_device', 'id': idHex, 'alias': cleaned });
  }

  rememberDevice(idHex: string): void {
    dispatchControl({ 'op': 'remember_device', 'id': idHex });
  }

  forgetDevice(idHex: string): void {
    dispatchControl({ 'op': 'forget_device', 'id': idHex });
    this.removeUnlockCredential(idHex, true);
    this.clearDeviceKbmOpen(idHex);
  }

  agreeRemember(idHex: string): void {
    dispatchControl({ 'op': 'respond_remember', 'id': idHex, 'accept': true });
  }

  refuseRemember(idHex: string): void {
    dispatchControl({ 'op': 'respond_remember', 'id': idHex, 'accept': false });
  }

  cancelRemember(idHex: string): void {
    dispatchControl({ 'op': 'cancel_remember', 'id': idHex });
  }

  retryDevice(idHex: string): void {
    dispatchControl({ 'op': 'retry_device', 'id': idHex });
  }

  setPrimaryRelay(url: string): void {
    dispatchControl({ 'op': 'set_primary_relay', 'url': url });
  }

  removeOwnRelay(url: string): void {
    RcNative.removeOwnRelay(url);
  }

  private async restoreEasyTier(): Promise<boolean> {
    try {
      const code = await restoreRoomCode(appPrefsStore, sealRoomCode, openRoomCode,
        (value: string): boolean => parseEasyTierCode(value) !== null);
      this.savedRoomCode = code;
      const enabled = code.length > 0 && appPrefsStore.readRoomPrefs().enabled && this.initError === null;
      const applied = !enabled || this.applyNativeRoom(code);
      this.easyTier = new EasyTierState({ installed: true, enabled: enabled && applied, room: parseEasyTierCode(code) });
      if (!applied) {
        return this.easyTierFailure(false);
      }
      return true;
    } catch {
      return this.easyTierFailure(true);
    }
  }

  private applyNativeRoom(code: string): boolean {
    try {
      return RcNative.setEasyTier(code);
    } catch {
      return false;
    }
  }

  private easyTierFailure(storage: boolean): boolean {
    const en = stringsFor(windowEnv.effectiveLang).isEn;
    const message = storage
      ? (en ? 'EasyTier secure storage is unavailable.' : 'EasyTier 安全存储不可用')
      : (en ? 'EasyTier settings were saved but could not be applied.' : 'EasyTier 配置已保存，但未能生效');
    this.showToast(message);
    return false;
  }

  setEasyTier(code: string, enabled: boolean): Promise<boolean> {
    // A single FIFO covers restore, import, save and toggle, including their flushes.
    this.easyTierWork = this.easyTierWork.then(() => this.applyEasyTier(code.trim(), enabled));
    return this.easyTierWork;
  }

  private async applyEasyTier(code: string, enabled: boolean): Promise<boolean> {
    const effectiveCode = code || this.savedRoomCode;
    const room = parseEasyTierCode(effectiveCode);
    if ((code || enabled) && room === null) {
      return false;
    }
    try {
      let encrypted: string | undefined = undefined;
      if (code && code !== this.savedRoomCode) {
        encrypted = await sealRoomCode(code);
      }
      await appPrefsStore.writeRoomPrefs(encrypted, enabled, encrypted !== undefined);
    } catch {
      return this.easyTierFailure(true);
    }
    this.savedRoomCode = effectiveCode;
    const ok = this.applyNativeRoom(enabled ? effectiveCode : '');
    if (!ok) {
      this.easyTier = new EasyTierState({ installed: true, enabled: enabled ? false : this.easyTier.enabled, room });
      return this.easyTierFailure(false);
    }
    this.easyTier = new EasyTierState({ installed: true, enabled, room });
    return true;
  }

  saveEasyTierRoom(name: string, secret: string, peers: string[], enabled: boolean): Promise<boolean> {
    const room = new EasyTierRoom(name.trim(), secret, peers);
    return this.setEasyTier(encodeEasyTierRoom(room), enabled);
  }



  async runNetworkDiagnosis(netInfoJson?: string): Promise<void> {
    this.networkCheck = NETWORK_CHECK_RUNNING;
    try {
      const payload: string = (netInfoJson !== undefined && netInfoJson.length > 0 && netInfoJson !== '{}')
        ? netInfoJson
        : (this.networkWatcher !== null ? await this.networkWatcher.getDoctorNetInfoJson() : '{}');
      const raw: string = await RcNative.diagnoseNetwork(payload, 'harmonyos');
      const report: NetworkCheckReport | null = parseNetworkCheckReport(raw);
      if (report !== null) {
        this.networkCheck = { kind: 'done', report };
      } else {
        this.networkCheck = { kind: 'failed', message: raw || 'Network check failed' };
      }
    } catch (e) {
      this.networkCheck = { kind: 'failed', message: String(e) };
    }
  }

  clearNetworkCheck(): void {
    this.networkCheck = NETWORK_CHECK_IDLE;
  }

  // ---- Monitors, Windows & Virtual Displays ----

  selectMonitor(index: number): void {
    if (index < 0 || index >= this.monitors.length) {
      return;
    }
    const changed: boolean = index !== this.currentMonitorIndex;
    this.activeWindow = null;
    this.currentMonitorIndex = index;
    if (changed && this.hostSupportsMultiTouch) {
      this.sendTouchFrame([]);
    }
    RcNative.selectMonitor(index);
  }

  setMonitorDpi(monitorId: string, dpiPercent: number): void {
    const nextMap: Map<string, number> = new Map<string, number>(this.sessionMonitorDpi);
    if (dpiPercent <= 0) {
      nextMap.delete(monitorId);
    } else {
      nextMap.set(monitorId, dpiPercent);
    }
    this.sessionMonitorDpi = nextMap;
    RcNative.setMonitorDpi(monitorId, dpiPercent);
  }

  setRememberMonitorDpi(enabled: boolean): void {
    if (this.activeDevice === null) {
      return;
    }
    if (!enabled) {
      this.sessionMonitorDpi = new Map<string, number>();
    }
    this.vdisplayPref = this.vdisplayPref.copy({ rememberMonitorDpi: enabled });
    dispatchControl({ 'op': 'set_remember_monitor_dpi', 'id': this.activeDevice.id, 'token': this.activeSessionToken, 'enabled': enabled });
  }

  focusWindow(target: RunningWindowItem | string): void {
    const hwnd: string = typeof target === 'string' ? target : target.id;
    let win: RunningWindowItem | null = typeof target === 'string' ? null : target;
    if (win === null) {
      for (let i = 0; i < this.windows.length; i++) {
        if (this.windows[i].id === hwnd) {
          win = this.windows[i];
          break;
        }
      }
    }
    const alreadySelected: boolean = this.activeWindow !== null && this.activeWindow.id === hwnd;
    if (win !== null) {
      const monitorChanged: boolean = win.monitor >= 0 &&
        win.monitor < this.monitors.length &&
        win.monitor !== this.currentMonitorIndex;
      this.activeWindow = win;
      if (win.monitor >= 0 && win.monitor < this.monitors.length) {
        this.currentMonitorIndex = win.monitor;
      }
      if (monitorChanged && this.hostSupportsMultiTouch) {
        this.sendTouchFrame([]);
      }
    }
    RcNative.focusWindow(hwnd);
    if (alreadySelected && this.layer === AppLayer.Hub && this.sessionPhase === SessionPhase.Connected) {
      this.layer = AppLayer.Fullscreen;
      RcNative.setWatchWindows(WATCH_WINDOWS_OFF);
      this.deferLayerQuality(ENTER_FULLSCREEN_QUALITY_DELAY_MS);
    } else {
      this.applyQualityToNative();
    }
  }

  focusWindowForPreview(hwnd: string): void {
    for (let i = 0; i < this.windows.length; i++) {
      if (this.windows[i].id === hwnd) {
        const win: RunningWindowItem = this.windows[i];
        this.activeWindow = win;
        if (win.monitor >= 0 && win.monitor < this.monitors.length) {
          this.currentMonitorIndex = win.monitor;
        }
        break;
      }
    }
    RcNative.focusWindowForPreview(this.activeSessionToken, hwnd);
  }

  finishLivePreviewFocus(): void {
    dispatchControl({ 'op': 'finish_live_preview_focus', 'token': this.activeSessionToken });
  }

  moveWindowToMonitor(hwnd: string, monitorIndex: number): void {
    const targetIdx: number = Math.max(0, Math.min(255, Math.trunc(monitorIndex)));
    const nextWindows: RunningWindowItem[] = [];
    let updated: boolean = false;
    for (let i = 0; i < this.windows.length; i++) {
      const w: RunningWindowItem = this.windows[i];
      if (w.id === hwnd) {
        const moved: RunningWindowItem = w.copy({ monitor: targetIdx, minimized: false });
        nextWindows.push(moved);
        if (this.activeWindow !== null && this.activeWindow.id === hwnd) {
          this.activeWindow = moved;
        }
        updated = true;
      } else {
        nextWindows.push(w);
      }
    }
    if (updated) {
      this.windows = nextWindows;
    }
    RcNative.moveWindowToMonitor(hwnd, targetIdx);
  }

  openCreateDisplay(forNoDisplay: boolean = false): void {
    this.vdisplayError = null;
    this.createDisplayForNoDisplay = forNoDisplay;
    this.createDisplayOpen = true;
  }

  closeCreateDisplay(): void {
    if (this.createDisplayForNoDisplay) {
      this.noDisplayDismissed = true;
    }
    this.createDisplayOpen = false;
    this.createDisplayForNoDisplay = false;
  }

  private maybeAutoOpenNoDisplay(): void {
    if (
      this.sessionPhase === SessionPhase.Connected &&
      this.hintCode === HINT_NO_DISPLAY &&
      this.vdriverStatus === VDRIVER_INSTALLED &&
      !this.vdisplayPref.hasAuto &&
      !this.noDisplayDismissed &&
      !this.createDisplayOpen &&
      !this.hostMac
    ) {
      this.openCreateDisplay(true);
    }
  }

  dismissNoDisplay(): void {
    this.noDisplayDismissed = true;
    this.createDisplayOpen = false;
    this.createDisplayForNoDisplay = false;
  }

  createVirtualDisplay(
    followController: boolean,
    width: number,
    height: number,
    hz: number,
    markHasAuto: boolean,
    isAutoKind: boolean,
  ): void {
    if (this.activeDevice === null) {
      return;
    }
    this.vdisplayError = null;
    RcNative.createVirtualDisplay(
      this.activeDevice.id,
      followController,
      width,
      height,
      hz,
      markHasAuto,
      isAutoKind,
    );
  }

  closeVirtualDisplay(id: string): void {
    RcNative.closeVirtualDisplay(id);
  }

  installVirtualDisplayDriver(): void {
    RcNative.installVirtualDisplayDriver();
  }

  clearVdisplayError(): void {
    this.vdisplayError = null;
  }

  // ---- Quality, Audio, Privacy & Unlock ----

  updateQuality(next: QualityPrefs): void {
    this.quality = next;
    appPrefsStore.setShowStatsHud(next.showStatsHud);
    if (this.activeDevice !== null) {
      appPrefsStore.saveDeviceQualityPrefs(this.activeDevice.id, next);
    }
    this.applyQualityToNative();
  }

  setRelayOnly(relayOnly: boolean): void {
    const next: QualityPrefs = new QualityPrefs({
      resPreset: this.quality.resPreset,
      fpsPreset: this.quality.fpsPreset,
      mbpsPreset: this.quality.mbpsPreset,
      relayOnly,
      showStatsHud: this.quality.showStatsHud,
    });
    this.quality = next;
    if (this.activeDevice !== null) {
      appPrefsStore.saveDeviceQualityPrefs(this.activeDevice.id, next);
    }
    RcNative.setRelayOnly(relayOnly);
  }

  setShowStatsHud(show: boolean): void {
    this.quality = new QualityPrefs({
      resPreset: this.quality.resPreset,
      fpsPreset: this.quality.fpsPreset,
      mbpsPreset: this.quality.mbpsPreset,
      relayOnly: this.quality.relayOnly,
      showStatsHud: show,
    });
    appPrefsStore.setShowStatsHud(show);
  }

  private deferLayerQuality(delayMs: number): void {
    this.clearDeferredQualityTimer();
    this.deferredQualityAt = Date.now() + delayMs;
    this.deferredQualityTimer = setTimeout((): void => {
      this.deferredQualityTimer = -1;
      this.deferredQualityAt = 0;
      this.applyQualityToNative();
    }, delayMs);
  }

  private clearDeferredQualityTimer(): void {
    if (this.deferredQualityTimer >= 0) {
      clearTimeout(this.deferredQualityTimer);
      this.deferredQualityTimer = -1;
    }
    this.deferredQualityAt = 0;
  }

  private applyQualityToNative(): void {
    if (this.sessionPhase !== SessionPhase.Connected || Date.now() < this.deferredQualityAt) {
      return;
    }
    if (this.layer === AppLayer.Hub) {
      RcNative.setQuality(0, 0, HUB_PREVIEW_SHORT, HUB_PREVIEW_FPS, HUB_PREVIEW_KBPS, false, false);
      return;
    }
    const q: QualityPrefs = this.quality;
    let fitW: number = 0;
    let fitH: number = 0;
    let shortSide: number = 0;
    if (q.resPreset === 0) {
      fitW = 3840;
      fitH = 2160;
      shortSide = 0;
    } else if (q.resPreset === 1) {
      fitW = 0;
      fitH = 0;
      shortSide = 0;
    } else {
      fitW = 0;
      fitH = 0;
      shortSide = Math.max(480, Math.min(2160, q.resPreset));
    }
    const autoFps: boolean = q.fpsPreset === 0;
    const fps: number = autoFps ? 60 : Math.max(15, Math.min(240, q.fpsPreset));
    const kbps: number = q.mbpsPreset > 0 ? q.mbpsPreset * 1000 : 0;
    // Never ask for 4:4:4: this client does not advertise CAN_HEVC444, so the host would ignore it.
    RcNative.setQuality(fitW, fitH, shortSide, fps, kbps, false, autoFps);
  }

  setAudioEnabled(enabled: boolean): void {
    RcNative.setAudioEnabled(enabled);
  }

  toggleAudioEnabled(): void {
    const cur: AudioState = this.audio;
    const nextEnabled: boolean = !(cur.enabled && cur.volume > 0);
    const restoredVol: number = Math.max(1, Math.min(100, cur.lastNonzeroVol > 0 ? cur.lastNonzeroVol : 100));
    this.audio = cur.copy({
      enabled: nextEnabled,
      volume: nextEnabled ? (cur.volume > 0 ? cur.volume : restoredVol) : cur.volume,
    });
    RcNative.setAudioEnabled(true);
    RcNative.toggleAudioEnabled();
  }

  setAudioVolume(volume: number, commit: boolean): void {
    const v: number = Math.max(0, Math.min(100, Math.round(volume)));
    const cur: AudioState = this.audio;
    this.audio = cur.copy({
      enabled: v > 0,
      volume: v,
      lastNonzeroVol: v > 0 ? v : cur.lastNonzeroVol,
    });
    RcNative.setAudioVolume(v, commit);
  }

  setHostAudioVolume(volume: number, commit: boolean): void {
    const v: number = Math.max(0, Math.min(100, Math.round(volume)));
    const cur: AudioState = this.audio;
    this.audio = cur.copy({
      hostVolume: v,
      hostLastNonzeroVol: v > 0 ? v : cur.hostLastNonzeroVol,
    });
    RcNative.setHostAudioVolume(v, commit);
  }

  toggleHostAudioMute(): void {
    const cur: AudioState = this.audio;
    const curDisp: number = cur.displayHostVolume;
    if (curDisp > 0) {
      this.audio = cur.copy({
        hostVolume: 0,
        hostLastNonzeroVol: curDisp,
      });
    } else {
      const restored: number = Math.max(1, Math.min(100, cur.hostLastNonzeroVol > 0 ? cur.hostLastNonzeroVol : 100));
      this.audio = cur.copy({
        hostVolume: restored,
      });
    }
    RcNative.toggleHostAudioMute();
  }

  setAudioOptions(lossless: boolean, channels: number): void {
    const ch: number = channels === 1 ? 1 : 2;
    this.audio = this.audio.copy({ lossless, channels: ch });
    RcNative.setAudioOptions(lossless, ch);
  }

  setPrivacyScreen(on: boolean): void {
    if (this.sessionPhase !== SessionPhase.Connected || !this.privacyAllowed || this.pendingPrivacy !== null) {
      return;
    }
    this.pendingPrivacy = on;
    this.privacyNotice = '';
    this.clearPrivacyTimeoutTimer();
    this.privacyTimeoutTimer = setTimeout((): void => {
      this.privacyTimeoutTimer = -1;
      if (this.pendingPrivacy !== null) {
        this.pendingPrivacy = null;
        this.privacyNotice = stringsFor(windowEnv.effectiveLang).privacyTimeout;
      }
    }, PRIVACY_TIMEOUT_MS);
    RcNative.setPrivacyScreen(on);
  }

  private clearPrivacyTimeoutTimer(): void {
    if (this.privacyTimeoutTimer >= 0) {
      clearTimeout(this.privacyTimeoutTimer);
      this.privacyTimeoutTimer = -1;
    }
  }

  setAutoPrivacy(on: boolean): void {
    if (!this.privacyAllowed || this.activeDevice === null) {
      return;
    }
    this.vdisplayPref = this.vdisplayPref.copy({ autoPrivacy: on });
    dispatchControl({ 'op': 'set_auto_privacy', 'id': this.activeDevice.id, 'token': this.activeSessionToken, 'on': on });
  }

  setPrivacyOverlay(overlay: boolean): void {
    if (
      this.activeDevice === null ||
      this.hostMac ||
      (!overlay && this.hostLinux) ||
      !this.privacyAllowed ||
      this.privacyScreen ||
      this.pendingPrivacy !== null ||
      this.vdisplayPref.privacyOverlay === overlay
    ) {
      return;
    }
    this.vdisplayPref = this.vdisplayPref.copy({ privacyOverlay: overlay });
    RcNative.setPrivacyOverlay(this.activeDevice.id, this.activeSessionToken, overlay);
  }

  setLockOnDisconnect(on: boolean): void {
    if (this.activeDevice === null || !this.privacyAllowed || this.privacyScreen) {
      return;
    }
    this.vdisplayPref = this.vdisplayPref.copy({ lockOnDisconnect: on });
    dispatchControl({ 'op': 'set_lock_on_disconnect', 'id': this.activeDevice.id, 'token': this.activeSessionToken, 'on': on });
  }

  submitUnlockPassword(secret: string, saveToVault: boolean, isPin: boolean = false): void {
    if (this.activeDevice === null || secret.length === 0) {
      return;
    }
    this.unlockBusy = true;
    this.unlockError = null;
    this.pendingUnlockSave = saveToVault
      ? { hostId: this.activeDevice.id, secret, isPin }
      : null;
    RcNative.sendUnlock(secret, isPin, false);
  }

  unlockWithSecret(secret: string, isPin: boolean, autoUnlock: boolean = false): void {
    this.unlockBusy = true;
    this.unlockError = null;
    RcNative.sendUnlock(secret, isPin, autoUnlock);
  }

  async unlockWithVault(hostId: string, autoUnlock: boolean = false): Promise<boolean> {
    const sessionToken: number = this.activeSessionToken;
    const entry = await UnlockVault.decrypt(hostId);
    if (entry === null) {
      if (!autoUnlock && this.activeSessionToken === sessionToken && this.activeDevice?.id === hostId) {
        this.showToast(stringsFor(windowEnv.effectiveLang).unlockCredMissing);
      }
      return false;
    }
    if (this.activeSessionToken !== sessionToken || this.activeDevice?.id !== hostId) {
      return false;
    }
    this.unlockBusy = true;
    this.unlockError = null;
    RcNative.sendUnlock(entry.secret, entry.meta.isPin, autoUnlock);
    return true;
  }

  async saveUnlockCredential(hostId: string, secret: string, isPin: boolean, auto: boolean): Promise<boolean> {
    const strings = stringsFor(windowEnv.effectiveLang);
    const ok: boolean = await UnlockVault.save(hostId, secret, isPin, auto);
    if (ok) {
      this.unlockVaultMeta = UnlockVault.listMeta();
      this.showToast(strings.unlockCredSaved);
    } else {
      this.showToast(strings.unlockCredSaveFailed);
    }
    return ok;
  }

  setUnlockAuto(hostId: string, auto: boolean): void {
    if (UnlockVault.setAuto(hostId, auto)) {
      this.unlockVaultMeta = UnlockVault.listMeta();
    }
  }

  removeUnlockCredential(hostId: string, silent: boolean = false): void {
    const hadMeta: boolean = this.unlockVaultMeta.has(hostId);
    if (UnlockVault.remove(hostId)) {
      this.unlockVaultMeta = UnlockVault.listMeta();
      if (!silent && hadMeta) {
        this.showToast(stringsFor(windowEnv.effectiveLang).unlockCredCleared);
      }
    }
  }

  private maybeAutoUnlock(): void {
    if (this.activeDevice === null || this.autoUnlockAttemptedToken === this.activeSessionToken) {
      return;
    }
    const meta: UnlockVaultMeta | undefined = this.unlockVaultMeta.get(this.activeDevice.id);
    if (meta === undefined || !meta.auto) {
      return;
    }
    this.autoUnlockAttemptedToken = this.activeSessionToken;
    this.unlockWithVault(this.activeDevice.id, true).catch(() => {});
  }

  // ---- Input, Preferences, Gamepad & KBM ----

  sendMouseMove(x: number, y: number): void {
    hostCursorStore.hideHostCursor();
    RcNative.sendMouseMove(Math.round(x), Math.round(y));
  }

  sendMouseDelta(dx: number, dy: number): void {
    hostCursorStore.hideHostCursor();
    RcNative.sendMouseDelta(Math.round(dx), Math.round(dy));
  }

  sendMouseButton(button: number, down: boolean): void {
    RcNative.sendMouseButton(Math.trunc(button), down);
  }

  nativeTouchAllowed(): boolean {
    return (
      this.sessionPhase === SessionPhase.Connected &&
      this.hostSupportsMultiTouch &&
      this.confirmedTouchMonitor >= 0 &&
      this.confirmedTouchMonitor === this.currentMonitorIndex
    );
  }

  sendTouchFrame(words: number[]): void {
    if (words.length > 0 && !this.nativeTouchAllowed()) {
      return;
    }
    RcNative.sendTouchFrame(words);
  }

  sendPen(phase: number, x: number, y: number, pressure: number, tiltX: number, tiltY: number, flags: number): void {
    RcNative.sendPen(
      Math.trunc(phase),
      Math.round(x),
      Math.round(y),
      Math.round(pressure),
      Math.round(tiltX),
      Math.round(tiltY),
      Math.trunc(flags),
    );
  }

  sendWheel(delta: number, horizontal: boolean): void {
    RcNative.sendWheel(Math.round(delta), horizontal);
  }

  sendKey(scan: number, down: boolean): void {
    RcNative.sendKey(Math.trunc(scan), down);
  }

  canInterceptKeys(): boolean {
    return RcNative.canInterceptKeys();
  }

  setKeyIntercept(on: boolean): boolean {
    return RcNative.setKeyIntercept(on);
  }

  sendText(text: string): void {
    RcNative.sendText(text);
  }

  releaseAll(): void {
    RcNative.releaseAll();
  }

  imeTapUp(seq: number): void {
    RcNative.imeTapUp(this.activeSessionToken, seq);
  }

  imeProbe(seq: number, x: number, y: number): void {
    RcNative.imeProbe(this.activeSessionToken, seq, x, y);
  }

  setTouchMode(mode: TouchMode): void {
    this.touchMode = mode;
    appPrefsStore.setTouchMode(mode);
  }

  setNativeMultiTouch(enabled: boolean): void {
    this.nativeMultiTouch = enabled;
    appPrefsStore.setNativeMultiTouch(enabled);
  }

  setFullscreenOrientation(orientation: FullscreenOrientation): void {
    this.fullscreenOrientation = orientation;
    appPrefsStore.setFullscreenOrientation(orientation);
    if (this.layer === AppLayer.Fullscreen) {
      setPreferredOrientation(orientation);
    }
  }

  setThemeMode(mode: ThemeMode): void {
    this.themeMode = mode;
    appPrefsStore.setThemeMode(mode);
    applyThemeMode(mode);
    windowEnv.syncFromStorage();
  }

  setAppLanguage(language: AppLanguage): void {
    this.appLanguage = language;
    appPrefsStore.setAppLanguage(language);
    const systemLang: string | undefined = AppStorage.get<string>('rcSystemLang');
    const resolvedSystem: 'zh' | 'en' = (systemLang !== undefined && systemLang.length > 0)
      ? (systemLang.toLowerCase().startsWith('zh') ? 'zh' : 'en')
      : 'zh';
    const effective: 'zh' | 'en' = language === AppLanguage.En
      ? 'en'
      : (language === AppLanguage.Zh ? 'zh' : resolvedSystem);
    AppStorage.setOrCreate<string>('rcAppLang', language);
    AppStorage.setOrCreate<number>('rcLangVersion', windowEnv.langVersion + 1);
    windowEnv.syncFromStorage({ effectiveLang: effective, langVersion: windowEnv.langVersion + 1 });
    // Native diagnostics still need the chosen language when engine initialization failed.
    RcNative.setLanguage(effective);
  }

  setCustomName(name: string): void {
    const cleaned: string = name.replace(/[\t\r\n]/g, ' ').trim().slice(0, MAX_DEVICE_NAME_LEN);
    const custom: string = cleaned === this.modelName ? '' : cleaned;
    if (custom === this.customName) {
      return;
    }
    this.customName = custom;
    appPrefsStore.setCustomName(custom);
    dispatchControl({ 'op': 'set_device_name', 'name': custom.length > 0 ? custom : this.modelName });
  }

  updateFeedbackPrefs(prefs: FeedbackPrefs): void {
    this.feedbackPrefs = prefs;
    windowEnv.glassTranslucency = prefs.glassTranslucency;
    windowEnv.glassBlur = prefs.glassBlur;
    appPrefsStore.saveFeedbackPrefs(prefs);
  }

  setClipboardSyncEnabled(enabled: boolean): void {
    this.clipboardSyncEnabled = enabled;
    appPrefsStore.setClipboardSyncEnabled(enabled);
    this.clipboardSync?.enabled(enabled);
  }

  sendClipboardNow(): void {
    this.clipboardSync?.sendNow();
  }

  setVirtualGamepadOpen(open: boolean): void {
    if (open && this.gamepadDriverStatus === GDRIVER_UNKNOWN) {
      const en: boolean = stringsFor(windowEnv.effectiveLang).isEn;
      this.showToast(
        en
          ? 'Remote PC is on an older version; update it to use gamepad'
          : '对方电脑版本较旧，请先更新电脑端以支持手柄',
      );
      return;
    }
    this.virtualGamepadOpen = open;
    if (open) {
      if (this.virtualKbmOpen) {
        this.releaseVirtualKbm(true);
      }
      this.virtualKbmOpen = false;
      if (this.activeDevice !== null) {
        this.saveDeviceKbmOpen(this.activeDevice.id, false);
      }
    }
    this.gamepadController?.setVirtualActive(open);
  }

  updateVirtualGamepadState(
    buttons: number,
    lt: number,
    rt: number,
    lx: number,
    ly: number,
    rx: number,
    ry: number,
  ): void {
    this.gamepadController?.updateVirtualState(buttons, lt, rt, lx, ly, rx, ry);
  }

  installGamepadDriver(): void {
    this.gamepadDriverBannerDismissed = false;
    RcNative.installGamepadDriver();
  }

  dismissGamepadDriverBanner(): void {
    this.gamepadDriverBannerDismissed = true;
  }

  setVirtualKbmOpen(open: boolean): void {
    if (!open && this.virtualKbmOpen) {
      this.releaseVirtualKbm(true);
    }
    this.virtualKbmOpen = open;
    if (this.activeDevice !== null) {
      this.saveDeviceKbmOpen(this.activeDevice.id, open);
    }
    if (open) {
      this.virtualGamepadOpen = false;
      this.gamepadController?.setVirtualActive(false);
    }
  }

  acknowledgeVirtualKbmRiskNotice(): void {
    this.kbmStore?.acknowledgeRiskNotice();
    this.virtualKbmRiskNoticeAcknowledged = true;
    appPrefsStore.setVirtualKbmRiskNoticeAcknowledged(true);
  }

  selectKbmProfile(id: string): void {
    if (this.kbmStore === null) {
      return;
    }
    this.kbmStore.select(id);
    this.syncKbmStateFromStore();
  }

  createKbmProfile(name: string): KbmProfile | null {
    if (this.kbmStore === null) {
      return null;
    }
    const created: KbmProfile = this.kbmStore.create(name);
    this.syncKbmStateFromStore();
    return created;
  }

  duplicateKbmProfile(id: string, customSuffix: string): KbmProfile | null {
    if (this.kbmStore === null) {
      return null;
    }
    const dup: KbmProfile = this.kbmStore.duplicate(id, customSuffix);
    this.syncKbmStateFromStore();
    return dup;
  }

  renameKbmProfile(id: string, name: string): void {
    if (this.kbmStore === null) {
      return;
    }
    this.kbmStore.rename(id, name);
    this.syncKbmStateFromStore();
  }

  deleteKbmProfile(id: string): boolean {
    if (this.kbmStore === null) {
      return false;
    }
    const ok: boolean = this.kbmStore.delete(id, Date.now());
    if (ok) {
      this.syncKbmStateFromStore();
      this.kbmUndoVisible = true;
      this.clearKbmUndoTimer();
      this.kbmUndoTimer = setTimeout((): void => {
        this.kbmUndoTimer = -1;
        this.kbmUndoVisible = false;
      }, 3000);
    }
    return ok;
  }

  undoDeleteKbmProfile(): boolean {
    if (this.kbmStore === null) {
      return false;
    }
    const ok: boolean = this.kbmStore.undoDelete(Date.now());
    this.clearKbmUndoTimer();
    this.kbmUndoVisible = false;
    if (ok) {
      this.syncKbmStateFromStore();
    }
    return ok;
  }

  updateKbmLayout(id: string, portrait: boolean, controls: KbmControl[], customSuffix: string): KbmProfile | null {
    if (this.kbmStore === null) {
      return null;
    }
    const updated: KbmProfile = this.kbmStore.updateLayout(id, portrait, controls, customSuffix);
    this.syncKbmStateFromStore();
    return updated;
  }

  updateKbmSettings(
    id: string,
    cameraMode: KbmCameraMode,
    sensitivity: number,
    opacity: number,
    blankTapMode?: KbmBlankTapMode,
    gyroMode?: KbmGyroMode,
    gyroSensitivity?: number,
  ): KbmProfile | null {
    if (this.kbmStore === null) {
      return null;
    }
    const updated: KbmProfile = this.kbmStore.updateSettings(
      id,
      cameraMode,
      sensitivity,
      opacity,
      blankTapMode,
      gyroMode,
      gyroSensitivity,
    );
    this.syncKbmStateFromStore();
    return updated;
  }

  updateKbmBlankTapMode(mode: KbmBlankTapMode): void {
    if (this.kbmStore === null) {
      return;
    }
    this.kbmStore.updateBlankTapMode(mode);
    this.syncKbmStateFromStore();
  }

  updateKbmGyro(mode: KbmGyroMode, sensitivity: number): void {
    if (this.kbmStore === null) {
      return;
    }
    this.kbmStore.updateGyro(mode, sensitivity);
    this.syncKbmStateFromStore();
  }

  importKbmShareCode(raw: string): KbmImportResult {
    if (this.kbmStore === null) {
      return VirtualKbmCodec.decodeShareCode(raw);
    }
    const res: KbmImportResult = this.kbmStore.importShareCode(raw);
    if (res.ok) {
      this.syncKbmStateFromStore();
    }
    return res;
  }

  exportKbmShareCode(profile: KbmProfile): string {
    return VirtualKbmCodec.encodeShareCode(profile);
  }

  saveKbmPillPos(portrait: boolean, pos: KbmPillPos): void {
    if (this.kbmStore === null) {
      return;
    }
    this.kbmPillPositions = this.kbmStore.savePillPos(portrait, pos);
  }

  private syncKbmStateFromStore(): void {
    if (this.kbmStore === null) {
      return;
    }
    const active: KbmProfile = this.kbmStore.currentProfile;
    this.kbmProfiles = this.kbmStore.profiles;
    this.kbmActiveProfile = active;
    this.virtualKbmActiveProfileId = active.id;
    this.virtualKbmRiskNoticeAcknowledged = this.kbmStore.riskNoticeAcknowledged;
    this.kbmPillPositions = this.kbmStore.pillPositions();
    appPrefsStore.setVirtualKbmActiveProfileId(active.id);
  }

  private clearKbmUndoTimer(): void {
    if (this.kbmUndoTimer >= 0) {
      clearTimeout(this.kbmUndoTimer);
      this.kbmUndoTimer = -1;
    }
  }

  // ---- File & Text Transfer Actions ----

  async pickAndSendFiles(peerId: string): Promise<void> {
    const picked: PickedFile[] = await filePicker.pickFiles();
    if (picked.length === 0) {
      return;
    }
    const paths: string[] = [];
    for (let i = 0; i < picked.length; i++) {
      paths.push(picked[i].stagedPath);
    }
    this.sendFilesToPeer(peerId, paths);
  }

  private findDeviceById(peerId: string): DeviceItem | null {
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].id === peerId) {
        return this.devices[i];
      }
    }
    return null;
  }

  sendFilesToPeer(peerId: string, paths: ReadonlyArray<string>): boolean {
    const strings = stringsFor(windowEnv.effectiveLang);
    const dev: DeviceItem | null = this.findDeviceById(peerId);
    if (dev === null || !dev.isOnline) {
      this.showToast(strings.fileTargetUnavailable(dev !== null ? dev.status : 'offline'));
      return false;
    }
    if (paths.length === 0) {
      this.showToast(strings.fileNoItems);
      return false;
    }
    const ok: boolean = RcNative.sendFiles(JSON.stringify({
      peer: peerId,
      job_id: newTransferIdHex(),
      sources: paths,
    }));
    if (!ok) {
      this.showToast(strings.fileStartError);
    }
    return ok;
  }

  sendTextToPeer(peerId: string, text: string): boolean {
    const strings = stringsFor(windowEnv.effectiveLang);
    const dev: DeviceItem | null = this.findDeviceById(peerId);
    if (dev === null || !dev.isOnline) {
      this.showToast(strings.fileTargetUnavailable(dev !== null ? dev.status : 'offline'));
      return false;
    }
    if (!validTransferText(text)) {
      this.showToast(strings.textInvalid);
      return false;
    }
    const ok: boolean = RcNative.sendFileText(JSON.stringify({
      peer: peerId,
      text,
    }));
    if (!ok) {
      this.showToast(strings.fileStartError);
    }
    return ok;
  }

  cancelFileTransfer(jobId: string): boolean {
    if (jobId.length === 0) {
      return false;
    }
    return RcNative.cancelFileTransfer(JSON.stringify({ job_id: jobId }));
  }

  retryFileTransfer(jobId: string): boolean {
    if (jobId.length === 0) {
      return false;
    }
    this.dismissedTransferIds.delete(jobId);
    const ok: boolean = RcNative.retryFileTransfer(JSON.stringify({ job_id: jobId }));
    if (!ok) {
      this.showToast(stringsFor(windowEnv.effectiveLang).fileStartError);
    }
    return ok;
  }

  dismissFileTransfer(jobId: string): void {
    if (jobId.length === 0) {
      return;
    }
    let dismissedPath: string | null = null;
    for (let i = 0; i < this.fileTransfers.length; i++) {
      if (this.fileTransfers[i].jobId === jobId) {
        dismissedPath = this.fileTransfers[i].primarySavedPath;
        break;
      }
    }
    this.dismissedTransferIds.add(jobId);
    this.fileTransfers = this.fileTransfers.filter((job: TransferJobSnapshot): boolean => job.jobId !== jobId);
    if (dismissedPath !== null && this.lastReceivedFile !== null && this.lastReceivedFile.uri === dismissedPath) {
      this.lastReceivedFile = null;
    }
  }

  clearFinishedFileTransfers(): void {
    const remaining: TransferJobSnapshot[] = [];
    for (let i = 0; i < this.fileTransfers.length; i++) {
      const job: TransferJobSnapshot = this.fileTransfers[i];
      if (isTransferActive(job.phase)) {
        remaining.push(job);
      } else {
        this.dismissedTransferIds.add(job.jobId);
      }
    }
    this.fileTransfers = remaining;
    this.lastReceivedFile = null;
  }

  copyReceivedText(item: ReceivedTextItem): boolean {
    try {
      const sysBoard: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, item.text);
      sysBoard.setDataSync(data);
      this.dismissReceivedText(item);
      return true;
    } catch {
      this.showToast(stringsFor(windowEnv.effectiveLang).textActionFailed);
      return false;
    }
  }

  dismissReceivedText(item: ReceivedTextItem): void {
    this.receivedTexts = this.receivedTexts.filter((t: ReceivedTextItem): boolean => t.id !== item.id);
    if (this.incomingTextBanner !== null && this.incomingTextBanner.id === item.id) {
      this.incomingTextBanner = this.receivedTexts.length > 0 ? this.receivedTexts[0] : null;
    }
    if (this.previewTextItem !== null && this.previewTextItem.id === item.id) {
      this.previewTextItem = null;
    }
  }

  dismissLastReceivedFile(): void {
    this.lastReceivedFile = null;
  }

  openRemoteFileTransferDir(): void {
    RcNative.openFileTransferDir();
  }

  openReceiveFolder(): void {
    const ctx: common.UIAbilityContext | undefined = getActiveAbilityContext();
    const strings = stringsFor(windowEnv.effectiveLang);
    if (ctx === undefined || ctx.filesDir.length === 0) {
      this.showToast(strings.fileOpenFolderFailed('RemoteControl'));
      return;
    }
    const dirPath: string = `${ctx.filesDir}/RemoteControl`;
    try {
      if (!fileIo.accessSync(dirPath)) {
        fileIo.mkdirSync(dirPath, true);
      }
    } catch {
      // Directory may already exist.
    }
    const uri: string = fileUri.getUriFromPath(dirPath);
    const want: Want = {
      action: 'ohos.want.action.viewData',
      uri: uri,
      type: 'resource/folder',
    };
    ctx.startAbility(want).catch(() => {
      const fallbackWant: Want = {
        bundleName: 'com.huawei.hmos.filemanager',
        abilityName: 'MainAbility',
        parameters: {
          fileUri: uri,
        },
      };
      ctx.startAbility(fallbackWant).catch(() => {
        this.showToast(strings.fileOpenFolderFailed(dirPath));
      });
    });
  }

  setSharedItems(items: SharedTransferItems | null): void {
    this.sharedItems = items;
  }

  clearSharedItems(): void {
    this.sharedItems = null;
  }

  openTextPreview(item: ReceivedTextItem): void {
    this.previewTextItem = item;
  }

  closeTextPreview(): void {
    this.previewTextItem = null;
  }

  openSendTextDialog(device: DeviceItem): void {
    this.sendTextTarget = device;
  }

  closeSendTextDialog(): void {
    this.sendTextTarget = null;
  }

  private handleIncomingText(peer: string, text: string): void {
    if (!validTransferText(text)) {
      return;
    }
    this.textSeq += 1;
    const item: ReceivedTextItem = {
      id: `txt_${this.textSeq}`,
      peer,
      text,
      isLink: isWebLink(text),
    };
    this.receivedTexts = [item].concat(this.receivedTexts);
    this.incomingTextBanner = item;
    if (!this.inForeground) {
      const strings = stringsFor(windowEnv.effectiveLang);
      const preview: string = text.length > 80 ? `${text.slice(0, 80)}...` : text;
      this.publishBackgroundNotification(INCOMING_TEXT_NOTIFICATION_ID, strings.textReceived, preview);
    }
  }

  private handleFileTransfersUpdated(jobs: ReadonlyArray<TransferJobSnapshot>): void {
    const strings = stringsFor(windowEnv.effectiveLang);
    const liveIds: Set<string> = new Set<string>();

    for (let i = 0; i < jobs.length; i++) {
      const job: TransferJobSnapshot = jobs[i];
      liveIds.add(job.jobId);
      const prevPhase: string | undefined = this.lastTransferPhases.get(job.jobId);
      this.lastTransferPhases.set(job.jobId, job.phase);

      if (isTransferActive(job.phase)) {
        this.seenTerminalTransfers.delete(job.jobId);
        this.dismissedTransferIds.delete(job.jobId);
        continue;
      }
      const prevTerminal: string | undefined = this.seenTerminalTransfers.get(job.jobId);
      if (prevTerminal === job.phase) {
        continue;
      }
      this.seenTerminalTransfers.set(job.jobId, job.phase);
      if (job.phase === 'Completed') {
        if (job.direction === 'Receive' && job.primarySavedPath !== null) {
          this.lastReceivedFile = {
            name: transferFileName(job.primarySavedPath),
            uri: job.primarySavedPath,
          };
        }
        if (prevPhase !== 'Completed') {
          if (!this.inForeground) {
            const title: string = job.title.length > 0 ? job.title : strings.fileComplete;
            this.publishBackgroundNotification(TRANSFER_DONE_NOTIFICATION_ID, title, strings.fileComplete);
          } else if (job.direction !== 'Receive' || this.layer !== AppLayer.Devices) {
            this.showToast(strings.fileComplete);
          }
        }
      } else if (job.phase === 'Failed') {
        this.showToast(strings.fileTransferError(job.errorMessage));
      }
    }

    const trackedIds: string[] = Array.from(this.lastTransferPhases.keys());
    for (let i = 0; i < trackedIds.length; i++) {
      if (!liveIds.has(trackedIds[i])) {
        this.lastTransferPhases.delete(trackedIds[i]);
      }
    }

    this.fileTransfers = jobs.filter((job: TransferJobSnapshot): boolean => !this.dismissedTransferIds.has(job.jobId));
    this.syncSessionService();
  }

  private syncSessionService(): void {
    const notif: TransferNotificationContent | null = activeTransferNotification(this.fileTransfers);
    const activeSession: boolean = this.activeDevice !== null && (
      this.sessionPhase === SessionPhase.Connecting ||
      this.sessionPhase === SessionPhase.WaitingConsent ||
      this.sessionPhase === SessionPhase.Connected ||
      this.sessionPhase === SessionPhase.Paused
    );
    const keepAlive: boolean = activeSession || notif !== null;
    if (keepAlive) {
      this.clearSessionStopTimer();
      this.sessionService?.start();
    } else if (this.sessionStopTimer < 0) {
      this.sessionStopTimer = setTimeout((): void => {
        this.sessionStopTimer = -1;
        this.sessionService?.stop();
      }, SessionService.STOP_DELAY_MS);
    }
    if (notif !== null) {
      const now: number = Date.now();
      const titleChanged: boolean = notif.title !== this.lastTransferNotifTitle;
      if (titleChanged || now - this.lastTransferNotifMs >= TRANSFER_PROGRESS_THROTTLE_MS) {
        this.lastTransferNotifMs = now;
        this.lastTransferNotifTitle = notif.title;
        this.sessionService?.updateTransferProgress(notif.title, notif.text);
      }
    } else {
      this.lastTransferNotifMs = 0;
      this.lastTransferNotifTitle = '';
      this.sessionService?.clearTransferProgress();
    }
  }

  private clearSessionStopTimer(): void {
    if (this.sessionStopTimer >= 0) {
      clearTimeout(this.sessionStopTimer);
      this.sessionStopTimer = -1;
    }
  }

  private publishBackgroundNotification(id: number, title: string, text: string): void {
    const req: notificationManager.NotificationRequest = {
      id,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title,
          text,
        },
      },
      isOngoing: false,
      isUnremovable: false,
    };
    notificationManager.publish(req).catch((err: Object): void => {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'publish background notification failed: %{public}s', String(err));
    });
  }

  // ---- Toast helper ----

  showToast(message: string): void {
    this.toastMessage = message;
    this.clearToastTimer();
    this.toastTimer = setTimeout((): void => {
      this.toastTimer = -1;
      this.toastMessage = null;
    }, TOAST_AUTO_CLEAR_MS);
  }

  consumeToast(): void {
    this.clearToastTimer();
    this.toastMessage = null;
  }

  private clearToastTimer(): void {
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
      this.toastTimer = -1;
    }
  }
}

export const rcAppStore: RcAppStore = new RcAppStore();
