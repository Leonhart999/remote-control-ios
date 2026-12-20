import { window } from '@kit.ArkUI';
import * as core from 'libentry.so';
import { AudioState, Monitor } from '../Remote';
import { localizeNativeMessage, RcStrings, stringsFor } from '../Strings';
import { DarkRcPalette } from '../Theme';
import { copyPlainText } from '../UiHelpers';
import { StatusDot } from './AmbientBackdrop';
import { Desktop } from './Desktop';

@Component
export struct Session {
  hostName: string = '';
  @Prop @Watch('onVisibleChange') visible: boolean = true;
  @Prop isEn: boolean = false;
  close: (message: string) => void = () => {};
  lobbyChanged: (json: string) => void = () => {};
  @State private status: string = '';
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

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  aboutToAppear(): void {
    this.status = this.s().sessionConnecting;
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
      // Ignore unavailable window
    }
  }

  private showNotice(text: string): void {
    clearTimeout(this.noticeTimer);
    this.notice = localizeNativeMessage(this.s(), text);
    this.noticeTimer = setTimeout(() => { this.notice = ''; }, 3500);
  }

  private refresh(): void {
    const update = core.poll();
    try {
      if (update.devices) this.lobbyChanged(update.devices);
      if (update.state === 'error' || update.state === 'disconnected') {
        clearInterval(this.timer);
        this.close(update.message || this.s().sessionDisconnected);
        return;
      }
      if (this.hasPicture && !update.hasPicture) core.release();
      this.hasPicture = update.hasPicture;
      if (update.state) {
        this.connected = update.state === 'connected';
        if (!this.connected) core.release();
        this.status = update.message
          ? localizeNativeMessage(this.s(), update.message)
          : (this.connected ? '' : update.state);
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
      this.showNotice(this.s().sessionUpdateError);
    }
  }

  private async copyIncoming(): Promise<void> {
    const text = this.incoming;
    if (!text) return;
    if (await copyPlainText(text)) {
      if (text === this.incoming) this.incoming = '';
      this.showNotice(this.s().sessionCopiedRemote);
    } else {
      this.showNotice(this.s().sessionCopyFailed);
    }
  }

  private sendDraft(clipboard: boolean): void {
    if (!this.connected || !this.hasPicture || !this.draft) return;
    if (clipboard) core.clipboard(this.draft);
    else core.text(this.draft);
    this.draft = '';
  }

  private sendKey(code: number): void {
    core.key(code, true);
    core.key(code, false);
  }

  @Builder
  glassPill(label: string, onTap: () => void) {
    Button(label)
      .height(32)
      .fontSize(12.5)
      .fontWeight(FontWeight.Medium)
      .fontColor(DarkRcPalette.label)
      .backgroundColor('#1FFFFFFF')
      .borderRadius(16)
      .border({ width: 0.5, color: '#29FFFFFF' })
      .padding({ left: 12, right: 12 })
      .onClick(() => { onTap(); })
  }

  @Builder
  controls() {
    Scroll() {
      Row({ space: 6 }) {
        Button(this.typing ? this.s().sessionHideInput : this.s().sessionKeyboard)
          .height(32)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.typing ? '#141519' : '#F5F5F7')
          .backgroundColor(this.typing ? '#F5F5F7' : '#1FFFFFFF')
          .borderRadius(16)
          .border({ width: 0.5, color: '#29FFFFFF' })
          .padding({ left: 12, right: 12 })
          .onClick(() => { this.typing = !this.typing; })

        Button(this.sound ? this.s().sessionMute : this.s().sessionUnmute)
          .height(32)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.sound ? '#30D158' : '#F5F5F7')
          .backgroundColor(this.sound ? '#2430D158' : '#1FFFFFFF')
          .borderRadius(16)
          .border({ width: 0.5, color: this.sound ? '#4030D158' : '#29FFFFFF' })
          .padding({ left: 12, right: 12 })
          .onClick(() => { core.toggleAudio(); })

        if (this.incoming.length > 0) {
          Button(this.s().sessionCopyRemote)
            .height(32)
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor('#141519')
            .backgroundColor('#30D158')
            .borderRadius(16)
            .padding({ left: 12, right: 12 })
            .onClick(() => { this.copyIncoming(); })
        }

        ForEach(this.monitors, (monitor: Monitor) => {
          Button(`${monitor.index === this.current ? '✓ ' : ''}${monitor.name || 'Display ' + (monitor.index + 1)}`)
            .height(32)
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(monitor.index === this.current ? '#141519' : '#F5F5F7')
            .backgroundColor(monitor.index === this.current ? '#F5F5F7' : '#1FFFFFFF')
            .borderRadius(16)
            .border({ width: 0.5, color: '#29FFFFFF' })
            .padding({ left: 12, right: 12 })
            .enabled(monitor.index !== this.current)
            .onClick(() => {
              core.release();
              core.monitor(monitor.index);
            })
        }, (monitor: Monitor) => `${monitor.index}:${monitor.name}:${this.current}`)

        this.glassPill(this.s().sessionRightClick, () => {
          core.button(1, true);
          core.button(1, false);
        })
        this.glassPill(this.s().sessionScrollUp, () => { core.wheel(120, false); })
        this.glassPill(this.s().sessionScrollDown, () => { core.wheel(-120, false); })
        this.glassPill('Esc', () => { this.sendKey(1); })
        this.glassPill('Tab', () => { this.sendKey(15); })
        this.glassPill('Enter', () => { this.sendKey(28); })
        this.glassPill('Backspace', () => { this.sendKey(14); })
        this.glassPill('Delete', () => { this.sendKey(0xe053); })
      }
      .padding({ left: 10, right: 10, top: 6, bottom: 8 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .backgroundColor('#CC14161E')
    .border({ width: { top: 0.5 }, color: '#22FFFFFF' })
    .enabled(this.connected && this.hasPicture)
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Row({ space: 8 }) {
          StatusDot({
            dotColor: this.connected && this.hasPicture ? DarkRcPalette.green : DarkRcPalette.warn,
            breathing: false,
          })
          Text(this.hostName)
            .fontColor('#F5F5F7')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)

        Button(this.s().sessionDisconnect)
          .id('disconnect')
          .height(32)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FF6961')
          .backgroundColor('#29FF453A')
          .borderRadius(16)
          .border({ width: 0.5, color: '#45FF453A' })
          .padding({ left: 12, right: 12 })
          .onClick(() => { this.close(''); })
      }
      .width('100%')
      .padding({ left: 14, right: 12, top: 8, bottom: 8 })
      .backgroundColor('#CC14161E')
      .border({ width: { bottom: 0.5 }, color: '#22FFFFFF' })

      if (this.notice || this.status || (this.connected && !this.hasPicture)) {
        Text(this.notice || this.status || this.s().sessionWaitingVideo)
          .fontColor('#D6DCE8')
          .fontSize(13)
          .maxLines(2)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor('#B30E1018')
      }

      Desktop({
        aspect: this.aspect,
        cursorX: this.cursorX,
        cursorY: this.cursorY,
        interactive: this.connected && this.hasPicture,
      })
        .layoutWeight(1)

      if (this.typing) {
        Row({ space: 6 }) {
          TextInput({ text: this.draft, placeholder: this.s().sessionTypePlaceholder })
            .layoutWeight(1)
            .height(38)
            .maxLength(4096)
            .fontSize(14)
            .fontColor('#F5F5F7')
            .placeholderColor('#70EBEBF5')
            .caretColor('#F5F5F7')
            .backgroundColor('#1EFFFFFF')
            .borderRadius(12)
            .padding({ left: 12, right: 12 })
            .onChange((text: string) => { this.draft = text; })
            .onSubmit(() => { this.sendDraft(false); })

          Button(this.s().sessionTypeBtn)
            .height(38)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#141519')
            .backgroundColor('#F5F5F7')
            .borderRadius(12)
            .padding({ left: 12, right: 12 })
            .enabled(this.connected && this.draft.length > 0)
            .onClick(() => { this.sendDraft(false); })

          Button(this.s().sessionCopyToPcBtn)
            .height(38)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#F5F5F7')
            .backgroundColor('#24FFFFFF')
            .borderRadius(12)
            .padding({ left: 12, right: 12 })
            .enabled(this.connected && this.draft.length > 0)
            .onClick(() => { this.sendDraft(true); })
        }
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .width('100%')
        .backgroundColor('#D914161E')
        .enabled(this.hasPicture)
      }

      this.controls()
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#05060A')
  }
}
