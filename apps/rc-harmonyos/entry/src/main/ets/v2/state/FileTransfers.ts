export const TRANSFER_CACHE_DIR: string = 'file_transfer';
export const MAX_TRANSFER_TEXT_BYTES: number = 65536;
export const MAX_TRANSFER_FILE_NAME_LEN: number = 120;

export type TransferDirection = 'Send' | 'Receive';

export type TransferPhase =
  | 'Preparing'
  | 'Transferring'
  | 'Reconnecting'
  | 'Completed'
  | 'Cancelled'
  | 'Failed';

export interface TransferJobSnapshot {
  readonly jobId: string;
  readonly peerId: string;
  readonly direction: TransferDirection;
  readonly phase: TransferPhase;
  readonly title: string;
  readonly filesDone: number;
  readonly filesTotal: number;
  readonly bytesDone: number;
  readonly bytesTotal: number;
  readonly speedBps: number;
  readonly etaSecs: number | null;
  readonly savedFilePaths?: string[];
  readonly primarySavedPath: string | null;
  readonly savedDir: string | null;
  readonly errorMessage: string | null;
  readonly canRetry: boolean;
  readonly canCancel: boolean;
  readonly updatedAtMs: number;
  readonly progressLine: string;
}

export interface ParsedFilePendingPayload {
  readonly peer: string;
  readonly text: string;
  readonly updatedAtMs: number;
}

type JsonRecord = Record<string, Object | null | undefined>;

function asRecord(val: Object | null | undefined): JsonRecord | null {
  if (val === null || val === undefined || typeof val !== 'object' || Array.isArray(val)) {
    return null;
  }
  return val as JsonRecord;
}

function readString(obj: JsonRecord, key: string, fallback: string = ''): string {
  const v: Object | null | undefined = obj[key];
  return typeof v === 'string' ? v : fallback;
}

function readNumber(obj: JsonRecord, key: string, fallback: number = 0): number {
  const v: Object | null | undefined = obj[key];
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  return fallback;
}

function readBool(obj: JsonRecord, key: string, fallback: boolean = false): boolean {
  const v: Object | null | undefined = obj[key];
  return typeof v === 'boolean' ? v : fallback;
}

function readOptionalString(obj: JsonRecord, key: string): string | null {
  const v: Object | null | undefined = obj[key];
  return typeof v === 'string' && v.length > 0 ? v : null;
}

function readOptionalNumber(obj: JsonRecord, key: string): number | null {
  const v: Object | null | undefined = obj[key];
  return typeof v === 'number' && Number.isFinite(v) ? Math.trunc(v) : null;
}

function parseTransferPhase(raw: string): TransferPhase {
  switch (raw) {
    case 'Preparing':
    case 'Transferring':
    case 'Reconnecting':
    case 'Completed':
    case 'Cancelled':
    case 'Failed':
      return raw;
    default:
      return 'Failed';
  }
}

export function parseFilePendingPayload(rawJson: string): ParsedFilePendingPayload | null {
  if (rawJson.trim().length === 0) {
    return null;
  }
  let parsed: Object | null = null;
  try {
    parsed = JSON.parse(rawJson) as Object | null;
  } catch {
    return null;
  }
  const obj: JsonRecord | null = asRecord(parsed);
  if (obj === null) {
    return null;
  }
  const kind: string = readString(obj, 'type', '');
  if (kind.length > 0 && kind !== 'text') {
    return null;
  }
  const peer: string = readString(obj, 'peer', '');
  const text: string = readString(obj, 'text', '');
  if (peer.length === 0 || text.length === 0) {
    return null;
  }
  return {
    peer,
    text,
    updatedAtMs: Math.trunc(readNumber(obj, 'updated_at_ms', 0)),
  };
}

