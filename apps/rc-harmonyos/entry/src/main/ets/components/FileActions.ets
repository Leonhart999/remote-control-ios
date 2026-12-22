import {
  FileTransferJob,
  formatBytes,
  PendingFileOffer,
  ReceivedTextItem,
  validTransferText,
} from '../Remote';
import { bannerTransition } from '../Motion';
import { RcStrings, stringsFor } from '../Strings';
import { paletteFor, RcColorPalette, RcRadius, RcShadow, surfaceBannerBg } from '../Theme';
import { copyPlainText } from '../UiHelpers';

@Component
export struct IncomingOfferCard {
  @Prop offer: PendingFileOffer = {
    peer: '',
    batch: '',
    count: 0,
    bytes: 0,
    confirm: false,
    textCount: 0,
    textPreview: '',
    receivedAtMs: 0,
  };
  @Prop peerName: string = '';
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  @StorageProp('liveGlass') private liveGlass: boolean = true;
  onAccept: (offer: PendingFileOffer) => void = () => {};
  onDecline: (offer: PendingFileOffer) => void = () => {};

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private summaryText(): string {
    const o = this.offer;
    if (o.textCount > 0 && o.textCount === o.count) {
      return this.isEn
        ? `${this.peerName || o.peer.slice(0, 8)} sent text`
        : `${this.peerName || o.peer.slice(0, 8)} 发来一段文本`;
    }
    const size = formatBytes(o.bytes);
    return this.isEn
      ? `${this.peerName || o.peer.slice(0, 8)} · ${o.count} item(s) · ${size}`
      : `${this.peerName || o.peer.slice(0, 8)} · ${o.count} 个文件 · ${size}`;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.doc_text'))
          .fontSize(18)
          .fontColor([this.c().greenText])
        Column({ space: 2 }) {
          Text(this.s().fileIncomingTitle)
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c().label)
          Text(this.summaryText())
            .fontSize(12.5)
            .fontColor(this.c().label2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.offer.textPreview.length > 0) {
        Text(this.offer.textPreview)
          .fontSize(13)
          .fontColor(this.c().label)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding(10)
          .backgroundColor(this.c().bgField)
          .borderRadius(10)
      }

      Row({ space: 10 }) {
        Button(this.s().fileDecline)
          .layoutWeight(1)
          .height(38)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().label)
          .backgroundColor(this.c().accentTint)
          .borderRadius(19)
          .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.onDecline(this.offer); })

        Button(this.s().fileAccept)
          .layoutWeight(1)
          .height(38)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().onPrimary)
          .backgroundColor(this.c().accent)
          .borderRadius(19)
          .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.onAccept(this.offer); })
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(surfaceBannerBg(this.c(), this.liveGlass))
    .backgroundBlurStyle(this.liveGlass ? BlurStyle.COMPONENT_REGULAR : BlurStyle.NONE, {
      colorMode: this.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT,
    })
    .borderRadius(18)
    .border({ width: 0.75, color: this.c().rimHi })
    .shadow({ radius: RcShadow.floatingRadius, color: this.c().shadowStrong, offsetY: RcShadow.floatingOffsetY })
    .transition(bannerTransition())
  }
}

@Component
struct TransferProgressItem {
  @Prop job: FileTransferJob = {
    id: '',
    peer: '',
    direction: '',
    state: '',
    done: 0,
    total: 0,
    count: 0,
    doneCount: 0,
    error: '',
    paths: [],
    texts: [],
    textIds: [],
  };
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  @StorageProp('liveGlass') private liveGlass: boolean = true;
  onExportFile: (path: string) => void = () => {};
  onDismissJob: (id: string) => void = () => {};

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private jobLabel(): string {
    const job = this.job;
    const str = this.s();
    if (job.state === 'completed') return str.fileTransferDone;
    if (job.state === 'failed' || job.state === 'canceled') {
      return job.error ? `${str.fileTransferFailed}: ${job.error}` : str.fileTransferFailed;
    }
    const dir = job.direction === 'send' ? str.fileTransferSending : job.direction === 'receive' ?
      str.fileTransferReceiving : (this.isEn ? 'Transferring' : '传输中');
    if (job.total > 0) {
      return `${dir} · ${formatBytes(job.done)} / ${formatBytes(job.total)}`;
    }
    return dir;
  }

  private jobPercent(): number {
    const job = this.job;
    if (job.state === 'completed') return 100;
    if (job.total <= 0) return 0;
    return Math.min(100, Math.max(0, Math.round((job.done * 100) / job.total)));
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(this.jobLabel())
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.job.state === 'failed' ? this.c().redText : this.c().label)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.job.paths.length === 1) {
          Button(this.s().fileExportSave)
            .height(28)
            .constraintSize({ minWidth: 44 })
            .fontSize(12)
            .fontColor(this.c().onPrimary)
            .backgroundColor(this.c().accent)
            .borderRadius(14)
            .padding({ left: 10, right: 10 })
            .responseRegion({ x: 0, y: -8, width: '100%', height: 44 })
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => { this.onExportFile(this.job.paths[0]); })
        }

        if (this.job.state === 'completed' || this.job.state === 'failed' || this.job.state === 'canceled') {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(12)
              .fontColor([this.c().label2])
          }
          .width(24)
          .height(24)
          .backgroundColor(this.c().accentTint)
          .responseRegion({ x: -10, y: -10, width: 44, height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.onDismissJob(this.job.id); })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.job.paths.length > 1) {
        Scroll() {
          Column({ space: 6 }) {
            ForEach(this.job.paths, (path: string) => {
              Button(`${this.s().fileExportSave} · ${path.slice(path.lastIndexOf('/') + 1)}`)
                .width('100%')
                .height(38)
                .fontSize(13)
                .fontColor(this.c().accent)
                .backgroundColor(this.c().accentTint)
                .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => { this.onExportFile(path); })
            }, (path: string) => path)
          }
        }.width('100%').constraintSize({ maxHeight: 150 })
      }
      if (this.job.state !== 'completed' && this.job.state !== 'failed' && this.job.state !== 'canceled') {
        Progress({ value: this.jobPercent(), total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(4)
          .color(this.c().green)
          .backgroundColor(this.c().segTrack)
      }
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 10, bottom: 10 })
    .backgroundColor(surfaceBannerBg(this.c(), this.liveGlass))
    .backgroundBlurStyle(this.liveGlass ? BlurStyle.COMPONENT_REGULAR : BlurStyle.NONE, {
      colorMode: this.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT,
    })
    .borderRadius(14)
    .border({ width: 0.75, color: this.c().rimHi })
    .shadow({ radius: RcShadow.cardRadius, color: this.c().shadowColor, offsetY: RcShadow.cardOffsetY })
    .transition(bannerTransition())
  }
}

