import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { isEasyTierRoomCode, pairingCandidate } from '../Remote';
import { paletteFor, RcColorPalette, RcRadius } from '../Theme';
import { RcStrings, stringsFor } from '../Strings';
import { scanPairingQr, submitPairingCode } from '../UiHelpers';

type FeedbackTone = 'neutral' | 'ok' | 'error';

@Component
export struct AddDeviceSheet {
  @Prop isDark: boolean = false;
  @Prop isEn: boolean = false;
  onDismiss: () => void = () => {};
  onRoomCode: (code: string) => void = () => {};

  @State private code: string = '';
  @State private busy: boolean = false;
  @State private feedback: string = '';
  @State private feedbackTone: FeedbackTone = 'neutral';
  private closeTimer: number = -1;
  private disposed: boolean = false;

  aboutToDisappear(): void {
    this.disposed = true;
    clearTimeout(this.closeTimer);
  }

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private s(): RcStrings {
    return stringsFor(this.isEn);
  }

  private setFeedback(text: string, tone: FeedbackTone = 'neutral'): void {
    this.feedback = text;
    this.feedbackTone = tone;
  }

  private feedbackColor(): string {
    if (this.feedbackTone === 'ok') return this.c().greenText;
    if (this.feedbackTone === 'error') return this.c().redText;
    return this.c().label2;
  }

  private async scanQr(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (this.busy || !context) return;
    this.busy = true;
    this.setFeedback('');
    const outcome = await scanPairingQr(context, this.s());
    if (this.disposed) return;
    this.busy = false;
    if (outcome.cancelled) return;
    if (outcome.error) {
      this.setFeedback(outcome.error, 'error');
      return;
    }
    this.code = outcome.candidate;
    await this.submitCode(outcome.candidate);
  }

  private async pasteFromClipboard(): Promise<void> {
    if (this.busy) return;
    try {
      const board = pasteboard.getSystemPasteboard();
      const data = await board.getData();
      if (this.disposed) return;
      const text = data.getPrimaryText();
      if (text && text.trim().length > 0) {
        this.code = text.trim();
        this.setFeedback('');
      } else {
        this.setFeedback(this.s().pasteEmptyError, 'error');
      }
    } catch (error) {
      if (this.disposed) return;
      const code = (error as BusinessError).code;
      this.setFeedback(code === 201 ? this.s().pastePermissionError : this.s().pasteEmptyError, 'error');
    }
  }

  private async submitCode(explicit?: string): Promise<void> {
    if (this.busy) return;
    const raw = explicit !== undefined ? explicit : this.code;
    if (raw.trim().length === 0) {
      this.setFeedback(this.s().pasteEmptyError, 'error');
      return;
    }
    const candidate = pairingCandidate(raw);
    if (!candidate) {
      this.setFeedback(this.s().pasteRejected, 'error');
      return;
    }
    if (isEasyTierRoomCode(candidate)) {
      this.code = '';
      this.onDismiss();
      this.onRoomCode(candidate);
      return;
    }
    this.busy = true;
    this.setFeedback(this.s().pasteChecking, 'neutral');
    const outcome = await submitPairingCode(candidate, this.s());
    if (this.disposed) return;
    this.busy = false;
    this.setFeedback(outcome.message, outcome.ok ? 'ok' : 'error');
    if (outcome.ok) {
      this.code = '';
      clearTimeout(this.closeTimer);
      this.closeTimer = setTimeout(() => {
        if (!this.disposed) {
          this.onDismiss();
        }
      }, 850);
    }
  }

  @Builder
  qrGlyph() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.qrcode'))
        .fontSize(20)
        .fontColor([this.c().qrTintFg])
    }
    .width(38)
    .height(38)
    .borderRadius(RcRadius.tile)
    .backgroundColor(this.c().qrTintBg)
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Row() {
          Text(this.s().addSheetTitle)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.c().label)
            .layoutWeight(1)

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([this.c().label2])
          }
          .id('close-add-sheet')
          .width(32)
          .height(32)
          .backgroundColor(this.c().accentTint)
          .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => { this.onDismiss(); })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 12 }) {
          this.qrGlyph()
          Column({ space: 3 }) {
            Text(this.s().scanHeroTitle)
              .fontSize(15.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c().label)
            Text(this.s().scanHeroSubtitle)
              .fontSize(12.5)
              .fontColor(this.c().label2)
              .maxLines(2)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(18)
            .constraintSize({ minWidth: 12, minHeight: 12 })
            .fontColor([this.c().label2])
        }
        .id('scan-qr')
        .width('100%')
        .padding({ left: 14, right: 14, top: 14, bottom: 14 })
        .borderRadius(18)
        .linearGradient({
          angle: 135,
          colors: [[this.c().heroBgStart, 0.0], [this.c().heroBgEnd, 1.0]],
        })
        .border({ width: 0.75, color: this.c().heroBorder })
        .hoverEffect(HoverEffect.Highlight)
        .stateStyles({
          normal: {
            .opacity(1.0)
          },
          pressed: {
            .opacity(0.82)
          },
        })
        .onClick(() => { this.scanQr(); })

        Row({ space: 10 }) {
          Divider().strokeWidth(0.5).color(this.c().separator).layoutWeight(1)
          Text(this.s().addSheetOr)
            .fontSize(12)
            .fontColor(this.c().label3)
          Divider().strokeWidth(0.5).color(this.c().separator).layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        TextInput({ text: this.code, placeholder: this.s().pastePlaceholder })
          .id('pair-code')
          .width('100%')
          .height(46)
          .type(InputType.Password)
          .showPasswordIcon(true)
          .fontSize(14)
          .fontFamily('monospace')
          .fontColor(this.c().label)
          .placeholderColor(this.c().label3)
          .caretColor(this.c().accent)
          .backgroundColor(this.c().bgField)
          .borderRadius(14)
          .padding({ left: 14, right: 14 })
          .enabled(!this.busy)
          .onChange((value: string) => {
            if (value !== this.code) {
              this.code = value;
              this.setFeedback('');
            }
          })
          .onSubmit(() => { this.submitCode(); })

        if (this.feedback.length > 0) {
          Text(this.feedback)
            .width('100%')
            .fontSize(13)
            .fontColor(this.feedbackColor())
            .maxLines(3)
        }

        Row({ space: 10 }) {
          Column() {
            PasteButton({ text: PasteDescription.PASTE })
              .width('100%')
              .height(44)
              .fontSize(14.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c().label)
              .backgroundColor(this.c().pasteBtnBg)
              .borderRadius(22)
              .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                if (this.busy) return;
                if (result === PasteButtonOnClickResult.SUCCESS) {
                  this.pasteFromClipboard();
                } else {
                  this.setFeedback(this.s().pastePermissionError, 'error');
                }
              })
          }
          .id('paste-clipboard')
          .layoutWeight(1)
          .borderRadius(22)
          .border({ width: 0.5, color: this.c().chipBorder })
          .enabled(!this.busy)

          Button(this.s().btnAdd)
            .id('confirm-code')
            .layoutWeight(1)
            .height(44)
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c().onPrimary)
            .backgroundColor(this.c().accent)
            .borderRadius(22)
            .hoverEffect(HoverEffect.Highlight)
            .enabled(!this.busy && this.code.trim().length > 0)
            .onClick(() => { this.submitCode(); })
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