export function parseFileTransfersPayload(rawJson: string): TransferJobSnapshot[] | null {
  if (rawJson.trim().length === 0) {
    return null;
  }
  let parsed: Object | null = null;
  try {
    parsed = JSON.parse(rawJson) as Object | null;
  } catch {
    return null;
  }
  if (!Array.isArray(parsed)) {
    return null;
  }
  const rawJobs: Array<Object | null | undefined> = parsed as Array<Object | null | undefined>;
  const jobs: TransferJobSnapshot[] = [];
  for (let i = 0; i < rawJobs.length; i++) {
    const j: JsonRecord | null = asRecord(rawJobs[i]);
    if (j === null) {
      continue;
    }
    const jobId: string = readString(j, 'job_id', '');
    if (jobId.length === 0) {
      continue;
    }
    jobs.push({
      jobId,
      peerId: readString(j, 'peer_id', ''),
      direction: readString(j, 'direction', 'Receive') === 'Send' ? 'Send' : 'Receive',
      phase: parseTransferPhase(readString(j, 'phase', 'Failed')),
      title: readString(j, 'title', ''),
      filesDone: Math.trunc(readNumber(j, 'files_done', 0)),
      filesTotal: Math.trunc(readNumber(j, 'files_total', 0)),
      bytesDone: Math.max(0, readNumber(j, 'bytes_done', 0)),
      bytesTotal: Math.max(0, readNumber(j, 'bytes_total', 0)),
      speedBps: Math.max(0, readNumber(j, 'speed_bps', 0)),
      etaSecs: readOptionalNumber(j, 'eta_secs'),
      savedFilePaths: j['saved_file_paths'] as string[] | undefined,
      primarySavedPath: readOptionalString(j, 'primary_saved_path'),
      savedDir: readOptionalString(j, 'saved_dir'),
      errorMessage: readOptionalString(j, 'error_message'),
      canRetry: readBool(j, 'can_retry', false),
      canCancel: readBool(j, 'can_cancel', false),
      updatedAtMs: Math.trunc(readNumber(j, 'updated_at_ms', 0)),
      progressLine: readString(j, 'progress_line', ''),
    });
  }
  return jobs;
}

export interface TransferCacheFs {
  join(base: string, name: string): string;
  normalize(path: string): string;
  isDirectory(path: string): boolean;
  listNames(dir: string): string[];
  deleteRecursive(path: string): boolean;
}

export interface TransferNotificationContent {
  readonly title: string;
  readonly text: string;
}

export function isTransferActive(phase: TransferPhase): boolean {
  return phase === 'Preparing' || phase === 'Transferring' || phase === 'Reconnecting';
}

export function transferProgressPercent(job: TransferJobSnapshot): number {
  if (job.phase === 'Completed') {
    return 100;
  }
  if (job.bytesTotal > 0) {
    return Math.max(0, Math.min(100, Math.round((job.bytesDone / job.bytesTotal) * 100)));
  }
  if (job.filesTotal > 0) {
    return Math.max(0, Math.min(100, Math.round((job.filesDone / job.filesTotal) * 100)));
  }
  return 0;
}

/**
 * Builds concise notification title + text from Rust's active transfer snapshots,
 * delegating progress formatting to Rust's `progressLine`.
 */
export function activeTransferNotification(
  jobs: ReadonlyArray<TransferJobSnapshot>,
): TransferNotificationContent | null {
  const active: TransferJobSnapshot[] = [];
  for (let i = 0; i < jobs.length; i++) {
    if (isTransferActive(jobs[i].phase)) {
      active.push(jobs[i]);
    }
  }
  if (active.length === 0) {
    return null;
  }
  const lead: TransferJobSnapshot = active[0];
  const title: string = active.length === 1
    ? (lead.title.length > 0 ? lead.title : 'File transfer')
    : `${lead.title.length > 0 ? lead.title : 'File transfer'} (+${active.length - 1})`;
  const text: string = lead.progressLine.length > 0 ? lead.progressLine : lead.phase;
  return { title, text };
}

/**
 * Removes stale staged entries under `<cacheDir>/file_transfer` while leaving
 * any paths in `activePaths` and sibling directories under `cacheDir` untouched.
 */
export function clearTransferCache(
  cacheDir: string,
  activePaths: ReadonlySet<string>,
  fs: TransferCacheFs,
): void {
  const transferDir: string = fs.join(cacheDir, TRANSFER_CACHE_DIR);
  if (!fs.isDirectory(transferDir)) {
    return;
  }
  const normalizedActive: Set<string> = new Set<string>();
  activePaths.forEach((p: string): void => {
    normalizedActive.add(fs.normalize(p));
  });
  const names: string[] = fs.listNames(transferDir);
  for (let i = 0; i < names.length; i++) {
    const child: string = fs.normalize(fs.join(transferDir, names[i]));
    if (!normalizedActive.has(child)) {
      fs.deleteRecursive(child);
    }
  }
}

