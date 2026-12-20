import type { VirtualKbmProfile } from './Remote';

// Wire format shared with Android's VirtualKbmCodec. Positions are center percentages.
export const KBM_MAX_BYTES = 32 * 1024;
export const KBM_MAX_CONTROLS = 24;
export const KBM_MODIFIERS = ['Ctrl', 'Shift', 'Alt', 'Win'];
export const KBM_MOUSE = ['LMB', 'RMB', 'MMB', 'WheelUp', 'WheelDown'];
export const KBM_TYPES = ['key', 'fire_aim', 'stick', 'look_orb', 'wheel'];
export const KBM_MODES = ['hold', 'tap', 'toggle', 'turbo'];
export const KBM_GYRO = ['off', 'aim_or_fire', 'always'];
export const KBM_CAMERA = ['fps_look', 'mmo_blank_rmb', 'passthrough'];
export const KBM_HAPTICS = ['off', 'light', 'medium', 'strong'];

// Only catalog entries can produce Set-1 input. Never take raw scan codes from JSON.
const scans = new Map<string, number>();
function row(first: number, keys: string): void {
  keys.split(' ').forEach((id: string, i: number) => scans.set(id, first + i));
}
row(0x01, 'Esc 1 2 3 4 5 6 7 8 9 0 Minus Equal Bksp Tab');
row(0x10, 'Q W E R T Y U I O P LBracket RBracket Enter Ctrl');
row(0x1e, 'A S D F G H J K L Semicolon Quote Grave Shift Backslash');
row(0x2c, 'Z X C V B N M Comma Period Slash');
row(0x38, 'Alt Space Caps F1 F2 F3 F4 F5 F6 F7 F8 F9 F10');
row(0x57, 'F11 F12');
row(0xe047, 'Home Up PgUp');
row(0xe04b, 'Left');
row(0xe04d, 'Right');
row(0xe04f, 'End Down PgDn Ins Del');
row(0xe05b, 'Win');
export const KBM_KEYS = Array.from(scans.keys());

export function kbmScan(id: string): number {
  return scans.get(id) || 0;
}

export interface KbmBinding {
  keyIds: string[];
  mouseAction?: string;
  label?: string;
}

export interface KbmSector {
  index: number;
  binding: KbmBinding | null;
}

export interface KbmControl {
  id: string;
  type: string;
  x: number;
  y: number;
  scale: number;
  triggerMode: string;
  stickMode: string;
  binding: KbmBinding | null;
  sectors: KbmSector[];
  turboRateHz: number;
  haptic: string;
}

interface KbmLayouts {
  landscape: KbmControl[];
  portrait: KbmControl[];
}

export interface KbmProfile {
  v: number;
  name: string;
  cameraMode: string;
  sensitivity: number;
  opacity: number;
  blankTapMode: string;
  gyroMode: string;
  gyroSensitivity: number;
  layouts: KbmLayouts;
}

export interface KbmBox {
  cx: number;
  cy: number;
  size: number;
}

function diameter(type: string): number {
  return type === 'stick' ? 118 : type === 'fire_aim' || type === 'look_orb' ? 64 : 48;
}

function clamp(value: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, value));
}

export function kbmBox(c: KbmControl, w: number, h: number): KbmBox {
  const size = Math.min(diameter(c.type) * c.scale, w, h);
  const r = size / 2;
  return { cx: clamp(w * c.x / 100, r, w - r), cy: clamp(h * c.y / 100, r, h - r), size: size };
}

export function moveControl(c: KbmControl, x: number, y: number, w: number, h: number): KbmControl {
  if (!(w > 0 && h > 0) || !Number.isFinite(x + y + w + h)) return c;
  const r = kbmBox(c, w, h).size / 2;
  return { ...c, x: clamp(clamp(x, r, w - r) / w * 100, 4, 96),
    y: clamp(clamp(y, r, h - r) / h * 100, 6, 94) };
}

