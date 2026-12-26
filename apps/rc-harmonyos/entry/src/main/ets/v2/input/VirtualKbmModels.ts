import { HapticLevel } from '../model/Models';
import { MobileUiStrings as Texts } from '../ui/MobileUiSpec';

export const KBM_SCHEMA_VERSION: number = 2;
export const KBM_MAX_CONTROLS: number = 24;
export const KBM_MAX_SHARE_BYTES: number = 32 * 1024;
export const KBM_WHEEL_STEP: number = 120;

export const KBM_MIN_X: number = 4;
export const KBM_MAX_X: number = 96;
export const KBM_MIN_Y: number = 6;
export const KBM_MAX_Y: number = 94;
export const KBM_MIN_SCALE: number = 0.65;
export const KBM_MAX_SCALE: number = 1.50;
export const KBM_MIN_SENSITIVITY: number = 0.3;
export const KBM_MAX_SENSITIVITY: number = 3.0;
export const KBM_MIN_GYRO_SENSITIVITY: number = 0.2;
export const KBM_MAX_GYRO_SENSITIVITY: number = 3.0;
export const KBM_DEFAULT_GYRO_SENSITIVITY: number = 1.0;
export const KBM_MIN_OPACITY: number = 0.2;
export const KBM_MAX_OPACITY: number = 1.0;
export const KBM_MAX_PROFILE_NAME_LEN: number = 32;
export const KBM_MAX_LABEL_LEN: number = 12;
export const KBM_MAX_COMBO_KEYS: number = 4;
export const KBM_MIN_TURBO_RATE_HZ: number = 4;
export const KBM_MAX_TURBO_RATE_HZ: number = 12;
export const KBM_DEFAULT_TURBO_RATE_HZ: number = 8;

export const KBM_BUILTIN_FPS_ID: string = 'fps';
export const KBM_BUILTIN_MMO_ID: string = 'mmo';
export const KBM_DEFAULT_PROFILE_ID: string = KBM_BUILTIN_FPS_ID;

export const KBM_BUILTIN_IDS: ReadonlySet<string> = new Set<string>([
  KBM_BUILTIN_FPS_ID,
  KBM_BUILTIN_MMO_ID,
]);

const HOST_MOUSE_LEFT: number = 0;
const HOST_MOUSE_RIGHT: number = 1;
const HOST_MOUSE_MIDDLE: number = 2;

function clampNumber(value: number, min: number, max: number): number {
  if (value < min) {
    return min;
  }
  if (value > max) {
    return max;
  }
  return value;
}

export enum KbmCameraMode {
  FPS_LOOK = 'fps_look',
  MMO_BLANK_RMB = 'mmo_blank_rmb',
  PASSTHROUGH = 'passthrough',
}

export function kbmCameraModeFromWire(value: string | null | undefined): KbmCameraMode | null {
  switch (value) {
    case KbmCameraMode.FPS_LOOK:
      return KbmCameraMode.FPS_LOOK;
    case KbmCameraMode.MMO_BLANK_RMB:
      return KbmCameraMode.MMO_BLANK_RMB;
    case KbmCameraMode.PASSTHROUGH:
      return KbmCameraMode.PASSTHROUGH;
    default:
      return null;
  }
}

export enum KbmBlankTapMode {
  OFF = 'off',
  LEFT = 'left',
}

export function kbmBlankTapModeFromWire(value: string | null | undefined): KbmBlankTapMode | null {
  switch (value) {
    case KbmBlankTapMode.OFF:
      return KbmBlankTapMode.OFF;
    case KbmBlankTapMode.LEFT:
      return KbmBlankTapMode.LEFT;
    default:
      return null;
  }
}

export enum KbmGyroMode {
  OFF = 'off',
  ALWAYS = 'always',
  AIM_OR_FIRE = 'aim_or_fire',
}

export function kbmGyroModeFromWire(value: string | null | undefined): KbmGyroMode | null {
  switch (value) {
    case KbmGyroMode.OFF:
      return KbmGyroMode.OFF;
    case KbmGyroMode.ALWAYS:
      return KbmGyroMode.ALWAYS;
    case KbmGyroMode.AIM_OR_FIRE:
      return KbmGyroMode.AIM_OR_FIRE;
    default:
      return null;
  }
}

export enum KbmControlHaptic {
  OFF = 'off',
  LIGHT = 'light',
  MEDIUM = 'medium',
  STRONG = 'strong',
}

export function kbmControlHapticFromWire(value: string | null | undefined): KbmControlHaptic | null {
  switch (value) {
    case 'follow':
      return KbmControlHaptic.MEDIUM;
    case KbmControlHaptic.OFF:
      return KbmControlHaptic.OFF;
    case KbmControlHaptic.LIGHT:
      return KbmControlHaptic.LIGHT;
    case KbmControlHaptic.MEDIUM:
      return KbmControlHaptic.MEDIUM;
    case KbmControlHaptic.STRONG:
      return KbmControlHaptic.STRONG;
    default:
      return null;
  }
}

export enum KbmControlType {
  KEY = 'key',
  FIRE_AIM = 'fire_aim',
  LOOK_ORB = 'look_orb',
  STICK = 'stick',
  WHEEL = 'wheel',
}

export function kbmControlTypeFromWire(value: string | null | undefined): KbmControlType | null {
  switch (value) {
    case KbmControlType.KEY:
      return KbmControlType.KEY;
    case KbmControlType.FIRE_AIM:
      return KbmControlType.FIRE_AIM;
    case KbmControlType.LOOK_ORB:
      return KbmControlType.LOOK_ORB;
    case KbmControlType.STICK:
      return KbmControlType.STICK;
    case KbmControlType.WHEEL:
      return KbmControlType.WHEEL;
    default:
      return null;
  }
}

export enum KbmTriggerMode {
  TAP = 'tap',
  HOLD = 'hold',
  TOGGLE = 'toggle',
  TURBO = 'turbo',
}

export function kbmTriggerModeFromWire(value: string | null | undefined): KbmTriggerMode | null {
  switch (value) {
    case KbmTriggerMode.TAP:
      return KbmTriggerMode.TAP;
    case KbmTriggerMode.HOLD:
      return KbmTriggerMode.HOLD;
    case KbmTriggerMode.TOGGLE:
      return KbmTriggerMode.TOGGLE;
    case KbmTriggerMode.TURBO:
      return KbmTriggerMode.TURBO;
    default:
      return null;
  }
}

export enum KbmStickMode {
  FIXED = 'fixed',
  FREE = 'free',
}

export function kbmStickModeFromWire(value: string | null | undefined): KbmStickMode | null {
  switch (value) {
    case KbmStickMode.FIXED:
      return KbmStickMode.FIXED;
    case KbmStickMode.FREE:
      return KbmStickMode.FREE;
    default:
      return null;
  }
}

export enum KbmMouseAction {
  LMB = 'LMB',
  RMB = 'RMB',
  MMB = 'MMB',
  WHEEL_UP = 'WheelUp',
  WHEEL_DOWN = 'WheelDown',
}

