import type { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { display } from '@kit.ArkUI';
import { sensor } from '@kit.SensorServiceKit';
import { KbmGyro } from './KbmInput';
import type { KbmProfile } from './KbmLayout';
import { encodeKbm, parseKbm } from './KbmLayout';

export class KbmStore {
  private prefs: preferences.Preferences;

  constructor(context: common.Context) {
    this.prefs = preferences.getPreferencesSync(context, { name: 'virtual_kbm' });
  }

  custom(): KbmProfile | null {
    return parseKbm(this.prefs.getSync('custom_v2', '') as string);
  }

  selected(): number {
    const index = this.prefs.getSync('selected', 0);
    return index === 1 || index === 2 ? index : 0;
  }

  async select(index: number): Promise<void> {
    this.prefs.putSync('selected', index);
    await this.prefs.flush();
  }

  async save(profile: KbmProfile): Promise<void> {
    const json = encodeKbm(profile);
    if (!json) throw new Error('Invalid KBM profile');
    const previous = this.prefs.getSync('custom_v2', '');
    const index = this.selected();
    try {
      this.prefs.putSync('custom_v2', json);
      await this.select(2);
    } catch (err) {
      try {
        this.prefs.putSync('custom_v2', previous);
        this.prefs.putSync('selected', index);
      } catch {
      }
      throw err;
    }
  }
}

// Keep one subscription per overlay. A stale callback from a previous touch or
// session must never send motion to the newly active window.
export class KbmDevice {
  private emit: (x: number, y: number) => void;
  private gyro = new KbmGyro();
  private rotation: number = 0;
  private sensitivity: number = 1;
  private closed: boolean = false;
  private listener: ((data: sensor.GyroscopeResponse) => void) | null = null;
  available: boolean = false;

  constructor(emit: (x: number, y: number) => void) {
    this.emit = emit;
  }

  private updateRotation = (): void => {
    try { this.rotation = display.getDefaultDisplaySync().rotation; } catch { this.rotation = 0; }
  };

  open(): void {
    try {
      sensor.getSingleSensorSync(sensor.SensorId.GYROSCOPE);
      this.available = true;
    } catch { this.available = false; }
  }

  sync(enabled: boolean, sensitivity: number): void {
    this.sensitivity = sensitivity;
    if (!enabled || this.closed || !this.available) {
      this.stop();
      return;
    }
    if (this.listener) return;
    this.updateRotation();
    const listen = (data: sensor.GyroscopeResponse): void => {
      if (this.closed || this.listener !== listen) return;
      this.gyro.sample(data.timestamp, data.x, data.y, data.z, this.rotation, this.sensitivity, this.emit);
    };
    this.listener = listen;
    try {
      display.on('change', this.updateRotation);
      sensor.on(sensor.SensorId.GYROSCOPE, listen, { interval: 'game' });
    } catch {
      this.available = false;
      this.stop();
    }
  }

  stop(): void {
    const listen = this.listener;
    this.listener = null;
    if (!listen) return;
    this.gyro.reset();
    try { sensor.off(sensor.SensorId.GYROSCOPE, listen); } catch {}
    try { display.off('change', this.updateRotation); } catch {}
  }

  close(): void {
    this.closed = true;
    this.stop();
  }
}
