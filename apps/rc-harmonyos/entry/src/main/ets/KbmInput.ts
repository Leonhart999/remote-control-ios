import type { KbmBinding, KbmBox, KbmControl, KbmProfile } from './KbmLayout';

export interface KbmOutput {
  scan: (id: string) => number;
  key: (scan: number, down: boolean) => void;
  button: (button: number, down: boolean) => void;
  wheel: (delta: number, horizontal: boolean) => void;
  delta: (dx: number, dy: number) => void;
  later: (callback: () => void, ms: number) => number;
  cancel: (timer: number) => void;
}

interface Pointer {
  id: number;
  control: KbmControl | null;
  startX: number;
  startY: number;
  lastX: number;
  lastY: number;
  radius: number;
  moving: boolean;
  keys: string[];
  binding: KbmBinding | null;
  timer: number;
}

export interface KbmWheel {
  control: KbmControl;
  index: number;
  x: number;
  y: number;
}

const LEFT: KbmBinding = { keyIds: [], mouseAction: 'LMB' };
const RIGHT: KbmBinding = { keyIds: [], mouseAction: 'RMB' };

function isAim(b: KbmBinding | null): boolean {
  return b !== null && (b.mouseAction === 'LMB' || b.mouseAction === 'RMB');
}

function direction(x: number, y: number): string[] {
  if (Math.hypot(x, y) < 0.25) return [];
  const keys: string[] = [];
  if (Math.abs(y) > Math.abs(x) * 0.414) keys.push(y < 0 ? 'W' : 'S');
  if (Math.abs(x) > Math.abs(y) * 0.414) keys.push(x < 0 ? 'A' : 'D');
  return keys;
}

function sector(dx: number, dy: number): number {
  return Math.hypot(dx, dy) < 16 ? -1 : (Math.round(Math.atan2(dx, -dy) * 3 / Math.PI) + 6) % 6;
}

// Each contact owns its timers and current edges. Reference counts prevent a
// second source (e.g. MOBA W and the stick) from lifting the first one's key.
export class KbmInput {
  private out: KbmOutput;
  private counts = new Map<string, number>();
  private pointers = new Map<number, Pointer>();
  private toggles = new Map<string, KbmBinding>();
  private taps = new Map<number, KbmBinding>();
  wheel: KbmWheel | null = null;

  constructor(out: KbmOutput) {
    this.out = out;
  }

  private edge(id: string, down: boolean): void {
    if (id === 'WheelUp' || id === 'WheelDown') {
      if (down) this.out.wheel(id === 'WheelUp' ? 120 : -120, false);
      return;
    }
    const count = this.counts.get(id) || 0;
    if (!down && count === 0) return;
    if (!down && count === 1) this.counts.delete(id);
    else this.counts.set(id, count + (down ? 1 : -1));
    if (count !== (down ? 0 : 1)) return;
    const button = ['LMB', 'RMB', 'MMB'].indexOf(id);
    if (button >= 0) this.out.button(button, down);
    else {
      const code = this.out.scan(id);
      if (code > 0) this.out.key(code, down);
    }
  }

  private bind(binding: KbmBinding, down: boolean): void {
    const keys = binding.keyIds;
    if (down) {
      for (const k of keys) this.edge(k, true);
      if (binding.mouseAction) this.edge(binding.mouseAction, true);
    } else {
      if (binding.mouseAction) this.edge(binding.mouseAction, false);
      for (let i = keys.length - 1; i >= 0; i--) this.edge(keys[i], false);
    }
  }

  private hold(p: Pointer, binding: KbmBinding | null): void {
    if (p.binding) this.bind(p.binding, false);
    p.binding = binding;
    if (binding) this.bind(binding, true);
  }

  private stick(p: Pointer, x: number, y: number): void {
    const next = direction((x - p.startX) / p.radius, (y - p.startY) / p.radius);
    for (const k of p.keys) if (!next.includes(k)) this.edge(k, false);
    for (const k of next) if (!p.keys.includes(k)) this.edge(k, true);
    p.keys = next;
  }

  private schedule(p: Pointer, delay: number, action: () => void): void {
    p.timer = this.out.later(() => {
      // Cancellation alone is insufficient if a callback was already queued and
      // the OS has since reused the pointer ID in a different layout/session.
      if (this.pointers.get(p.id) !== p) return;
      p.timer = -1;
      action();
    }, delay);
  }

  private pulse(p: Pointer, b: KbmBinding, rate: number): void {
    const period = Math.round(1000 / Math.max(4, Math.min(12, rate)));
    const hold = Math.min(90, Math.round(period * 0.42));
    this.hold(p, b);
    this.schedule(p, hold, () => {
      this.hold(p, null);
      this.schedule(p, period - hold, () => this.pulse(p, b, rate));
    });
  }

  private tap(b: KbmBinding): void {
    // A down/up in one frame can be missed by polling games. The tap owns its
    // release independently of pointer-up, but not beyond focus/session loss.
    this.bind(b, true);
    const taps = this.taps;
    const timer = this.out.later(() => {
      if (taps.delete(timer)) this.bind(b, false);
    }, 60);
    taps.set(timer, b);
  }

  private press(p: Pointer, c: KbmControl, b: KbmBinding): void {
    if (c.triggerMode === 'turbo') this.pulse(p, b, c.turboRateHz);
    else if (c.triggerMode === 'tap' || (c.triggerMode === 'toggle' &&
      (b.mouseAction === 'WheelUp' || b.mouseAction === 'WheelDown'))) {
      this.tap(b);
    } else if (c.triggerMode === 'toggle') {
      const was = this.toggles.get(c.id);
      if (was) this.toggles.delete(c.id);
      else this.toggles.set(c.id, b);
      this.bind(was || b, !was);
    } else this.hold(p, b);
  }

