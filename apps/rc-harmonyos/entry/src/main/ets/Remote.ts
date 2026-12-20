export type AppLayer = 'devices' | 'hub' | 'fullscreen';
export type TouchMode = 'trackpad' | 'direct';
export type FullscreenOrientation = 'auto' | 'landscape' | 'portrait';
export type HapticLevel = 'off' | 'light' | 'medium' | 'strong';
export type SessionPhase = 'idle' | 'connecting' | 'waiting_consent' | 'connected' | 'paused' | 'disconnected' | 'error';

export const VDISP_KIND_NONE = 0;
export const VDISP_KIND_PERSISTENT = 1;
export const VDISP_KIND_TEMP = 2;
export const VDISP_KIND_AUTO = 3;

export const VDRIVER_NOT_INSTALLED = 0;
export const VDRIVER_INSTALLING = 1;
export const VDRIVER_INSTALLED = 2;
export const VDRIVER_FAILED = 3;

export const GDRIVER_UNKNOWN = -1;
export const GDRIVER_NOT_INSTALLED = 0;
export const GDRIVER_INSTALLING = 1;
export const GDRIVER_INSTALLED = 2;
export const GDRIVER_FAILED = 3;

export const HINT_NO_DISPLAY = 1;
export const HINT_RDP = 4;
export const HINT_MAC_PERMISSION = 5;
export const HINT_ELEVATED = 6;
export const MAX_VIRTUAL_DISPLAYS = 4;

export const GP_DPAD_UP = 0x0001;
export const GP_DPAD_DOWN = 0x0002;
export const GP_DPAD_LEFT = 0x0004;
export const GP_DPAD_RIGHT = 0x0008;
export const GP_START = 0x0010;
export const GP_BACK = 0x0020;
export const GP_LTHUMB = 0x0040;
export const GP_RTHUMB = 0x0080;
export const GP_LB = 0x0100;
export const GP_RB = 0x0200;
export const GP_GUIDE = 0x0400;
export const GP_A = 0x1000;
export const GP_B = 0x2000;
export const GP_X = 0x4000;
export const GP_Y = 0x8000;

export const SCAN_ESC = 0x01;
export const SCAN_BACKSPACE = 0x0e;
export const SCAN_TAB = 0x0f;
export const SCAN_ENTER = 0x1c;
export const SCAN_CTRL = 0x1d;
export const SCAN_SHIFT = 0x2a;
export const SCAN_ALT = 0x38;
export const SCAN_SPACE = 0x39;
export const SCAN_CAPS = 0x3a;
export const SCAN_F1 = 0x3b;
export const SCAN_F11 = 0x57;
export const SCAN_F12 = 0x58;
export const SCAN_RCTRL = 0xe01d;
export const SCAN_RALT = 0xe038;
export const SCAN_HOME = 0xe047;
export const SCAN_UP = 0xe048;
export const SCAN_PGUP = 0xe049;
export const SCAN_LEFT = 0xe04b;
export const SCAN_RIGHT = 0xe04d;
export const SCAN_END = 0xe04f;
export const SCAN_DOWN = 0xe050;
export const SCAN_PGDN = 0xe051;
export const SCAN_INSERT = 0xe052;
export const SCAN_DELETE = 0xe053;
export const SCAN_WIN = 0xe05b;

export interface Device {
  id: string;
  short_id: string;
  name: string;
  form?: string;
  status: string;
  rtt_ms: number;
  path: string;
  on_lan: boolean;
  remembered: boolean;
  has_self_hosted_relay?: boolean;
  ask: string;
  error: string;
}

export interface Relay {
  url: string;
  host: string;
  primary: boolean;
}

export interface Lobby {
  device_id?: string;
  own_relay_count?: number;
  devices: Device[];
  own_relays: Relay[];
}

export interface NetworkCheckItem {
  id: string;
  level: string;
  title: string;
  value: string;
  detail: string;
}

export interface NetworkCheckReport {
  ok: boolean;
  level: string;
  summary: string;
  elapsed_ms: number;
  checks: NetworkCheckItem[];
  plain_text: string;
}

export interface PasteResult {
  ok: boolean;
  message: string;
}

export interface Monitor {
  index: number;
  name: string;
  id: string;
  x: number;
  y: number;
  width: number;
  height: number;
  primary: boolean;
  rotation: number;
  hz: number;
  isVirtual: boolean;
  kind: number;
  slot: number;
  dpiPercent: number;
  dpiSteps: number[];
}

export interface RunningWindowItem {
  hwnd: string;
  appKey: string;
  appName: string;
  title: string;
  monitor: number;
  minimized: boolean;
  rx: number;
  ry: number;
  rw: number;
  rh: number;
}

