import {
  GP_A, GP_B, GP_BACK, GP_DPAD_DOWN, GP_DPAD_LEFT, GP_DPAD_RIGHT, GP_DPAD_UP, GP_GUIDE,
  GP_LB, GP_LTHUMB, GP_RB, GP_RTHUMB, GP_START, GP_X, GP_Y,
} from './Remote';

// ArkUI only delivers mouse events inside the component. Do not infer movement
// across a leave/re-entry, device switch, resize or relative-mode transition.
export class RelativeMouse {
  private lastX: number = NaN;
  private lastY: number = NaN;
  private carryX: number = 0;
  private carryY: number = 0;

  reset(): void {
    this.lastX = NaN;
    this.lastY = NaN;
    this.carryX = 0;
    this.carryY = 0;
  }

  move(x: number, y: number, rawX?: number, rawY?: number): [number, number] {
    // Some touchpads report two zero raw axes even while the pointer moves.
    const raw = rawX !== undefined && rawY !== undefined && Number.isFinite(rawX) &&
      Number.isFinite(rawY) && (rawX !== 0 || rawY !== 0);
    const dx = raw && rawX !== undefined ? rawX : x - this.lastX;
    const dy = raw && rawY !== undefined ? rawY : y - this.lastY;
    this.lastX = x;
    this.lastY = y;
    if (!Number.isFinite(dx) || !Number.isFinite(dy)) return [0, 0];
    this.carryX += dx;
    this.carryY += dy;
    const ix = Math.trunc(this.carryX);
    const iy = Math.trunc(this.carryY);
    this.carryX -= ix;
    this.carryY -= iy;
    return [Math.max(-32768, Math.min(32767, ix)) || 0, Math.max(-32768, Math.min(32767, iy)) || 0];
  }
}

// A user must explicitly arm the lock, then click inside the video (not on
// the toolbar itself). A failed request never implies that we own the cursor.
export class WindowCursorLock {
  private windowId: number = -1;
  private change: (id: number, lock: boolean) => boolean;

  constructor(change: (id: number, lock: boolean) => boolean) { this.change = change; }

  get locked(): boolean { return this.windowId >= 0; }

  acquire(id: number): boolean {
    if (id < 0 || this.locked) return false;
    if (!this.change(id, true)) return false;
    this.windowId = id;
    return true;
  }

  release(lostFocus: boolean): boolean {
    if (!this.locked) return true;
    // WindowManager automatically releases on window focus loss. Otherwise
    // retain ownership on error so a later Esc/cleanup can retry.
    if (!this.change(this.windowId, false) && !lostFocus) return false;
    this.windowId = -1;
    return true;
  }
}

// ArkUI touch IDs need not be consecutive. Windows requires every live slot
// (including those being released) exactly once in every touch frame.
export class NativeContacts {
  private ids: number[] = new Array<number>(10).fill(-1);
  private slots: Int32Array = new Int32Array(40);
  private frame: Int32Array = new Int32Array(40);
  private views: Int32Array[] = [];

  get active(): boolean { return this.ids.some((id: number) => id >= 0); }

  reset(): void { this.ids.fill(-1); }

  point(id: number, phase: number, x: number, y: number): void {
    if (id < 0) return;
    let slot = this.ids.indexOf(id);
    if (slot < 0 && phase === 1) {
      slot = this.ids.indexOf(-1);
      if (slot >= 0) this.ids[slot] = id;
    } else if (slot >= 0 && phase === 1) return;
    if (slot < 0) return; // late move/up, palm or >10 fingers
    const base = slot * 4;
    this.slots[base + 1] = phase;
    this.slots[base + 2] = x;
    this.slots[base + 3] = y;
  }

  finish(cancel: boolean): Int32Array | undefined {
    let count = 0;
    for (let slot = 0; slot < this.ids.length; slot++) {
      if (this.ids[slot] < 0) continue;
      const idx = count++ * 4;
      const base = slot * 4;
      const phase = cancel ? 4 : this.slots[base + 1];
      this.frame[idx] = slot;
      this.frame[idx + 1] = phase;
      this.frame[idx + 2] = this.slots[base + 2];
      this.frame[idx + 3] = this.slots[base + 3];
      if (phase >= 3) this.ids[slot] = -1;
      this.slots[base + 1] = 2;
    }
    if (count === 0) return undefined;
    if (!this.views[count]) this.views[count] = this.frame.subarray(0, count * 4);
    return this.views[count];
  }
}