export interface KbmMouseActionMeta {
  readonly wire: string;
  readonly wireButton: number | null;
  readonly wheelDelta: number | null;
  readonly shortLabel: string;
}

const MOUSE_ACTION_META: Map<KbmMouseAction, KbmMouseActionMeta> = new Map<KbmMouseAction, KbmMouseActionMeta>([
  [KbmMouseAction.LMB, { wire: 'LMB', wireButton: HOST_MOUSE_LEFT, wheelDelta: null, shortLabel: 'LMB' }],
  [KbmMouseAction.RMB, { wire: 'RMB', wireButton: HOST_MOUSE_RIGHT, wheelDelta: null, shortLabel: 'RMB' }],
  [KbmMouseAction.MMB, { wire: 'MMB', wireButton: HOST_MOUSE_MIDDLE, wheelDelta: null, shortLabel: 'MMB' }],
  [KbmMouseAction.WHEEL_UP, { wire: 'WheelUp', wireButton: null, wheelDelta: KBM_WHEEL_STEP, shortLabel: 'Whl+' }],
  [KbmMouseAction.WHEEL_DOWN, { wire: 'WheelDown', wireButton: null, wheelDelta: -KBM_WHEEL_STEP, shortLabel: 'Whl-' }],
]);

export function kbmMouseActionMeta(action: KbmMouseAction): KbmMouseActionMeta {
  const meta = MOUSE_ACTION_META.get(action);
  if (meta !== undefined) {
    return meta;
  }
  return { wire: 'LMB', wireButton: HOST_MOUSE_LEFT, wheelDelta: null, shortLabel: 'LMB' };
}

export function kbmMouseActionFromWire(value: string | null | undefined): KbmMouseAction | null {
  switch (value) {
    case KbmMouseAction.LMB:
      return KbmMouseAction.LMB;
    case KbmMouseAction.RMB:
      return KbmMouseAction.RMB;
    case KbmMouseAction.MMB:
      return KbmMouseAction.MMB;
    case KbmMouseAction.WHEEL_UP:
      return KbmMouseAction.WHEEL_UP;
    case KbmMouseAction.WHEEL_DOWN:
      return KbmMouseAction.WHEEL_DOWN;
    default:
      return null;
  }
}

export interface KbmBindingInit {
  keyIds?: string[];
  mouseAction?: KbmMouseAction | null;
  label?: string;
}

export class KbmBinding {
  readonly keyIds: string[];
  readonly mouseAction: KbmMouseAction | null;
  readonly label: string;

  constructor(init?: KbmBindingInit) {
    this.keyIds = init !== undefined && init.keyIds !== undefined ? init.keyIds.slice() : [];
    this.mouseAction = init !== undefined && init.mouseAction !== undefined ? init.mouseAction : null;
    this.label = init !== undefined && init.label !== undefined ? init.label : '';
  }

  copy(patch?: KbmBindingInit): KbmBinding {
    return new KbmBinding({
      keyIds: patch !== undefined && patch.keyIds !== undefined ? patch.keyIds : this.keyIds,
      mouseAction: patch !== undefined && patch.mouseAction !== undefined ? patch.mouseAction : this.mouseAction,
      label: patch !== undefined && patch.label !== undefined ? patch.label : this.label,
    });
  }

  isEmpty(): boolean {
    return this.keyIds.length === 0 && this.mouseAction === null;
  }

  displayText(): string {
    const trimmed = this.label.trim();
    if (trimmed.length > 0) {
      return trimmed;
    }
    const normalized = KbmKeyCatalog.normalizeComboKeyIds(this.keyIds, this.mouseAction !== null);
    const segments: string[] = normalized.map((id: string): string => KbmKeyCatalog.shortLabel(id));
    if (this.mouseAction !== null) {
      segments.push(kbmMouseActionMeta(this.mouseAction).shortLabel);
    }
    return segments.join('+');
  }

  compactDisplayText(maxLen: number = 8): string {
    const trimmed = this.label.trim();
    if (trimmed.length > 0) {
      return trimmed;
    }
    const full = this.displayText();
    if (full.length <= maxLen) {
      return full;
    }
    const normalized = KbmKeyCatalog.normalizeComboKeyIds(this.keyIds, this.mouseAction !== null);
    const segments: string[] = normalized.map((id: string): string => KbmKeyCatalog.compactModifierLabel(id));
    if (this.mouseAction !== null) {
      segments.push(kbmMouseActionMeta(this.mouseAction).shortLabel);
    }
    return segments.join('+');
  }
}

export class KbmWheelSector {
  readonly index: number;
  readonly binding: KbmBinding | null;

  constructor(index: number, binding: KbmBinding | null = null) {
    this.index = index;
    this.binding = binding;
  }
}

export interface KbmControlInit {
  id: string;
  type: KbmControlType;
  x: number;
  y: number;
  scale?: number;
  binding?: KbmBinding | null;
  triggerMode?: KbmTriggerMode;
  stickMode?: KbmStickMode;
  sectors?: KbmWheelSector[];
  turboRateHz?: number;
  haptic?: KbmControlHaptic;
}

export interface KbmControlPatch {
  id?: string;
  type?: KbmControlType;
  x?: number;
  y?: number;
  scale?: number;
  binding?: KbmBinding | null;
  triggerMode?: KbmTriggerMode;
  stickMode?: KbmStickMode;
  sectors?: KbmWheelSector[];
  turboRateHz?: number;
  haptic?: KbmControlHaptic;
}

export class KbmControl {
  readonly id: string;
  readonly type: KbmControlType;
  readonly x: number;
  readonly y: number;
  readonly scale: number;
  readonly binding: KbmBinding | null;
  readonly triggerMode: KbmTriggerMode;
  readonly stickMode: KbmStickMode;
  readonly sectors: KbmWheelSector[];
  readonly turboRateHz: number;
  readonly haptic: KbmControlHaptic;

  constructor(init: KbmControlInit) {
    this.id = init.id;
    this.type = init.type;
    this.x = init.x;
    this.y = init.y;
    this.scale = init.scale !== undefined ? init.scale : 1;
    this.binding = init.binding !== undefined ? init.binding : null;
    this.triggerMode = init.triggerMode !== undefined ? init.triggerMode : KbmTriggerMode.HOLD;
    this.stickMode = init.stickMode !== undefined ? init.stickMode : KbmStickMode.FIXED;
    this.sectors = init.sectors !== undefined ? init.sectors.slice() : [];
    this.turboRateHz = init.turboRateHz !== undefined ? init.turboRateHz : KBM_DEFAULT_TURBO_RATE_HZ;
    this.haptic = init.haptic !== undefined ? init.haptic : KbmControlHaptic.MEDIUM;
  }

