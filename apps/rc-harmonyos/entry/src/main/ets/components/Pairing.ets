import { BusinessError } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import * as core from 'libentry.so';
import { pairingCandidate, PasteResult } from '../Remote';

@Component
export struct Pairing {
  @State private code: string = '';
  @State private busy: boolean = false;
  @State private message: string = '';

  private async scan(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (this.busy || !context) return;
    this.busy = true;
    this.message = '';
    this.code = '';
    try {
      const result = await scanBarcode.startScanForResult(context, {
        scanTypes: [scanCore.ScanType.QR_CODE], enableMultiMode: false, enableAlbum: true
      });
      this.code = pairingCandidate(result.originalValue);
      if (!this.code) this.message = 'Scan a Remote Control connection or relay QR code.';
    } catch (error) {
      if ((error as BusinessError).code !== 1000500002) this.message = 'Scan unavailable. Paste a code instead.';
    } finally {
      this.busy = false;
    }
  }

  private async submit(): Promise<void> {
    if (this.busy) return;
    const candidate = pairingCandidate(this.code);
    if (!candidate) {
      this.message = 'Enter one connection code (rc1…) or relay code (rcr1…).';
      return;
    }
    this.busy = true;
    this.message = 'Checking code…';
    try {
      const result = JSON.parse(await core.paste(candidate)) as PasteResult;
      this.message = result.message || (result.ok ? 'Code accepted.' : 'Code not accepted.');
      if (result.ok) this.code = '';
    } catch {
      this.message = 'Could not check the code. Try again.';
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      Text('Add a device or relay').fontSize(19).fontWeight(FontWeight.Medium).fontColor($r('app.color.primary'))
      TextInput({ text: this.code, placeholder: 'Connection or relay code' })
        .id('pair-code').type(InputType.Password).showPasswordIcon(true).enabled(!this.busy)
        .onChange((value: string) => {
          if (value !== this.code) {
            this.code = value;
            this.message = '';
          }
        })
      Row({ space: 8 }) {
        Button('Scan QR').id('scan-qr').layoutWeight(1).buttonStyle(ButtonStyleMode.NORMAL)
          .enabled(!this.busy).onClick(() => { this.scan(); })
        Button(this.code.trim().startsWith('rcr1') ? 'Add relay' : 'Pair')
          .id('confirm-code').layoutWeight(1).enabled(!this.busy && this.code.length > 0)
          .onClick(() => { this.submit(); })
      }
      if (this.message) {
        Text(this.message).fontSize(15).fontColor($r('app.color.secondary'))
      }
    }
    .alignItems(HorizontalAlign.Start).padding(18).width('100%')
    .backgroundColor($r('app.color.surface')).borderRadius(20)
  }
}
