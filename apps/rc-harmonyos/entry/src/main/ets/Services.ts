import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { connection } from '@kit.NetworkKit';
import { vibrator } from '@kit.SensorServiceKit';
import * as core from 'libentry.so';
import { HapticLevel, UnlockVaultMeta } from './Remote';

// ---- Network Watcher: LAN broadcast/subnet push + networkChanged() ----

function parseIpv4(addr: string): number[] | null {
  const parts = addr.split('.');
  if (parts.length !== 4) return null;
  const nums: number[] = [];
  for (let i = 0; i < 4; i++) {
    const n = Number(parts[i]);
    if (!Number.isInteger(n) || n < 0 || n > 255) return null;
    nums.push(n);
  }
  return nums;
}

function ipv4Broadcast(ip: number[], prefixLen: number): string {
  const bits = Math.min(32, Math.max(0, prefixLen));
  const mask = bits === 0 ? 0 : (~0 << (32 - bits)) >>> 0;
  const ipNum = (((ip[0] << 24) | (ip[1] << 16) | (ip[2] << 8) | ip[3]) >>> 0);
  const bcast = (ipNum | (~mask >>> 0)) >>> 0;
  return `${(bcast >>> 24) & 255}.${(bcast >>> 16) & 255}.${(bcast >>> 8) & 255}.${bcast & 255}`;
}

export class NetworkWatcher {
  private netCon: connection.NetConnection | null = null;
  private started: boolean = false;
  private lastSignature: string = '';

  start(): void {
    if (this.started) return;
    this.started = true;
    this.refreshNetworkInfo(false);
    try {
      const con = connection.createNetConnection();
      this.netCon = con;
      con.on('netAvailable', () => { this.refreshNetworkInfo(true); });
      con.on('netLost', () => { this.refreshNetworkInfo(true); });
      con.on('netConnectionPropertiesChange', () => { this.refreshNetworkInfo(true); });
      con.register(() => {});
    } catch {
      // Ignore if NetConnection is unavailable on simulator
    }
  }

  stop(): void {
    this.started = false;
    if (this.netCon) {
      try {
        this.netCon.unregister(() => {});
      } catch {
        // Ignore cleanup errors
      }
      this.netCon = null;
    }
  }

  async refreshNetworkInfo(notifyEngine: boolean): Promise<void> {
    try {
      const net = await connection.getDefaultNet();
      if (!net || net.netId === 0) {
        core.setBroadcasts('');
        core.setLocalSubnets('');
        if (notifyEngine) core.networkChanged();
        return;
      }
      const props = await connection.getConnectionProperties(net);
      const addrs = props.linkAddresses || [];
      const bcasts: string[] = [];
      const subnets: string[] = [];
      for (let i = 0; i < addrs.length; i++) {
        const addr = addrs[i].address?.address || '';
        const prefix = addrs[i].prefixLength || 24;
        const ip = parseIpv4(addr);
        if (!ip || ip[0] === 127) continue;
        const bcast = ipv4Broadcast(ip, prefix);
        if (!bcasts.includes(bcast)) bcasts.push(bcast);
        const cidr = `${addr}/${prefix}`;
        if (!subnets.includes(cidr)) subnets.push(cidr);
      }
      const sig = `${bcasts.join(',')}|${subnets.join(',')}`;
      core.setBroadcasts(bcasts.join(','));
      core.setLocalSubnets(subnets.join(','));
      if (notifyEngine && sig !== this.lastSignature) {
        this.lastSignature = sig;
        core.networkChanged();
      } else {
        this.lastSignature = sig;
      }
    } catch {
      // Fallback safely
    }
  }
}

// ---- Haptic Feedback ----

export function triggerHaptic(level: HapticLevel, heavy: boolean = false): void {
  if (level === 'off') return;
  let duration = 12;
  if (level === 'light') duration = heavy ? 16 : 8;
  else if (level === 'medium') duration = heavy ? 28 : 14;
  else if (level === 'strong') duration = heavy ? 42 : 24;
  try {
    vibrator.startVibration(
      { type: 'time', duration: duration },
      { id: 0, usage: 'touch' }
    ).catch(() => {});
  } catch {
    // Ignore on devices without vibrator
  }
}

// ---- Unlock Credential Vault ----

export interface UnlockVaultEntry {
  hostId: string;
  secret: string;
  isPin: boolean;
  autoUnlock: boolean;
  updatedAt: number;
}

const VAULT_STORE = 'rc_unlock_vault';
const VAULT_KEY = 'entries_v1';

