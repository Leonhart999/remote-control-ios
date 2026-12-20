import { image } from '@kit.ImageKit';
import * as core from 'libentry.so';
import {
  HINT_NO_DISPLAY,
  MAX_VIRTUAL_DISPLAYS,
  Monitor,
  monitorKindLabel,
  monitorShortRes,
  PhoneDisplaySpec,
  RunningWindowItem,
  vdisplaySpecValid,
  VDRIVER_FAILED,
  VDRIVER_INSTALLING,
  VDRIVER_NOT_INSTALLED,
} from '../Remote';
import { RcStrings, stringsFor } from '../Strings';
import { DarkRcPalette } from '../Theme';
import { StatusDot } from './AmbientBackdrop';

class HubPreviewSurface extends XComponentController {
  onSurfaceCreated(id: string): void { core.surface(id); }
  onSurfaceDestroyed(id: string): void { core.detachSurface(id); }
}

interface DockAppEntry {
  appKey: string;
  appName: string;
  count: number;
}

@Component
export struct HubView {
  @Prop hostId: string = '';
  @Prop hostName: string = '';
  @Prop isEn: boolean = false;
  @Prop connected: boolean = false;
  @Prop hasPicture: boolean = false;
  @Prop statusText: string = '';
  @Prop aspect: number = 16 / 9;
  @Prop monitors: Monitor[] = [];
  @Prop currentMonitor: number = 0;
  @Prop windows: RunningWindowItem[] = [];
  @Prop hostMac: boolean = false;
  @Prop vdriverStatus: number = VDRIVER_NOT_INSTALLED;
  @Prop vdriverError: string = '';
  @Prop hintCode: number = 0;
  @Prop privacyScreen: boolean = false;
  @Prop remoteLocked: boolean = false;
  @Prop phoneSpec: PhoneDisplaySpec = { width: 1920, height: 1080, hz: 60 };
  @Prop assetRevision: number = 0;
  appIcons: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  windowThumbs: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();

  onDisconnect: () => void = () => {};
  onEnterFullscreen: () => void = () => {};
  onSelectMonitor: (index: number) => void = () => {};
  onFocusWindow: (win: RunningWindowItem) => void = () => {};
  onMoveWindowToMonitor: (hwnd: string, monitorIndex: number) => void = () => {};
  onOpenSendFiles: () => void = () => {};
  onOpenSendPhotos: () => void = () => {};
  onOpenSendText: () => void = () => {};

  @State private selectedAppKey: string = '';
  @State private showCreateVdisplay: boolean = false;
  @State private vdispAutoMode: boolean = true;
  @State private customWidthText: string = '1920';
  @State private customHeightText: string = '1080';
  @State private customHzText: string = '60';
  @State private vdispFormError: string = '';
  private previewController: HubPreviewSurface = new HubPreviewSurface();

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private virtualDisplayCount(): number {
    let n = 0;
    for (let i = 0; i < this.monitors.length; i++) {
      if (this.monitors[i].isVirtual) n += 1;
    }
    return n;
  }

  private dockApps(): DockAppEntry[] {
    const map = new Map<string, DockAppEntry>();
    for (let i = 0; i < this.windows.length; i++) {
      const w = this.windows[i];
      const key = w.appKey || w.appName || 'app';
      const existing = map.get(key);
      if (existing) {
        existing.count += 1;
      } else {
        map.set(key, { appKey: key, appName: w.appName || key, count: 1 });
      }
    }
    const result: DockAppEntry[] = [];
    map.forEach((entry: DockAppEntry) => { result.push(entry); });
    return result;
  }

  private filteredWindows(): RunningWindowItem[] {
    if (!this.selectedAppKey) return this.windows;
    const out: RunningWindowItem[] = [];
    for (let i = 0; i < this.windows.length; i++) {
      const w = this.windows[i];
      const key = w.appKey || w.appName || 'app';
      if (key === this.selectedAppKey) out.push(w);
    }
    return out;
  }