type PenSender = (phase: number, x: number, y: number, pressure: number, tiltX: number, tiltY: number,
  flags: number) => void;

// Windows bit 0 means the barrel button, NOT tip contact. The eraser is bit 1.
export class PenInput {
  private send: PenSender;
  private contactId: number = -1;
  private lastX: number = 0;
  private lastY: number = 0;
  private flags: number = 0;

  constructor(send: PenSender) { this.send = send; }

  get writing(): boolean { return this.contactId >= 0; }

  sample(phase: number, id: number, x: number, y: number, pressure: number, tiltX: number, tiltY: number,
    eraser: boolean): void {
    if (phase === 1) {
      this.cancel();
      this.contactId = id;
      this.flags = eraser ? 2 : 0;
    } else if (phase === 0) {
      if (this.writing) return;
    } else if (!this.writing || id !== this.contactId) {
      return; // ignore late movement/up from a cancelled stroke
    }
    this.lastX = x;
    this.lastY = y;
    const p = Number.isFinite(pressure) ? Math.min(1, Math.max(0, pressure)) : 0.5;
    const tx = Number.isFinite(tiltX) ? Math.round(Math.min(90, Math.max(-90, tiltX))) : 0;
    const ty = Number.isFinite(tiltY) ? Math.round(Math.min(90, Math.max(-90, tiltY))) : 0;
    this.send(phase, x, y, phase === 1 || phase === 2 ? Math.round(p * 1024) : 0, tx, ty,
      phase === 0 ? (eraser ? 2 : 0) : this.flags);
    if (phase >= 3) this.contactId = -1;
  }

  cancel(): void {
    if (this.writing) this.send(4, this.lastX, this.lastY, 0, 0, 0, this.flags);
    this.contactId = -1;
  }
}

// Numeric values from InputKit KeyCode, not Android key codes. The BUTTON_*
// enum members and KeySource.JOYSTICK were only added to ArkUI in API 15.
function buttonBit(code: number): number {
  switch (code) {
    case 2012: return GP_DPAD_UP;
    case 2013: return GP_DPAD_DOWN;
    case 2014: return GP_DPAD_LEFT;
    case 2015: return GP_DPAD_RIGHT;
    case 2301: return GP_A;
    case 2302: return GP_B;
    case 2304: return GP_X;
    case 2305: return GP_Y;
    case 2307: return GP_LB;
    case 2308: return GP_RB;
    case 2311: return GP_BACK;
    case 2312: return GP_START;
    case 2313: return GP_GUIDE;
    case 2314: return GP_LTHUMB;
    case 2315: return GP_RTHUMB;
    default: return 0;
  }
}

function stick(value: number): number {
  // Match the mobile controller's 5% dead zone and invert Y at the call site.
  const magnitude = Math.min(1, Math.abs(value));
  if (magnitude <= 0.05) return 0;
  return Math.sign(value) * Math.round((magnitude - 0.05) / 0.95 * 32767);
}

function stronger(first: number, second: number): number {
  return Math.abs(first) >= Math.abs(second) ? first : second;
}

export interface GamepadAxes {
  x?: number;
  y?: number;
  z?: number;
  rz?: number;
  rx?: number;
  ry?: number;
  brake?: number;
  gas?: number;
  hatX?: number;
  hatY?: number;
}

type GamepadSender = (slot: number, activeMask: number, buttons: number, lt: number, rt: number,
  lx: number, ly: number, rx: number, ry: number) => void;

function axis(value: number | undefined, previous: number): number {
  return value !== undefined && Number.isFinite(value) ? value : previous;
}

class Gamepad {
  deviceId: number;
  keys: number = 0;
  leftDown: boolean = false;
  rightDown: boolean = false;
  private x: number = 0;
  private y: number = 0;
  private z: number = 0;
  private rz: number = 0;
  private rx: number = 0;
  private ry: number = 0;
  private brake: number = 0;
  private gas: number = 0;
  private hatX: number = 0;
  private hatY: number = 0;
  private previous: number[] = [];

