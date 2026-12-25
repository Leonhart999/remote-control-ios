import { deviceInfo } from '@kit.BasicServicesKit';
import { inputDevice, KeyCode } from '@kit.InputKit';
import { vibrator } from '@kit.SensorServiceKit';
import { GamepadState } from '../model/Models';
import {
  GamepadKeyCode,
  GamepadNormalizer,
  GamepadPipeline,
  GamepadSource,
} from './GamepadMap';
import type { GamepadAxesInput } from './GamepadMap';

const API_LEVEL_DEVICE_VIBRATOR: number = 19;
const API_LEVEL_IS_VIRTUAL: number = 23;
const PHYSICAL_RUMBLE_DURATION_MS: number = 180;

export interface GamepadControllerCallbacks {
  onSendState: (state: GamepadState) => void;
  onPhysicalCountChanged?: (count: number) => void;
  onVirtualRumble?: (largeMotor: number, smallMotor: number) => void;
  onStopVirtualRumble?: () => void;
  onPhysicalRumble?: (deviceId: number, largeMotor: number, smallMotor: number) => void;
}

/**
 * ArkUI / HarmonyOS physical & virtual gamepad controller wrapper around [GamepadPipeline].
 * Schedules 125 Hz analog coalescing flushes, discovers hotplugged controllers via InputKit,
 * and routes virtual slot-0 and physical controller rumble.
 */
export class GamepadController {
  private readonly callbacks: GamepadControllerCallbacks;
  private readonly pipeline: GamepadPipeline;
  private listening: boolean = false;
  private flushTimerId: number | null = null;
  private readonly onInputDeviceChange = (event: inputDevice.DeviceListener): void => {
    if (!this.listening) {
      return;
    }
    if (event.type === 'add') {
      this.probeAndRegisterDevice(event.deviceId);
    } else if (event.type === 'remove') {
      this.onDeviceRemoved(event.deviceId);
    }
  };

  constructor(callbacks: GamepadControllerCallbacks, clockMs?: () => number) {
    this.callbacks = callbacks;
    this.pipeline = new GamepadPipeline({
      clockMs,
      onEmit: (state: GamepadState): void => {
        this.callbacks.onSendState(state);
      },
    });
  }

  start(): void {
    if (this.listening) {
      return;
    }
    this.listening = true;
    try {
      inputDevice.on('change', this.onInputDeviceChange);
    } catch {
      // Input device hotplug listener unavailable on this platform/context.
    }
    this.scanConnectedDevices();
  }

  stop(): void {
    if (!this.listening) {
      return;
    }
    this.listening = false;
    this.cancelFlush();
    try {
      inputDevice.off('change', this.onInputDeviceChange);
    } catch {
      // Ignore listener teardown failures.
    }
  }

  scanConnectedDevices(): void {
    try {
      inputDevice.getDeviceList().then((ids: number[]): void => {
        if (!this.listening) {
          return;
        }
        for (let i = 0; i < ids.length; i++) {
          this.probeAndRegisterDevice(ids[i]);
        }
      }).catch((): void => {});
    } catch {
      // Input device enumeration unavailable.
    }
  }

  private probeAndRegisterDevice(deviceId: number): void {
    try {
      const info: inputDevice.InputDeviceData = inputDevice.getDeviceInfoSync(deviceId);
      const isVirtual: boolean = deviceInfo.sdkApiVersion >= API_LEVEL_IS_VIRTUAL && info.isVirtual === true;
      if (!isVirtual && info.sources.includes('joystick')) {
        this.onDeviceAdded(deviceId, GamepadSource.SOURCE_JOYSTICK);
      }
    } catch {
      // Device may have disconnected before info query completed.
    }
  }

  physicalCount(): number {
    return this.pipeline.physicalCount();
  }

  activeMask(): number {
    return this.pipeline.activeMask();
  }

  onDeviceAdded(deviceId: number, sources: number): void {
    if (!GamepadNormalizer.isGamepadSource(sources)) {
      return;
    }
    const wasVirtual = this.isVirtualSlotZeroOnly();
    this.pipeline.registerDevice(deviceId);
    this.stopVirtualRumbleIfTakenOver(wasVirtual);
    this.notifyPhysicalCount();
  }

