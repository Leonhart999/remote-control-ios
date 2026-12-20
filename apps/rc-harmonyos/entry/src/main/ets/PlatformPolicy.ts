// The native renderer accepts at most 96 kHz. Use a rate common to all selected outputs.
export function routeRate(rates: number[][]): number {
  if (!rates.length) return 48000;
  for (const rate of [96000, 88200, 48000, 44100]) {
    if (rates.every((r: number[]) => r.includes(rate))) return rate;
  }
  return 48000;
}

export function tableHeight(height: number, width: number, hingeTop: number, hingeWidth: number,
  hingeHeight: number): number {
  if (height < 440 || width < 340 || hingeWidth < width * 0.8 || hingeHeight > height * 0.12 ||
    hingeTop < height * 0.35 || hingeTop > height * 0.65 || height - hingeTop - hingeHeight < 210) return 0;
  return Math.floor(height - hingeTop - hingeHeight);
}

export const GRACE_MS = 180000;

export function needsTransferTask(live: boolean, transfers: boolean, visible: boolean, hiddenMs: number): boolean {
  return (live || transfers) && (visible || (hiddenMs >= 0 && hiddenMs < GRACE_MS));
}

export function transferId(uuid: string): string {
  const hex = uuid.replace(/-/g, '').toLowerCase();
  if (!/^[0-9a-f]{32}$/.test(hex)) throw new Error('Invalid transfer UUID');
  return hex;
}

export interface ShareItem {
  uri?: string;
  content?: string;
}

export function shareFileLabel(uri: string): string {
  try {
    const path = decodeURIComponent(uri.split(/[?#]/)[0]);
    return path.slice(path.lastIndexOf('/') + 1).replace(/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g, '');
  } catch { return ''; }
}

export interface ShareDraft {
  uris: string[];
  text: string;
}

// Ignore embedded destinations; the user always selects a peer inside the app.
export function shareDraft(records: ShareItem[], ownBundle: string): ShareDraft | null {
  if (!records.length || records.length > 20) return null;
  const uris: string[] = [];
  const texts: string[] = [];
  let bytes = 0;
  for (const record of records) {
    if (record.uri) {
      if (record.content && record.content.trim()) return null;
      const uri = record.uri;
      if (uri.length > 4096 || !/^file:\/\/[A-Za-z0-9._-]+\/.+/.test(uri)) return null;
      const authority = uri.split('/')[2].toLowerCase();
      if (authority === ownBundle.toLowerCase() || authority === '.' || authority === '..') return null;
      try {
        const decoded = decodeURIComponent(uri);
        if (decoded.includes('\\') || decoded.includes('\u0000') || decoded.split('/').includes('..')) return null;
      } catch { return null; }
      if (!uris.includes(uri)) uris.push(uri);
    } else if (record.content && record.content.trim() && !record.content.includes('\u0000')) {
      if (record.content.length > 65536) return null;
      try { bytes += encodeURIComponent(record.content).replace(/%../g, '_').length + (texts.length ? 1 : 0); }
      catch { return null; }
      if (bytes > 65536) return null;
      texts.push(record.content);
    } else return null;
  }
  // A single prompt must never enqueue an unreported second operation.
  if (uris.length && texts.length) return null;
  return { uris, text: texts.join('\n') };
}