/**
 * Validates transfer text using UTF-8 byte length (<= 65536 bytes), rejecting empty/whitespace,
 * NUL bytes, and unpaired UTF-16 surrogates.
 */
export function validTransferText(text: string): boolean {
  if (text.trim().length === 0) {
    return false;
  }
  let utf8Bytes: number = 0;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code === 0) {
      return false;
    }
    if (code >= 0xd800 && code <= 0xdbff) {
      if (i + 1 >= text.length) {
        return false;
      }
      const next: number = text.charCodeAt(i + 1);
      if (next < 0xdc00 || next > 0xdfff) {
        return false;
      }
      utf8Bytes += 4;
      i += 1;
    } else if (code >= 0xdc00 && code <= 0xdfff) {
      return false;
    } else if (code < 0x80) {
      utf8Bytes += 1;
    } else if (code < 0x800) {
      utf8Bytes += 2;
    } else {
      utf8Bytes += 3;
    }
    if (utf8Bytes > MAX_TRANSFER_TEXT_BYTES) {
      return false;
    }
  }
  return utf8Bytes > 0 && utf8Bytes <= MAX_TRANSFER_TEXT_BYTES;
}

function isValidPort(portText: string): boolean {
  if (portText.length === 0 || portText.length > 5) {
    return false;
  }
  for (let i = 0; i < portText.length; i++) {
    const c: number = portText.charCodeAt(i);
    if (c < 0x30 || c > 0x39) {
      return false;
    }
  }
  const port: number = Number(portText);
  return port >= 1 && port <= 65535;
}

function isValidIpv6Literal(inner: string): boolean {
  if (inner.length === 0) {
    return false;
  }
  let hasColon: boolean = false;
  for (let i = 0; i < inner.length; i++) {
    const ch: string = inner.charAt(i);
    if (ch === ':') {
      hasColon = true;
    } else if (
      !(ch >= '0' && ch <= '9') &&
      !(ch >= 'a' && ch <= 'f') &&
      !(ch >= 'A' && ch <= 'F') &&
      ch !== '.'
    ) {
      return false;
    }
  }
  return hasColon;
}

/**
 * Returns true only when `text` is a single complete http:// or https:// web link
 * with a valid host, optional valid port (1..65535), no userinfo (`@`), and no whitespace
 * or backslashes.
 */
export function isWebLink(text: string): boolean {
  if (text.length === 0) {
    return false;
  }
  for (let i = 0; i < text.length; i++) {
    const c: number = text.charCodeAt(i);
    if (c <= 0x20 || c === 0x7f || c === 0x5c) {
      return false;
    }
  }
  const lower: string = text.toLowerCase();
  let restStart: number = 0;
  if (lower.startsWith('https://')) {
    restStart = 8;
  } else if (lower.startsWith('http://')) {
    restStart = 7;
  } else {
    return false;
  }
  const rest: string = text.slice(restStart);
  if (rest.length === 0) {
    return false;
  }

  let authEnd: number = rest.length;
  for (let i = 0; i < rest.length; i++) {
    const ch: string = rest.charAt(i);
    if (ch === '/' || ch === '?' || ch === '#') {
      authEnd = i;
      break;
    }
  }
  const authority: string = rest.slice(0, authEnd);
  if (authority.length === 0 || authority.indexOf('@') >= 0) {
    return false;
  }

  let host: string = '';
  let port: string | null = null;
  if (authority.startsWith('[')) {
    const closeIdx: number = authority.indexOf(']');
    if (closeIdx <= 1) {
      return false;
    }
    const ipv6Inner: string = authority.slice(1, closeIdx);
    if (!isValidIpv6Literal(ipv6Inner)) {
      return false;
    }
    host = ipv6Inner;
    const tail: string = authority.slice(closeIdx + 1);
    if (tail.length > 0) {
      if (!tail.startsWith(':')) {
        return false;
      }
      port = tail.slice(1);
    }
  } else {
    const colonIdx: number = authority.indexOf(':');
    if (colonIdx >= 0) {
      if (authority.indexOf(':', colonIdx + 1) >= 0) {
        return false;
      }
      host = authority.slice(0, colonIdx);
      port = authority.slice(colonIdx + 1);
    } else {
      host = authority;
    }
    if (host.length === 0 || host.startsWith('.') || host.endsWith('.') || host.indexOf('..') >= 0) {
      return false;
    }
  }

  if (port !== null && !isValidPort(port)) {
    return false;
  }
  return host.length > 0;
}