  constructor(deviceId: number) { this.deviceId = deviceId; }

  update(a: GamepadAxes): void {
    // Retain unrelated axes when a device sends a sparse update.
    this.x = axis(a.x, this.x);
    this.y = axis(a.y, this.y);
    this.z = axis(a.z, this.z);
    this.rz = axis(a.rz, this.rz);
    this.rx = axis(a.rx, this.rx);
    this.ry = axis(a.ry, this.ry);
    this.brake = axis(a.brake, this.brake);
    this.gas = axis(a.gas, this.gas);
    this.hatX = axis(a.hatX, this.hatX);
    this.hatY = axis(a.hatY, this.hatY);
  }

  emit(slot: number, mask: number, send: GamepadSender): void {
    let buttons = this.keys;
    if (this.hatX <= -0.5) buttons |= GP_DPAD_LEFT;
    if (this.hatX >= 0.5) buttons |= GP_DPAD_RIGHT;
    if (this.hatY <= -0.5) buttons |= GP_DPAD_UP;
    if (this.hatY >= 0.5) buttons |= GP_DPAD_DOWN;
    const lt = this.leftDown ? 255 : Math.round(255 * Math.min(1, Math.max(0, this.brake)));
    const rt = this.rightDown ? 255 : Math.round(255 * Math.min(1, Math.max(0, this.gas)));
    const lx = stick(this.x);
    const ly = stick(-this.y);
    const rx = stick(stronger(this.z, this.rx));
    const ry = stick(-stronger(this.rz, this.ry));
    const next = [buttons, lt, rt, lx, ly, rx, ry];
    if (next.every((v: number, i: number) => v === this.previous[i])) return;
    this.previous = next;
    send(slot, mask, buttons, lt, rt, lx, ly, rx, ry);
  }
}

export class PhysicalGamepads {
  private pads: (Gamepad | undefined)[] = [undefined, undefined, undefined, undefined];
  private mask: number = 0;
  private send: GamepadSender;

  constructor(send: GamepadSender) { this.send = send; }

  private slot(id: number): number {
    return this.pads.findIndex((pad: Gamepad | undefined) => pad?.deviceId === id);
  }

  private connect(id: number): number {
    const existing = this.slot(id);
    if (existing >= 0) return existing;
    const slot = this.pads.indexOf(undefined);
    if (slot < 0 || id < 0) return -1;
    this.pads[slot] = new Gamepad(id);
    this.mask |= 1 << slot;
    return slot;
  }

  key(id: number, code: number, down: boolean, joystick: boolean): boolean {
    // Keyboard arrows have the same codes as a D-pad. Never steal them by default.
    if (code >= 2012 && code <= 2015 && !joystick && this.slot(id) < 0) return false;
    const bit = buttonBit(code);
    if (!bit && code !== 2309 && code !== 2310) return false;
    const slot = down ? this.connect(id) : this.slot(id);
    const pad = this.pads[slot];
    if (pad) {
      if (code === 2309) pad.leftDown = down;
      else if (code === 2310) pad.rightDown = down;
      else pad.keys = down ? (pad.keys | bit) : (pad.keys & ~bit);
      pad.emit(slot, this.mask, this.send);
    }
    return true;
  }

  axes(id: number, axes: GamepadAxes): void {
    const slot = this.connect(id);
    const pad = this.pads[slot];
    if (!pad) return;
    pad.update(axes);
    pad.emit(slot, this.mask, this.send);
  }

  remove(id: number): void {
    const slot = this.slot(id);
    if (slot < 0) return;
    this.pads[slot] = undefined;
    this.mask &= ~(1 << slot);
    this.send(slot, this.mask, 0, 0, 0, 0, 0, 0, 0);
  }

  release(): void {
    if (!this.mask) return;
    this.mask = 0;
    this.pads.fill(undefined);
    this.send(0, 0, 0, 0, 0, 0, 0, 0, 0);
  }
}
