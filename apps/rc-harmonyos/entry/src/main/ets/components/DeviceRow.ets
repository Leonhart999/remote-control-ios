import * as core from 'libentry.so';
import { Device } from '../Remote';
import { paletteFor, RcColorPalette, RcRadius } from '../Theme';
import { localizeNativeMessage, RcStrings, stringsFor } from '../Strings';
import { DeviceFormTile, StatusDot } from './AmbientBackdrop';

@Observed
export class DeviceModel {
  id: string = '';
  short_id: string = '';
  name: string = '';
  form: string = '';
  status: string = 'offline';
  rtt_ms: number = 0;
  path: string = '';
  remembered: boolean = false;
  ask: string = 'none';
  error: string = '';
  showTopDivider: boolean = false;

  constructor(src?: Device) {
    if (src) {
      this.apply(src, false);
    }
  }

  apply(src: Device, showTopDivider: boolean): void {
    const form = src.form || '';
    if (this.id !== src.id) this.id = src.id;
    if (this.short_id !== src.short_id) this.short_id = src.short_id;
    if (this.name !== src.name) this.name = src.name;
    if (this.form !== form) this.form = form;
    if (this.status !== src.status) this.status = src.status;
    if (this.rtt_ms !== src.rtt_ms) this.rtt_ms = src.rtt_ms;
    if (this.path !== src.path) this.path = src.path;
    if (this.remembered !== src.remembered) this.remembered = src.remembered;
    if (this.ask !== src.ask) this.ask = src.ask;
    if (this.error !== src.error) this.error = src.error;
    if (this.showTopDivider !== showTopDivider) this.showTopDivider = showTopDivider;
  }
}

@Component
export struct DeviceRow {
  @ObjectLink device: DeviceModel;
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  @Prop isOfflineGroup: boolean = false;
  @Prop showDivider: boolean = false;
  onConnect: (device: DeviceModel) => void = () => {};
  onConfirmRemove: (device: DeviceModel) => void = () => {};
  onSendFiles: (device: DeviceModel) => void = () => {};
  onSendPhotos: (device: DeviceModel) => void = () => {};
  onSendText: (device: DeviceModel) => void = () => {};

  @State private editing: boolean = false;
  @State private renameDraft: string = '';

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private isAskIn(): boolean {
    return this.device.ask === 'in';
  }

  private isAskOut(): boolean {
    return this.device.ask === 'out';
  }

  private isFailed(): boolean {
    return this.device.status === 'unreachable' || this.device.status === 'refused';
  }

  private isOffline(): boolean {
    return this.device.status === 'offline' && !this.isAskIn();
  }

  private canConnect(): boolean {
    return this.device.status === 'online' && !this.editing && !this.isAskIn();
  }

  private dotColor(): string {
    if (this.isAskIn() || this.isAskOut() || this.device.status === 'checking') {
      return this.c().warn;
    }
    if (this.isFailed()) {
      return this.c().red;
    }
    if (this.device.status === 'online') {
      return this.c().green;
    }
    return this.c().label3;
  }

  private subtitleColor(): string {
    if (this.isAskIn() || this.isAskOut()) {
      return this.c().warnText;
    }
    if (this.isFailed()) {
      return this.c().redText;
    }
    return this.c().label2;
  }

  private subtitleText(): string {
    const str = this.s();
    if (this.isAskIn()) return str.statusAsking;
    if (this.isAskOut()) return str.statusSentRemember;
    if (this.device.status === 'checking') return str.statusChecking;
    if (this.device.status === 'unreachable') {
      return this.device.error ? localizeNativeMessage(str, this.device.error) : str.statusUnreachable;
    }
    if (this.device.status === 'refused') {
      return this.device.error ? localizeNativeMessage(str, this.device.error) : str.statusRefused;
    }
    if (this.device.status === 'offline') return str.statusOffline;
    let label = str.statusOnline;
    if (this.device.path === 'direct' || this.device.path === 'public') {
      label = str.statusDirect;
    } else if (this.device.path === 'relay') {
      label = str.statusRelay;
    }
    if (this.device.rtt_ms !== null && this.device.rtt_ms !== undefined) {
      return `${label} · ${this.device.rtt_ms} ms`;
    }
    return label;
  }

  private startRename(): void {
    this.renameDraft = this.device.name || this.device.short_id;
    this.editing = true;
  }

  private commitRename(): void {
    const trimmed = this.renameDraft.trim();
    this.editing = false;
    if (trimmed.length > 0 && trimmed !== this.device.name) {
      core.rename(this.device.id, trimmed);
    }
  }

  @Builder
  moreMenu() {
    Menu() {
      if (this.device.status === 'online') {
        MenuItem({ content: this.s().menuSendFiles })
          .onClick(() => { this.onSendFiles(this.device); })
        MenuItem({ content: this.s().menuSendPhotos })
          .onClick(() => { this.onSendPhotos(this.device); })
        MenuItem({ content: this.s().menuSendText })
          .onClick(() => { this.onSendText(this.device); })
      }
      MenuItem({ content: this.s().menuRename })
        .onClick(() => { this.startRename(); })
      if (!this.device.remembered && this.device.status === 'online' && !this.isAskOut() && !this.isAskIn()) {
        MenuItem({ content: this.s().menuRemember })
          .onClick(() => { core.remember(this.device.id); })
      }
      if (this.isAskOut()) {
        MenuItem({ content: this.s().menuCancelAsk })
          .onClick(() => { core.cancel(this.device.id); })
      }
      if (this.device.status !== 'online' && this.device.status !== 'checking') {
        MenuItem({ content: this.s().menuRecheck })
          .onClick(() => { core.retry(this.device.id); })
      }
      if (this.device.remembered || this.device.status === 'offline' || this.device.status === 'unreachable') {
        MenuItem({ content: this.device.remembered ? this.s().menuForget : this.s().menuRemove })
          .contentFontColor(this.c().redText)
          .onClick(() => { this.onConfirmRemove(this.device); })
      }
    }
  }