export interface AudioState {
  enabled: boolean;
  volume: number;
  lastNonzeroVol: number;
  channels: number;
  lossless: boolean;
  activeRateHz: number;
  hostVolume: number;
  hostLastNonzeroVol: number;
}

export interface VdisplayPref {
  lastDisplayId: string;
  hasAuto: boolean;
  autoMode: boolean;
  customW: number;
  customH: number;
  customHz: number;
  autoPrivacy: boolean;
  lockOnDisconnect: boolean;
  rememberMonitorDpi: boolean;
  monitorDpi: Record<string, number>;
}

export interface PhoneDisplaySpec {
  width: number;
  height: number;
  hz: number;
}

export interface QualityPrefs {
  resPreset: number;
  fpsPreset: number;
  mbpsPreset: number;
  yuv444: boolean;
  showStatsHud: boolean;
}

export interface LiveStats {
  fps: number;
  kbps: number;
  rttMs: number;
  pathKind: string;
}

export interface FeedbackPrefs {
  trackpadRipple: boolean;
  trackpadHoldRing: boolean;
  trackpadHaptic: HapticLevel;
  directRipple: boolean;
  directHoldRing: boolean;
  directHaptic: HapticLevel;
  nativeTouchHaptic: HapticLevel;
  keyboardWheelHaptic: HapticLevel;
  uiHaptic: HapticLevel;
  showScrollWheel: boolean;
  showPanWheel: boolean;
  threeFingerAutoIme: boolean;
}

export interface PendingFileOffer {
  peer: string;
  batch: string;
  count: number;
  bytes: number;
  confirm: boolean;
  textCount: number;
  textPreview: string;
  receivedAtMs: number;
}

export interface FileTransferJob {
  id: string;
  peer: string;
  direction: string;
  state: string;
  done: number;
  total: number;
  count: number;
  doneCount: number;
  error: string;
  paths: string[];
  texts: string[];
  textIds: string[];
}

export interface ReceivedTextItem {
  id: string;
  peer: string;
  peerName: string;
  text: string;
  receivedAtMs: number;
}

export interface UnlockVaultMeta {
  hostId: string;
  isPin: boolean;
  autoUnlock: boolean;
  updatedAt: number;
}

export interface CursorShapeMeta {
  id: number;
  width: number;
  height: number;
  dispW: number;
  dispH: number;
  hotX: number;
  hotY: number;
}

export interface VirtualKbmButton {
  id: string;
  label: string;
  xPct: number;
  yPct: number;
  sizeVp: number;
  scan: number;
  mouseButton: number;
  isWasd: boolean;
}

export interface VirtualKbmProfile {
  id: string;
  name: string;
  nameZh: string;
  buttons: VirtualKbmButton[];
}

export function defaultAudioState(): AudioState {
  return {
    enabled: true,
    volume: 100,
    lastNonzeroVol: 100,
    channels: 2,
    lossless: false,
    activeRateHz: 48000,
    hostVolume: 100,
    hostLastNonzeroVol: 100,
  };
}

export function defaultVdisplayPref(): VdisplayPref {
  return {
    lastDisplayId: '',
    hasAuto: false,
    autoMode: true,
    customW: 1920,
    customH: 1080,
    customHz: 60,
    autoPrivacy: false,
    lockOnDisconnect: false,
    rememberMonitorDpi: false,
    monitorDpi: {},
  };
}

export function defaultQualityPrefs(): QualityPrefs {
  return {
    resPreset: 0,
    fpsPreset: 0,
    mbpsPreset: 0,
    yuv444: false,
    showStatsHud: false,
  };
}

export function defaultFeedbackPrefs(): FeedbackPrefs {
  return {
    trackpadRipple: true,
    trackpadHoldRing: true,
    trackpadHaptic: 'medium',
    directRipple: true,
    directHoldRing: true,
    directHaptic: 'medium',
    nativeTouchHaptic: 'medium',
    keyboardWheelHaptic: 'medium',
    uiHaptic: 'medium',
    showScrollWheel: true,
    showPanWheel: true,
    threeFingerAutoIme: true,
  };
}

export function nextHapticLevel(level: HapticLevel): HapticLevel {
  if (level === 'off') return 'light';
  if (level === 'light') return 'medium';
  if (level === 'medium') return 'strong';
  return 'off';
}

export function hasHoldCueWarning(prefs: FeedbackPrefs): boolean {
  return (!prefs.trackpadHoldRing && prefs.trackpadHaptic === 'off') ||
    (!prefs.directHoldRing && prefs.directHaptic === 'off');
}

// 只做输入分流；校验和、身份验证及协议版本判断交给 rc-ident。
export function isEasyTierRoomCode(value: string): boolean {
  const code = value.trim();
  return code.length <= 512 && /^rcet1:[A-Za-z0-9_-]+$/.test(code);
}

