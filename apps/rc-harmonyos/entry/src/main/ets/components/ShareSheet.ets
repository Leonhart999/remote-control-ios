import { common } from '@kit.AbilityKit';
import { shareFileLabel, ShareDraft } from '../PlatformPolicy';
import { sendFileTextToPeer, stageAndSendUris } from '../Services';
import { paletteFor, RcColorPalette, RcRadius } from '../Theme';
import { DeviceModel } from './DeviceRow';

interface IncomingShare {
  generation: number;
  draft: ShareDraft | null;
}

@Component
struct ShareTargetButton {
  @ObjectLink peer: DeviceModel;
  @Prop selected: boolean = false;
  @Prop busy: boolean = false;
  @Prop dark: boolean = false;
  onSelect: (id: string) => void = () => {};

  private c(): RcColorPalette {
    return paletteFor(this.dark);
  }

  build() {
    if (this.peer.status === 'online') {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          if (this.selected) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor([this.c().onPrimary])
          }
          Text(`${this.peer.name || this.peer.short_id} · ${this.peer.id.slice(0, 8)}`)
            .fontSize(15)
            .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selected ? this.c().onPrimary : this.c().label)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 14, right: 14 })
      }
      .width('100%')
      .height(44)
      .borderRadius(RcRadius.input)
      .backgroundColor(this.selected ? this.c().accent : this.c().bgField)
      .hoverEffect(HoverEffect.Highlight)
      .enabled(!this.busy)
      .onClick(() => { this.onSelect(this.peer.id); })
    }
  }
}

@Component
export struct ShareSheet {
  @Link @Watch('onInboxChange') inbox: string;
  @Prop en: boolean = false;
  @Prop dark: boolean = false;
  @Prop @Watch('onPeersChange') peers: DeviceModel[] = [];
  @State private busy: boolean = false;
  @State private failed: boolean = false;
  @State private selected: string = '';
  @State private draft: ShareDraft | null = null;
  private original: string = '';

  private c(): RcColorPalette {
    return paletteFor(this.dark);
  }

  aboutToAppear(): void {
    this.onInboxChange();
    this.onPeersChange();
  }

  private onInboxChange(): void {
    this.original = this.inbox;
    this.failed = false;
    try { this.draft = (JSON.parse(this.original) as IncomingShare).draft; } catch { this.draft = null; }
  }

  private onPeersChange(): void {
    if (this.selected.length > 0 && !this.peers.some((d: DeviceModel) => d.id === this.selected && d.status === 'online')) {
      this.selected = '';
    }
  }

  private closed: boolean = false;

  aboutToDisappear(): void { this.closed = true; }

  private async submit(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const draft = this.draft;
    if (!ctx || !draft || this.busy || this.original !== this.inbox ||
      !this.peers.some((d: DeviceModel) => d.id === this.selected && d.status === 'online')) return;
    this.busy = true;
    try {
      const peerId = this.selected;
      const accepted = draft.uris.length > 0 ? await stageAndSendUris(ctx, peerId, draft.uris,
        () => !this.closed && this.inbox === this.original && this.peers.some((d: DeviceModel) => d.id === peerId && d.status === 'online')) :
        sendFileTextToPeer(peerId, draft.text);
      if (this.closed) return;
      if (accepted && this.original === this.inbox) this.inbox = '';
      else this.failed = true;
    } catch { if (!this.closed) this.failed = true; }
    finally { if (!this.closed) this.busy = false; }
  }

  private preview(): string {
    if (!this.draft) return '';
    if (this.draft.text) return this.draft.text;
    const names = this.draft.uris.map((uri: string, i: number) => shareFileLabel(uri) || `file_${i + 1}`);
    return (this.en ? `${names.length} file(s): ` : `共 ${names.length} 个文件：`) + names.join(' · ');
  }

  @Builder
  targets() {
    Scroll() {
      Column({ space: 6 }) {
        ForEach(this.peers, (peer: DeviceModel) => {
          ShareTargetButton({
            peer: peer,
            selected: this.selected === peer.id,
            busy: this.busy,
            dark: this.dark,
            onSelect: (id: string) => {
              this.selected = id;
              this.failed = false;
            },
          })
        }, (peer: DeviceModel) => peer.id)
      }
    }.constraintSize({ maxHeight: 220 }).width('100%').scrollBar(BarState.Off)
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Row() {
          Text(this.en ? 'Send to computer' : '发送到电脑')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.c().label)
            .layoutWeight(1)

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(13)
              .fontColor([this.c().label2])
          }
          .width(32)
          .height(32)
          .backgroundColor(this.c().accentTint)
          .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.inbox = ''; })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.draft) {
          Scroll() {
            Text(this.preview())
              .fontSize(14)
              .width('100%')
              .fontColor(this.c().label2)
          }.constraintSize({ maxHeight: 88 }).width('100%').scrollBar(BarState.Off)
          if (this.peers.some((d: DeviceModel) => d.status === 'online')) {
            this.targets()
          } else {
            Text(this.en ? 'Waiting for an online computer…' : '正在等待电脑上线…')
              .fontColor(this.c().label2)
          }
        } else if (this.inbox.startsWith('loading:')) {
          Text(this.en ? 'Reading shared content…' : '正在读取分享内容…')
            .fontColor(this.c().label2)
        } else {
          Text(this.en ? 'Share text or up to 20 files at a time.' : '请单独分享文本，或一次最多分享 20 个文件。')
            .fontColor(this.c().label)
        }
        if (this.failed) {
          Text(this.en ? 'Could not queue transfer. Check file access and retry.' : '未能加入传输队列，请检查文件授权后重试。')
            .fontColor(this.c().redText)
        }
        Row({ space: 10 }) {
          Button(this.en ? 'Cancel' : '取消')
            .layoutWeight(1)
            .height(44)
            .borderRadius(22)
            .backgroundColor(this.c().bgField)
            .fontColor(this.c().label)
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => { this.inbox = ''; })
          Button(this.busy ? (this.en ? 'Preparing…' : '准备中…') : (this.en ? 'Send' : '发送'))
            .id('share-confirm')
            .layoutWeight(1)
            .height(44)
            .borderRadius(22)
            .backgroundColor(this.c().accent)
            .fontColor(this.c().onPrimary)
            .hoverEffect(HoverEffect.Highlight)
            .enabled(!this.busy && this.selected.length > 0 && this.peers.some((d: DeviceModel) => d.id === this.selected && d.status === 'online'))
            .onClick(() => { this.submit(); })
        }
      }
      .width('100%')
      .padding({ top: 10, left: 20, right: 20, bottom: 18 })
    }
    .width('100%')
    .scrollBar(BarState.Off)
  }
}
