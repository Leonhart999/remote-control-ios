import { sensor } from '@kit.SensorServiceKit';
import { RcNative } from '../nativebridge/RcNative';

interface GyroCommand {
  op: string;
  token: number;
  mode: string;
  sensitivity: number;
}

export class VirtualKbmGyroController {
  readonly hasGyroscope: boolean;
  private token: number = 0;
  private rotation: number = 0;
  private sensitivity: number = 0;
  private lastTimestampNs: number = 0;
  private emitting: boolean = false;
  private listener?: (sample: sensor.GyroscopeResponse) => void;

  private readonly shouldEmit: () => boolean;

  constructor(shouldEmit: () => boolean) {
    this.shouldEmit = shouldEmit;
    try {
      this.hasGyroscope = sensor.getSensorListSync().some((s: sensor.Sensor): boolean => s.sensorId === sensor.SensorId.GYROSCOPE);
    } catch (e) {
      this.hasGyroscope = false;
      console.warn('Virtual KBM gyroscope discovery: ' + (e as Error).message);
    }
  }

  private setMode(aim: boolean): void {
    const command: GyroCommand = {
      op: 'set_gyro', token: this.token, mode: aim ? 'mouse' : 'off', sensitivity: this.sensitivity,
    };
    RcNative.dispatchJson(JSON.stringify(command));
    this.emitting = aim;
    this.lastTimestampNs = 0;
  }

  private sample(sample: sensor.GyroscopeResponse): void {
    const aim: boolean = this.shouldEmit();
    if (this.emitting !== aim) this.setMode(aim);
    if (!aim) return;
    const prev: number = this.lastTimestampNs;
    this.lastTimestampNs = sample.timestamp;
    if (prev > 0 && sample.timestamp > prev) {
      RcNative.feedGyro(this.token, sample.x, sample.y, sample.z, (sample.timestamp - prev) * 1e-9, this.rotation);
    }
  }

  start(token: number, sensitivity: number, rotation: number): void {
    this.rotation = rotation;
    if (this.token === token) {
      if (this.sensitivity !== sensitivity) {
        this.sensitivity = sensitivity;
        if (this.emitting) this.setMode(true);
      }
      return;
    }
    this.stop();
    this.sensitivity = sensitivity;
    try {
      const callback = (sample: sensor.GyroscopeResponse): void => {
        if (this.listener === callback) this.sample(sample);
      };
      sensor.on(sensor.SensorId.GYROSCOPE, callback, { interval: 'game' });
      this.listener = callback;
      this.token = token;
    } catch (e) {
      console.warn('Virtual KBM gyroscope subscription: ' + (e as Error).message);
    }
  }

  stop(): void {
    const callback = this.listener;
    if (callback === undefined) return;
    this.listener = undefined;
    if (this.emitting) this.setMode(false);
    this.token = 0;
    try {
      sensor.off(sensor.SensorId.GYROSCOPE, callback);
    } catch (e) {
      console.warn('Virtual KBM gyroscope unsubscribe: ' + (e as Error).message);
    }
  }
}