export function pairingCandidate(value: string): string {
  const code = value.trim();
  if (isEasyTierRoomCode(code)) return code;
  const roomMatch = /rcet1:[A-Za-z0-9_-]+/.exec(code);
  if (roomMatch && roomMatch[0].length <= 512) return roomMatch[0];
  if (code.length > 4096 || !/^rcr?1[1-9A-HJ-NP-Za-km-z]+$/.test(code)) return '';
  return code;
}

export function deviceStatus(device: Device): string {
  if (device.status === 'online') {
    const route = device.on_lan && device.path === 'direct' ? 'LAN' : device.path;
    return `Online · ${route} · ${device.rtt_ms} ms`;
  }
  if (device.status === 'checking') return 'Checking connection…';
  if (device.status === 'refused') return device.error || 'Access declined';
  if (device.status === 'offline') return 'Offline';
  return 'Unreachable';
}

export function normalized(value: number, extent: number): number {
  if (extent <= 0 || !Number.isFinite(value) || !Number.isFinite(extent)) return 0;
  return Math.round(Math.min(1, Math.max(0, value / extent)) * 65535);
}

// 按 HarmonyOS 的 KeyCode 分组映射到 PC Set 1；扩展按键保留 E0 前缀。
const letters: number[] = [0x1e, 0x30, 0x2e, 0x20, 0x12, 0x21, 0x22, 0x23, 0x17, 0x24, 0x25, 0x26,
  0x32, 0x31, 0x18, 0x19, 0x10, 0x13, 0x1f, 0x14, 0x16, 0x2f, 0x11, 0x2d, 0x15, 0x2c];
const symbols: number[] = [0x33, 0x34, 0x38, 0xe038, 0x2a, 0x36, 0x0f, 0x39, 0, 0, 0, 0x1c, 0x0e,
  0x29, 0x0c, 0x0d, 0x1a, 0x1b, 0x2b, 0x27, 0x28, 0x35, 0, 0, 0xe05d, 0xe049, 0xe051, 1, 0xe053,
  0x1d, 0xe01d, 0x3a, 0x46, 0xe05b, 0xe05c, 0, 0, 0, 0xe047, 0xe04f, 0xe052];
const arrows: number[] = [0xe048, 0xe050, 0xe04b, 0xe04d];

export function scanCode(key: number): number {
  if (key >= 2000 && key <= 2009) return key === 2000 ? 11 : key - 1999;
  if (key >= 2012 && key <= 2015) return arrows[key - 2012];
  if (key >= 2017 && key <= 2042) return letters[key - 2017];
  if (key >= 2043 && key <= 2083) return symbols[key - 2043];
  if (key >= 2090 && key <= 2099) return key - 2090 + 0x3b;
  if (key === 2100 || key === 2101) return key - 2100 + 0x57;
  return 0;
}

export function fKeyScan(n: number): number {
  if (n >= 1 && n <= 10) return 0x3a + n;
  if (n === 11) return 0x57;
  if (n === 12) return 0x58;
  return 0;
}

export function charToScan(ch: string): number {
  if (!ch) return 0;
  const c = ch.toLowerCase().charCodeAt(0);
  if (c >= 97 && c <= 122) return letters[c - 97];
  if (c >= 49 && c <= 57) return c - 49 + 0x02;
  if (c === 48) return 0x0b;
  if (ch === ' ') return SCAN_SPACE;
  if (ch === '-') return 0x0c;
  if (ch === '=') return 0x0d;
  if (ch === '[') return 0x1a;
  if (ch === ']') return 0x1b;
  if (ch === ';') return 0x27;
  if (ch === '\'') return 0x28;
  if (ch === '`') return 0x29;
  if (ch === '\\') return 0x2b;
  if (ch === ',') return 0x33;
  if (ch === '.') return 0x34;
  if (ch === '/') return 0x35;
  return 0;
}

export interface ScreenKey {
  label: string;
  shifted: string;
  scan: number;
  weight: number;
  modifier: boolean;
  repeat: boolean;
}

function key(label: string, scan: number, weight: number = 1, shifted: string = '', modifier: boolean = false): ScreenKey {
  return {
    label, shifted, scan, weight, modifier,
    repeat: scan === SCAN_DELETE || scan === SCAN_BACKSPACE || arrows.includes(scan),
  };
}

function printable(row: string, shifted: string): ScreenKey[] {
  const keys: ScreenKey[] = [];
  for (let i = 0; i < row.length; i++) keys.push(key(row[i], charToScan(row[i]), 1, shifted[i]));
  return keys;
}

export function keyLegend(k: ScreenKey, shift: boolean, caps: boolean): string {
  const upper = k.label.length === 1 && k.label >= 'a' && k.label <= 'z' ? shift !== caps : shift;
  return upper && k.shifted ? k.shifted : k.label;
}