  onDeviceRemoved(deviceId: number): void {
    this.pipeline.unregisterDevice(deviceId);
    this.notifyPhysicalCount();
  }

  onKey(
    deviceId: number,
    sources: number,
    keyCode: number,
    isDown: boolean,
    isRepeat: boolean = false,
  ): boolean {
    if (!GamepadNormalizer.isGamepadSource(sources)) {
      return false;
    }
    if (isDown && isRepeat) {
      return true;
    }
    const wasVirtual = this.isVirtualSlotZeroOnly();
    const consumed = this.pipeline.onKey(deviceId, keyCode, isDown);
    this.stopVirtualRumbleIfTakenOver(wasVirtual);
    if (consumed) {
      this.notifyPhysicalCount();
    }
    return consumed;
  }

  onRoutedKey(deviceId: number, button: number, down: boolean): boolean {
    return this.onKey(deviceId, GamepadSource.SOURCE_GAMEPAD, button, down);
  }

  onAxes(sources: number, input: GamepadAxesInput): boolean {
    if (!GamepadNormalizer.isGamepadSource(sources)) {
      return false;
    }
    const wasVirtual = this.isVirtualSlotZeroOnly();
    const consumed = this.pipeline.onAxes(input);
    this.stopVirtualRumbleIfTakenOver(wasVirtual);
    this.scheduleFlush();
    if (consumed) {
      this.notifyPhysicalCount();
    }
    return consumed;
  }

  setVirtualActive(active: boolean): void {
    this.pipeline.setVirtualActive(active);
    if (!active && this.callbacks.onStopVirtualRumble !== undefined) {
      this.callbacks.onStopVirtualRumble();
    }
  }

  updateVirtualState(
    buttons: number,
    lt: number,
    rt: number,
    lx: number,
    ly: number,
    rx: number,
    ry: number,
  ): void {
    this.pipeline.updateVirtualState(buttons, lt, rt, lx, ly, rx, ry);
    this.scheduleFlush();
  }

  disconnectAll(): void {
    this.cancelFlush();
    this.pipeline.disconnectAll();
    if (this.callbacks.onStopVirtualRumble !== undefined) {
      this.callbacks.onStopVirtualRumble();
    }
    this.notifyPhysicalCount();
  }

  onRumble(slot: number, largeMotor: number, smallMotor: number): void {
    const amp: number = Math.max(0, Math.min(255, Math.max(largeMotor, smallMotor)));
    const deviceId = this.pipeline.deviceIdForSlot(slot);
    if (deviceId === GamepadPipeline.NO_DEVICE) {
      if (
        slot === 0 &&
        this.pipeline.isVirtualActive() &&
        this.callbacks.onVirtualRumble !== undefined
      ) {
        this.callbacks.onVirtualRumble(largeMotor, smallMotor);
      }
      return;
    }
    if (this.callbacks.onPhysicalRumble !== undefined) {
      this.callbacks.onPhysicalRumble(deviceId, largeMotor, smallMotor);
      return;
    }
    this.dispatchPhysicalRumble(deviceId, amp);
  }

  private dispatchPhysicalRumble(deviceId: number, amp: number): void {
    if (deviceInfo.sdkApiVersion < API_LEVEL_DEVICE_VIBRATOR) {
      return;
    }
    try {
      const infos: vibrator.VibratorInfo[] = vibrator.getVibratorInfoSync({ deviceId });
      let target: vibrator.VibratorInfo | null = null;
      for (let i = 0; i < infos.length; i++) {
        const info: vibrator.VibratorInfo = infos[i];
        if (!info.isLocalVibrator && info.deviceId === deviceId) {
          target = info;
          break;
        }
      }
      if (target === null) {
        return;
      }
      if (amp === 0) {
        vibrator.stopVibration({
          deviceId: target.deviceId,
          vibratorId: target.vibratorId,
        }).catch((): void => {});
        return;
      }
      const attr: vibrator.VibrateAttribute = {
        deviceId: target.deviceId,
        id: target.vibratorId,
        usage: 'touch',
      };
      const intensity: number = Math.max(1, Math.min(100, Math.round((amp / 255) * 100)));
      try {
        const builder: vibrator.VibratorPatternBuilder = new vibrator.VibratorPatternBuilder();
        const param: vibrator.ContinuousParam = {
          intensity,
          frequency: 50,
          index: 0,
        };
        builder.addContinuousEvent(0, PHYSICAL_RUMBLE_DURATION_MS, param);
        const patternEffect: vibrator.VibrateFromPattern = {
          type: 'pattern',
          pattern: builder.build(),
        };
        vibrator.startVibration(patternEffect, attr).catch((): void => {
          const fallback: vibrator.VibrateTime = {
            type: 'time',
            duration: PHYSICAL_RUMBLE_DURATION_MS,
          };
          vibrator.startVibration(fallback, attr).catch((): void => {});
        });
      } catch {
        const fallback: vibrator.VibrateTime = {
          type: 'time',
          duration: PHYSICAL_RUMBLE_DURATION_MS,
        };
        vibrator.startVibration(fallback, attr).catch((): void => {});
      }
    } catch {
      // Physical controller vibrator unsupported or disconnected.
    }
  }