/**
 * Resolves shared text from a share intent/want.
 * Prefers file streams when `hasStreams` is true (returning null), and otherwise
 * falls back from `extraText` to `clipText` when valid.
 */
export function sharedText(
  action: string,
  hasStreams: boolean,
  extraText: string | null,
  clipText: string | null,
): string | null {
  if (action !== 'android.intent.action.SEND' && action !== 'ohos.want.action.sendData' && action !== 'send') {
    return null;
  }
  if (hasStreams) {
    return null;
  }
  if (extraText !== null && validTransferText(extraText)) {
    return extraText;
  }
  if (clipText !== null && validTransferText(clipText)) {
    return clipText;
  }
  return null;
}

/**
 * Sanitizes an incoming or outgoing display file name while preserving its extension
 * and capping the total length to `MAX_TRANSFER_FILE_NAME_LEN`.
 */
export function transferFileName(rawName: string | null, fallbackBase: string = 'file'): string {
  if (rawName === null || rawName.trim().length === 0) {
    return fallbackBase;
  }
  const slashIdx: number = Math.max(rawName.lastIndexOf('/'), rawName.lastIndexOf('\\'));
  const baseSegment: string = slashIdx >= 0 ? rawName.slice(slashIdx + 1) : rawName;

  let cleaned: string = '';
  for (let i = 0; i < baseSegment.length; i++) {
    const c: number = baseSegment.charCodeAt(i);
    const ch: string = baseSegment.charAt(i);
    if (
      c < 0x20 ||
      c === 0x7f ||
      ch === ':' ||
      ch === '*' ||
      ch === '?' ||
      ch === '"' ||
      ch === '<' ||
      ch === '>' ||
      ch === '|'
    ) {
      cleaned += '_';
    } else {
      cleaned += ch;
    }
  }
  cleaned = cleaned.trim().replace(/^\.+/, '').replace(/\.+$/, '');
  if (cleaned.length === 0) {
    return fallbackBase;
  }
  if (cleaned.length <= MAX_TRANSFER_FILE_NAME_LEN) {
    return cleaned;
  }

  const dotIdx: number = cleaned.lastIndexOf('.');
  if (dotIdx > 0 && dotIdx < cleaned.length - 1) {
    const ext: string = cleaned.slice(dotIdx);
    if (ext.length < MAX_TRANSFER_FILE_NAME_LEN) {
      const maxStem: number = MAX_TRANSFER_FILE_NAME_LEN - ext.length;
      const stem: string = cleaned.slice(0, maxStem).replace(/\.+$/, '');
      if (stem.length > 0) {
        return stem + ext;
      }
    }
  }
  return cleaned.slice(0, MAX_TRANSFER_FILE_NAME_LEN);
}

/**
 * Resolves a MIME type from a file name extension (case-insensitive).
 */
export function fileMime(name: string): string {
  const dotIdx: number = name.lastIndexOf('.');
  if (dotIdx < 0 || dotIdx === name.length - 1) {
    return 'application/octet-stream';
  }
  const ext: string = name.slice(dotIdx + 1).toLowerCase();
  switch (ext) {
    case 'apk':
      return 'application/vnd.android.package-archive';
    case 'hap':
      return 'application/vnd.harmonyos.hap';
    case 'pdf':
      return 'application/pdf';
    case 'png':
      return 'image/png';
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'webp':
      return 'image/webp';
    case 'gif':
      return 'image/gif';
    case 'svg':
      return 'image/svg+xml';
    case 'txt':
    case 'log':
    case 'md':
      return 'text/plain';
    case 'json':
      return 'application/json';
    case 'zip':
      return 'application/zip';
    case 'mp4':
      return 'video/mp4';
    case 'mp3':
      return 'audio/mpeg';
    default:
      return 'application/octet-stream';
  }
}
