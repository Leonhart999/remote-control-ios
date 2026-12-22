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
struct HubMonitorChip {
  @Prop monitorIndex: number = 0;
  @Prop fallbackMonitor: Monitor = {
    index: 0, id: '', name: '', x: 0, y: 0, width: 0, height: 0,
    primary: false, rotation: 0, hz: 60, isVirtual: false, kind: 0, slot: 0, dpiPercent: 100, dpiSteps: [],
  };
  onSelect: (index: number) => void = () => {};

  @Consume('hubCurrentMonitor') currentMonitor: number;
  @Consume('hubMonitors') monitors: Monitor[];
  @Consume('hubIsEn') isEn: boolean;

  private currentMon(): Monitor {
    for (let i = 0; i < this.monitors.length; i++) {
      if (this.monitors[i].index === this.monitorIndex) {
        return this.monitors[i];
      }
    }
    return this.fallbackMonitor;
  }

  private monitorTitle(): string {
    const m = this.currentMon();
    const base = m.name || `Display ${m.index + 1}`;
    const res = monitorShortRes(m.width, m.height);
    const kind = m.isVirtual ? monitorKindLabel(m.kind, this.isEn) : '';
    if (res && kind) return `${base} · ${res} · ${kind}`;
    if (res) return `${base} · ${res}`;
    return base;
  }

  private isSelected(): boolean {
    return this.monitorIndex === this.currentMonitor;
  }

  build() {
    Row({ space: 6 }) {
      Text(this.monitorTitle())
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isSelected() ? '#141519' : '#F5F5F7')

      if (this.currentMon().isVirtual && this.currentMon().id.length > 0) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.isSelected() ? '#141519' : '#F5F5F7'])
        }
        .width(24)
        .height(24)
        .backgroundColor(this.isSelected() ? '#22000000' : '#26FFFFFF')
        .onClick(() => { core.closeVirtualDisplay(this.currentMon().id); })
      }
    }
    .height(34)
    .padding({ left: 12, right: this.currentMon().isVirtual ? 8 : 12 })
    .backgroundColor(this.isSelected() ? '#F5F5F7' : '#1AFFFFFF')
    .borderRadius(17)
    .border({ width: 0.5, color: '#2EFFFFFF' })
    .alignItems(VerticalAlign.Center)
    .onClick(() => { this.onSelect(this.monitorIndex); })
  }
}

@Component
struct HubDockAppChip {
  appKey: string = '';
  fallbackEntry: DockAppEntry = { appKey: '', appName: '', count: 0 };
  dockAppMap: Map<string, DockAppEntry> = new Map<string, DockAppEntry>();
  appIcons: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  onSelect: (appKey: string) => void = () => {};

  @Consume('hubSelectedAppKey') selectedAppKey: string;
  @Consume('hubAssetRevision') assetRevision: number;
  @Consume('hubWindowRev') windowRev: number;

  private currentEntry(): DockAppEntry {
    if (this.windowRev >= 0) {
      const latest = this.dockAppMap.get(this.appKey);
      if (latest) return latest;
    }
    return this.fallbackEntry;
  }

  private hasIcon(): boolean {
    return this.assetRevision >= 0 && this.appIcons.has(this.appKey);
  }

  private isSelected(): boolean {
    return this.selectedAppKey === this.appKey;
  }

  build() {
    Row({ space: 6 }) {
      if (this.hasIcon()) {
        Image(this.appIcons.get(this.appKey))
          .width(16)
          .height(16)
          .borderRadius(4)
      }
      Text(`${this.currentEntry().appName} (${this.currentEntry().count})`)
        .fontSize(12)
        .fontColor(this.isSelected() ? '#141519' : '#F5F5F7')
    }
    .height(30)
    .padding({ left: 10, right: 12 })
    .backgroundColor(this.isSelected() ? '#F5F5F7' : '#1AFFFFFF')
    .borderRadius(15)
    .alignItems(VerticalAlign.Center)
    .onClick(() => { this.onSelect(this.appKey); })
  }
}

@Component
struct HubWindowCard {
  hwnd: string = '';
  fallbackWin: RunningWindowItem = {
    hwnd: '', title: '', appName: '', appKey: '', monitor: 0, rx: 0, ry: 0, rw: 0, rh: 0, minimized: false,
  };
  windowMap: Map<string, RunningWindowItem> = new Map<string, RunningWindowItem>();
  appIcons: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  windowThumbs: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  onSelectWindow: (win: RunningWindowItem) => void = () => {};
  onMoveToMonitor: (hwnd: string, monitorIndex: number) => void = () => {};