  private isVirtualSlotZeroOnly(): boolean {
    return this.pipeline.isVirtualActive() && this.pipeline.deviceIdForSlot(0) === GamepadPipeline.NO_DEVICE;
  }

  private stopVirtualRumbleIfTakenOver(wasVirtual: boolean): void {
    if (
      wasVirtual &&
      this.pipeline.deviceIdForSlot(0) !== GamepadPipeline.NO_DEVICE &&
      this.callbacks.onStopVirtualRumble !== undefined
    ) {
      this.callbacks.onStopVirtualRumble();
    }
  }

  private notifyPhysicalCount(): void {
    if (this.callbacks.onPhysicalCountChanged !== undefined) {
      this.callbacks.onPhysicalCountChanged(this.pipeline.physicalCount());
    }
  }

  private scheduleFlush(): void {
    if (this.flushTimerId === null && this.pipeline.hasPendingAnalog()) {
      this.flushTimerId = setTimeout((): void => {
        this.flushTimerId = null;
        this.pipeline.flushPending();
        if (this.pipeline.hasPendingAnalog()) {
          this.scheduleFlush();
        }
      }, GamepadNormalizer.COALESCE_INTERVAL_MS);
    }
  }

  private cancelFlush(): void {
    if (this.flushTimerId !== null) {
      clearTimeout(this.flushTimerId);
      this.flushTimerId = null;
    }
  }
}

export function harmonyKeyCodeToGamepad(keyCode: number): number | null {
  switch (keyCode) {
    case KeyCode.KEYCODE_DPAD_UP:
      return GamepadKeyCode.KEYCODE_DPAD_UP;
    case KeyCode.KEYCODE_DPAD_DOWN:
      return GamepadKeyCode.KEYCODE_DPAD_DOWN;
    case KeyCode.KEYCODE_DPAD_LEFT:
      return GamepadKeyCode.KEYCODE_DPAD_LEFT;
    case KeyCode.KEYCODE_DPAD_RIGHT:
      return GamepadKeyCode.KEYCODE_DPAD_RIGHT;
    // Match the SDK's BUTTON_* event codes without referencing the API 15 enum members.
    case 2301:
      return GamepadKeyCode.KEYCODE_BUTTON_A;
    case 2302:
      return GamepadKeyCode.KEYCODE_BUTTON_B;
    case 2304:
      return GamepadKeyCode.KEYCODE_BUTTON_X;
    case 2305:
      return GamepadKeyCode.KEYCODE_BUTTON_Y;
    case 2307:
      return GamepadKeyCode.KEYCODE_BUTTON_L1;
    case 2308:
      return GamepadKeyCode.KEYCODE_BUTTON_R1;
    case 2309:
      return GamepadKeyCode.KEYCODE_BUTTON_L2;
    case 2310:
      return GamepadKeyCode.KEYCODE_BUTTON_R2;
    case 2311:
      return GamepadKeyCode.KEYCODE_BUTTON_SELECT;
    case 2312:
      return GamepadKeyCode.KEYCODE_BUTTON_START;
    case 2313:
      return GamepadKeyCode.KEYCODE_BUTTON_MODE;
    case 2314:
      return GamepadKeyCode.KEYCODE_BUTTON_THUMBL;
    case 2315:
      return GamepadKeyCode.KEYCODE_BUTTON_THUMBR;
    default:
      return null;
  }
}