  @Builder
  actionPill(label: () => string, onTap: () => void) {
    Button(label())
      .height(30)
      .constraintSize({ minWidth: 44 })
      .fontSize(12.5)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.c().label)
      .backgroundColor(this.c().accentTint)
      .borderRadius(RcRadius.pill)
      .border({ width: 0.5, color: this.c().chipBorder })
      .padding({ left: 11, right: 11 })
      .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
      .hoverEffect(HoverEffect.Highlight)
      .stateStyles({
        normal: {
          .backgroundColor(this.c().accentTint)
        },
        pressed: {
          .backgroundColor(this.c().pillPressed)
        },
      })
      .onClick(() => { onTap(); })
  }

  @Builder
  moreMenuButton() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
        .fontSize(18)
        .constraintSize({ minWidth: 12, minHeight: 12 })
        .fontColor([this.c().label2])
    }
    .width(32)
    .height(32)
    .backgroundColor(Color.Transparent)
    .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
    .hoverEffect(HoverEffect.Highlight)
    .stateStyles({
      normal: {
        .backgroundColor(Color.Transparent)
      },
      pressed: {
        .backgroundColor(this.c().accentTint)
      },
    })
    .bindMenu(this.moreMenu)
  }

  build() {
    Column() {
      if (this.showDivider && this.device.showTopDivider) {
        Divider().strokeWidth(0.5).color(this.c().separator).margin({ left: 68 })
      }
      Row({ space: 12 }) {
        DeviceFormTile({
          form: this.device.form || '',
          isDark: this.isDark,
          offline: this.isOffline(),
          askIn: this.isAskIn(),
          remembered: this.device.remembered,
        })

        Column({ space: 3 }) {
          if (this.editing) {
            Row({ space: 6 }) {
              TextInput({ text: this.renameDraft })
                .layoutWeight(1)
                .height(34)
                .fontSize(14.5)
                .fontColor(this.c().label)
                .caretColor(this.c().accent)
                .backgroundColor(this.c().bgField)
                .borderRadius(8)
                .padding({ left: 8, right: 8 })
                .maxLength(48)
                .onChange((val: string) => { this.renameDraft = val; })
                .onSubmit(() => { this.commitRename(); })

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(13)
                  .fontColor([this.c().onPrimary])
              }
              .width(30)
              .height(30)
              .backgroundColor(this.c().accent)
              .responseRegion({ x: -7, y: -7, width: 44, height: 44 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => { this.commitRename(); })

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(12)
                  .fontColor([this.c().label2])
              }
              .width(30)
              .height(30)
              .backgroundColor(this.c().accentTint)
              .responseRegion({ x: -7, y: -7, width: 44, height: 44 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => { this.editing = false; })
            }
            .width('100%')
          } else {
            Text(this.device.name || this.device.short_id)
              .fontSize(15.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c().label)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }

          Row({ space: 6 }) {
            StatusDot({
              dotColor: this.dotColor(),
              breathing: this.device.status === 'checking' || this.isAskIn(),
            })
            Text(this.subtitleText())
              .fontSize(12.5)
              .fontColor(this.subtitleColor())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .alignItems(VerticalAlign.Center)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (!this.editing) {
          Row({ space: 6 }) {
            if (this.isAskIn()) {
              this.actionPill(() => this.s().btnRefuse, () => { core.refuse(this.device.id); })

              Button(this.s().btnAgree)
                .height(30)
                .constraintSize({ minWidth: 44 })
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.c().onPrimary)
                .backgroundColor(this.c().accent)
                .borderRadius(RcRadius.pill)
                .padding({ left: 12, right: 12 })
                .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => { core.agree(this.device.id); })
            } else if (this.isAskOut()) {
              this.actionPill(() => this.s().cancel, () => { core.cancel(this.device.id); })
              this.moreMenuButton()
            } else {
              if (this.isFailed()) {
                this.actionPill(() => this.s().retry, () => { core.retry(this.device.id); })
              } else if (!this.device.remembered && this.device.status === 'online') {
                this.actionPill(() => this.s().btnRemember, () => { core.remember(this.device.id); })
              }

              this.moreMenuButton()
            }
          }
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: this.isAskIn() ? 11 : 14, right: 12, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .border({
        width: { left: this.isAskIn() ? 3 : 0 },
        color: { left: this.c().warn },
      })
      .backgroundColor(this.isAskIn() ? this.c().askBg : Color.Transparent)
      .hoverEffect(this.canConnect() ? HoverEffect.Highlight : HoverEffect.None)
      .stateStyles({
        normal: {
          .backgroundColor(this.isAskIn() ? this.c().askBg : Color.Transparent)
        },
        pressed: {
          .backgroundColor(this.canConnect() ? this.c().rowPressed : (this.isAskIn() ? this.c().askBg : Color.Transparent))
        },
      })
      .opacity(this.isOfflineGroup ? 0.66 : 1.0)
      .onClick(() => {
        if (this.canConnect()) {
          this.onConnect(this.device);
        }
      })
    }
    .width('100%')
  }
}