// The Mac injector translates PC Ctrl to Command and Win to Control, including right-side keys.
export function fullKeyboardRows(mac: boolean, keypad: boolean = false): ScreenKey[][] {
  if (keypad) {
    return [
      [key(mac ? 'Help' : 'Ins', SCAN_INSERT), key('Home', SCAN_HOME), key('PgUp', SCAN_PGUP),
        key(mac ? 'Clear' : 'Num', 0x45), key('/', 0xe035), key('*', 0x37), key('-', 0x4a)],
      [key(mac ? '⌦' : 'Del', SCAN_DELETE), key('End', SCAN_END), key('PgDn', SCAN_PGDN),
        key('7', 0x47), key('8', 0x48), key('9', 0x49), key('+', 0x4e)],
      [key(mac ? 'F13' : 'PrtSc', 0xe037), key(mac ? 'F14' : 'ScrLk', 0x46), key('Menu', 0xe05d),
        key('4', 0x4b), key('5', 0x4c), key('6', 0x4d), key('⌫', SCAN_BACKSPACE)],
      [key(mac ? '⌃' : 'Ctrl', mac ? SCAN_WIN : SCAN_CTRL, 1, '', true), key('↑', SCAN_UP), key('⇧', SCAN_SHIFT, 1, '', true),
        key('1', 0x4f), key('2', 0x50), key('3', 0x51), key('Tab', SCAN_TAB)],
      [key('←', SCAN_LEFT), key('↓', SCAN_DOWN), key('→', SCAN_RIGHT),
        key('0', 0x52, 2), key('.', 0x53), key('↵', 0xe01c)],
    ];
  }
  const fn: ScreenKey[] = [key(mac ? 'esc' : 'Esc', SCAN_ESC)];
  for (let i = 1; i <= 12; i++) fn.push(key(`F${i}`, fKeyScan(i)));
  fn.push(key(mac ? '⌦' : 'Del', SCAN_DELETE));
  const numbers = printable('`1234567890-=', '~!@#$%^&*()_+');
  numbers.push(key('⌫', SCAN_BACKSPACE, 1.6));
  const top = [key('Tab', SCAN_TAB, 1.4)].concat(printable('qwertyuiop[]\\', 'QWERTYUIOP{}|'));
  const home = [key(mac ? '⇪' : 'Caps', SCAN_CAPS, 1.7)].concat(printable("asdfghjkl;'", 'ASDFGHJKL:"'));
  home.push(key(mac ? 'return' : 'Enter', SCAN_ENTER, 1.9));
  const bottom = [key(mac ? '⇧' : 'Shift', SCAN_SHIFT, 2, '', true)].concat(printable('zxcvbnm,./', 'ZXCVBNM<>?'));
  bottom.push(key(mac ? '⇧' : 'Shift', 0x36, 2, '', true));
  const mods: ScreenKey[] = mac ? [key('⌃', SCAN_WIN, 1.1, '', true), key('⌥', SCAN_ALT, 1.1, '', true),
    key('⌘', SCAN_CTRL, 1.3, '', true)] : [key('Ctrl', SCAN_CTRL, 1.3, '', true), key('Win', SCAN_WIN, 1.1, '', true),
    key('Alt', SCAN_ALT, 1.1, '', true)];
  mods.push(key(mac ? 'space' : 'Space', SCAN_SPACE, 4),
    key(mac ? '⌘' : 'AltGr', mac ? SCAN_RCTRL : SCAN_RALT, 1.3, '', true),
    key(mac ? '⌥' : 'Ctrl', mac ? SCAN_RALT : SCAN_RCTRL, 1.1, '', true),
    key('←', SCAN_LEFT), key('↑', SCAN_UP), key('↓', SCAN_DOWN), key('→', SCAN_RIGHT));
  return [fn, numbers, top, home, bottom, mods];
}

export function monitorShortRes(width: number, height: number): string {
  const shortSide = Math.min(width, height);
  if (shortSide >= 2160) return '4K';
  if (shortSide > 0) return `${shortSide}p`;
  return '';
}

export function monitorKindLabel(kind: number, isEn: boolean): string {
  if (kind === VDISP_KIND_PERSISTENT) return isEn ? 'Persistent' : '常驻';
  if (kind === VDISP_KIND_TEMP) return isEn ? 'Temp' : '临时';
  if (kind === VDISP_KIND_AUTO) return isEn ? 'Auto' : '自动';
  return '';
}