export class UnlockVault {
  private static loadRaw(context: common.Context): Record<string, UnlockVaultEntry> {
    try {
      const store = preferences.getPreferencesSync(context, { name: VAULT_STORE });
      const raw = store.getSync(VAULT_KEY, '') as string;
      if (!raw) return {};
      return JSON.parse(raw) as Record<string, UnlockVaultEntry>;
    } catch {
      return {};
    }
  }

  private static saveRaw(context: common.Context, data: Record<string, UnlockVaultEntry>): boolean {
    try {
      const store = preferences.getPreferencesSync(context, { name: VAULT_STORE });
      store.putSync(VAULT_KEY, JSON.stringify(data));
      store.flush().catch(() => {});
      return true;
    } catch {
      return false;
    }
  }

  static save(context: common.Context, hostId: string, secret: string, isPin: boolean, autoUnlock: boolean): boolean {
    if (!hostId || !secret) return false;
    const all = UnlockVault.loadRaw(context);
    all[hostId] = {
      hostId: hostId,
      secret: secret,
      isPin: isPin,
      autoUnlock: autoUnlock,
      updatedAt: Date.now(),
    };
    return UnlockVault.saveRaw(context, all);
  }

  static get(context: common.Context, hostId: string): UnlockVaultEntry | null {
    const all = UnlockVault.loadRaw(context);
    return all[hostId] || null;
  }

  static setAuto(context: common.Context, hostId: string, autoUnlock: boolean): boolean {
    const all = UnlockVault.loadRaw(context);
    const entry = all[hostId];
    if (!entry) return false;
    entry.autoUnlock = autoUnlock;
    entry.updatedAt = Date.now();
    return UnlockVault.saveRaw(context, all);
  }

  static remove(context: common.Context, hostId: string): boolean {
    const all = UnlockVault.loadRaw(context);
    if (!all[hostId]) return true;
    delete all[hostId];
    return UnlockVault.saveRaw(context, all);
  }

  static listMeta(context: common.Context): UnlockVaultMeta[] {
    const all = UnlockVault.loadRaw(context);
    const keys = Object.keys(all);
    const out: UnlockVaultMeta[] = [];
    for (let i = 0; i < keys.length; i++) {
      const e = all[keys[i]];
      if (!e) continue;
      out.push({
        hostId: e.hostId,
        isPin: e.isPin,
        autoUnlock: e.autoUnlock,
        updatedAt: e.updatedAt,
      });
    }
    return out;
  }
}

// ---- Bidirectional Clipboard Helpers ----

export async function readLocalClipboardText(): Promise<string> {
  try {
    const pb = pasteboard.getSystemPasteboard();
    if (!pb.hasDataSync()) return '';
    const data = await pb.getData();
    const text = data.getPrimaryText();
    return text || '';
  } catch {
    return '';
  }
}

export async function writeLocalClipboardText(text: string): Promise<boolean> {
  if (!text) return false;
  try {
    const pb = pasteboard.getSystemPasteboard();
    await pb.setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text));
    return true;
  } catch {
    return false;
  }
}

export async function writeLocalClipboardPng(png: ArrayBuffer): Promise<boolean> {
  if (!png || png.byteLength === 0) return false;
  let src: image.ImageSource | null = null;
  try {
    src = image.createImageSource(png);
    const pm = await src.createPixelMap();
    const pb = pasteboard.getSystemPasteboard();
    await pb.setData(pasteboard.createData(pasteboard.MIMETYPE_PIXELMAP, pm));
    return true;
  } catch {
    return false;
  } finally {
    if (src) {
      src.release().catch(() => {});
    }
  }
}

export async function decodePngPixelMap(png: ArrayBuffer): Promise<image.PixelMap | null> {
  if (!png || png.byteLength === 0) return null;
  let src: image.ImageSource | null = null;
  try {
    src = image.createImageSource(png);
    return await src.createPixelMap();
  } catch {
    return null;
  } finally {
    if (src) {
      src.release().catch(() => {});
    }
  }
}

export async function decodeRgbaPixelMap(rgba: ArrayBuffer, width: number, height: number): Promise<image.PixelMap | null> {
  if (!rgba || width <= 0 || height <= 0) return null;
  try {
    const opts: image.InitializationOptions = {
      editable: false,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      size: { width: width, height: height },
    };
    return await image.createPixelMap(rgba, opts);
  } catch {
    return null;
  }
}

// ---- File Transfer Staging & Pickers ----

function makeJobId(): string {
  const ts = Date.now().toString(16);
  const rand = Math.floor(Math.random() * 0xffffffff).toString(16).padStart(8, '0');
  return `${ts}${rand}`;
}

