import { deviceInfo } from '@kit.BasicServicesKit';
import { display } from '@kit.ArkUI';
import * as core from 'libentry.so';
import { Device, deviceStatus, Lobby, Relay } from '../Remote';
import { Pairing } from '../components/Pairing';
import { Session } from '../components/Session';

@Entry
@Component
struct Index {
  @State private ready: boolean = false;
  @State private starting: boolean = false;
  @State private message: string = '';
  @State private devices: Device[] = [];
  @State private relays: Relay[] = [];
  @State private session: string = '';
  @State private relayOnly: boolean = false;
  @State private refreshing: boolean = false;
  @State private visible: boolean = true;
  private pollTimer: number = -1;
  private scanTimer: number = -1;
  private lastBackPress: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.initialize();
  }

  private async initialize(): Promise<void> {
    if (this.starting) return;
    this.starting = true;
    this.message = '';
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) throw new Error('Context unavailable');
      const error = await core.init(context.filesDir, deviceInfo.deviceType === 'tablet');
      if (this.disposed) return;
      this.message = error;
      this.ready = !error;
      if (this.ready) {
        core.foreground(this.visible);
        this.startPolling();
      }
    } catch {
      this.message = 'Could not start Remote Control. Try again.';
    } finally {
      this.starting = false;
    }
  }

  private startPolling(): void {
    clearInterval(this.pollTimer);
    if (!this.ready || this.session || !this.visible || this.disposed) return;
    this.pollLobby();
    this.pollTimer = setInterval(() => this.pollLobby(), 350);
  }

  private updateLobby(json: string): void {
    const lobby = JSON.parse(json) as Lobby;
    this.devices = lobby.devices;
    this.relays = lobby.own_relays;
  }

  private pollLobby(): void {
    const update = core.poll();
    try {
      if (update.devices) this.updateLobby(update.devices);
      if (update.notice) this.message = update.notice;
    } catch {
      this.message = 'Could not read the device list.';
    }
  }

  onPageShow(): void {
    this.visible = true;
    if (this.ready) core.foreground(true);
    this.startPolling();
  }

  onPageHide(): void {
    this.visible = false;
    clearInterval(this.pollTimer);
    if (this.ready) core.foreground(false);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    clearInterval(this.pollTimer);
    clearTimeout(this.scanTimer);
    if (this.session) core.disconnect();
  }

  onBackPress(): boolean {
    if (!this.session) return false;
    const now = Date.now();
    if (now - this.lastBackPress < 2000) {
      this.lastBackPress = 0;
      this.disconnect('');
      return true;
    }
    this.lastBackPress = now;
    try {
      this.getUIContext().getPromptAction().showToast({ message: 'Swipe back again to disconnect' });
    } catch {
      // 忽略 toast 不可用时的异常。
    }
    return true;
  }

  private refresh(): void {
    if (this.refreshing) return;
    this.message = '';
    this.refreshing = true;
    core.scan();
    this.scanTimer = setTimeout(() => { this.refreshing = false; }, 2000);
  }

  private connect(device: Device): void {
    if (this.session) return;
    let width = 1280;
    let height = 720;
    try {
      const screen = display.getDefaultDisplaySync();
      width = screen.width;
      height = screen.height;
    } catch {
      // 无法取得当前屏幕时仍允许连接，使用保守的初始尺寸。
    }
    const error = core.connect(device.id, width, height, this.relayOnly);
    if (error) {
      this.message = error;
      return;
    }
    clearInterval(this.pollTimer);
    this.session = device.name || device.short_id;
  }

  private disconnect(reason: string): void {
    core.disconnect();
    this.session = '';
    this.message = reason;
    this.startPolling();
  }

  private confirmRemove(name: string, action: () => void): void {
    this.getUIContext().showAlertDialog({
      title: 'Remove ' + name + '?', message: 'You may need a new code to add it again.',
      primaryButton: { value: 'Cancel', action: () => {} },
      secondaryButton: { value: 'Remove', action: action }
    });
  }

  @Builder
  header() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Image($r('app.media.app_icon')).width(36).height(36).borderRadius(9)
        Text($r('app.string.app_name')).fontColor($r('app.color.accent')).fontSize(18).layoutWeight(1)
      }
      Row({ space: 12 }) {
        Text($r('app.string.devices')).fontSize(30).fontColor($r('app.color.primary')).fontWeight(FontWeight.Bold).layoutWeight(1)
        if (this.starting) {
          LoadingProgress().width(32).height(32).color($r('app.color.accent'))
        } else if (this.ready) {
          Button(this.refreshing ? $r('app.string.searching') : $r('app.string.refresh')).id('find-devices')
            .enabled(!this.refreshing).onClick(() => this.refresh())
        } else {
          Button('Retry').onClick(() => { this.initialize(); })
        }
      }
      if (this.message) {
        Text(this.message).fontColor($r('app.color.secondary')).fontSize(16).id('lobby-message')
      }
      if (this.ready && this.devices.length === 0) {
        Text($r('app.string.intro'))
          .fontColor($r('app.color.secondary')).fontSize(16)
      }
    }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 24, bottom: 8 })
  }


  @Builder
  relaySettings() {
    Column({ space: 14 }) {
      Row({ space: 12 }) {
        Text('Relay only').fontSize(18).fontColor($r('app.color.primary')).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.relayOnly }).accessibilityText('Relay only')
          .onChange((enabled: boolean) => { this.relayOnly = enabled; })
      }
      ForEach(this.relays, (relay: Relay) => {
        Column({ space: 8 }) {
          Text(relay.host).fontColor($r('app.color.primary'))
          Row({ space: 6 }) {
            Button(relay.primary ? 'Use automatic' : 'Prefer').buttonStyle(ButtonStyleMode.NORMAL)
              .onClick(() => core.primaryRelay(relay.primary ? '' : relay.url))
            Button('Remove').buttonStyle(ButtonStyleMode.TEXTUAL)
              .onClick(() => this.confirmRemove(relay.host, () => core.removeRelay(relay.url)))
          }
        }.alignItems(HorizontalAlign.Start)
      }, (relay: Relay) => `${relay.url}:${relay.primary}`)
    }.padding(18).alignItems(HorizontalAlign.Start).width('100%')
    .backgroundColor($r('app.color.surface')).borderRadius(20)
  }

  build() {
    Column() {
      if (this.session) {
        Session({ hostName: this.session, visible: this.visible, close: (msg: string) => this.disconnect(msg),
          lobbyChanged: (json: string) => this.updateLobby(json) })
      } else {
        List({ space: 12 }) {
          ListItem() { this.header() }
          ForEach(this.devices, (device: Device) => {
            ListItem() {
              DeviceCard({
                device: device,
                onConnect: (target: Device) => this.connect(target),
                onConfirmRemove: (name: string, action: () => void) => this.confirmRemove(name, action)
              })
            }
          }, (device: Device) => device.id)
          if (this.ready) {
            ListItem() { Pairing() }
            ListItem() { this.relaySettings() }
          }
        }
        .width('100%').constraintSize({ maxWidth: 680 }).height('100%')
        .padding({ left: 20, right: 20, bottom: 16 })
      }
    }.width('100%').height('100%').backgroundColor($r('app.color.start_window_background'))
  }
}