  private monitorTitle(m: Monitor): string {
    const base = m.name || `Display ${m.index + 1}`;
    const res = monitorShortRes(m.width, m.height);
    const kind = m.isVirtual ? monitorKindLabel(m.kind, this.isEn) : '';
    if (res && kind) return `${base} · ${res} · ${kind}`;
    if (res) return `${base} · ${res}`;
    return base;
  }

  private submitCreateVdisplay(): void {
    this.vdispFormError = '';
    if (this.vdispAutoMode) {
      core.createVirtualDisplay(
        this.hostId,
        true,
        this.phoneSpec.width,
        this.phoneSpec.height,
        this.phoneSpec.hz,
        true,
        true
      );
      this.showCreateVdisplay = false;
      return;
    }
    const w = Math.floor(Number(this.customWidthText) || 0);
    const h = Math.floor(Number(this.customHeightText) || 0);
    const hz = Math.floor(Number(this.customHzText) || 60);
    if (!vdisplaySpecValid(w, h, hz)) {
      this.vdispFormError = this.s().hubVdisplayInvalidSpec;
      return;
    }
    core.createVirtualDisplay(this.hostId, false, w, h, hz, false, false);
    this.showCreateVdisplay = false;
  }

  @Builder
  transferMenu() {
    Menu() {
      MenuItem({ content: this.s().menuSendFiles })
        .onClick(() => { this.onOpenSendFiles(); })
      MenuItem({ content: this.s().menuSendPhotos })
        .onClick(() => { this.onOpenSendPhotos(); })
      MenuItem({ content: this.s().menuSendText })
        .onClick(() => { this.onOpenSendText(); })
    }
  }

  @Builder
  moveMonitorMenu(hwnd: string) {
    Menu() {
      ForEach(this.monitors, (m: Monitor) => {
        MenuItem({ content: `${this.s().hubMoveToMonitor} ${m.name || (m.index + 1)}` })
          .onClick(() => { this.onMoveWindowToMonitor(hwnd, m.index); })
      }, (m: Monitor) => `mv:${hwnd}:${m.index}`)
    }
  }