export function audioStatusSummary(audio: AudioState, isEn: boolean): string {
  const hostMuted = audio.hostVolume <= 0;
  if (!audio.enabled || audio.volume <= 0) {
    if (hostMuted) return isEn ? 'Local muted · Host muted' : '未传回本机 · 对方已静音';
    return isEn ? 'Local muted' : '未传回本机';
  }
  const parts: string[] = [];
  parts.push(audio.lossless ? (isEn ? 'Lossless PCM' : '无损 PCM') : 'Opus');
  parts.push(audio.channels === 1 ? (isEn ? 'Mono' : '单声道') : (isEn ? 'Stereo' : '立体声'));
  if (audio.activeRateHz > 0) {
    const khz = audio.activeRateHz % 1000 === 0
      ? `${Math.floor(audio.activeRateHz / 1000)} kHz`
      : `${(audio.activeRateHz / 1000).toFixed(1)} kHz`;
    parts.push(khz);
  }
  if (hostMuted) parts.push(isEn ? 'Host muted' : '对方已静音');
  return parts.join(' · ');
}

export function normalizePhoneDisplaySpec(screenW: number, screenH: number, screenHz: number): PhoneDisplaySpec {
  const longSide = Math.max(screenW, screenH);
  const shortSide = Math.min(screenW, screenH);
  let w = 1920;
  let h = 1080;
  if (longSide >= 640 && shortSide >= 480) {
    w = Math.min(3840, Math.max(1280, Math.floor(longSide))) & ~1;
    h = Math.min(2160, Math.max(720, Math.floor(shortSide))) & ~1;
  }
  const hz = screenHz >= 60 ? Math.min(240, Math.max(60, Math.floor(screenHz))) : 60;
  return { width: w, height: h, hz: hz };
}

export function vdisplaySpecValid(width: number, height: number, hz: number): boolean {
  const longSide = Math.max(width, height);
  const shortSide = Math.min(width, height);
  return longSide >= 1280 && longSide <= 3840 && shortSide >= 720 && shortSide <= 2160 && hz >= 60 && hz <= 240;
}

