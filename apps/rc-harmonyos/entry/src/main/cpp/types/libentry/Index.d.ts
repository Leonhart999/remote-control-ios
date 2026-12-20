export interface StatsUpdate {
  fps: number;
  kbps: number;
  rttMs: number;
  pathKind: string;
}

export interface HintUpdate {
  code: number;
  message: string;
}

export interface DriverStatusUpdate {
  status: number;
  error: string;
}

export interface PrivacyScreenUpdate {
  on: boolean;
  error: string;
  allowed: boolean;
}

export interface GamepadRumbleUpdate {
  slot: number;
  largeMotor: number;
  smallMotor: number;
}

export interface ImeTargetUpdate {
  seq: number;
  field: number;
}

export interface LockStateUpdate {
  locked: boolean;
  canUnlock: boolean;
}

export interface UnlockResultUpdate {
  ok: boolean;
  reason: number;
}

export interface AppIconUpdate {
  key: string;
  png: ArrayBuffer;
}

export interface WindowThumbUpdate {
  hwnd: string;
  png: ArrayBuffer;
}

export interface CursorShapeUpdate {
  id: number;
  width: number;
  height: number;
  dispW: number;
  dispH: number;
  hotX: number;
  hotY: number;
  rgba: ArrayBuffer;
}

export interface Update {
  hasPicture: boolean;
  devices?: string;
  state?: string;
  message?: string;
  notice?: string;
  filePending?: string[];
  fileTransfers?: string[];
  width?: number;
  height?: number;
  encoder?: string;
  streamFps?: number;
  maxKbps?: number;
  monitors?: string;
  current?: number;
  windows?: string;
  appIcons?: AppIconUpdate[];
  windowThumbs?: WindowThumbUpdate[];
  stats?: StatsUpdate;
  hint?: HintUpdate;
  audio?: string;
  clipboard?: string;
  clipboardImage?: ArrayBuffer;
  cursorX?: number;
  cursorY?: number;
  cursorHidden?: boolean;
  cursorUse?: number;
  cursorMeta?: number;
  cursorShapes?: CursorShapeUpdate[];
  vdriverStatus?: DriverStatusUpdate;
  vdisplayError?: string;
  vdisplayPref?: string;
  privacyScreen?: PrivacyScreenUpdate;
  routeRelayOnly?: boolean;
  hostMac?: boolean;
  touchCapability?: boolean;
  imeSupported?: boolean;
  imeTarget?: ImeTargetUpdate;
  relativeMouse?: boolean;
  gamepadRumble?: GamepadRumbleUpdate;
  gamepadDriver?: DriverStatusUpdate;
  lockState?: LockStateUpdate;
  unlockResult?: UnlockResultUpdate;
}

export const initSecure: (directory: string, tablet: boolean, seed: Uint8Array) => Promise<string>;
/** @deprecated Fails closed. Use initSecureCore in Services. */
export const init: (directory: string, tablet: boolean) => Promise<string>;
export const paste: (code: string) => Promise<string>;
export const diagnose: (netInfoJson: string, platform: string) => Promise<string>;
export interface BackgroundActivity {
  ended: boolean;
  fileTransfers?: string[];
}
export const pollActivity: () => BackgroundActivity;
export const poll: () => Update | undefined;
export const scan: () => void;
export const setCursorLocked: (windowId: number, locked: boolean) => boolean;
export const microphoneStatus: () => number;
export const requestMicrophone: () => boolean;
export const stopMicrophone: () => void;
export const foreground: (active: boolean) => void;
export const setLanguage: (lang: string) => void;
export const setDeviceName: (name: string) => void;
export const rename: (id: string, alias: string) => void;
export const setRelayOnly: (relayOnly: boolean) => void;
export const remember: (id: string) => void;
export const agree: (id: string) => void;
export const refuse: (id: string) => void;
export const cancel: (id: string) => void;
export const forget: (id: string) => void;
export const retry: (id: string) => void;
export const primaryRelay: (url: string) => void;
export const removeRelay: (url: string) => void;
export const connect: (
  id: string,
  width: number,
  height: number,
  relayOnly: boolean,
  fps?: number,
  screenHz?: number,
  watchWindows?: number,
  displayOverride?: string
) => string;
export const disconnect: () => void;
export const monitor: (index: number) => void;
export const surface: (id: string) => void;
export const detachSurface: (id: string) => void;
export const move: (x: number, y: number) => void;
export const button: (button: number, down: boolean) => void;
export const imeTapUp: (seq: number) => void;
export const wheel: (delta: number, horizontal: boolean) => void;
export const key: (scan: number, down: boolean) => void;
export const text: (text: string) => void;
export const release: () => void;
export const setAudioDeviceRate: (hz: number) => void;
export const toggleAudio: () => void;
export const clipboard: (text: string) => void;
export const clipboardImage: (png: ArrayBuffer) => void;
export const setBroadcasts: (csv: string) => void;
export const setLocalSubnets: (csv: string) => void;
export const networkChanged: () => void;
export const confirmInitialDisplay: () => boolean;
export const setWatchWindows: (mode: number) => void;
export const setAudioEnabled: (enabled: boolean) => void;
export const setAudioVolume: (volume: number, commit: boolean) => void;
export const setHostAudioVolume: (volume: number, commit: boolean) => void;
export const toggleHostAudioMute: () => void;
export const setAudioOptions: (lossless: boolean, channels: number) => void;
export const focusWindow: (hwnd: string) => void;
export const focusWindowForPreview: (hwnd: string) => void;
export const finishLivePreviewFocus: () => void;
export const moveWindowToMonitor: (hwnd: string, monitor: number) => void;
export const createVirtualDisplay: (
  id: string,
  followController: boolean,
  width: number,
  height: number,
  hz: number,
  markHasAuto: boolean,
  isAutoKind: boolean
) => void;
export const closeVirtualDisplay: (id: string) => void;
export const installVirtualDisplayDriver: () => void;
export const setPrivacyScreen: (on: boolean) => void;
export const setAutoPrivacy: (id: string, on: boolean) => void;
export const setLockOnDisconnect: (id: string, on: boolean) => void;
export const sendLockOnDisconnect: (id: string, on: boolean) => void;
export const setMonitorDpi: (id: string, dpi: number) => void;
export const setRememberMonitorDpi: (id: string, enabled: boolean) => void;
export const requestKeyframe: () => void;
export const setQuality: (
  fitW: number,
  fitH: number,
  shortSide: number,
  fps: number,
  kbps: number,
  yuv444: boolean,
  autoFps: boolean
) => void;
export const mouseDelta: (dx: number, dy: number) => void;
export const sendPen: (
  phase: number,
  x: number,
  y: number,
  pressure: number,
  tiltX: number,
  tiltY: number,
  flags: number
) => void;
export const sendTouchFrame: (words: Int32Array) => void;
export const sendGamepadState: (
  slot: number,
  activeMask: number,
  buttons: number,
  lt: number,
  rt: number,
  lx: number,
  ly: number,
  rx: number,
  ry: number
) => void;
export const installGamepadDriver: () => void;
export const sendUnlock: (secret: string, isPin: boolean, autoUnlock: boolean) => void;
export const acceptFiles: (json: string) => boolean;
export const declineFiles: (json: string) => boolean;
export const sendFiles: (json: string) => boolean;
export const sendFileText: (json: string) => boolean;
export const pullFiles: (json: string) => boolean;
export const decodeRoom: (code: string) => string;
export const setEasyTier: (code: string) => boolean;
export const easyTierAvailable: () => boolean;