  copy(patch?: KbmControlPatch): KbmControl {
    return new KbmControl({
      id: patch !== undefined && patch.id !== undefined ? patch.id : this.id,
      type: patch !== undefined && patch.type !== undefined ? patch.type : this.type,
      x: patch !== undefined && patch.x !== undefined ? patch.x : this.x,
      y: patch !== undefined && patch.y !== undefined ? patch.y : this.y,
      scale: patch !== undefined && patch.scale !== undefined ? patch.scale : this.scale,
      binding: patch !== undefined && patch.binding !== undefined ? patch.binding : this.binding,
      triggerMode: patch !== undefined && patch.triggerMode !== undefined ? patch.triggerMode : this.triggerMode,
      stickMode: patch !== undefined && patch.stickMode !== undefined ? patch.stickMode : this.stickMode,
      sectors: patch !== undefined && patch.sectors !== undefined ? patch.sectors : this.sectors,
      turboRateHz: patch !== undefined && patch.turboRateHz !== undefined ? patch.turboRateHz : this.turboRateHz,
      haptic: patch !== undefined && patch.haptic !== undefined ? patch.haptic : this.haptic,
    });
  }

  clamped(): KbmControl {
    return this.copy({
      x: clampNumber(Number.isFinite(this.x) ? this.x : 50, KBM_MIN_X, KBM_MAX_X),
      y: clampNumber(Number.isFinite(this.y) ? this.y : 50, KBM_MIN_Y, KBM_MAX_Y),
      scale: clampNumber(Number.isFinite(this.scale) ? this.scale : 1, KBM_MIN_SCALE, KBM_MAX_SCALE),
      turboRateHz: clampNumber(Math.trunc(this.turboRateHz), KBM_MIN_TURBO_RATE_HZ, KBM_MAX_TURBO_RATE_HZ),
    });
  }

  normalizedSectors(): KbmWheelSector[] {
    const byIdx: Map<number, KbmWheelSector> = new Map<number, KbmWheelSector>();
    for (let i = 0; i < this.sectors.length; i++) {
      const sector = this.sectors[i];
      byIdx.set(sector.index, sector);
    }
    const result: KbmWheelSector[] = [];
    for (let idx = 0; idx < 6; idx++) {
      const found = byIdx.get(idx);
      result.push(found !== undefined ? found : new KbmWheelSector(idx, null));
    }
    return result;
  }
}

export function baseDiameterDp(control: KbmControl): number {
  switch (control.type) {
    case KbmControlType.STICK:
      return 118;
    case KbmControlType.FIRE_AIM:
    case KbmControlType.LOOK_ORB:
      return 64;
    case KbmControlType.KEY:
    case KbmControlType.WHEEL:
      return 48;
  }
}

export function clampControlPercent(
  xPct: number,
  yPct: number,
  radiusPx: number,
  widthPx: number,
  heightPx: number,
): [number, number] {
  const safeRadius = Number.isFinite(radiusPx) ? Math.max(radiusPx, 0) : 0;
  let clampedX: number;
  if (!Number.isFinite(widthPx) || widthPx <= 2 * safeRadius) {
    clampedX = 50;
  } else {
    const cx = clampNumber(((Number.isFinite(xPct) ? xPct : 50) / 100) * widthPx, safeRadius, widthPx - safeRadius);
    clampedX = clampNumber((cx / widthPx) * 100, 0, 100);
  }
  let clampedY: number;
  if (!Number.isFinite(heightPx) || heightPx <= 2 * safeRadius) {
    clampedY = 50;
  } else {
    const cy = clampNumber(((Number.isFinite(yPct) ? yPct : 50) / 100) * heightPx, safeRadius, heightPx - safeRadius);
    clampedY = clampNumber((cy / heightPx) * 100, 0, 100);
  }
  return [clampedX, clampedY];
}

export interface KbmLayoutsInit {
  landscape?: KbmControl[];
  portrait?: KbmControl[];
}

export class KbmLayouts {
  readonly landscape: KbmControl[];
  readonly portrait: KbmControl[];

  constructor(init?: KbmLayoutsInit) {
    this.landscape = init !== undefined && init.landscape !== undefined ? init.landscape.slice() : [];
    this.portrait = init !== undefined && init.portrait !== undefined ? init.portrait.slice() : [];
  }

  forOrientation(isPortrait: boolean): KbmControl[] {
    return isPortrait ? this.portrait : this.landscape;
  }

  withOrientation(isPortrait: boolean, controls: KbmControl[]): KbmLayouts {
    return isPortrait
      ? new KbmLayouts({ landscape: this.landscape, portrait: controls })
      : new KbmLayouts({ landscape: controls, portrait: this.portrait });
  }
}

export interface KbmPillPos {
  readonly x: number;
  readonly y: number;
}

export interface KbmPillPositionsInit {
  landscape?: KbmPillPos | null;
  portrait?: KbmPillPos | null;
}

export class KbmPillPositions {
  readonly landscape: KbmPillPos | null;
  readonly portrait: KbmPillPos | null;

  constructor(init?: KbmPillPositionsInit) {
    this.landscape = init !== undefined && init.landscape !== undefined ? init.landscape : null;
    this.portrait = init !== undefined && init.portrait !== undefined ? init.portrait : null;
  }

  forOrientation(isPortrait: boolean): KbmPillPos | null {
    return isPortrait ? this.portrait : this.landscape;
  }

  withOrientation(isPortrait: boolean, pos: KbmPillPos | null): KbmPillPositions {
    return isPortrait
      ? new KbmPillPositions({ landscape: this.landscape, portrait: pos })
      : new KbmPillPositions({ landscape: pos, portrait: this.portrait });
  }
}

export interface KbmProfileInit {
  id: string;
  name: string;
  builtin: boolean;
  cameraMode: KbmCameraMode;
  sensitivity?: number;
  opacity?: number;
  layouts?: KbmLayouts;
  blankTapMode?: KbmBlankTapMode;
  gyroMode?: KbmGyroMode;
  gyroSensitivity?: number;
}

export interface KbmProfilePatch {
  id?: string;
  name?: string;
  builtin?: boolean;
  cameraMode?: KbmCameraMode;
  sensitivity?: number;
  opacity?: number;
  layouts?: KbmLayouts;
  blankTapMode?: KbmBlankTapMode;
  gyroMode?: KbmGyroMode;
  gyroSensitivity?: number;
}

export class KbmProfile {
  readonly id: string;
  readonly name: string;
  readonly builtin: boolean;
  readonly cameraMode: KbmCameraMode;
  readonly sensitivity: number;
  readonly opacity: number;
  readonly layouts: KbmLayouts;
  readonly blankTapMode: KbmBlankTapMode;
  readonly gyroMode: KbmGyroMode;
  readonly gyroSensitivity: number;

  constructor(init: KbmProfileInit) {
    this.id = init.id;
    this.name = init.name;
    this.builtin = init.builtin;
    this.cameraMode = init.cameraMode;
    this.sensitivity = init.sensitivity !== undefined ? init.sensitivity : 1.0;
    this.opacity = init.opacity !== undefined ? init.opacity : 0.75;
    this.layouts = init.layouts !== undefined ? init.layouts : new KbmLayouts();
    this.blankTapMode = init.blankTapMode !== undefined ? init.blankTapMode : KbmBlankTapMode.OFF;
    this.gyroMode = init.gyroMode !== undefined ? init.gyroMode : KbmGyroMode.OFF;
    this.gyroSensitivity = init.gyroSensitivity !== undefined ? init.gyroSensitivity : KBM_DEFAULT_GYRO_SENSITIVITY;
  }