export function keepCardOrder(shown: string[], windows: RunningWindowItem[]): RunningWindowItem[] {
  const place = new Map<string, number>();
  for (let i = 0; i < shown.length; i++) {
    place.set(shown[i], i);
  }
  const fresh: RunningWindowItem[] = [];
  const known: RunningWindowItem[] = [];
  for (let i = 0; i < windows.length; i++) {
    if (place.has(windows[i].hwnd)) known.push(windows[i]);
    else fresh.push(windows[i]);
  }
  known.sort((a: RunningWindowItem, b: RunningWindowItem) => (place.get(a.hwnd) ?? 0) - (place.get(b.hwnd) ?? 0));
  return fresh.concat(known);
}

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 B';
  if (bytes < 1024) return `${Math.round(bytes)} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

export function validTransferText(text: string): boolean {
  if (!text.trim() || text.length > 65536 || text.includes('\u0000')) return false;
  try { return encodeURIComponent(text).replace(/%../g, '_').length <= 65536; }
  catch { return false; }
}

interface RawMonitorJson {
  index?: number;
  name?: string;
  id?: string;
  x?: number;
  y?: number;
  width?: number;
  height?: number;
  primary?: boolean;
  rotation?: number;
  hz?: number;
  is_virtual?: boolean;
  kind?: number;
  slot?: number;
  dpi_percent?: number;
  dpi_steps?: number[];
}

export function parseMonitors(json: string): Monitor[] {
  const raw = JSON.parse(json) as RawMonitorJson[];
  if (!Array.isArray(raw)) return [];
  const out: Monitor[] = [];
  for (let i = 0; i < raw.length; i++) {
    const o = raw[i];
    if (!o) continue;
    out.push({
      index: typeof o.index === 'number' ? o.index : i,
      name: o.name || '',
      id: o.id || '',
      x: o.x || 0,
      y: o.y || 0,
      width: o.width || 0,
      height: o.height || 0,
      primary: Boolean(o.primary),
      rotation: o.rotation || 0,
      hz: o.hz || 60,
      isVirtual: Boolean(o.is_virtual),
      kind: o.kind || VDISP_KIND_NONE,
      slot: o.slot || 0,
      dpiPercent: o.dpi_percent || 0,
      dpiSteps: Array.isArray(o.dpi_steps) ? o.dpi_steps : [],
    });
  }
  return out;
}

interface RawWindowJson {
  hwnd?: number | string;
  app_key?: string;
  app_name?: string;
  title?: string;
  monitor?: number;
  minimized?: boolean;
  rx?: number;
  ry?: number;
  rw?: number;
  rh?: number;
}

export function parseWindows(json: string): RunningWindowItem[] {
  const raw = JSON.parse(json) as RawWindowJson[];
  if (!Array.isArray(raw)) return [];
  const out: RunningWindowItem[] = [];
  for (let i = 0; i < raw.length; i++) {
    const o = raw[i];
    if (!o) continue;
    const hwnd = o.hwnd !== undefined && o.hwnd !== null ? String(o.hwnd) : '0';
    out.push({
      hwnd: hwnd,
      appKey: o.app_key || '',
      appName: o.app_name || '',
      title: o.title || '',
      monitor: o.monitor || 0,
      minimized: Boolean(o.minimized),
      rx: Math.min(1, Math.max(0, o.rx || 0)),
      ry: Math.min(1, Math.max(0, o.ry || 0)),
      rw: Math.min(1, Math.max(0, o.rw || 0)),
      rh: Math.min(1, Math.max(0, o.rh || 0)),
    });
  }
  return out;
}

interface RawAudioJson {
  enabled?: boolean;
  volume?: number;
  last_nonzero_vol?: number;
  channels?: number;
  lossless?: boolean;
  active_rate_hz?: number;
  host_volume?: number;
  host_last_nonzero_vol?: number;
}

export function parseAudioState(json: string): AudioState {
  const o = JSON.parse(json) as RawAudioJson;
  return {
    enabled: o.enabled !== undefined ? Boolean(o.enabled) : true,
    volume: typeof o.volume === 'number' ? Math.min(100, Math.max(0, o.volume)) : 100,
    lastNonzeroVol: typeof o.last_nonzero_vol === 'number' ? o.last_nonzero_vol : 100,
    channels: o.channels === 1 ? 1 : 2,
    lossless: Boolean(o.lossless),
    activeRateHz: typeof o.active_rate_hz === 'number' ? o.active_rate_hz : 48000,
    hostVolume: typeof o.host_volume === 'number' ? Math.min(100, Math.max(0, o.host_volume)) : 100,
    hostLastNonzeroVol: typeof o.host_last_nonzero_vol === 'number' ? o.host_last_nonzero_vol : 100,
  };
}

interface RawVdisplayPrefJson {
  last_display_id?: string;
  has_auto?: boolean;
  auto_mode?: boolean;
  custom_w?: number;
  custom_h?: number;
  custom_hz?: number;
  auto_privacy?: boolean;
  lock_on_disconnect?: boolean;
  remember_monitor_dpi?: boolean;
  monitor_dpi?: Record<string, number>;
}

export function parseVdisplayPref(json: string): VdisplayPref {
  const o = JSON.parse(json) as RawVdisplayPrefJson;
  return {
    lastDisplayId: o.last_display_id || '',
    hasAuto: Boolean(o.has_auto),
    autoMode: o.auto_mode !== undefined ? Boolean(o.auto_mode) : true,
    customW: o.custom_w || 1920,
    customH: o.custom_h || 1080,
    customHz: o.custom_hz || 60,
    autoPrivacy: Boolean(o.auto_privacy),
    lockOnDisconnect: Boolean(o.lock_on_disconnect),
    rememberMonitorDpi: Boolean(o.remember_monitor_dpi),
    monitorDpi: o.monitor_dpi || {},
  };
}

interface RawPendingFileJson {
  peer?: string;
  batch?: string;
  count?: number;
  bytes?: number;
  confirm?: boolean;
  textCount?: number;
  textPreview?: string;
}

export function parsePendingOffer(json: string, nowMs: number): PendingFileOffer | null {
  const o = JSON.parse(json) as RawPendingFileJson;
  if (!o.peer) return null;
  const count = o.count || 0;
  if (count <= 0) {
    return {
      peer: o.peer,
      batch: '',
      count: 0,
      bytes: 0,
      confirm: false,
      textCount: 0,
      textPreview: '',
      receivedAtMs: nowMs,
    };
  }
  return {
    peer: o.peer,
    batch: o.batch || '',
    count: count,
    bytes: o.bytes || 0,
    confirm: Boolean(o.confirm),
    textCount: o.textCount || 0,
    textPreview: o.textPreview || '',
    receivedAtMs: nowMs,
  };
}

interface RawTransferJobJson {
  id?: string;
  direction?: string;
  state?: string;
  done?: number;
  total?: number;
  count?: number;
  doneCount?: number;
  error?: string;
  paths?: string[];
  texts?: (string | WireText)[];
}

interface WireText {
  id: string;
  text: string;
}

interface RawTransfersEnvelopeJson {
  peer?: string;
  jobs?: RawTransferJobJson[];
}

export interface ParsedTransfers {
  peer: string;
  jobs: FileTransferJob[];
}

export function parseFileTransfers(json: string): ParsedTransfers {
  const o = JSON.parse(json) as RawTransfersEnvelopeJson;
  const peer = o.peer || '';
  const rawJobs = Array.isArray(o.jobs) ? o.jobs : [];
  const jobs: FileTransferJob[] = [];
  for (let i = 0; i < rawJobs.length; i++) {
    const j = rawJobs[i];
    if (!j || !j.id) continue;
    const texts: string[] = [];
    const textIds: string[] = [];
    if (Array.isArray(j.texts)) {
      for (const entry of j.texts) {
        if (typeof entry === 'string') texts.push(entry);
        else if (entry && typeof entry.text === 'string' && /^[0-9a-f]{32}$/i.test(entry.id)) {
          texts.push(entry.text);
          textIds.push(entry.id);
        }
      }
    }
    jobs.push({
      id: j.id,
      peer: peer,
      direction: j.direction || '',
      state: j.state || '',
      done: j.done || 0,
      total: j.total || 0,
      count: j.count || 0,
      doneCount: j.doneCount || 0,
      error: j.error || '',
      paths: Array.isArray(j.paths) ? j.paths : [],
      texts: texts,
      textIds: textIds,
    });
  }
  return { peer: peer, jobs: jobs };
}

export function computePanClamp(zoom: number, videoW: number, videoH: number, panX: number, panY: number): [number, number] {
  if (zoom <= 1.001) return [0, 0];
  const maxX = (videoW * (zoom - 1)) / 2;
  const maxY = (videoH * (zoom - 1)) / 2;
  const cx = Math.min(maxX, Math.max(-maxX, panX));
  const cy = Math.min(maxY, Math.max(-maxY, panY));
  return [cx, cy];
}

export function screenToRemoteNorm(
  localX: number,
  localY: number,
  videoW: number,
  videoH: number,
  zoom: number,
  panX: number,
  panY: number
): [number, number] {
  if (videoW <= 0 || videoH <= 0 || zoom <= 0) return [0, 0];
  const centerX = videoW / 2;
  const centerY = videoH / 2;
  const unzoomedX = (localX - centerX - panX) / zoom + centerX;
  const unzoomedY = (localY - centerY - panY) / zoom + centerY;
  return [normalized(unzoomedX, videoW), normalized(unzoomedY, videoH)];
}

export class ClipboardDeduper {
  private lastLocalKey: string = '';
  private lastRemoteKey: string = '';
  enabled: boolean = true;

  reset(): void {
    this.lastLocalKey = '';
    this.lastRemoteKey = '';
  }

  shouldSendLocal(key: string, manual: boolean): boolean {
    if (!key) return false;
    if (!manual && (!this.enabled || key === this.lastRemoteKey || key === this.lastLocalKey)) {
      return false;
    }
    this.lastLocalKey = key;
    return true;
  }

  shouldAcceptRemote(key: string): boolean {
    if (!this.enabled || !key || key === this.lastRemoteKey || key === this.lastLocalKey) {
      return false;
    }
    this.lastRemoteKey = key;
    return true;
  }
}

export const DEFAULT_KBM_PROFILES: VirtualKbmProfile[] = [
  {
    id: 'fps',
    name: 'FPS',
    nameZh: 'FPS 射击',
    buttons: [
      { id: 'wasd', label: 'WASD', xPct: 0.14, yPct: 0.72, sizeVp: 112, scan: 0, mouseButton: -1, isWasd: true },
      { id: 'shift', label: 'Shift', xPct: 0.08, yPct: 0.44, sizeVp: 48, scan: SCAN_SHIFT, mouseButton: -1, isWasd: false },
      { id: 'ctrl', label: 'Ctrl', xPct: 0.22, yPct: 0.44, sizeVp: 48, scan: SCAN_CTRL, mouseButton: -1, isWasd: false },
      { id: 'r', label: 'R', xPct: 0.78, yPct: 0.44, sizeVp: 48, scan: 0x13, mouseButton: -1, isWasd: false },
      { id: 'e', label: 'E', xPct: 0.88, yPct: 0.44, sizeVp: 48, scan: 0x12, mouseButton: -1, isWasd: false },
      { id: 'lmb', label: 'LMB', xPct: 0.86, yPct: 0.68, sizeVp: 58, scan: 0, mouseButton: 0, isWasd: false },
      { id: 'rmb', label: 'RMB', xPct: 0.74, yPct: 0.62, sizeVp: 52, scan: 0, mouseButton: 1, isWasd: false },
      { id: 'space', label: 'Space', xPct: 0.76, yPct: 0.82, sizeVp: 54, scan: SCAN_SPACE, mouseButton: -1, isWasd: false },
    ],
  },
  {
    id: 'moba',
    name: 'MOBA / RPG',
    nameZh: 'MOBA / 动作',
    buttons: [
      { id: 'wasd', label: 'WASD', xPct: 0.14, yPct: 0.72, sizeVp: 112, scan: 0, mouseButton: -1, isWasd: true },
      { id: 'q', label: 'Q', xPct: 0.70, yPct: 0.78, sizeVp: 48, scan: 0x10, mouseButton: -1, isWasd: false },
      { id: 'w', label: 'W', xPct: 0.78, yPct: 0.64, sizeVp: 48, scan: 0x11, mouseButton: -1, isWasd: false },
      { id: 'e', label: 'E', xPct: 0.88, yPct: 0.56, sizeVp: 48, scan: 0x12, mouseButton: -1, isWasd: false },
      { id: 'r', label: 'R', xPct: 0.88, yPct: 0.76, sizeVp: 52, scan: 0x13, mouseButton: -1, isWasd: false },
      { id: 'f', label: 'F', xPct: 0.76, yPct: 0.46, sizeVp: 44, scan: 0x21, mouseButton: -1, isWasd: false },
      { id: 'space', label: 'Space', xPct: 0.62, yPct: 0.84, sizeVp: 50, scan: SCAN_SPACE, mouseButton: -1, isWasd: false },
    ],
  },
];

// ---- EasyTier Plugin ----

export interface EasyTierRoom {
  name: string;
  password: string;
  peers: string[];
}

export interface EasyTierPublicPeer {
  labelZh: string;
  labelEn: string;
  url: string;
}

export const EASYTIER_PUBLIC_PEERS: EasyTierPublicPeer[] = [
  { labelZh: '浙江电信', labelEn: 'ZJ Telecom', url: 'tcp://ros.scpsl.com.cn:11010' },
  { labelZh: '张家口', labelEn: 'Zhangjiakou', url: 'tcp://boi.de5.net:11010' },
  { labelZh: '厦门唯爱', labelEn: 'Xiamen', url: 'tcp://easytier.weiai.org.cn:11010' },
  { labelZh: '海波', labelEn: 'Haibo', url: 'tcp://225284.xyz:11010' },
];

export function defaultEasyTierPublicUrls(): string[] {
  const out: string[] = [];
  for (let i = 0; i < EASYTIER_PUBLIC_PEERS.length; i++) {
    out.push(EASYTIER_PUBLIC_PEERS[i].url);
  }
  return out;
}

function utf8Bytes(text: string): number[] {
  const bytes: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let cp = text.charCodeAt(i);
    if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < text.length) {
      const next = text.charCodeAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        cp = ((cp - 0xD800) << 10) + (next - 0xDC00) + 0x10000;
        i++;
      }
    }
    if (cp < 0x80) {
      bytes.push(cp);
    } else if (cp < 0x800) {
      bytes.push(0xC0 | (cp >> 6), 0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
      bytes.push(0xE0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
    } else {
      bytes.push(
        0xF0 | (cp >> 18),
        0x80 | ((cp >> 12) & 0x3F),
        0x80 | ((cp >> 6) & 0x3F),
        0x80 | (cp & 0x3F),
      );
    }
  }
  return bytes;
}

const B64URL = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

function base64UrlEncodeBytes(bytes: number[]): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i];
    const has1 = i + 1 < bytes.length;
    const has2 = i + 2 < bytes.length;
    const b1 = has1 ? bytes[i + 1] : 0;
    const b2 = has2 ? bytes[i + 2] : 0;
    out += B64URL[(b0 >> 2) & 0x3F];
    out += B64URL[((b0 & 0x03) << 4) | ((b1 >> 4) & 0x0F)];
    if (has1) {
      out += B64URL[((b1 & 0x0F) << 2) | ((b2 >> 6) & 0x03)];
    }
    if (has2) {
      out += B64URL[b2 & 0x3F];
    }
  }
  return out;
}

interface EasyTierWireRoom {
  n: string;
  s: string;
  p: string[];
}

export function normalizeEasyTierRoom(room: EasyTierRoom): EasyTierRoom {
  const seen = new Set<string>();
  const peers: string[] = [];
  for (let i = 0; i < room.peers.length; i++) {
    const p = room.peers[i].trim();
    if (p.length > 0 && !seen.has(p)) {
      seen.add(p);
      peers.push(p);
    }
  }
  return {
    name: room.name.trim(),
    password: room.password,
    peers: peers,
  };
}

export function encodeEasyTierRoom(room: EasyTierRoom): string {
  const norm = normalizeEasyTierRoom(room);
  const wire: EasyTierWireRoom = { n: norm.name, s: norm.password, p: norm.peers };
  const json = JSON.stringify(wire);
  return 'rcet1:' + base64UrlEncodeBytes(utf8Bytes(json));
}

export function parseEasyTierRoomJson(raw: string): EasyTierRoom | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw) as EasyTierWireRoom;
    if (!parsed || typeof parsed.n !== 'string' || typeof parsed.s !== 'string' || !Array.isArray(parsed.p)) {
      return null;
    }
    const peers: string[] = [];
    for (let i = 0; i < parsed.p.length; i++) {
      if (typeof parsed.p[i] === 'string') {
        peers.push(parsed.p[i]);
      }
    }
    return { name: parsed.n, password: parsed.s, peers: peers };
  } catch {
    return null;
  }
}