@Component
struct DeviceCard {
  @Prop device: Device;
  onConnect: (device: Device) => void = () => {};
  onConfirmRemove: (name: string, action: () => void) => void = () => {};

  build() {
    Column({ space: 10 }) {
      Text(this.device.name).fontColor($r('app.color.primary')).fontSize(20).fontWeight(FontWeight.Medium)
      Text(`${this.device.short_id} · ${deviceStatus(this.device)}`).fontColor($r('app.color.secondary')).fontSize(15)
      if (this.device.ask === 'in') {
        Text('Allow this computer to remember you?').fontColor($r('app.color.primary'))
        Row({ space: 8 }) {
          Button('Allow').onClick(() => core.agree(this.device.id))
          Button('Decline').buttonStyle(ButtonStyleMode.NORMAL).onClick(() => core.refuse(this.device.id))
        }
      } else {
        Flex({ wrap: FlexWrap.Wrap }) {
          if (this.device.status === 'online') {
            Button('Connect').onClick(() => this.onConnect(this.device)).margin(4)
          } else {
            Button('Retry').enabled(this.device.status !== 'checking').onClick(() => core.retry(this.device.id)).margin(4)
          }
          if (this.device.ask === 'out') {
            Button('Cancel request').buttonStyle(ButtonStyleMode.NORMAL).onClick(() => core.cancel(this.device.id)).margin(4)
          } else if (!this.device.remembered && this.device.status === 'online') {
            Button('Remember').buttonStyle(ButtonStyleMode.NORMAL).onClick(() => core.remember(this.device.id)).margin(4)
          }
          if (this.device.remembered || this.device.status === 'offline' || this.device.status === 'unreachable') {
            Button('Remove').buttonStyle(ButtonStyleMode.TEXTUAL).margin(4)
              .onClick(() => this.onConfirmRemove(this.device.name, () => core.forget(this.device.id)))
          }
        }
      }
    }.padding(18).alignItems(HorizontalAlign.Start).width('100%')
    .backgroundColor($r('app.color.surface')).borderRadius(20)
  }
}