  @Consume('hubAssetRevision') assetRevision: number;
  @Consume('hubWindowRev') windowRev: number;
  @Consume('hubMonitors') monitors: Monitor[];
  @Consume('hubIsEn') isEn: boolean;

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private currentWin(): RunningWindowItem {
    if (this.windowRev >= 0) {
      const latest = this.windowMap.get(this.hwnd);
      if (latest) return latest;
    }
    return this.fallbackWin;
  }

  private hasThumb(): boolean {
    return this.assetRevision >= 0 && this.windowThumbs.has(this.hwnd);
  }

  private hasAppIcon(): boolean {
    return this.assetRevision >= 0 && this.appIcons.has(this.currentWin().appKey);
  }

  @Builder
  moveMonitorMenu() {
    Menu() {
      ForEach(this.monitors, (m: Monitor) => {
        MenuItem({ content: `${this.s().hubMoveToMonitor} ${m.name || (m.index + 1)}` })
          .onClick(() => { this.onMoveToMonitor(this.hwnd, m.index); })
      }, (m: Monitor) => `mv:${this.hwnd}:${m.index}`)
    }
  }

  build() {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.hasThumb()) {
          Image(this.windowThumbs.get(this.hwnd))
            .width(92)
            .height(56)
            .objectFit(ImageFit.Cover)
            .borderRadius(10)
        } else if (this.hasAppIcon()) {
          Image(this.appIcons.get(this.currentWin().appKey))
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
        Text(this.currentWin().title || this.currentWin().appName || 'Window')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#F5F5F7')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 6 }) {
          Text(this.currentWin().appName)
            .fontSize(12)
            .fontColor(DarkRcPalette.label2)
            .maxLines(1)
          if (this.currentWin().minimized) {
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
        .bindMenu(this.moveMonitorMenu)
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor('#14FFFFFF')
    .borderRadius(16)
    .border({ width: 0.5, color: '#24FFFFFF' })
    .alignItems(VerticalAlign.Center)
    .onClick(() => { this.onSelectWindow(this.currentWin()); })
  }
}

@Component
export struct HubView {
  @StorageProp('liveGlass') private liveGlass: boolean = true;
  @Prop hostId: string = '';
  @Prop hostName: string = '';
  @Prop @Watch('onIsEnChange') isEn: boolean = false;
  @Prop connected: boolean = false;
  @Prop hasPicture: boolean = false;
  @Prop statusText: string = '';
  @Prop aspect: number = 16 / 9;
  @Prop @Watch('onMonitorsChange') monitors: Monitor[] = [];
  @Prop @Watch('onCurrentMonitorChange') currentMonitor: number = 0;
  @Prop @Watch('onWindowsChange') windows: RunningWindowItem[] = [];
  @Prop hostMac: boolean = false;
  @Prop vdriverStatus: number = VDRIVER_NOT_INSTALLED;
  @Prop vdriverError: string = '';
  @Prop hintCode: number = 0;
  @Prop privacyScreen: boolean = false;
  @Prop remoteLocked: boolean = false;
  @Prop phoneSpec: PhoneDisplaySpec = { width: 1920, height: 1080, hz: 60 };
  @Prop @Watch('onAssetRevisionChange') assetRevision: number = 0;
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

  @Provide('hubSelectedAppKey') selectedAppKey: string = '';
  @Provide('hubAssetRevision') hubAssetRevision: number = 0;
  @Provide('hubCurrentMonitor') hubCurrentMonitor: number = 0;
  @Provide('hubMonitors') hubMonitors: Monitor[] = [];
  @Provide('hubIsEn') hubIsEn: boolean = false;
  @Provide('hubWindowRev') hubWindowRev: number = 0;
  @State private showCreateVdisplay: boolean = false;
  @State private vdispAutoMode: boolean = true;
  @State private customWidthText: string = '1920';
  @State private customHeightText: string = '1080';
  @State private customHzText: string = '60';
  @State private vdispFormError: string = '';
  private previewController: HubPreviewSurface = new HubPreviewSurface();
  private windowMap: Map<string, RunningWindowItem> = new Map<string, RunningWindowItem>();
  private dockAppMap: Map<string, DockAppEntry> = new Map<string, DockAppEntry>();

  aboutToAppear(): void {
    this.hubIsEn = this.isEn;
    this.hubMonitors = this.monitors;
    this.hubCurrentMonitor = this.currentMonitor;
    this.hubAssetRevision = this.assetRevision;
    this.syncWindowCaches();
  }

