import { window } from '@kit.ArkUI';
import { pointer } from '@kit.InputKit';

// A split-screen window can lose focus without a page hide or a component blur.
export class InputWindow {
  active: boolean = true;
  private current?: window.Window;
  private changed: (active: boolean) => void = () => {};
  private listener = (event: window.WindowEventType): void => {
    if (!this.current) return;
    if (event === window.WindowEventType.WINDOW_ACTIVE) this.setActive(true);
    else if (event === window.WindowEventType.WINDOW_INACTIVE || event === window.WindowEventType.WINDOW_HIDDEN ||
      event === window.WindowEventType.WINDOW_DESTROYED) this.setActive(false);
  };

  private setActive(active: boolean): void {
    if (active === this.active) return;
    this.active = active;
    this.changed(active);
  }

  watch(name: string | undefined, changed: (active: boolean) => void): void {
    this.changed = changed;
    if (!name) return;
    try {
      const win = window.findWindow(name);
      win.on('windowEvent', this.listener);
      this.current = win;
      this.setActive(win.isFocused());
    } catch { /* Component blur and Session visibility still release input. */ }
  }

  focusedId(): number {
    try {
      if (this.current?.isFocused()) return this.current.getWindowProperties().id;
    } catch {}
    return -1;
  }

  close(): void {
    try { this.current?.off('windowEvent', this.listener); } catch {}
    this.current = undefined;
    this.active = false;
  }
}

// Changes visibility only. This does not lock, recenter or capture the pointer.
export class RelativeCursor {
  private attempted: boolean = false;
  private hiddenByUs: boolean = false;

  hide(): void {
    if (this.attempted) return;
    this.attempted = true;
    try {
      if (pointer.isPointerVisibleSync()) {
        pointer.setPointerVisibleSync(false);
        this.hiddenByUs = true;
      }
    } catch { /* Not all products support a hardware cursor. */ }
  }

  restore(): void {
    this.attempted = false;
    if (!this.hiddenByUs) return;
    try {
      pointer.setPointerVisibleSync(true);
      this.hiddenByUs = false;
    } catch { /* Retry on the next cleanup. */ }
  }
}