export function hitControl(items: KbmControl[], x: number, y: number, w: number, h: number,
  selected: string): KbmControl | null {
  let hit: KbmControl | null = null;
  for (let i = items.length - 1; i >= 0; i--) {
    const b = kbmBox(items[i], w, h);
    if (Math.hypot(x - b.cx, y - b.cy) <= b.size / 2) {
      if (items[i].id === selected) return items[i];
      if (!hit) hit = items[i];
    }
  }
  return hit;
}

export function bindingKeys(binding: KbmBinding | null): string[] {
  if (!binding) return [];
  return binding.mouseAction ? binding.keyIds.concat(binding.mouseAction) : binding.keyIds.slice();
}

export function makeBinding(ids: string[]): KbmBinding | null {
  if (ids.length < 1 || ids.length > 4 || new Set(ids).size !== ids.length) return null;
  const mods = KBM_MODIFIERS.filter((id: string) => ids.includes(id));
  const rest = ids.filter((id: string) => !KBM_MODIFIERS.includes(id));
  if (rest.length === 1 && KBM_MOUSE.includes(rest[0])) return { keyIds: mods, mouseAction: rest[0] };
  if (!rest.every((id: string) => scans.has(id))) return null;
  return { keyIds: mods.concat(rest) };
}

// Show the actual action even if an untrusted share code supplied a misleading label.
export function controlLabel(c: KbmControl): string {
  if (c.type === 'stick') return 'WASD';
  if (c.type === 'look_orb') return 'RMB';
  if (c.type === 'wheel') return '1–6';
  return bindingKeys(c.binding).join('+') || '—';
}

export function newControl(id: string, type: string): KbmControl {
  const sectors: KbmSector[] = [];
  if (type === 'wheel') {
    for (let i = 0; i < 6; i++) sectors.push({ index: i, binding: makeBinding([String(i + 1)]) });
  }
  return {
    id, type, x: 50, y: 50, scale: 1, triggerMode: 'hold', stickMode: 'fixed', sectors,
    binding: type === 'key' ? makeBinding(['Space']) : type === 'fire_aim' ? makeBinding(['LMB']) : null,
    turboRateHz: 8, haptic: 'off',
  };
}

export function addControl(items: KbmControl[], type: string): KbmControl | null {
  if (items.length >= KBM_MAX_CONTROLS || !KBM_TYPES.includes(type)) return null;
  let n = 1;
  while (items.some((c: KbmControl) => c.id === `key${n}`)) n++;
  const c = newControl(`key${n}`, type);
  // Prefer the middle of the canvas, then the first vacant grid location.
  for (let i = 0; i < 25; i++) {
    const cell = (12 + i) % 25;
    c.x = 10 + (cell % 5) * 20;
    c.y = 10 + Math.floor(cell / 5) * 20;
    if (!items.some((other: KbmControl) => Math.hypot(other.x - c.x, other.y - c.y) < 10)) break;
  }
  return c;
}

export function fromTemplate(source: VirtualKbmProfile): KbmProfile {
  const controls: KbmControl[] = source.buttons.map(b => {
    const c = newControl(b.id, b.isWasd ? 'stick' : b.mouseButton === 0 ? 'fire_aim' : 'key');
    c.x = b.xPct * 100;
    c.y = b.yPct * 100;
    c.scale = b.sizeVp / diameter(c.type);
    if (!b.isWasd) c.binding = makeBinding([b.mouseButton >= 0 ? KBM_MOUSE[b.mouseButton] : b.label]);
    return c;
  });
  const portrait = controls.map((c: KbmControl) => {
    const copy = { ...c };
    // Separate the pairs of controls that would otherwise overlap on phones.
    if (c.id === 'wasd') copy.x = 21;
    if (c.id === 'ctrl') copy.x = 26;
    if (c.id === 'rmb') copy.x = 64;
    if (c.id === 'r' && source.id === 'fps') copy.x = 66;
    return copy;
  });
  return { v: 2, name: source.name, cameraMode: source.id === 'fps' ? 'fps_look' : 'mmo_blank_rmb',
    sensitivity: 1, opacity: 1, blankTapMode: 'off', gyroMode: 'off', gyroSensitivity: 1,
    layouts: { landscape: controls, portrait } };
}

