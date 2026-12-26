// Exercise the actual ETS player. Only the two device SDK modules are substituted.
import { readFileSync } from 'node:fs';
import { registerHooks } from 'node:module';

export const deviceInfo = { sdkApiVersion: 18 };
export class BusinessError extends Error {}
export const calls = [];
export const hardware = { hd: true, continuous: true };
export const vibrator = {
  isHdHapticSupported: () => hardware.hd,
  VibratorPatternBuilder: class {
    events = [];
    addTransientEvent(at, { intensity, frequency }) { this.events.push(['transient', at, intensity, frequency]); }
    addContinuousEvent(at, ms, { intensity, frequency }) { this.events.push(['continuous', at, ms, intensity, frequency]); }
    build() { return this.events; }
  },
  stopVibrationSync: () => calls.push('stop'),
  async startVibration(effect, attr) {
    if (effect.pattern?.[0]?.[0] === 'continuous' && !hardware.continuous) throw Object.assign(new Error(), { code: 801 });
    calls.push([effect.type === 'time' ? effect.duration : effect.pattern, attr.usage]);
  },
};

export async function openPlayer(sdk = 18, hd = true, continuous = true) {
  calls.length = 0;
  Object.assign(hardware, { hd, continuous });
  deviceInfo.sdkApiVersion = sdk;
  const adapter = new URL('../../entry/src/main/ets/v2/input/VirtualKbmHaptics.ets', import.meta.url).href;
  const hooks = registerHooks({
    resolve(spec, context, next) {
      if (context.parentURL === adapter && (spec === '@kit.SensorServiceKit' || spec === '@kit.BasicServicesKit')) {
        return { url: import.meta.url, shortCircuit: true };
      }
      return next(spec, context);
    },
    load(url, context, next) {
      return url === adapter ? { format: 'module-typescript', source: readFileSync(new URL(url)), shortCircuit: true }
        : next(url, context);
    },
  });
  try { return new (await import(adapter)).VirtualKbmHapticsPlayer(); }
  finally { hooks.deregister(); }
}
