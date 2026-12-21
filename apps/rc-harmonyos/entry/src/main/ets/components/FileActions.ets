import {
  FileTransferJob,
  formatBytes,
  PendingFileOffer,
  ReceivedTextItem,
  validTransferText,
} from '../Remote';
import { RcStrings, stringsFor } from '../Strings';
import { paletteFor, RcColorPalette } from '../Theme';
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
          .height(36)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().label)
          .backgroundColor(this.c().accentTint)
          .borderRadius(18)
          .onClick(() => { this.onDecline(this.offer); })

        Button(this.s().fileAccept)
          .layoutWeight(1)
          .height(36)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c().onPrimary)
          .backgroundColor(this.c().accent)
          .borderRadius(18)
          .onClick(() => { this.onAccept(this.offer); })
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.isDark ? this.c().sheetBg : this.c().bgGrouped)
    .borderRadius(18)
    .border({ width: 0.75, color: this.c().rimHi })
  }
}

@Component
export struct TransferProgressList {
  @Prop jobs: FileTransferJob[] = [];
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  onExportFile: (path: string) => void = () => {};
  onDismissJob: (id: string) => void = () => {};

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private jobLabel(job: FileTransferJob): string {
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

  private jobPercent(job: FileTransferJob): number {
    if (job.state === 'completed') return 100;
    if (job.total <= 0) return 0;
    return Math.min(100, Math.max(0, Math.round((job.done * 100) / job.total)));
  }

  build() {
    Column({ space: 8 }) {
      ForEach(this.jobs, (job: FileTransferJob) => {
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            Text(this.jobLabel(job))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(job.state === 'failed' ? this.c().redText : this.c().label)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            if (job.paths.length === 1) {
              Button(this.s().fileExportSave)
                .height(26)
                .fontSize(12)
                .fontColor(this.c().onPrimary)
                .backgroundColor(this.c().accent)
                .borderRadius(13)
                .padding({ left: 10, right: 10 })
                .onClick(() => { this.onExportFile(job.paths[0]); })
            }

            if (job.state === 'completed' || job.state === 'failed' || job.state === 'canceled') {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(10)
                  .fontColor([this.c().label2])
              }
              .width(22)
              .height(22)
              .backgroundColor(this.c().accentTint)
              .onClick(() => { this.onDismissJob(job.id); })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (job.paths.length > 1) {
            Scroll() {
              Column({ space: 6 }) {
                ForEach(job.paths, (path: string) => {
                  Button(`${this.s().fileExportSave} · ${path.slice(path.lastIndexOf('/') + 1)}`)
                    .width('100%').height(36).fontSize(13).fontColor(this.c().accent)
                    .backgroundColor(this.c().accentTint).onClick(() => { this.onExportFile(path); })
                }, (path: string) => path)
              }
            }.width('100%').constraintSize({ maxHeight: 150 })
          }
          if (job.state !== 'completed' && job.state !== 'failed' && job.state !== 'canceled') {
            Progress({ value: this.jobPercent(job), total: 100, type: ProgressType.Linear })
              .width('100%')
              .height(4)
              .color(this.c().green)
              .backgroundColor(this.c().segTrack)
          }
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 10, bottom: 10 })
        .backgroundColor(this.isDark ? this.c().sheetBg : this.c().bgGrouped)
        .borderRadius(14)
        .border({ width: 0.75, color: this.c().rimHi })
      }, (job: FileTransferJob) => `${job.id}:${job.state}:${job.done}:${job.total}:${job.paths.length}:${job.error}`)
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
          .height(26)
          .fontSize(12)
          .fontColor(this.c().onPrimary)
          .backgroundColor(this.c().accent)
          .borderRadius(13)
          .padding({ left: 10, right: 10 })
          .onClick(() => {
            copyPlainText(this.item.text).then((ok: boolean) => {
              if (ok) this.onCopied();
            });
          })

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(10)
            .fontColor([this.c().label2])
        }
        .width(24)
        .height(24)
        .backgroundColor(this.c().accentTint)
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
    .backgroundColor(this.isDark ? this.c().sheetBg : this.c().bgGrouped)
    .borderRadius(16)
    .border({ width: 0.75, color: this.c().rimHi })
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
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.c().sheetBackdrop)
        .onClick(() => { this.onDismiss(); })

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
          .width(30)
          .height(30)
          .backgroundColor(this.c().accentTint)
          .onClick(() => { this.onDismiss(); })
        }
        .width('100%')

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
            .height(42)
            .fontSize(14.5)
            .fontColor(this.c().label)
            .backgroundColor(this.c().accentTint)
            .borderRadius(21)
            .onClick(() => { this.onDismiss(); })

          Button(this.s().fileSendBtn)
            .layoutWeight(1)
            .height(42)
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c().onPrimary)
            .backgroundColor(this.c().accent)
            .borderRadius(21)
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
      .constraintSize({ maxWidth: 560 })
      .padding({ left: 20, right: 20, top: 18, bottom: 26 })
      .backgroundColor(this.c().sheetBg)
      .borderRadius({ topLeft: 24, topRight: 24 })
      .border({ width: { top: 0.75 }, color: this.c().sheetBorder })
    }
    .width('100%')
    .height('100%')
  }
}
