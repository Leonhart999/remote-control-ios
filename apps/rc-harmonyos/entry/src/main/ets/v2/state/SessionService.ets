import { wantAgent } from '@kit.AbilityKit';
import type { common, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const LOG_DOMAIN: number = 0x0000;
const LOG_TAG: string = 'SessionService';
const TRANSFER_NOTIFICATION_ID: number = 4201;

// One service per ability. The store holds it while a control session or file transfer is active.
export class SessionService {
  static readonly STOP_DELAY_MS: number = 1000;
  private context: common.UIAbilityContext;
  private running: boolean = false;
  private pending: Promise<void> = Promise.resolve();
  private lastNotifKey: string = '';

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  start(): Promise<void> {
    return this.setRunning(true);
  }

  stop(): Promise<void> {
    this.clearTransferProgress();
    return this.setRunning(false);
  }

  updateTransferProgress(title: string, progressLine: string): void {
    const key: string = `${title}\n${progressLine}`;
    if (key === this.lastNotifKey) {
      return;
    }
    this.lastNotifKey = key;
    const req: notificationManager.NotificationRequest = {
      id: TRANSFER_NOTIFICATION_ID,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title,
          text: progressLine,
        },
      },
      isOngoing: true,
      isUnremovable: false,
    };
    notificationManager.publish(req).catch((err: Object): void => {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'publish transfer notification failed: %{public}s', String(err));
    });
  }

  clearTransferProgress(): void {
    if (this.lastNotifKey.length === 0) {
      return;
    }
    this.lastNotifKey = '';
    notificationManager.cancel(TRANSFER_NOTIFICATION_ID).catch((err: Object): void => {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'cancel transfer notification failed: %{public}s', String(err));
    });
  }

  private setRunning(active: boolean): Promise<void> {
    // A disconnect can arrive while the start request is still at the OS.
    const apply = async (): Promise<void> => {
      if (!active && !this.running) {
        return;
      }
      if (active) {
        try {
          const info: wantAgent.WantAgentInfo = {
            wants: [{ bundleName: this.context.abilityInfo.bundleName, abilityName: this.context.abilityInfo.name }],
            actionType: wantAgent.OperationType.START_ABILITY,
            requestCode: 0,
            actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
          };
          const agent: WantAgent = await wantAgent.getWantAgent(info);
          await backgroundTaskManager.startBackgroundRunning(
            this.context, backgroundTaskManager.BackgroundMode.DATA_TRANSFER, agent);
          this.running = true;
        } catch (err) {
          hilog.warn(LOG_DOMAIN, LOG_TAG, 'startBackgroundRunning failed: %{public}s', String(err));
        }
      } else {
        try {
          await backgroundTaskManager.stopBackgroundRunning(this.context);
        } catch (err) {
          hilog.warn(LOG_DOMAIN, LOG_TAG, 'stopBackgroundRunning failed: %{public}s', String(err));
        } finally {
          this.running = false;
        }
      }
    };
    this.pending = this.pending.then(apply, apply);
    return this.pending;
  }
}