export function withControls(p: KbmProfile, portrait: boolean, controls: KbmControl[]): KbmProfile {
  return { ...p, layouts: portrait ? { landscape: p.layouts.landscape, portrait: controls } :
    { landscape: controls, portrait: p.layouts.portrait } };
}

// JSON.parse silently accepts duplicate names. Reject them (even escaped ones) and
// excessive nesting before parsing; count UTF-8 bytes, not UTF-16 code units.
function validEnvelope(raw: string): boolean {
  if (!raw || raw.length > KBM_MAX_BYTES) return false;
  let bytes = 0;
  let start = -1;
  let escaped = false;
  const levels: Set<string>[] = [];
  for (let i = 0; i < raw.length; i++) {
    const code = raw.charCodeAt(i);
    bytes += code < 128 ? 1 : code < 2048 ? 2 : code >= 0xd800 && code <= 0xdfff ? 2 : 3;
    if (bytes > KBM_MAX_BYTES) return false;
    const ch = raw[i];
    if (start >= 0) {
      if (escaped) escaped = false;
      else if (ch === '\\') escaped = true;
      else if (ch === '"') {
        let next = i + 1;
        while (next < raw.length && /\s/.test(raw[next])) next++;
        if (raw[next] === ':') {
          const key = JSON.parse(raw.slice(start, i + 1)) as string;
          const level = levels[levels.length - 1];
          if (!level || level.has(key)) return false;
          level.add(key);
        }
        start = -1;
      }
    } else if (ch === '"') start = i;
    else if (ch === '[' || ch === '{') {
      if (levels.length >= 10) return false;
      levels.push(new Set<string>());
    } else if (ch === ']' || ch === '}') levels.pop();
  }
  return start < 0 && levels.length === 0;
}

function requireValid(ok: boolean): void {
  if (!ok) throw new Error('Invalid virtual KBM layout');
}

function fields(obj: object, allowed: string[]): void {
  requireValid(obj !== null && typeof obj === 'object' && !Array.isArray(obj) &&
    Object.keys(obj).every((key: string) => allowed.includes(key)));
}

function safeText(s: string, max: number): boolean {
  return typeof s === 'string' && s.length <= max &&
    !/[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]/.test(s) &&
    !/[\ud800-\udfff]/.test(s.replace(/[\ud800-\udbff][\udc00-\udfff]/g, ''));
}

function range(n: number, min: number, max: number): number {
  requireValid(Number.isFinite(n) && n >= min && n <= max);
  return n;
}

function checkBinding(b: KbmBinding | null): KbmBinding | null {
  if (b === null || b === undefined) return null;
  fields(b, ['keyIds', 'mouseAction', 'label']);
  const ids = b.keyIds === undefined ? [] : b.keyIds;
  requireValid(Array.isArray(ids) && ids.length <= 4 && ids.every((k: string) => scans.has(k)));
  if (b.mouseAction !== undefined) requireValid(KBM_MOUSE.includes(b.mouseAction));
  const out = makeBinding(b.mouseAction ? ids.concat(b.mouseAction) : ids);
  if (!out) throw new Error('Invalid KBM binding');
  if (b.label !== undefined) {
    requireValid(safeText(b.label, 12));
    out.label = b.label;
  }
  return out;
}