  private onIsEnChange(): void {
    this.hubIsEn = this.isEn;
  }

  private onMonitorsChange(): void {
    this.hubMonitors = this.monitors;
  }

  private onCurrentMonitorChange(): void {
    this.hubCurrentMonitor = this.currentMonitor;
  }

  private onAssetRevisionChange(): void {
    this.hubAssetRevision = this.assetRevision;
  }

  private onWindowsChange(): void {
    this.syncWindowCaches();
    if (this.selectedAppKey.length > 0 && !this.dockAppMap.has(this.selectedAppKey)) {
      this.selectedAppKey = '';
    }
    this.hubWindowRev += 1;
  }

  private syncWindowCaches(): void {
    this.windowMap.clear();
    this.dockAppMap.clear();
    for (let i = 0; i < this.windows.length; i++) {
      const w = this.windows[i];
      this.windowMap.set(w.hwnd, w);
      const key = w.appKey || w.appName || 'app';
      const existing = this.dockAppMap.get(key);
      if (existing) {
        existing.count += 1;
      } else {
        this.dockAppMap.set(key, { appKey: key, appName: w.appName || key, count: 1 });
      }
    }
  }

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
        .enabled(this.connected && this.hasPicture)
        .opacity(this.connected && this.hasPicture ? 1 : 0.45)
        .onClick(() => {
          if (this.connected && this.hasPicture) this.onEnterFullscreen();
        })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundBlurStyle(this.liveGlass ? BlurStyle.COMPONENT_REGULAR : BlurStyle.NONE, { colorMode: ThemeColorMode.DARK })
    .backgroundColor(this.liveGlass ? '#9912141C' : '#F212141C')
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
            .fontSize(12)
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
            .placeholderColor(DarkRcPalette.label3)
            .backgroundColor('#1AFFFFFF')
            .borderRadius(10)
            .onChange((v: string) => { this.customWidthText = v; })

          TextInput({ text: this.customHeightText, placeholder: this.s().hubVdisplayHeight })
            .layoutWeight(1)
            .height(36)
            .type(InputType.Number)
            .fontSize(13)
            .fontColor('#F5F5F7')
            .placeholderColor(DarkRcPalette.label3)
            .backgroundColor('#1AFFFFFF')
            .borderRadius(10)
            .onChange((v: string) => { this.customHeightText = v; })

          TextInput({ text: this.customHzText, placeholder: this.s().hubVdisplayHz })
            .width(72)
            .height(36)
            .type(InputType.Number)
            .fontSize(13)
            .fontColor('#F5F5F7')
            .placeholderColor(DarkRcPalette.label3)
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

            if (this.connected && this.hasPicture) {
              Text(this.s().hubLivePreview)
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#F5F5F7')
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .margin(10)
                .backgroundColor('#99000000')
                .borderRadius(12)
            }
          }
          .width('100%')
          .aspectRatio(Math.max(1.2, Math.min(2.4, this.aspect)))
          .backgroundColor('#0A0C14')
          .borderRadius(20)
          .border({ width: 0.75, color: '#2EFFFFFF' })
          .clip(true)
          .onClick(() => {
            if (this.connected && this.hasPicture) this.onEnterFullscreen();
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
                  HubMonitorChip({
                    monitorIndex: m.index,
                    fallbackMonitor: m,
                    onSelect: (index: number) => { this.onSelectMonitor(index); },
                  })
                }, (m: Monitor) => m.id.length > 0 ? m.id : String(m.index))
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
                    HubDockAppChip({
                      appKey: app.appKey,
                      fallbackEntry: app,
                      dockAppMap: this.dockAppMap,
                      appIcons: this.appIcons,
                      onSelect: (key: string) => { this.selectedAppKey = key; },
                    })
                  }, (app: DockAppEntry) => app.appKey)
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
                HubWindowCard({
                  hwnd: win.hwnd,
                  fallbackWin: win,
                  windowMap: this.windowMap,
                  appIcons: this.appIcons,
                  windowThumbs: this.windowThumbs,
                  onSelectWindow: (target: RunningWindowItem) => { this.onFocusWindow(target); },
                  onMoveToMonitor: (hwnd: string, monitorIndex: number) => {
                    this.onMoveWindowToMonitor(hwnd, monitorIndex);
                  },
                })
              }, (win: RunningWindowItem) => win.hwnd)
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
