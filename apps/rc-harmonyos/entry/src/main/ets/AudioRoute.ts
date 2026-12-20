import { audio } from '@kit.AudioKit';
import * as core from 'libentry.so';
import { routeRate } from './PlatformPolicy';

// Advertise the route's PCM ceiling, not the rate of an incoming Opus frame.
export class AudioRoute {
  private routing?: audio.AudioRoutingManager;
  private info: audio.AudioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_GAME, rendererFlags: 0 };
  private update = (devices: audio.AudioDeviceDescriptors): void => {
    if (this.routing) core.setAudioDeviceRate(routeRate(devices.map(d => d.sampleRates)));
  };

  start(): void {
    this.stop();
    try {
      this.routing = audio.getAudioManager().getRoutingManager();
      this.routing.on('preferOutputDeviceChangeForRendererInfo', this.info, this.update);
    } catch {}
    this.refresh();
  }

  refresh(): void {
    try {
      if (this.routing) {
        this.update(this.routing.getPreferredOutputDeviceForRendererInfoSync(this.info));
        return;
      }
    } catch {}
    core.setAudioDeviceRate(48000);
  }

  stop(): void {
    try { this.routing?.off('preferOutputDeviceChangeForRendererInfo', this.update); } catch {}
    this.routing = undefined;
  }
}
