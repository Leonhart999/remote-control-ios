import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { GRACE_MS, needsTransferTask } from './PlatformPolicy';

// Start only while the UI is visible and a session or transfer is active. A pending
// start may outlive its owner, so serialize reconciliation, including the final stop.
export class TransferTask {
  private running: boolean = false;
  private desired: boolean = false;
  private visible: boolean = true;
  private busy: boolean = false;
  private disposed: boolean = false;
  private hiddenAt: number = 0;
  private timer: number = -1;
  private monitor: number = -1;
  private retry: number = -1;
  private failures: number = 0;
  private context?: common.UIAbilityContext;
  private onDenied: () => void = () => {};
  private onBackgroundTick: () => void = () => {};

  attach(ctx: common.UIAbilityContext, onDenied: () => void, onBackgroundTick: () => void): void {
    this.context = ctx;
    this.onDenied = onDenied;
    this.onBackgroundTick = onBackgroundTick;
  }

  private monitorActivity(): void {
    const watch = this.running && this.desired && !this.visible && !this.disposed;
    if (watch && this.monitor === -1) this.monitor = setInterval(() => this.onBackgroundTick(), 1000);
    if (!watch && this.monitor !== -1) {
      clearInterval(this.monitor);
      this.monitor = -1;
    }
  }

  update(session: boolean, jobs: boolean, visible: boolean): void {
    if (this.disposed) return;
    const visibilityChanged = visible !== this.visible;
    if (visibilityChanged) {
      clearTimeout(this.timer);
      this.visible = visible;
      this.hiddenAt = visible ? 0 : Date.now();
      if (!visible) {
        this.timer = setTimeout(() => {
          this.hiddenAt = 0;
          this.desired = false;
          this.sync();
        }, GRACE_MS);
      }
    }
    const wanted = needsTransferTask(session, jobs, visible, Date.now() - this.hiddenAt);
    if (this.desired === wanted && !visibilityChanged) return;
    this.desired = wanted;
    this.sync();
  }

  dispose(): void {
    this.disposed = true;
    clearTimeout(this.timer);
    this.timer = -1;
    clearTimeout(this.retry);
    this.retry = -1;
    this.desired = false;
    this.sync();
  }

  private async sync(): Promise<void> {
    const ctx = this.context;
    this.monitorActivity();
    if (this.desired) {
      clearTimeout(this.retry);
      this.failures = 0;
    }
    if (!ctx || this.busy || this.running === this.desired || (!this.visible && !this.running)) return;
    this.busy = true;
    const goal = this.desired;
    try {
      if (goal) {
        const agent = await wantAgent.getWantAgent({
          wants: [{ bundleName: ctx.abilityInfo.bundleName, abilityName: ctx.abilityInfo.name }],
          actionType: wantAgent.OperationType.START_ABILITY,
          requestCode: 1,
          wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
        });
        if (!this.desired || !this.visible) return;
        await backgroundTaskManager.startBackgroundRunning(ctx, ['dataTransfer'], agent);
        this.running = true;
      } else {
        clearTimeout(this.retry);
        await backgroundTaskManager.stopBackgroundRunning(ctx);
        this.running = false;
        this.failures = 0;
      }
    } catch {
      if (!this.disposed && goal && this.desired) this.onDenied();
      if (!goal && !this.desired && this.failures < 3) {
        this.failures++;
        this.retry = setTimeout(() => this.sync(), this.failures * 1000);
      }
    } finally {
      this.busy = false;
      this.monitorActivity();
      if (goal !== this.desired) this.sync();
    }
  }
}
