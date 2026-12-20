import { PiPWindow } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';

export class PreviewWindow {
  private controller?: PiPWindow.PiPController;
  private epoch: number = 0;
  private starting: boolean = false;
  private active: boolean = false;
  private changed: (active: boolean) => void = () => {};

  supported(): boolean {
    try { return PiPWindow.isPiPEnabled(); } catch { return false; }
  }

  private setActive(active: boolean): void {
    if (this.active === active) return;
    this.active = active;
    this.changed(active);
  }

  async start(ctx: common.Context, surface: XComponentController, aspect: number,
    changed: (active: boolean) => void, failed: () => void): Promise<void> {
    if (this.starting || this.active) return;
    const epoch = ++this.epoch;
    this.starting = true;
    this.changed = changed;
    try {
      const ctrl = await PiPWindow.create({ context: ctx, componentController: surface,
        templateType: PiPWindow.PiPTemplateType.VIDEO_LIVE, contentWidth: Math.round(720 * aspect), contentHeight: 720 });
      if (epoch !== this.epoch) return;
      this.controller = ctrl;
      ctrl.on('stateChange', (state: PiPWindow.PiPState) => {
        if (epoch !== this.epoch) return;
        if (state === PiPWindow.PiPState.ABOUT_TO_START || state === PiPWindow.PiPState.STARTED) this.setActive(true);
        if (state === PiPWindow.PiPState.STOPPED || state === PiPWindow.PiPState.ERROR) {
          this.close(false);
          if (state === PiPWindow.PiPState.ERROR) failed();
        }
      });
      await ctrl.startPiP();
      if (epoch !== this.epoch) {
        try { await ctrl.stopPiP(); } catch {}
        return;
      }
      this.setActive(true);
    } catch {
      if (epoch === this.epoch) { this.close(false); failed(); }
    } finally {
      if (epoch === this.epoch) this.starting = false;
    }
  }

  resize(width: number, height: number): void {
    if (this.active && width > 0 && height > 0) {
      try { this.controller?.updateContentSize(width, height); } catch {}
    }
  }

  close(stop: boolean = true): void {
    this.epoch++;
    this.starting = false;
    const ctrl = this.controller;
    this.controller = undefined;
    this.setActive(false);
    if (!ctrl) return;
    try { ctrl.off('stateChange'); } catch {}
    if (stop) {
      try { ctrl.stopPiP().catch(() => {}); } catch {}
    }
  }
}
