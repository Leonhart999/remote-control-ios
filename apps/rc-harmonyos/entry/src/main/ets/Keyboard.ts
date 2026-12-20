// Reserve the shortcut strip and, outside tabletop mode, room for the video.
export function fullKeyHeight(width: number, panelHeight: number, tabletop: boolean): number {
  const preferred = width >= 900 ? 42 : (width >= 600 ? 36 : 32);
  if (panelHeight <= 0) return preferred;
  const available = tabletop ? panelHeight : Math.min(panelHeight * 0.62, panelHeight - 120);
  return Math.min(preferred, Math.max(23, Math.floor((available - 70) / 6)));
}

export type ImeAction = 'none' | 'open' | 'hide' | 'close';

// Only a matching, recent tap can own the IME. A manual keyboard is never
// closed by a receipt; a manually dismissed field stays quiet until focus moves.
export class AutoIme {
  private sequence: number = 0;
  private pending: number = 0;
  private sentAt: number = 0;
  private field: number = 0;
  private dismissed: number = 0;
  private openedBar: boolean = false;

  cancelTap(): void {
    this.pending = 0;
  }

  tap(now: number, eligible: boolean, imeOpen: boolean): number {
    this.cancelTap();
    if (!eligible || (imeOpen && this.field === 0)) return 0;
    this.sequence = this.sequence === 0xffffffff ? 1 : this.sequence + 1;
    this.pending = this.sequence;
    this.sentAt = now;
    return this.pending;
  }

  receive(seq: number, field: number, now: number, barOpen: boolean): ImeAction {
    if (!seq || seq !== this.pending) return 'none';
    this.cancelTap();
    if (now < this.sentAt || now - this.sentAt > 800) return 'none';
    if (field === 0) return this.reset();
    if (field === this.dismissed) return 'none';
    if (!this.field) this.openedBar = !barOpen;
    this.field = field;
    this.dismissed = 0;
    return 'open';
  }

  manual(): void {
    this.cancelTap();
    if (this.field) this.dismissed = this.field;
    this.field = 0;
    this.openedBar = false;
  }

  dismiss(): ImeAction {
    const action: ImeAction = this.openedBar ? 'close' : 'hide';
    this.manual();
    return action;
  }

  reset(): ImeAction {
    const action: ImeAction = !this.field ? 'none' : (this.openedBar ? 'close' : 'hide');
    this.manual();
    this.dismissed = 0;
    return action;
  }
}

// The first tap holds a modifier for the next key. A quick second tap locks it;
// a later tap cancels it. A shortcut must not release another owner's hold.
export class ModifierLatch {
  sticky: number[] = [];
  locked: number[] = [];
  private lastScan: number = 0;
  private lastAt: number = 0;
  private send: (scan: number, down: boolean) => void;

  constructor(send: (scan: number, down: boolean) => void) {
    this.send = send;
  }

  toggle(scan: number, now: number): void {
    if (this.locked.includes(scan)) {
      this.locked = this.locked.filter((n: number) => n !== scan);
      this.send(scan, false);
    } else if (this.sticky.includes(scan)) {
      this.sticky = this.sticky.filter((n: number) => n !== scan);
      if (this.lastScan === scan && now >= this.lastAt && now - this.lastAt <= 380) {
        this.locked = this.locked.concat([scan]);
      } else {
        this.send(scan, false);
      }
    } else {
      this.sticky = this.sticky.concat([scan]);
      this.send(scan, true);
    }
    this.lastScan = scan;
    this.lastAt = now;
  }

  tap(scan: number, mods: number[] = []): void {
    const held = this.sticky.concat(this.locked);
    const temporary = mods.filter((m: number) => !held.includes(m) && !held.includes(m === 0x2a ? 0x36 : m | 0xe000));
    for (let i = 0; i < temporary.length; i++) this.send(temporary[i], true);
    this.send(scan, true);
    this.send(scan, false);
    for (let i = temporary.length - 1; i >= 0; i--) this.send(temporary[i], false);
    for (let i = this.sticky.length - 1; i >= 0; i--) this.send(this.sticky[i], false);
    this.sticky = [];
    this.lastScan = 0;
  }

  release(alreadyReleased: boolean = false): void {
    if (!alreadyReleased) {
      const held = this.sticky.concat(this.locked);
      for (let i = held.length - 1; i >= 0; i--) this.send(held[i], false);
    }
    this.sticky = [];
    this.locked = [];
    this.lastScan = 0;
  }
}