  copy(patch?: KbmProfilePatch): KbmProfile {
    return new KbmProfile({
      id: patch !== undefined && patch.id !== undefined ? patch.id : this.id,
      name: patch !== undefined && patch.name !== undefined ? patch.name : this.name,
      builtin: patch !== undefined && patch.builtin !== undefined ? patch.builtin : this.builtin,
      cameraMode: patch !== undefined && patch.cameraMode !== undefined ? patch.cameraMode : this.cameraMode,
      sensitivity: patch !== undefined && patch.sensitivity !== undefined ? patch.sensitivity : this.sensitivity,
      opacity: patch !== undefined && patch.opacity !== undefined ? patch.opacity : this.opacity,
      layouts: patch !== undefined && patch.layouts !== undefined ? patch.layouts : this.layouts,
      blankTapMode: patch !== undefined && patch.blankTapMode !== undefined ? patch.blankTapMode : this.blankTapMode,
      gyroMode: patch !== undefined && patch.gyroMode !== undefined ? patch.gyroMode : this.gyroMode,
      gyroSensitivity: patch !== undefined && patch.gyroSensitivity !== undefined
        ? patch.gyroSensitivity
        : this.gyroSensitivity,
    });
  }

  clamped(): KbmProfile {
    const landscapeClamped: KbmControl[] = this.layouts.landscape
      .slice(0, KBM_MAX_CONTROLS)
      .map((c: KbmControl): KbmControl => c.clamped());
    const portraitClamped: KbmControl[] = this.layouts.portrait
      .slice(0, KBM_MAX_CONTROLS)
      .map((c: KbmControl): KbmControl => c.clamped());
    return this.copy({
      sensitivity: clampNumber(
        Number.isFinite(this.sensitivity) ? this.sensitivity : 1.0,
        KBM_MIN_SENSITIVITY,
        KBM_MAX_SENSITIVITY,
      ),
      opacity: clampNumber(
        Number.isFinite(this.opacity) ? this.opacity : 0.75,
        KBM_MIN_OPACITY,
        KBM_MAX_OPACITY,
      ),
      layouts: new KbmLayouts({
        landscape: landscapeClamped,
        portrait: portraitClamped,
      }),
      gyroSensitivity: clampNumber(
        Number.isFinite(this.gyroSensitivity) ? this.gyroSensitivity : KBM_DEFAULT_GYRO_SENSITIVITY,
        KBM_MIN_GYRO_SENSITIVITY,
        KBM_MAX_GYRO_SENSITIVITY,
      ),
    });
  }
}

export interface KbmKeySpec {
  readonly id: string;
  readonly scan: number;
  readonly shortLabel: string;
  readonly isModifier: boolean;
}

export interface KbmComboPreset {
  readonly label: string;
  readonly keyIds: string[];
}

function makeKeySpec(id: string, scan: number, shortLabel: string, isModifier: boolean = false): KbmKeySpec {
  return { id, scan, shortLabel, isModifier };
}

/**
 * Single source of truth for Windows Set-1 scan codes and 2-Tab Visual Key Picker groups.
 */
export class KbmKeyCatalog {
  static readonly SCAN_W: number = 0x11;
  static readonly SCAN_A: number = 0x1E;
  static readonly SCAN_S: number = 0x1F;
  static readonly SCAN_D: number = 0x20;

  static readonly allKeys: ReadonlyArray<KbmKeySpec> = [
    // Modifiers
    makeKeySpec('Ctrl', 0x1D, 'Ctrl', true),
    makeKeySpec('Shift', 0x2A, 'Shift', true),
    makeKeySpec('Alt', 0x38, 'Alt', true),
    makeKeySpec('Win', 0xE05B, 'Win', true),
    // Core control & whitespace
    makeKeySpec('Esc', 0x01, 'Esc'),
    makeKeySpec('Tab', 0x0F, 'Tab'),
    makeKeySpec('Caps', 0x3A, 'Caps'),
    makeKeySpec('Space', 0x39, 'Space'),
    makeKeySpec('Enter', 0x1C, 'Enter'),
    makeKeySpec('Bksp', 0x0E, 'Bksp'),
    // Digits
    makeKeySpec('1', 0x02, '1'),
    makeKeySpec('2', 0x03, '2'),
    makeKeySpec('3', 0x04, '3'),
    makeKeySpec('4', 0x05, '4'),
    makeKeySpec('5', 0x06, '5'),
    makeKeySpec('6', 0x07, '6'),
    makeKeySpec('7', 0x08, '7'),
    makeKeySpec('8', 0x09, '8'),
    makeKeySpec('9', 0x0A, '9'),
    makeKeySpec('0', 0x0B, '0'),
    // Letters (QWERTY scan order)
    makeKeySpec('Q', 0x10, 'Q'),
    makeKeySpec('W', 0x11, 'W'),
    makeKeySpec('E', 0x12, 'E'),
    makeKeySpec('R', 0x13, 'R'),
    makeKeySpec('T', 0x14, 'T'),
    makeKeySpec('Y', 0x15, 'Y'),
    makeKeySpec('U', 0x16, 'U'),
    makeKeySpec('I', 0x17, 'I'),
    makeKeySpec('O', 0x18, 'O'),
    makeKeySpec('P', 0x19, 'P'),
    makeKeySpec('A', 0x1E, 'A'),
    makeKeySpec('S', 0x1F, 'S'),
    makeKeySpec('D', 0x20, 'D'),
    makeKeySpec('F', 0x21, 'F'),
    makeKeySpec('G', 0x22, 'G'),
    makeKeySpec('H', 0x23, 'H'),
    makeKeySpec('J', 0x24, 'J'),
    makeKeySpec('K', 0x25, 'K'),
    makeKeySpec('L', 0x26, 'L'),
    makeKeySpec('Z', 0x2C, 'Z'),
    makeKeySpec('X', 0x2D, 'X'),
    makeKeySpec('C', 0x2E, 'C'),
    makeKeySpec('V', 0x2F, 'V'),
    makeKeySpec('B', 0x30, 'B'),
    makeKeySpec('N', 0x31, 'N'),
    makeKeySpec('M', 0x32, 'M'),
    // Punctuation / symbols
    makeKeySpec('Grave', 0x29, '`'),
    makeKeySpec('Minus', 0x0C, '-'),
    makeKeySpec('Equal', 0x0D, '='),
    makeKeySpec('LBracket', 0x1A, '['),
    makeKeySpec('RBracket', 0x1B, ']'),
    makeKeySpec('Backslash', 0x2B, '\\'),
    makeKeySpec('Semicolon', 0x27, ';'),
    makeKeySpec('Quote', 0x28, "'"),
    makeKeySpec('Comma', 0x33, ','),
    makeKeySpec('Period', 0x34, '.'),
    makeKeySpec('Slash', 0x35, '/'),
    // Function keys
    makeKeySpec('F1', 0x3B, 'F1'),
    makeKeySpec('F2', 0x3C, 'F2'),
    makeKeySpec('F3', 0x3D, 'F3'),
    makeKeySpec('F4', 0x3E, 'F4'),
    makeKeySpec('F5', 0x3F, 'F5'),
    makeKeySpec('F6', 0x40, 'F6'),
    makeKeySpec('F7', 0x41, 'F7'),
    makeKeySpec('F8', 0x42, 'F8'),
    makeKeySpec('F9', 0x43, 'F9'),
    makeKeySpec('F10', 0x44, 'F10'),
    makeKeySpec('F11', 0x57, 'F11'),
    makeKeySpec('F12', 0x58, 'F12'),
    // Navigation & editing
    makeKeySpec('Ins', 0xE052, 'Ins'),
    makeKeySpec('Del', 0xE053, 'Del'),
    makeKeySpec('Home', 0xE047, 'Home'),
    makeKeySpec('End', 0xE04F, 'End'),
    makeKeySpec('PgUp', 0xE049, 'PgUp'),
    makeKeySpec('PgDn', 0xE051, 'PgDn'),
    makeKeySpec('Up', 0xE048, '↑'),
    makeKeySpec('Down', 0xE050, '↓'),
    makeKeySpec('Left', 0xE04B, '←'),
    makeKeySpec('Right', 0xE04D, '→'),
  ];

