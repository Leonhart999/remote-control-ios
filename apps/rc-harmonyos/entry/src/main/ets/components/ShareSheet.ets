import { common } from '@kit.AbilityKit';
import { shareFileLabel, ShareDraft } from '../PlatformPolicy';
import { sendFileTextToPeer, stageAndSendUris } from '../Services';
import { paletteFor } from '../Theme';
import { DeviceModel } from './DeviceRow';

interface IncomingShare {
  generation: number;
  draft: ShareDraft | null;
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
          if (peer.status === 'online') {
            Button(`${this.selected === peer.id ? '✓  ' : ''}${peer.name || peer.short_id} · ${peer.id.slice(0, 8)}`)
              .width('100%').height(44).fontSize(15)
              .backgroundColor(this.selected === peer.id ? paletteFor(this.dark).accent : paletteFor(this.dark).bgField)
              .fontColor(this.selected === peer.id ? paletteFor(this.dark).onPrimary : paletteFor(this.dark).label)
              .enabled(!this.busy)
              .onClick(() => { this.selected = peer.id; this.failed = false; })
          }
        }, (peer: DeviceModel) => `${peer.id}:${peer.status}:${peer.name}`)
      }
    }.constraintSize({ maxHeight: 220 }).width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#88000000')
      Scroll() {
        this.content()
      }.width('100%').constraintSize({ maxWidth: 560, maxHeight: '100%' }).align(Alignment.Bottom)
        .backgroundColor(paletteFor(this.dark).sheetBg).borderRadius({ topLeft: 24, topRight: 24 })
    }.width('100%').height('100%')
  }

  @Builder
  private content() {
    Column({ space: 14 }) {
      Text(this.en ? 'Send to computer' : '发送到电脑').fontSize(20).fontWeight(FontWeight.Bold)
        .fontColor(paletteFor(this.dark).label).width('100%')
      if (this.draft) {
        Scroll() {
          Text(this.preview()).fontSize(14).width('100%').fontColor(paletteFor(this.dark).label2)
        }.constraintSize({ maxHeight: 88 }).width('100%')
        if (this.peers.some((d: DeviceModel) => d.status === 'online')) {
          this.targets()
        } else {
          Text(this.en ? 'Waiting for an online computer…' : '正在等待电脑上线…').fontColor(paletteFor(this.dark).label2)
        }
      } else if (this.inbox.startsWith('loading:')) {
        Text(this.en ? 'Reading shared content…' : '正在读取分享内容…').fontColor(paletteFor(this.dark).label2)
      } else {
        Text(this.en ? 'Share text or up to 20 files at a time.' : '请单独分享文本，或一次最多分享 20 个文件。')
          .fontColor(paletteFor(this.dark).label)
      }
      if (this.failed) {
        Text(this.en ? 'Could not queue transfer. Check file access and retry.' : '未能加入传输队列，请检查文件授权后重试。')
          .fontColor(paletteFor(this.dark).redText)
      }
      Row({ space: 10 }) {
        Button(this.en ? 'Cancel' : '取消').layoutWeight(1).height(44)
          .backgroundColor(paletteFor(this.dark).bgField).fontColor(paletteFor(this.dark).label)
          .onClick(() => { this.inbox = ''; })
        Button(this.busy ? (this.en ? 'Preparing…' : '准备中…') : (this.en ? 'Send' : '发送'))
          .id('share-confirm')
          .layoutWeight(1).height(44)
          .backgroundColor(paletteFor(this.dark).accent)
          .fontColor(paletteFor(this.dark).onPrimary)
          .enabled(!this.busy && this.selected.length > 0 && this.peers.some((d: DeviceModel) => d.id === this.selected && d.status === 'online'))
          .onClick(() => { this.submit(); })
      }
    }.width('100%').padding({ top: 24, left: 20, right: 20, bottom: 36 })
  }
}
