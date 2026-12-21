import { audio } from '@kit.AudioKit';
import * as core from 'libentry.so';
import { routeRate } from './PlatformPolicy';

// Advertise the route's PCM ceiling, not the rate of an incoming Opus frame.
export class AudioRoute {
  private routing?: audio.AudioRoutingManager;
  private info: audio.AudioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_GAME, rendererFlags: 0 };
  private lastRouteKey: string = '';

  private applyDevices(devices: audio.AudioDeviceDescriptors, force: boolean): void {
    const key = devices.map((d) => `${d.id}:${d.deviceType}:${d.sampleRates.join(',')}`).join('|');
    if (!force && key === this.lastRouteKey) return;
    this.lastRouteKey = key;
    if (this.routing) core.setAudioDeviceRate(routeRate(devices.map(d => d.sampleRates)));
  }

  private update = (devices: audio.AudioDeviceDescriptors): void => {
    this.applyDevices(devices, true);
  };

  start(): void {
    this.stop();
    this.lastRouteKey = '';
    try {
      this.routing = audio.getAudioManager().getRoutingManager();
      this.routing.on('preferOutputDeviceChangeForRendererInfo', this.info, this.update);
    } catch {}
    this.refresh();
  }

  refresh(): void {
    try {
      if (this.routing) {
        this.applyDevices(this.routing.getPreferredOutputDeviceForRendererInfoSync(this.info), this.lastRouteKey === '');
        return;
      }
    } catch {}
    if (this.lastRouteKey === '') {
      this.lastRouteKey = 'fallback';
      core.setAudioDeviceRate(48000);
    }
  }

  stop(): void {
    try { this.routing?.off('preferOutputDeviceChangeForRendererInfo', this.update); } catch {}
    this.routing = undefined;
    this.lastRouteKey = '';
  }
}