function checkControls(items: KbmControl[]): KbmControl[] {
  requireValid(Array.isArray(items) && items.length <= KBM_MAX_CONTROLS);
  const ids = new Set<string>();
  return items.map((c: KbmControl) => {
    fields(c, ['id', 'type', 'x', 'y', 'scale', 'triggerMode', 'stickMode', 'binding', 'sectors',
      'turboRateHz', 'haptic']);
    requireValid(safeText(c.id, 64) && /^[a-zA-Z0-9_+.-]+$/.test(c.id) && !ids.has(c.id));
    ids.add(c.id);
    requireValid(KBM_TYPES.includes(c.type) && (c.type !== 'key' || c.binding !== undefined));
    const out = newControl(c.id, c.type);
    out.x = range(c.x, 4, 96);
    out.y = range(c.y, 6, 94);
    if (c.scale !== undefined) out.scale = range(c.scale, 0.65, 1.5);
    if (c.turboRateHz !== undefined) out.turboRateHz = range(c.turboRateHz, 4, 12);
    if (c.triggerMode !== undefined) out.triggerMode = c.triggerMode;
    if (c.stickMode !== undefined) out.stickMode = c.stickMode;
    if (c.haptic !== undefined) out.haptic = c.haptic === 'follow' ? 'medium' : c.haptic;
    requireValid(Number.isInteger(out.turboRateHz) && KBM_MODES.includes(out.triggerMode) &&
      ['fixed', 'free'].includes(out.stickMode) && KBM_HAPTICS.includes(out.haptic));
    out.binding = checkBinding(c.binding);
    if (c.type === 'wheel') out.sectors.forEach((s: KbmSector) => { s.binding = null; });
    if (c.sectors !== undefined) {
      requireValid(Array.isArray(c.sectors) && c.sectors.length <= out.sectors.length);
      const seen = new Set<number>();
      for (const s of c.sectors) {
        fields(s, ['index', 'binding']);
        requireValid(Number.isInteger(s.index) && s.index >= 0 && s.index < 6 && !seen.has(s.index));
        seen.add(s.index);
        out.sectors[s.index].binding = checkBinding(s.binding);
      }
    }
    return out;
  });
}

interface KbmShare extends KbmProfile {
  id?: string;
  builtin?: boolean;
  hapticLevel?: string;
}

// Invalid JSON never replaces the last good draft. IDs and builtin flags are not
// storage keys, and are intentionally discarded when importing Android profiles.
export function parseKbm(raw: string): KbmProfile | null {
  try {
    if (typeof raw !== 'string' || !validEnvelope(raw)) return null;
    const p = JSON.parse(raw) as KbmShare;
    fields(p, ['v', 'name', 'cameraMode', 'sensitivity', 'opacity', 'layouts', 'blankTapMode',
      'gyroMode', 'gyroSensitivity', 'id', 'builtin', 'hapticLevel']);
    requireValid((p.id === undefined || safeText(p.id, 64)) &&
      (p.builtin === undefined || typeof p.builtin === 'boolean') &&
      (p.hapticLevel === undefined || KBM_HAPTICS.includes(p.hapticLevel)));
    fields(p.layouts, ['landscape', 'portrait']);
    const gyro = p.gyroMode === undefined ? 'off' : p.gyroMode;
    const blank = p.blankTapMode === undefined ? 'off' : p.blankTapMode;
    requireValid(p.v === 2 && safeText(p.name, 32) && KBM_CAMERA.includes(p.cameraMode) &&
      KBM_GYRO.includes(gyro) && ['off', 'left'].includes(blank));
    const profile: KbmProfile = {
      v: 2, name: p.name.trim() || 'Custom', cameraMode: p.cameraMode, blankTapMode: blank,
      sensitivity: range(p.sensitivity, 0.3, 3), opacity: range(p.opacity, 0.2, 1), gyroMode: gyro,
      gyroSensitivity: p.gyroSensitivity === undefined ? 1 : range(p.gyroSensitivity, 0.2, 3),
      layouts: { landscape: checkControls(p.layouts.landscape), portrait: checkControls(p.layouts.portrait) },
    };
    return validEnvelope(JSON.stringify(profile)) ? profile : null;
  } catch {
    return null;
  }
}

export function encodeKbm(profile: KbmProfile): string {
  const checked = parseKbm(JSON.stringify(profile));
  return checked ? JSON.stringify(checked) : '';
}