  private static readonly byId: Map<string, KbmKeySpec> = KbmKeyCatalog.buildById();
  private static readonly byScan: Map<number, KbmKeySpec> = KbmKeyCatalog.buildByScan();

  private static buildById(): Map<string, KbmKeySpec> {
    const map: Map<string, KbmKeySpec> = new Map<string, KbmKeySpec>();
    for (let i = 0; i < KbmKeyCatalog.allKeys.length; i++) {
      const k = KbmKeyCatalog.allKeys[i];
      map.set(k.id, k);
    }
    return map;
  }

  private static buildByScan(): Map<number, KbmKeySpec> {
    const map: Map<number, KbmKeySpec> = new Map<number, KbmKeySpec>();
    for (let i = 0; i < KbmKeyCatalog.allKeys.length; i++) {
      const k = KbmKeyCatalog.allKeys[i];
      map.set(k.scan, k);
    }
    return map;
  }

  static readonly modifierIds: ReadonlyArray<string> = ['Ctrl', 'Shift', 'Alt', 'Win'];

  static readonly commonGameKeyIds: ReadonlyArray<string> = [
    'W', 'A', 'S', 'D', 'Space', 'Shift', 'Ctrl', 'Alt',
    'E', 'F', 'R', 'Q', 'Z', 'C', 'V', 'G', 'Tab', 'Esc',
    '1', '2', '3', '4', '5', '6',
  ];

  static readonly commonCombos: ReadonlyArray<KbmComboPreset> = [
    { label: 'Ctrl+C', keyIds: ['Ctrl', 'C'] },
    { label: 'Ctrl+V', keyIds: ['Ctrl', 'V'] },
    { label: 'Ctrl+Z', keyIds: ['Ctrl', 'Z'] },
    { label: 'Ctrl+F', keyIds: ['Ctrl', 'F'] },
    { label: 'Alt+Tab', keyIds: ['Alt', 'Tab'] },
  ];

  static readonly fullKeyboardRows: ReadonlyArray<ReadonlyArray<string>> = [
    ['Esc', 'F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12'],
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0', 'Minus', 'Equal', 'Bksp'],
    ['Tab', 'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', 'LBracket', 'RBracket'],
    ['Caps', 'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', 'Semicolon', 'Quote', 'Enter'],
    ['Shift', 'Z', 'X', 'C', 'V', 'B', 'N', 'M', 'Comma', 'Period', 'Slash', 'Up'],
    ['Ctrl', 'Win', 'Alt', 'Space', 'Ins', 'Del', 'Home', 'End', 'PgUp', 'PgDn', 'Left', 'Down', 'Right'],
  ];

  static idToScan(id: string): number | null {
    const spec = KbmKeyCatalog.byId.get(id);
    return spec !== undefined ? spec.scan : null;
  }

  static scanToId(scan: number): string | null {
    const spec = KbmKeyCatalog.byScan.get(scan);
    return spec !== undefined ? spec.id : null;
  }

  static shortLabel(id: string): string {
    const spec = KbmKeyCatalog.byId.get(id);
    return spec !== undefined ? spec.shortLabel : id;
  }

  static compactModifierLabel(id: string): string {
    switch (id) {
      case 'Ctrl':
        return 'C';
      case 'Shift':
        return 'S';
      case 'Alt':
        return 'A';
      case 'Win':
        return 'W';
      default:
        return KbmKeyCatalog.shortLabel(id);
    }
  }

  static isValidKeyId(id: string): boolean {
    return KbmKeyCatalog.byId.has(id);
  }

  static isModifierId(id: string): boolean {
    const spec = KbmKeyCatalog.byId.get(id);
    return spec !== undefined && spec.isModifier;
  }

  static normalizeComboKeyIds(keyIds: ReadonlyArray<string>, hasMouseAction: boolean = false): string[] {
    const seen: Set<string> = new Set<string>();
    const validUnique: string[] = [];
    for (let i = 0; i < keyIds.length; i++) {
      const id = keyIds[i];
      if (KbmKeyCatalog.isValidKeyId(id) && !seen.has(id)) {
        seen.add(id);
        validUnique.push(id);
      }
    }
    const mods: string[] = [];
    for (let i = 0; i < KbmKeyCatalog.modifierIds.length; i++) {
      const m = KbmKeyCatalog.modifierIds[i];
      if (seen.has(m)) {
        mods.push(m);
      }
    }
    if (hasMouseAction) {
      return mods.slice(0, KBM_MAX_COMBO_KEYS - 1);
    }
    const nonMods: string[] = [];
    for (let i = 0; i < validUnique.length; i++) {
      const id = validUnique[i];
      if (!KbmKeyCatalog.isModifierId(id)) {
        nonMods.push(id);
      }
    }
    return mods.concat(nonMods).slice(0, KBM_MAX_COMBO_KEYS);
  }
}

export enum KbmHapticCue {
  KEY_CLICK = 'key_click',
  TRIGGER_HEAVY = 'trigger_heavy',
  WHEEL_OPEN = 'wheel_open',
  WHEEL_TICK = 'wheel_tick',
  STICK_EDGE = 'stick_edge',
  TURBO_PULSE = 'turbo_pulse',
  LOOK_TOUCH = 'look_touch',
}

export function toHapticLevel(haptic: KbmControlHaptic): HapticLevel {
  switch (haptic) {
    case KbmControlHaptic.OFF:
      return HapticLevel.OFF;
    case KbmControlHaptic.LIGHT:
      return HapticLevel.LIGHT;
    case KbmControlHaptic.MEDIUM:
      return HapticLevel.MEDIUM;
    case KbmControlHaptic.STRONG:
      return HapticLevel.STRONG;
  }
}

export function kbmHapticFromNativeCue(cue: number): KbmControlHaptic {
  switch (cue) {
    case 1:
    case 4:
      return KbmControlHaptic.LIGHT;
    case 2:
      return KbmControlHaptic.MEDIUM;
    case 3:
      return KbmControlHaptic.STRONG;
    default:
      return KbmControlHaptic.OFF;
  }
}