  @Builder
  topBar() {
    Row({ space: 10 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(17)
          .fontColor([DarkRcPalette.label])
      }
      .id('hub-disconnect')
      .width(36)
      .height(36)
      .backgroundColor('#1FFFFFFF')
      .border({ width: 0.5, color: '#2EFFFFFF' })
      .onClick(() => { this.onDisconnect(); })

      Column({ space: 2 }) {
        Row({ space: 6 }) {
          StatusDot({
            dotColor: this.connected && this.hasPicture ? DarkRcPalette.green : DarkRcPalette.warn,
            breathing: !this.connected,
          })
          Text(this.hostName)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor('#F5F5F7')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.privacyScreen || this.remoteLocked || this.statusText.length > 0) {
          Text(this.remoteLocked
            ? this.s().unlockTitle
            : (this.privacyScreen ? this.s().ccPrivacyScreen : this.statusText))
            .fontSize(11.5)
            .fontColor(this.remoteLocked ? DarkRcPalette.warnText : DarkRcPalette.label2)
            .maxLines(1)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.paperplane'))
          .fontSize(16)
          .fontColor(['#F5F5F7'])
      }
      .width(36)
      .height(36)
      .backgroundColor('#1FFFFFFF')
      .border({ width: 0.5, color: '#2EFFFFFF' })
      .bindMenu(this.transferMenu)

      Button(this.s().hubEnterFullscreen)
        .id('hub-enter-fullscreen')
        .height(36)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor('#141519')
        .backgroundColor('#F5F5F7')
        .borderRadius(18)
        .padding({ left: 14, right: 14 })
        .enabled(this.connected)
        .onClick(() => { this.onEnterFullscreen(); })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor('#D912141C')
    .border({ width: { bottom: 0.5 }, color: '#22FFFFFF' })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  createVdisplayCard() {
    Column({ space: 10 }) {
      Row() {
        Text(this.s().hubCreateVirtualDisplay)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#F5F5F7')
          .layoutWeight(1)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(11)
            .fontColor([DarkRcPalette.label2])
        }
        .width(26)
        .height(26)
        .backgroundColor('#1FFFFFFF')
        .onClick(() => { this.showCreateVdisplay = false; })
      }
      .width('100%')

      Row({ space: 8 }) {
        Button(`${this.s().hubVdisplayAutoSpec} (${this.phoneSpec.width}×${this.phoneSpec.height})`)
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontColor(this.vdispAutoMode ? '#141519' : '#F5F5F7')
          .backgroundColor(this.vdispAutoMode ? '#F5F5F7' : '#1FFFFFFF')
          .borderRadius(10)
          .onClick(() => { this.vdispAutoMode = true; this.vdispFormError = ''; })

        Button(this.s().hubVdisplayCustomSpec)
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontColor(!this.vdispAutoMode ? '#141519' : '#F5F5F7')
          .backgroundColor(!this.vdispAutoMode ? '#F5F5F7' : '#1FFFFFFF')
          .borderRadius(10)
          .onClick(() => { this.vdispAutoMode = false; })
      }
      .width('100%')

      if (!this.vdispAutoMode) {
        Row({ space: 8 }) {
          TextInput({ text: this.customWidthText, placeholder: this.s().hubVdisplayWidth })
            .layoutWeight(1)
            .height(36)
            .type(InputType.Number)
            .fontSize(13)
            .fontColor('#F5F5F7')
            .backgroundColor('#1AFFFFFF')
            .borderRadius(10)
            .onChange((v: string) => { this.customWidthText = v; })

          TextInput({ text: this.customHeightText, placeholder: this.s().hubVdisplayHeight })
            .layoutWeight(1)
            .height(36)
            .type(InputType.Number)
            .fontSize(13)
            .fontColor('#F5F5F7')
            .backgroundColor('#1AFFFFFF')
            .borderRadius(10)
            .onChange((v: string) => { this.customHeightText = v; })

          TextInput({ text: this.customHzText, placeholder: this.s().hubVdisplayHz })
            .width(72)
            .height(36)
            .type(InputType.Number)
            .fontSize(13)
            .fontColor('#F5F5F7')
            .backgroundColor('#1AFFFFFF')
            .borderRadius(10)
            .onChange((v: string) => { this.customHzText = v; })
        }
        .width('100%')
      }

      if (this.vdispFormError.length > 0) {
        Text(this.vdispFormError)
          .fontSize(12)
          .fontColor(DarkRcPalette.redText)
          .width('100%')
      }

      Button(this.s().hubVdisplayCreateBtn)
        .width('100%')
        .height(38)
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor('#141519')
        .backgroundColor('#30D158')
        .borderRadius(19)
        .onClick(() => { this.submitCreateVdisplay(); })
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#1AFFFFFF')
    .borderRadius(18)
    .border({ width: 0.75, color: '#33FFFFFF' })
  }

  build() {
    Column() {
      this.topBar()

      Scroll() {
        Column({ space: 14 }) {
          // 1. Live Preview Card
          Stack({ alignContent: Alignment.BottomEnd }) {
            XComponent({ type: XComponentType.SURFACE, controller: this.previewController })
              .width('100%')
              .height('100%')
              .hitTestBehavior(HitTestMode.None)

            if (!this.hasPicture) {
              Column({ space: 8 }) {
                LoadingProgress()
                  .width(28)
                  .height(28)
                  .color('#D6DCE8')
                Text(this.statusText || this.s().sessionWaitingVideo)
                  .fontSize(13)
                  .fontColor('#D6DCE8')
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .backgroundColor('#CC080A12')
            }

            Text(this.s().hubLivePreview)
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#F5F5F7')
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .margin(10)
              .backgroundColor('#99000000')
              .borderRadius(12)
          }
          .width('100%')
          .aspectRatio(Math.max(1.2, Math.min(2.4, this.aspect)))
          .backgroundColor('#0A0C14')
          .borderRadius(20)
          .border({ width: 0.75, color: '#2EFFFFFF' })
          .clip(true)
          .onClick(() => {
            if (this.connected) this.onEnterFullscreen();
          })

          // 2. No-display / Virtual Driver prompt
          if (!this.hostMac && (this.hintCode === HINT_NO_DISPLAY || this.vdriverStatus === VDRIVER_FAILED)) {
            Row({ space: 10 }) {
              Text(this.vdriverError || this.s().hubNoDisplayHint)
                .fontSize(12.5)
                .fontColor(DarkRcPalette.warnText)
                .layoutWeight(1)
              if (this.vdriverStatus === VDRIVER_NOT_INSTALLED || this.vdriverStatus === VDRIVER_FAILED) {
                Button(this.s().hubInstallVdriver)
                  .height(30)
                  .fontSize(12)
                  .fontColor('#141519')
                  .backgroundColor(DarkRcPalette.warn)
                  .borderRadius(15)
                  .padding({ left: 12, right: 12 })
                  .onClick(() => { core.installVirtualDisplayDriver(); })
              } else if (this.vdriverStatus === VDRIVER_INSTALLING) {
                Text(this.s().hubVdriverInstalling)
                  .fontSize(12)
                  .fontColor(DarkRcPalette.label2)
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor('#26FFAA32')
            .borderRadius(14)
            .alignItems(VerticalAlign.Center)
          }

          // 3. Monitors & Virtual Displays
          Column({ space: 8 }) {
            Row() {
              Text(this.s().hubDisplays)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(DarkRcPalette.label2)
                .layoutWeight(1)

              if (!this.hostMac && this.connected && this.virtualDisplayCount() < MAX_VIRTUAL_DISPLAYS) {
                Button(`+ ${this.s().hubCreateVirtualDisplay}`)
                  .height(28)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#F5F5F7')
                  .backgroundColor('#1FFFFFFF')
                  .borderRadius(14)
                  .border({ width: 0.5, color: '#33FFFFFF' })
                  .padding({ left: 10, right: 10 })
                  .onClick(() => { this.showCreateVdisplay = !this.showCreateVdisplay; })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.showCreateVdisplay) {
              this.createVdisplayCard()
            }

            Scroll() {
              Row({ space: 8 }) {
                ForEach(this.monitors, (m: Monitor) => {
                  Row({ space: 6 }) {
                    Text(this.monitorTitle(m))
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(m.index === this.currentMonitor ? '#141519' : '#F5F5F7')

                    if (m.isVirtual && m.id.length > 0) {
                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.xmark'))
                          .fontSize(9)
                          .fontColor([m.index === this.currentMonitor ? '#141519' : '#F5F5F7'])
                      }
                      .width(20)
                      .height(20)
                      .backgroundColor(m.index === this.currentMonitor ? '#22000000' : '#26FFFFFF')
                      .onClick(() => { core.closeVirtualDisplay(m.id); })
                    }
                  }
                  .height(34)
                  .padding({ left: 12, right: m.isVirtual ? 8 : 12 })
                  .backgroundColor(m.index === this.currentMonitor ? '#F5F5F7' : '#1AFFFFFF')
                  .borderRadius(17)
                  .border({ width: 0.5, color: '#2EFFFFFF' })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => { this.onSelectMonitor(m.index); })
                }, (m: Monitor) => `${m.index}:${m.id}:${m.width}x${m.height}:${this.currentMonitor}`)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
          }
          .width('100%')

          // 4. App Dock Filter & Running Windows
          Column({ space: 10 }) {
            Row() {
              Text(this.s().hubWindows)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(DarkRcPalette.label2)
                .layoutWeight(1)
              Text(`${this.filteredWindows().length}`)
                .fontSize(12)
                .fontColor(DarkRcPalette.label3)
            }
            .width('100%')

            if (this.dockApps().length > 1) {
              Scroll() {
                Row({ space: 8 }) {
                  Button(this.s().hubAllApps)
                    .height(30)
                    .fontSize(12)
                    .fontColor(this.selectedAppKey === '' ? '#141519' : '#F5F5F7')
                    .backgroundColor(this.selectedAppKey === '' ? '#F5F5F7' : '#1AFFFFFF')
                    .borderRadius(15)
                    .padding({ left: 12, right: 12 })
                    .onClick(() => { this.selectedAppKey = ''; })

                  ForEach(this.dockApps(), (app: DockAppEntry) => {
                    Row({ space: 6 }) {
                      if (this.appIcons.has(app.appKey)) {
                        Image(this.appIcons.get(app.appKey))
                          .width(16)
                          .height(16)
                          .borderRadius(4)
                      }
                      Text(`${app.appName} (${app.count})`)
                        .fontSize(12)
                        .fontColor(this.selectedAppKey === app.appKey ? '#141519' : '#F5F5F7')
                    }
                    .height(30)
                    .padding({ left: 10, right: 12 })
                    .backgroundColor(this.selectedAppKey === app.appKey ? '#F5F5F7' : '#1AFFFFFF')
                    .borderRadius(15)
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => { this.selectedAppKey = app.appKey; })
                  }, (app: DockAppEntry) => `${app.appKey}:${app.count}:${this.selectedAppKey}:${this.assetRevision}`)
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }

            if (this.filteredWindows().length === 0) {
              Text(this.s().hubNoWindows)
                .fontSize(13)
                .fontColor(DarkRcPalette.label3)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 20, bottom: 20 })
                .backgroundColor('#10FFFFFF')
                .borderRadius(16)
            } else {
              ForEach(this.filteredWindows(), (win: RunningWindowItem) => {
                Row({ space: 12 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.windowThumbs.has(win.hwnd)) {
                      Image(this.windowThumbs.get(win.hwnd))
                        .width(92)
                        .height(56)
                        .objectFit(ImageFit.Cover)
                        .borderRadius(10)
                    } else if (this.appIcons.has(win.appKey)) {
                      Image(this.appIcons.get(win.appKey))
                        .width(28)
                        .height(28)
                        .borderRadius(6)
                    } else {
                      SymbolGlyph($r('sys.symbol.rectangle_on_rectangle'))
                        .fontSize(22)
                        .fontColor([DarkRcPalette.label2])
                    }
                  }
                  .width(92)
                  .height(56)
                  .backgroundColor('#18FFFFFF')
                  .borderRadius(10)
                  .clip(true)

                  Column({ space: 4 }) {
                    Text(win.title || win.appName || 'Window')
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#F5F5F7')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Row({ space: 6 }) {
                      Text(win.appName)
                        .fontSize(12)
                        .fontColor(DarkRcPalette.label2)
                        .maxLines(1)
                      if (win.minimized) {
                        Text(this.s().hubMinimized)
                          .fontSize(11)
                          .fontColor(DarkRcPalette.warnText)
                      }
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  if (this.monitors.length > 1) {
                    Button({ type: ButtonType.Circle }) {
                      Text('···')
                        .fontSize(14)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(DarkRcPalette.label2)
                    }
                    .width(30)
                    .height(30)
                    .backgroundColor('#14FFFFFF')
                    .bindMenu(this.moveMonitorMenu(win.hwnd))
                  }
                }
                .width('100%')
                .padding(10)
                .backgroundColor('#14FFFFFF')
                .borderRadius(16)
                .border({ width: 0.5, color: '#24FFFFFF' })
                .alignItems(VerticalAlign.Center)
                .onClick(() => { this.onFocusWindow(win); })
              }, (win: RunningWindowItem) => `${win.hwnd}:${win.title}:${win.minimized}:${this.assetRevision}`)
            }
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: 820 })
        .padding({ left: 16, right: 16, top: 14, bottom: 32 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#05060A')
  }
}
