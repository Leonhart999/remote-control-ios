import { pasteboard } from '@kit.BasicServicesKit';
import { window } from '@kit.ArkUI';
import * as core from 'libentry.so';
import { AudioState, Monitor } from '../Remote';
import { Desktop } from './Desktop';

@Component
export struct Session {
  hostName: string = '';
  @Prop @Watch('onVisibleChange') visible: boolean = true;
  close: (message: string) => void = () => {};
  lobbyChanged: (json: string) => void = () => {};
  @State private status: string = 'Connecting…';
  @State private notice: string = '';
  @State private connected: boolean = false;
  @State private hasPicture: boolean = false;
  @State private aspect: number = 16 / 9;
  @State private cursorX: number = -1;
  @State private cursorY: number = -1;
  @State private monitors: Monitor[] = [];
  @State private current: number = -1;
  @State private sound: boolean = false;
  @State private typing: boolean = false;
  @State private draft: string = '';
  @State private incoming: string = '';
  private timer: number = -1;
  private noticeTimer: number = -1;

  aboutToAppear(): void {
    this.setKeepScreenOn(true);
    this.syncPolling();
  }

  aboutToDisappear(): void {
    clearInterval(this.timer);
    clearTimeout(this.noticeTimer);
    this.setKeepScreenOn(false);
    this.draft = '';
    this.incoming = '';
  }

  private onVisibleChange(): void {
    if (!this.visible) core.release();
    this.syncPolling();
  }

  private syncPolling(): void {
    clearInterval(this.timer);
    this.timer = -1;
    if (!this.visible) return;
    this.refresh();
    this.timer = setInterval(() => this.refresh(), 40);
  }

  private setKeepScreenOn(keepOn: boolean): void {
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) return;
      window.getLastWindow(context).then((win: window.Window) => {
        win.setWindowKeepScreenOn(keepOn).catch(() => {});
      }).catch(() => {});
    } catch {
      // 忽略窗口不可用时的异常。
    }
  }

  private showNotice(text: string): void {
    clearTimeout(this.noticeTimer);
    this.notice = text;
    this.noticeTimer = setTimeout(() => { this.notice = ''; }, 3500);
  }

  private refresh(): void {
    const update = core.poll();
    try {
      if (update.devices) this.lobbyChanged(update.devices);
      if (update.state === 'error' || update.state === 'disconnected') {
        clearInterval(this.timer);
        this.close(update.message || 'Disconnected');
        return;
      }
      if (this.hasPicture && !update.hasPicture) core.release();
      this.hasPicture = update.hasPicture;
      if (update.state) {
        this.connected = update.state === 'connected';
        if (!this.connected) core.release();
        this.status = update.message || (this.connected ? '' : update.state);
      }
      if (update.width && update.height) this.aspect = update.width / update.height;
      if (update.cursorX !== undefined && update.cursorY !== undefined) {
        this.cursorX = update.cursorX;
        this.cursorY = update.cursorY;
      }
      if (update.monitors) {
        this.monitors = JSON.parse(update.monitors) as Monitor[];
        this.current = update.current ?? -1;
      }
      if (update.audio) this.sound = (JSON.parse(update.audio) as AudioState).enabled;
      if (update.clipboard) this.incoming = update.clipboard;
      if (update.notice) this.showNotice(update.notice);
    } catch {
      this.showNotice('Could not read the session update.');
    }
  }

  private async copyIncoming(): Promise<void> {
    const text = this.incoming;
    if (!text) return;
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text));
      if (text === this.incoming) this.incoming = '';
      this.showNotice('Copied remote text.');
    } catch {
      this.showNotice('Could not copy text.');
    }
  }

  private sendDraft(clipboard: boolean): void {
    if (!this.connected || !this.hasPicture || !this.draft) return;
    if (clipboard) core.clipboard(this.draft);
    else core.text(this.draft);
    this.draft = '';
  }

  @Builder
  keyButton(label: string, code: number) {
    Button(label).buttonStyle(ButtonStyleMode.NORMAL)
      .backgroundColor('#232D3B').fontColor('#F3F6FA')
      .onClick(() => {
        core.key(code, true);
        core.key(code, false);
      })
  }

  @Builder
  controls() {
    Scroll() {
      Row({ space: 8 }) {
        Button(this.typing ? 'Hide input' : 'Text').onClick(() => { this.typing = !this.typing; })
        Button(this.sound ? 'Mute' : 'Unmute').onClick(() => core.toggleAudio())
        if (this.incoming.length > 0) {
          Button('Copy remote text').onClick(() => { this.copyIncoming(); })
        }
        ForEach(this.monitors, (monitor: Monitor) => {
          Button(`${monitor.index === this.current ? '✓ ' : ''}${monitor.name || 'Display ' + (monitor.index + 1)}`)
            .enabled(monitor.index !== this.current).onClick(() => { core.release(); core.monitor(monitor.index); })
        }, (monitor: Monitor) => `${monitor.index}:${monitor.name}:${this.current}`)
        Button('Right click').buttonStyle(ButtonStyleMode.NORMAL)
          .backgroundColor('#232D3B').fontColor('#F3F6FA')
          .onClick(() => {
            core.button(1, true);
            core.button(1, false);
          })
        Button('Scroll up').buttonStyle(ButtonStyleMode.NORMAL)
          .backgroundColor('#232D3B').fontColor('#F3F6FA')
          .onClick(() => core.wheel(120, false))
        Button('Scroll down').buttonStyle(ButtonStyleMode.NORMAL)
          .backgroundColor('#232D3B').fontColor('#F3F6FA')
          .onClick(() => core.wheel(-120, false))
        this.keyButton('Esc', 1)
        this.keyButton('Tab', 15)
        this.keyButton('Enter', 28)
        this.keyButton('Backspace', 14)
        this.keyButton('Delete', 0xe053)
      }.padding(8)
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').enabled(this.connected && this.hasPicture)
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Text(this.hostName).fontColor(Color.White).fontSize(16).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Button('Disconnect').id('disconnect').onClick(() => this.close(''))
      }.width('100%').padding(8)
      if (this.notice || this.status || (this.connected && !this.hasPicture)) {
        Text(this.notice || this.status || 'Waiting for video…').fontColor('#E4ECF7').fontSize(14).maxLines(3).padding(6)
      }
      Desktop({ aspect: this.aspect, cursorX: this.cursorX, cursorY: this.cursorY, interactive: this.connected && this.hasPicture })
        .layoutWeight(1)
      if (this.typing) {
        Row({ space: 6 }) {
          TextInput({ text: this.draft, placeholder: 'Type or paste text' }).layoutWeight(1).maxLength(4096)
            .fontColor('#F3F6FA').placeholderColor('#99A7BD').caretColor('#4DA3FF').backgroundColor('#232D3B')
            .onChange((text: string) => { this.draft = text; }).onSubmit(() => this.sendDraft(false))
          Button('Type').enabled(this.connected && !!this.draft).onClick(() => this.sendDraft(false))
          Button('Copy to PC').enabled(this.connected && !!this.draft).onClick(() => this.sendDraft(true))
        }.padding(8).width('100%').enabled(this.hasPicture)
      }
      this.controls()
    }.width('100%').height('100%').backgroundColor('#141B25')
  }
}