export interface KbmOverlaySnapshotInit {
  pressedControlIds?: ReadonlySet<string>;
  activeToggleIds?: ReadonlySet<string>;
  stickActive?: boolean;
  stickCenterPx?: [number, number] | null;
  stickKnobOffsetPx?: [number, number];
  expandedWheelControlId?: string | null;
  wheelCenterPx?: [number, number] | null;
  wheelHighlightSector?: number | null;
  wheelTapLocked?: boolean;
  effectiveCursorUnlocked?: boolean;
  autoUnlocked?: boolean;
  isAimingOrFiring?: boolean;
}

export class KbmOverlaySnapshot {
  readonly pressedControlIds: ReadonlySet<string>;
  readonly activeToggleIds: ReadonlySet<string>;
  readonly stickActive: boolean;
  readonly stickCenterPx: [number, number] | null;
  readonly stickKnobOffsetPx: [number, number];
  readonly expandedWheelControlId: string | null;
  readonly wheelCenterPx: [number, number] | null;
  readonly wheelHighlightSector: number | null;
  readonly wheelTapLocked: boolean;
  readonly effectiveCursorUnlocked: boolean;
  readonly autoUnlocked: boolean;
  readonly isAimingOrFiring: boolean;

  constructor(init?: KbmOverlaySnapshotInit) {
    this.pressedControlIds = init !== undefined && init.pressedControlIds !== undefined
      ? new Set<string>(init.pressedControlIds)
      : new Set<string>();
    this.activeToggleIds = init !== undefined && init.activeToggleIds !== undefined
      ? new Set<string>(init.activeToggleIds)
      : new Set<string>();
    this.stickActive = init !== undefined && init.stickActive !== undefined ? init.stickActive : false;
    this.stickCenterPx = init !== undefined && init.stickCenterPx !== undefined ? init.stickCenterPx : null;
    this.stickKnobOffsetPx = init !== undefined && init.stickKnobOffsetPx !== undefined
      ? init.stickKnobOffsetPx
      : [0, 0];
    this.expandedWheelControlId = init !== undefined && init.expandedWheelControlId !== undefined
      ? init.expandedWheelControlId
      : null;
    this.wheelCenterPx = init !== undefined && init.wheelCenterPx !== undefined ? init.wheelCenterPx : null;
    this.wheelHighlightSector = init !== undefined && init.wheelHighlightSector !== undefined
      ? init.wheelHighlightSector
      : null;
    this.wheelTapLocked = init !== undefined && init.wheelTapLocked !== undefined ? init.wheelTapLocked : false;
    this.effectiveCursorUnlocked = init !== undefined && init.effectiveCursorUnlocked !== undefined
      ? init.effectiveCursorUnlocked
      : false;
    this.autoUnlocked = init !== undefined && init.autoUnlocked !== undefined ? init.autoUnlocked : false;
    this.isAimingOrFiring = init !== undefined && init.isAimingOrFiring !== undefined
      ? init.isAimingOrFiring
      : false;
  }
}

export interface RustKbmMouseButton {
  readonly button: string;
}

export type RustKbmMouse = RustKbmMouseButton | 'wheel_up' | 'wheel_down';

export interface RustKbmBinding {
  readonly keys: number[];
  readonly mouse: RustKbmMouse | null;
  readonly label: string;
}

export interface RustKbmControl {
  readonly id: string;
  readonly kind: string;
  readonly position: [number, number];
  readonly scale: number;
  readonly binding: RustKbmBinding | null;
  readonly trigger: string;
  readonly free_stick: boolean;
  readonly rate_hz: number;
  readonly sectors: (RustKbmBinding | null)[];
  readonly haptic: string;
}

export interface RustKbmProfile {
  readonly id: string;
  readonly camera: string;
  readonly sensitivity: number;
  readonly blank_left: boolean;
  readonly landscape: RustKbmControl[];
  readonly portrait: RustKbmControl[];
}

export function kbmCameraModeToRust(mode: KbmCameraMode): string {
  switch (mode) {
    case KbmCameraMode.FPS_LOOK:
      return 'fps';
    case KbmCameraMode.MMO_BLANK_RMB:
      return 'mmo';
    case KbmCameraMode.PASSTHROUGH:
      return 'passthrough';
  }
}

export function kbmMouseActionToRust(action: KbmMouseAction | null): RustKbmMouse | null {
  switch (action) {
    case KbmMouseAction.LMB:
      return { button: 'left' };
    case KbmMouseAction.RMB:
      return { button: 'right' };
    case KbmMouseAction.MMB:
      return { button: 'middle' };
    case KbmMouseAction.WHEEL_UP:
      return 'wheel_up';
    case KbmMouseAction.WHEEL_DOWN:
      return 'wheel_down';
    default:
      return null;
  }
}

export function kbmMouseActionFromRust(raw: Object | null | undefined): KbmMouseAction | null {
  if (raw === null || raw === undefined) {
    return null;
  }
  if (typeof raw === 'string') {
    if (raw === 'wheel_up') {
      return KbmMouseAction.WHEEL_UP;
    }
    if (raw === 'wheel_down') {
      return KbmMouseAction.WHEEL_DOWN;
    }
    return null;
  }
  const obj = raw as Record<string, Object>;
  const btn = obj['button'];
  if (btn === 'left') {
    return KbmMouseAction.LMB;
  }
  if (btn === 'right') {
    return KbmMouseAction.RMB;
  }
  if (btn === 'middle') {
    return KbmMouseAction.MMB;
  }
  return null;
}

export function kbmBindingToRust(binding: KbmBinding | null): RustKbmBinding | null {
  if (binding === null) {
    return null;
  }
  const scans: number[] = [];
  for (let i = 0; i < binding.keyIds.length; i++) {
    const scan = KbmKeyCatalog.idToScan(binding.keyIds[i]);
    if (scan !== null) {
      scans.push(scan);
    }
  }
  return {
    keys: scans,
    mouse: kbmMouseActionToRust(binding.mouseAction),
    label: binding.label,
  };
}

export function kbmBindingFromRust(raw: Object | null | undefined): KbmBinding | null {
  if (raw === null || raw === undefined || typeof raw !== 'object') {
    return null;
  }
  const obj = raw as Record<string, Object>;
  const rawKeys = obj['keys'];
  const keyIds: string[] = [];
  if (Array.isArray(rawKeys)) {
    for (let i = 0; i < rawKeys.length; i++) {
      const scan = rawKeys[i];
      if (typeof scan === 'number') {
        const id = KbmKeyCatalog.scanToId(scan);
        if (id !== null) {
          keyIds.push(id);
        }
      }
    }
  }
  const mouseAction = kbmMouseActionFromRust(obj['mouse']);
  const label = typeof obj['label'] === 'string' ? (obj['label'] as string) : '';
  return new KbmBinding({ keyIds, mouseAction, label });
}

