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
  width: number;
  height: number;
}

export interface AudioState {
  enabled: boolean;
}

// 只做输入分流；校验和、身份验证及协议版本判断交给 rc-ident。
export function pairingCandidate(value: string): string {
  const code = value.trim();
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