  down(id: number, x: number, y: number, c: KbmControl | null, box: KbmBox | null, profile: KbmProfile): void {
    if (this.pointers.has(id)) this.finish(id, true);
    if (!c && profile.cameraMode === 'passthrough') return;
    if (c && c.type === 'wheel' && this.wheel) return;
    const fixed = c && c.type === 'stick' && c.stickMode === 'fixed';
    const p: Pointer = { id, control: c, startX: fixed && box ? box.cx : x, startY: fixed && box ? box.cy : y,
      lastX: x, lastY: y, radius: box ? Math.max(1, box.size / 2) : 1, moving: false,
      keys: [], binding: null, timer: -1 };
    this.pointers.set(id, p);
    if (!c) {
      if (profile.cameraMode === 'fps_look' && profile.blankTapMode === 'left') this.hold(p, LEFT);
    } else if (c.type === 'stick') this.stick(p, x, y);
    else if (c.type === 'wheel') this.wheel = { control: c, index: -1, x, y };
    else if (c.type === 'look_orb') this.hold(p, RIGHT);
    else if (c.binding) this.press(p, c, c.binding);
  }

  move(id: number, x: number, y: number, profile: KbmProfile): void {
    const p = this.pointers.get(id);
    if (!p) return;
    const c = p.control;
    if (c && c.type === 'stick') this.stick(p, x, y);
    else if (c && c.type === 'wheel') {
      const index = sector(x - p.startX, y - p.startY);
      if (this.wheel && this.wheel.index !== index) this.wheel = { control: c, index, x: p.startX, y: p.startY };
    } else if (!c || c.type === 'look_orb' || c.type === 'fire_aim') {
      if (!p.moving) {
        if (Math.hypot(x - p.startX, y - p.startY) < 2) return;
        p.moving = true;
        if (!c && profile.cameraMode === 'mmo_blank_rmb') this.hold(p, RIGHT);
      }
      const dx = Math.trunc((x - p.lastX) * profile.sensitivity);
      const dy = Math.trunc((y - p.lastY) * profile.sensitivity);
      p.lastX += dx / profile.sensitivity;
      p.lastY += dy / profile.sensitivity;
      if (dx || dy) this.out.delta(dx, dy);
    }
  }

  finish(id: number, cancel: boolean): void {
    const p = this.pointers.get(id);
    if (!p) return;
    this.pointers.delete(id);
    if (p.timer >= 0) this.out.cancel(p.timer);
    this.hold(p, null);
    for (const k of p.keys) this.edge(k, false);
    if (p.control && p.control.type === 'wheel' && this.wheel) {
      const index = this.wheel.index;
      this.wheel = null;
      if (cancel || index < 0) return;
      const b = p.control.sectors[index].binding;
      if (b) this.tap(b);
    }
  }

  release(): void {
    this.taps.forEach((binding: KbmBinding, timer: number) => {
      this.out.cancel(timer);
      this.bind(binding, false);
    });
    this.taps.clear();
    this.taps = new Map<number, KbmBinding>();
    this.pointers.forEach((p: Pointer) => this.finish(p.id, true));
    this.toggles.forEach((binding: KbmBinding) => this.bind(binding, false));
    this.toggles.clear();
    this.counts.clear();
    this.wheel = null;
  }

  pressed(): string[] {
    const ids = Array.from(this.toggles.keys());
    this.pointers.forEach((p: Pointer) => {
      if (p.control && p.control.triggerMode !== 'toggle') ids.push(p.control.id);
    });
    return ids;
  }

  aiming(): boolean {
    let aim = false;
    this.pointers.forEach((p: Pointer) => {
      const c = p.control;
      if (isAim(p.binding) || (c && (c.type === 'fire_aim' ||
        (c.triggerMode === 'turbo' && isAim(c.binding))))) aim = true;
    });
    this.toggles.forEach((b: KbmBinding) => { if (isAim(b)) aim = true; });
    return aim;
  }
}

export function gyroActive(mode: string, live: boolean, aiming: boolean): boolean {
  return live && (mode === 'always' || (mode === 'aim_or_fire' && aiming));
}

// Match Android's display-relative axes, drift dead zone, and fractional carry.
export class KbmGyro {
  private timestamp: number = 0;
  private remX: number = 0;
  private remY: number = 0;
  private rotation: number = -1;

  reset(): void {
    this.timestamp = 0;
    this.remX = 0;
    this.remY = 0;
  }

  sample(ns: number, gx: number, gy: number, gz: number, rotation: number, sensitivity: number,
    emit: (dx: number, dy: number) => void): void {
    if (!Number.isFinite(ns) || ns <= 0 || !Number.isFinite(gx + gy + gz + sensitivity)) return;
    if (this.rotation !== rotation) {
      this.reset();
      this.rotation = rotation;
    }
    if (ns <= this.timestamp) return;
    const previous = this.timestamp;
    this.timestamp = ns;
    if (previous === 0 || Math.hypot(gx, gy) < 0.015) return;
    const yaw = rotation === 1 ? -gx : rotation === 2 ? gy : rotation === 3 ? gx : -gy;
    const pitch = rotation === 1 ? gy : rotation === 2 ? gx : rotation === 3 ? -gy : -gx;
    const scale = Math.min((ns - previous) * 1e-9, 0.05) * 420 * Math.max(0.2, Math.min(3, sensitivity));
    this.remX += yaw * scale;
    this.remY += pitch * scale;
    const dx = Math.trunc(this.remX);
    const dy = Math.trunc(this.remY);
    this.remX -= dx;
    this.remY -= dy;
    if (dx || dy) emit(dx || 0, dy || 0);
  }
}