export function kbmControlToRust(control: KbmControl): RustKbmControl {
  const normSectors = control.normalizedSectors();
  const sectors: (RustKbmBinding | null)[] = [];
  for (let i = 0; i < 6; i++) {
    sectors.push(kbmBindingToRust(normSectors[i].binding));
  }
  return {
    id: control.id,
    kind: control.type,
    position: [control.x, control.y],
    scale: control.scale,
    binding: kbmBindingToRust(control.binding),
    trigger: control.triggerMode,
    free_stick: control.stickMode === KbmStickMode.FREE,
    rate_hz: control.turboRateHz,
    sectors,
    haptic: control.haptic,
  };
}

export function kbmControlFromRust(raw: Object): KbmControl {
  const obj = raw as Record<string, Object>;
  const id = typeof obj['id'] === 'string' ? (obj['id'] as string) : 'key_0';
  const type = kbmControlTypeFromWire(typeof obj['kind'] === 'string' ? (obj['kind'] as string) : null) ?? KbmControlType.KEY;
  let x = 50;
  let y = 50;
  const pos = obj['position'];
  if (Array.isArray(pos) && pos.length >= 2) {
    if (typeof pos[0] === 'number') {
      x = pos[0] as number;
    }
    if (typeof pos[1] === 'number') {
      y = pos[1] as number;
    }
  }
  const scale = typeof obj['scale'] === 'number' ? (obj['scale'] as number) : 1;
  const binding = kbmBindingFromRust(obj['binding']);
  const triggerMode = kbmTriggerModeFromWire(typeof obj['trigger'] === 'string' ? (obj['trigger'] as string) : null) ?? KbmTriggerMode.HOLD;
  const stickMode = obj['free_stick'] === true ? KbmStickMode.FREE : KbmStickMode.FIXED;
  const turboRateHz = typeof obj['rate_hz'] === 'number' ? (obj['rate_hz'] as number) : KBM_DEFAULT_TURBO_RATE_HZ;
  const haptic = kbmControlHapticFromWire(typeof obj['haptic'] === 'string' ? (obj['haptic'] as string) : null) ?? KbmControlHaptic.MEDIUM;
  const sectors: KbmWheelSector[] = [];
  const rawSectors = obj['sectors'];
  if (Array.isArray(rawSectors)) {
    for (let i = 0; i < Math.min(6, rawSectors.length); i++) {
      sectors.push(new KbmWheelSector(i, kbmBindingFromRust(rawSectors[i])));
    }
  }
  return new KbmControl({
    id,
    type,
    x,
    y,
    scale,
    binding,
    triggerMode,
    stickMode,
    sectors,
    turboRateHz,
    haptic,
  });
}

export function kbmProfileToRust(profile: KbmProfile): RustKbmProfile {
  return {
    id: profile.id,
    camera: kbmCameraModeToRust(profile.cameraMode),
    sensitivity: profile.sensitivity,
    blank_left: profile.blankTapMode === KbmBlankTapMode.LEFT,
    landscape: profile.layouts.landscape.map((c: KbmControl): RustKbmControl => kbmControlToRust(c)),
    portrait: profile.layouts.portrait.map((c: KbmControl): RustKbmControl => kbmControlToRust(c)),
  };
}

interface SurfacePoint { x: number; y: number; }
export interface SurfaceView {
  size: SurfacePoint;
  video: SurfacePoint;
  zoom: number;
  pan: SurfacePoint;
  ime_lift_y: number;
  cursor: SurfacePoint;
  precision_hover: boolean;
}
export interface RustSurfaceConfig {
  view: SurfaceView;
  mode: 'direct' | 'trackpad';
  density: number;
  slop: number;
  pinch_slop: number;
  profile: RustKbmProfile | null;
  testing: boolean;
}
interface SurfaceStick { center: [number, number]; knob: [number, number]; }
interface SurfaceWheel {
  id: string;
  center: [number, number];
  sector: number | null;
  locked: boolean;
}

export interface RustSurfaceSnapshot {
  cursor: SurfacePoint;
  hold: SurfacePoint | null;
  pressed_ids: string[];
  toggled_ids: string[];
  stick: SurfaceStick | null;
  wheel: SurfaceWheel | null;
  effective_cursor_unlocked: boolean;
  auto_unlocked: boolean;
  is_aiming_or_firing: boolean;
}

export interface SurfaceSnapshotResponse {
  ok: boolean;
  snapshot?: RustSurfaceSnapshot;
}

export function kbmOverlaySnapshotFromRust(raw: RustSurfaceSnapshot): KbmOverlaySnapshot {
  return new KbmOverlaySnapshot({
    pressedControlIds: new Set<string>(raw.pressed_ids),
    activeToggleIds: new Set<string>(raw.toggled_ids),
    stickActive: raw.stick !== null,
    stickCenterPx: raw.stick?.center,
    stickKnobOffsetPx: raw.stick?.knob,
    expandedWheelControlId: raw.wheel?.id,
    wheelCenterPx: raw.wheel?.center,
    wheelHighlightSector: raw.wheel?.sector,
    wheelTapLocked: raw.wheel?.locked,
    effectiveCursorUnlocked: raw.effective_cursor_unlocked,
    autoUnlocked: raw.auto_unlocked,
    isAimingOrFiring: raw.is_aiming_or_firing,
  });
}

export function canAdjustLookSensitivity(profile: KbmProfile): boolean {
  if (profile.cameraMode !== KbmCameraMode.PASSTHROUGH) {
    return true;
  }
  const hasLandscapeOrb = profile.layouts.landscape.some(
    (c: KbmControl): boolean => c.type === KbmControlType.LOOK_ORB,
  );
  if (hasLandscapeOrb) {
    return true;
  }
  return profile.layouts.portrait.some(
    (c: KbmControl): boolean => c.type === KbmControlType.LOOK_ORB,
  );
}

export function kbmProfileDisplayName(profile: KbmProfile, zh: boolean): string {
  if (profile.id === KBM_BUILTIN_FPS_ID) {
    return Texts.kbmTemplateFpsName(zh);
  }
  if (profile.id === KBM_BUILTIN_MMO_ID) {
    return Texts.kbmTemplateMmoName(zh);
  }
  return profile.name;
}

export function kbmButtonLabelFontSizeSp(label: string, scale: number): number {
  const len = label.length;
  let base: number;
  if (len <= 1) {
    base = 17;
  } else if (len <= 3) {
    base = 12;
  } else if (len <= 5) {
    base = 10;
  } else if (len <= 7) {
    base = 8.5;
  } else {
    base = 7.5;
  }
  return base * scale;
}

export function formatKbmMultiplier(value: number): string {
  return `${value.toFixed(1)}×`;
}

export function formatKbmPercent(value: number): string {
  return `${Math.round(value * 100)}%`;
}

export function kbmEditorControlLabel(control: KbmControl): string {
  switch (control.type) {
    case KbmControlType.STICK:
      return 'WASD';
    case KbmControlType.LOOK_ORB:
      return 'LOOK';
    case KbmControlType.WHEEL:
      return 'WHEEL';
    case KbmControlType.KEY:
    case KbmControlType.FIRE_AIM: {
      const text = control.binding !== null ? control.binding.compactDisplayText() : '';
      return text.length > 0 ? text : '?';
    }
  }
}