@Component
export struct TransferProgressList {
  @Prop jobs: FileTransferJob[] = [];
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  onExportFile: (path: string) => void = () => {};
  onDismissJob: (id: string) => void = () => {};

  build() {
    Column({ space: 8 }) {
      ForEach(this.jobs, (job: FileTransferJob) => {
        TransferProgressItem({
          job: job,
          isDark: this.isDark,
          isEn: this.isEn,
          onExportFile: (path: string) => { this.onExportFile(path); },
          onDismissJob: (id: string) => { this.onDismissJob(id); },
        })
      }, (job: FileTransferJob) => job.id)
    }
    .width('100%')
  }
}

@Component
export struct ReceivedTextBanner {
  @Prop item: ReceivedTextItem = {
    id: '',
    peer: '',
    peerName: '',
    text: '',
    receivedAtMs: 0,
  };
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  @StorageProp('liveGlass') private liveGlass: boolean = true;
  onCopied: () => void = () => {};
  onDismiss: () => void = () => {};

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(`${this.s().fileReceivedTextTitle} · ${this.item.peerName}`)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().greenText)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Button(this.s().copied === 'Copied' ? 'Copy' : '复制')
          .height(28)
          .constraintSize({ minWidth: 44 })
          .fontSize(12)
          .fontColor(this.c().onPrimary)
          .backgroundColor(this.c().accent)
          .borderRadius(14)
          .padding({ left: 10, right: 10 })
          .responseRegion({ x: 0, y: -8, width: '100%', height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => {
            copyPlainText(this.item.text).then((ok: boolean) => {
              if (ok) this.onCopied();
            });
          })

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.c().label2])
        }
        .width(24)
        .height(24)
        .backgroundColor(this.c().accentTint)
        .responseRegion({ x: -10, y: -10, width: 44, height: 44 })
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => { this.onDismiss(); })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.item.text)
        .fontSize(13.5)
        .fontColor(this.c().label)
        .maxLines(4)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .padding(12)
    .backgroundColor(surfaceBannerBg(this.c(), this.liveGlass))
    .backgroundBlurStyle(this.liveGlass ? BlurStyle.COMPONENT_REGULAR : BlurStyle.NONE, {
      colorMode: this.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT,
    })
    .borderRadius(RcRadius.banner)
    .border({ width: 0.75, color: this.c().rimHi })
    .shadow({ radius: RcShadow.floatingRadius, color: this.c().shadowStrong, offsetY: RcShadow.floatingOffsetY })
    .transition(bannerTransition())
  }
}

@Component
export struct SendTextSheet {
  @Prop targetName: string = '';
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  onSend: (text: string) => boolean = () => false;
  onDismiss: () => void = () => {};

  @State private draft: string = '';
  @State private failed: boolean = false;

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row() {
          Text(`${this.s().fileSendTitle}${this.targetName}`)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.c().label)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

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
          .onClick(() => { this.onDismiss(); })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        TextArea({ text: this.draft, placeholder: this.s().fileSendTextPlaceholder })
          .width('100%')
          .height(120)
          .fontSize(14.5)
          .fontColor(this.c().label)
          .placeholderColor(this.c().label3)
          .caretColor(this.c().accent)
          .backgroundColor(this.c().bgField)
          .borderRadius(14)
          .padding(12)
          .onChange((val: string) => { this.draft = val; this.failed = false; })

        if (this.failed) {
          Text(this.isEn ? 'Could not queue text. Check the connection and retry.' : '未能加入传输队列，请检查连接后重试。')
            .fontSize(13).fontColor(this.c().redText)
        } else if (this.draft.trim() && !validTransferText(this.draft)) {
          Text(this.isEn ? 'Use valid text up to 64 KiB in UTF-8.' : '请输入有效文本，UTF-8 编码后不超过 64 KiB。')
            .fontSize(13).fontColor(this.c().redText)
        }

        Row({ space: 10 }) {
          Button(this.s().cancel)
            .layoutWeight(1)
            .height(44)
            .fontSize(14.5)
            .fontColor(this.c().label)
            .backgroundColor(this.c().accentTint)
            .borderRadius(22)
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => { this.onDismiss(); })

          Button(this.s().fileSendBtn)
            .layoutWeight(1)
            .height(44)
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c().onPrimary)
            .backgroundColor(this.c().accent)
            .borderRadius(22)
            .hoverEffect(HoverEffect.Highlight)
            .enabled(validTransferText(this.draft))
            .onClick(() => {
              if (validTransferText(this.draft)) {
                if (!this.onSend(this.draft)) { this.failed = true; return; }
                this.draft = '';
                this.onDismiss();
              }
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 18 })
    }
    .width('100%')
    .scrollBar(BarState.Off)
  }
}