function safeFileNameFromUri(uri: string, idx: number): string {
  const decoded = decodeURIComponent(uri);
  const slash = decoded.lastIndexOf('/');
  const base = slash >= 0 ? decoded.slice(slash + 1) : decoded;
  const cleaned = base.replace(/[\\/:*?"<>|]/g, '_').trim();
  return cleaned.length > 0 ? cleaned : `file_${idx + 1}`;
}

function ensureDir(path: string): void {
  try {
    if (!fileIo.accessSync(path)) {
      fileIo.mkdirSync(path, true);
    }
  } catch {
    try {
      fileIo.mkdirSync(path, true);
    } catch {
      // Directory may already exist
    }
  }
}

async function copyUriToFile(srcUri: string, dstPath: string): Promise<boolean> {
  let srcFile: fileIo.File | null = null;
  let dstFile: fileIo.File | null = null;
  try {
    srcFile = await fileIo.open(srcUri, fileIo.OpenMode.READ_ONLY);
    dstFile = await fileIo.open(dstPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    const buf = new ArrayBuffer(256 * 1024);
    let offset = 0;
    while (true) {
      const readLen = await fileIo.read(srcFile.fd, buf);
      if (readLen <= 0) break;
      await fileIo.write(dstFile.fd, buf, { offset: offset, length: readLen });
      offset += readLen;
    }
    return true;
  } catch {
    return false;
  } finally {
    if (srcFile) {
      try { await fileIo.close(srcFile); } catch {}
    }
    if (dstFile) {
      try { await fileIo.close(dstFile); } catch {}
    }
  }
}

export async function pickAndSendDocuments(context: common.Context, peerId: string): Promise<boolean> {
  try {
    const docPicker = new picker.DocumentViewPicker(context);
    const opts = new picker.DocumentSelectOptions();
    opts.maxSelectNumber = 20;
    const uris = await docPicker.select(opts);
    if (!uris || uris.length === 0) return false;
    return await stageAndSendUris(context, peerId, uris);
  } catch {
    return false;
  }
}

export async function pickAndSendPhotos(context: common.Context, peerId: string): Promise<boolean> {
  try {
    const photoPicker = new photoAccessHelper.PhotoViewPicker();
    const opts = new photoAccessHelper.PhotoSelectOptions();
    opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_VIDEO_TYPE;
    opts.maxSelectNumber = 20;
    const res = await photoPicker.select(opts);
    const uris = res.photoUris || [];
    if (uris.length === 0) return false;
    return await stageAndSendUris(context, peerId, uris);
  } catch {
    return false;
  }
}

async function stageAndSendUris(context: common.Context, peerId: string, uris: string[]): Promise<boolean> {
  const jobId = makeJobId();
  const stageDir = `${context.cacheDir}/transfer/${jobId}`;
  ensureDir(stageDir);
  const sources: string[] = [];
  for (let i = 0; i < uris.length; i++) {
    const name = safeFileNameFromUri(uris[i], i);
    const dst = `${stageDir}/${i}_${name}`;
    const ok = await copyUriToFile(uris[i], dst);
    if (ok) sources.push(dst);
  }
  if (sources.length === 0) return false;
  const payload = JSON.stringify({
    peer: peerId,
    id: jobId,
    sources: sources,
  });
  return core.sendFiles(payload);
}

export function sendFileTextToPeer(peerId: string, text: string): boolean {
  if (!peerId || !text.trim()) return false;
  const payload = JSON.stringify({
    peer: peerId,
    id: makeJobId(),
    text: text,
  });
  return core.sendFileText(payload);
}

export function acceptPendingFiles(context: common.Context, peerId: string, batch: string, textOnly: boolean): boolean {
  const jobId = makeJobId();
  if (textOnly) {
    const payload = JSON.stringify({
      peer: peerId,
      id: jobId,
      batch: batch,
    });
    return core.pullFiles(payload);
  }
  const destDir = `${context.filesDir}/received/${jobId}`;
  ensureDir(destDir);
  const payload = JSON.stringify({
    peer: peerId,
    id: jobId,
    batch: batch,
    dest: destDir,
  });
  return core.pullFiles(payload);
}

export function declinePendingFiles(peerId: string, batch: string): boolean {
  const payload = JSON.stringify({
    peer: peerId,
    batch: batch,
  });
  return core.declineFiles(payload);
}

export async function exportReceivedFile(context: common.Context, localPath: string): Promise<boolean> {
  try {
    const slash = localPath.lastIndexOf('/');
    const fileName = slash >= 0 ? localPath.slice(slash + 1) : localPath;
    const docPicker = new picker.DocumentViewPicker(context);
    const saveOpts = new picker.DocumentSaveOptions();
    saveOpts.newFileNames = [fileName];
    const uris = await docPicker.save(saveOpts);
    if (!uris || uris.length === 0) return false;
    return await copyUriToFile(localPath, uris[0]);
  } catch {
    return false;
  }
}