export function kbmControlTypeName(zh: boolean, type: KbmControlType): string {
  switch (type) {
    case KbmControlType.KEY:
      return Texts.kbmTypeKey(zh);
    case KbmControlType.FIRE_AIM:
      return Texts.kbmTypeFireAim(zh);
    case KbmControlType.LOOK_ORB:
      return Texts.kbmTypeLookOrb(zh);
    case KbmControlType.STICK:
      return Texts.kbmTypeStick(zh);
    case KbmControlType.WHEEL:
      return Texts.kbmTypeWheel(zh);
  }
}

export function kbmControlModeName(zh: boolean, control: KbmControl): string {
  if (control.type === KbmControlType.STICK) {
    return control.stickMode === KbmStickMode.FIXED ? Texts.kbmStickFixed(zh) : Texts.kbmStickFree(zh);
  }
  switch (control.triggerMode) {
    case KbmTriggerMode.TAP:
      return Texts.kbmTriggerTap(zh);
    case KbmTriggerMode.HOLD:
      return Texts.kbmTriggerHold(zh);
    case KbmTriggerMode.TOGGLE:
      return Texts.kbmTriggerToggle(zh);
    case KbmTriggerMode.TURBO:
      return Texts.kbmTriggerTurbo(zh);
  }
}

export function kbmControlHapticName(zh: boolean, haptic: KbmControlHaptic): string {
  switch (haptic) {
    case KbmControlHaptic.OFF:
      return Texts.feedbackFbToggleOff(zh);
    case KbmControlHaptic.LIGHT:
      return Texts.feedbackFbHapticLight(zh);
    case KbmControlHaptic.MEDIUM:
      return Texts.feedbackFbHapticMedium(zh);
    case KbmControlHaptic.STRONG:
      return Texts.feedbackFbHapticStrong(zh);
  }
}

function bindingEqual(a: KbmBinding | null, b: KbmBinding | null): boolean {
  if (a === b) {
    return true;
  }
  if (a === null || b === null) {
    return false;
  }
  if (a.mouseAction !== b.mouseAction || a.label !== b.label || a.keyIds.length !== b.keyIds.length) {
    return false;
  }
  for (let i = 0; i < a.keyIds.length; i++) {
    if (a.keyIds[i] !== b.keyIds[i]) {
      return false;
    }
  }
  return true;
}

export function controlsEqual(a: ReadonlyArray<KbmControl>, b: ReadonlyArray<KbmControl>): boolean {
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    const ca = a[i];
    const cb = b[i];
    if (
      ca.id !== cb.id ||
      ca.type !== cb.type ||
      Math.abs(ca.x - cb.x) > 1e-4 ||
      Math.abs(ca.y - cb.y) > 1e-4 ||
      Math.abs(ca.scale - cb.scale) > 1e-4 ||
      ca.triggerMode !== cb.triggerMode ||
      ca.stickMode !== cb.stickMode ||
      ca.turboRateHz !== cb.turboRateHz ||
      ca.haptic !== cb.haptic ||
      !bindingEqual(ca.binding, cb.binding)
    ) {
      return false;
    }
    const sa = ca.normalizedSectors();
    const sb = cb.normalizedSectors();
    for (let s = 0; s < 6; s++) {
      if (!bindingEqual(sa[s].binding, sb[s].binding)) {
        return false;
      }
    }
  }
  return true;
}

export function initialArmedModifiers(binding: KbmBinding | null): Set<string> {
  const armed: Set<string> = new Set<string>();
  if (binding === null) {
    return armed;
  }
  const isCombo = binding.mouseAction !== null || binding.keyIds.length > 1;
  if (!isCombo) {
    return armed;
  }
  for (let i = 0; i < binding.keyIds.length; i++) {
    const id = binding.keyIds[i];
    if (KbmKeyCatalog.isModifierId(id)) {
      armed.add(id);
    }
  }
  return armed;
}

export function toggleArmedModifier(armed: ReadonlySet<string>, modifierId: string): Set<string> {
  const next: Set<string> = new Set<string>(armed);
  if (!KbmKeyCatalog.isModifierId(modifierId)) {
    return next;
  }
  if (next.has(modifierId)) {
    next.delete(modifierId);
    return next;
  }
  if (next.size >= KBM_MAX_COMBO_KEYS - 1) {
    return next;
  }
  next.add(modifierId);
  return next;
}

export function toggleBindingModifier(
  binding: KbmBinding | null,
  armed: ReadonlySet<string>,
  modifierId: string,
): [KbmBinding | null, Set<string>] {
  const nextArmed = toggleArmedModifier(armed, modifierId);
  if (nextArmed.size === armed.size) {
    return [binding, nextArmed];
  }
  if (binding === null) {
    return [null, nextArmed];
  }
  if (binding.mouseAction !== null) {
    return [buildMouseComboBinding(binding, nextArmed, binding.mouseAction), nextArmed];
  }
  const nonMods = binding.keyIds.filter((id: string): boolean => !KbmKeyCatalog.isModifierId(id));
  if (nonMods.length > 0) {
    const raw: string[] = Array.from(nextArmed).concat(nonMods);
    const normalized = KbmKeyCatalog.normalizeComboKeyIds(raw, false);
    return [binding.copy({ keyIds: normalized, mouseAction: null }), nextArmed];
  }
  return [binding, nextArmed];
}

export function buildKeyComboBinding(
  current: KbmBinding | null,
  armedModifiers: ReadonlySet<string>,
  keyId: string,
): KbmBinding {
  const raw: string[] = Array.from(armedModifiers);
  raw.push(keyId);
  const normalized = KbmKeyCatalog.normalizeComboKeyIds(raw, false);
  return new KbmBinding({
    keyIds: normalized,
    mouseAction: null,
    label: current !== null ? current.label : '',
  });
}

export function buildMouseComboBinding(
  current: KbmBinding | null,
  armedModifiers: ReadonlySet<string>,
  mouse: KbmMouseAction,
): KbmBinding {
  const normalized = KbmKeyCatalog.normalizeComboKeyIds(Array.from(armedModifiers), true);
  return new KbmBinding({
    keyIds: normalized,
    mouseAction: mouse,
    label: current !== null ? current.label : '',
  });
}

export enum KbmImportErrorCode {
  TOO_LARGE = 'TOO_LARGE',
  INVALID_JSON = 'INVALID_JSON',
  UNSUPPORTED_VERSION = 'UNSUPPORTED_VERSION',
  INVALID_SCHEMA = 'INVALID_SCHEMA',
  TOO_MANY_CONTROLS = 'TOO_MANY_CONTROLS',
  INVALID_KEY_BINDING = 'INVALID_KEY_BINDING',
  INVALID_NUMBER = 'INVALID_NUMBER',
}

export interface KbmImportSuccess {
  readonly ok: true;
  readonly profile: KbmProfile;
}

export interface KbmImportError {
  readonly ok: false;
  readonly code: KbmImportErrorCode;
}

export type KbmImportResult = KbmImportSuccess | KbmImportError;
