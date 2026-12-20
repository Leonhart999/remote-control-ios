import { common } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import * as core from 'libentry.so';
import { pairingCandidate, PasteResult } from './Remote';
import { localizeNativeMessage, RcStrings } from './Strings';

export async function copyPlainText(text: string): Promise<boolean> {
  if (!text) return false;
  try {
    await pasteboard.getSystemPasteboard().setData(
      pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text)
    );
    return true;
  } catch {
    return false;
  }
}

export interface QrScanOutcome {
  cancelled: boolean;
  candidate: string;
  error: string;
}

export async function scanPairingQr(context: common.Context, s: RcStrings): Promise<QrScanOutcome> {
  try {
    const result = await scanBarcode.startScanForResult(context, {
      scanTypes: [scanCore.ScanType.QR_CODE],
      enableMultiMode: false,
      enableAlbum: true,
    });
    const candidate = pairingCandidate(result.originalValue || '');
    if (!candidate) {
      return { cancelled: false, candidate: '', error: s.scanInvalidCode };
    }
    return { cancelled: false, candidate, error: '' };
  } catch (error) {
    if ((error as BusinessError).code === 1000500002) {
      return { cancelled: true, candidate: '', error: '' };
    }
    return { cancelled: false, candidate: '', error: s.scanUnavailable };
  }
}

export interface SubmitCodeOutcome {
  ok: boolean;
  message: string;
}

export async function submitPairingCode(candidate: string, s: RcStrings): Promise<SubmitCodeOutcome> {
  try {
    const raw = await core.paste(candidate);
    const result = JSON.parse(raw) as PasteResult;
    const message = result.message
      ? localizeNativeMessage(s, result.message)
      : (result.ok ? s.pasteAccepted : s.pasteRejected);
    return { ok: result.ok, message };
  } catch {
    return { ok: false, message: s.pasteParseError };
  }
}
