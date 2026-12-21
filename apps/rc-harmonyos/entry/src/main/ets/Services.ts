import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { shareFileLabel, transferId } from './PlatformPolicy';
import { fileIo, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { connection } from '@kit.NetworkKit';
import { vibrator } from '@kit.SensorServiceKit';
import * as core from 'libentry.so';
import { HapticLevel, validTransferText } from './Remote';
export { EasyTierRoomStore, initSecureCore, UnlockVault, UnlockVaultEntry } from './SecureStorage';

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
  private epoch: number = 0;

  start(): void {
    if (this.started) return;
    this.started = true;
    this.epoch += 1;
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
    this.epoch += 1;
    this.lastSignature = '';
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
    if (!this.started) return;
    const seq = ++this.epoch;
    try {
      const net = await connection.getDefaultNet();
      if (!this.started || seq !== this.epoch) return;
      if (!net || net.netId === 0) {
        const hadNet = this.lastSignature !== '';
        this.lastSignature = '';
        core.setBroadcasts('');
        core.setLocalSubnets('');
        if (notifyEngine && hadNet) core.networkChanged();
        return;
      }
      const props = await connection.getConnectionProperties(net);
      if (!this.started || seq !== this.epoch) return;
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

const presetSupportCache = new Map<string, boolean>();

function isPresetHapticSupported(effectId: string): boolean {
  const cached = presetSupportCache.get(effectId);
  if (cached !== undefined) return cached;
  try {
    const supported = vibrator.isSupportEffectSync(effectId);
    presetSupportCache.set(effectId, supported);
    return supported;
  } catch {
    presetSupportCache.set(effectId, false);
    return false;
  }
}

function triggerTimeHaptic(duration: number): void {
  try {
    vibrator.startVibration(
      { type: 'time', duration: duration },
      { id: 0, usage: 'touch' }
    ).catch(() => {});
  } catch {
    // Ignore on devices without vibrator
  }
}

export function triggerHaptic(level: HapticLevel, heavy: boolean = false): void {
  if (level === 'off') return;
  let duration = 12;
  let effectId: string = vibrator.HapticFeedback.EFFECT_SHARP;
  let intensity = 75;
  if (level === 'light') {
    duration = heavy ? 16 : 8;
    effectId = vibrator.HapticFeedback.EFFECT_SOFT;
    intensity = heavy ? 90 : 60;
  } else if (level === 'medium') {
    duration = heavy ? 28 : 14;
    effectId = heavy ? vibrator.HapticFeedback.EFFECT_HARD : vibrator.HapticFeedback.EFFECT_SHARP;
    intensity = heavy ? 80 : 75;
  } else if (level === 'strong') {
    duration = heavy ? 42 : 24;
    effectId = vibrator.HapticFeedback.EFFECT_HARD;
    intensity = heavy ? 100 : 90;
  }

  if (isPresetHapticSupported(effectId)) {
    try {
      vibrator.startVibration(
        { type: 'preset', effectId: effectId, count: 1, intensity: intensity },
        { id: 0, usage: 'touch' }
      ).catch(() => {
        triggerTimeHaptic(duration);
      });
      return;
    } catch {
      // Fall back to time-based vibration
    }
  }
  triggerTimeHaptic(duration);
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
  let pm: image.PixelMap | null = null;
  try {
    src = image.createImageSource(png);
    pm = await src.createPixelMap();
    const pb = pasteboard.getSystemPasteboard();
    await pb.setData(pasteboard.createData(pasteboard.MIMETYPE_PIXELMAP, pm));
    return true;
  } catch {
    return false;
  } finally {
    if (pm) {
      pm.release().catch(() => {});
    }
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
  return transferId(util.generateRandomUUID());
}

function truncateUtf8Name(name: string, maxBytes: number): string {
  const encoder = util.TextEncoder.create('utf-8');
  if (encoder.encodeInto(name).byteLength <= maxBytes) return name;
  const dot = name.lastIndexOf('.');
  let ext = '';
  let stem = name;
  if (dot > 0 && dot < name.length - 1) {
    const candidate = name.slice(dot);
    if (encoder.encodeInto(candidate).byteLength <= 32) {
      ext = candidate;
      stem = name.slice(0, dot);
    }
  }
  const budget = Math.max(8, maxBytes - encoder.encodeInto(ext).byteLength);
  let out = '';
  let used = 0;
  for (const ch of stem) {
    const len = encoder.encodeInto(ch).byteLength;
    if (used + len > budget) break;
    out += ch;
    used += len;
  }
  return (out || 'file') + ext;
}

function safeFileNameFromUri(uri: string, idx: number): string {
  const base = shareFileLabel(uri);
  const cleaned = base.replace(/[\\/:*?"<>|]/g, '_').trim();
  const chosen = cleaned.length > 0 ? cleaned : `file_${idx + 1}`;
  return truncateUtf8Name(chosen, 235);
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

async function copyUriToFile(srcUri: string, dstPath: string, stillSelected: () => boolean = () => true): Promise<boolean> {
  let srcFile: fileIo.File | null = null;
  let dstFile: fileIo.File | null = null;
  let ok = false;
  try {
    srcFile = await fileIo.open(srcUri, fileIo.OpenMode.READ_ONLY);
    dstFile = await fileIo.open(dstPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    const buf = new ArrayBuffer(256 * 1024);
    while (true) {
      if (!stillSelected()) return false;
      const readLen = await fileIo.read(srcFile.fd, buf);
      if (readLen <= 0) break;
      let written = 0;
      while (written < readLen) {
        const chunk = written === 0 ? buf : buf.slice(written, readLen);
        const n = await fileIo.write(dstFile.fd, chunk, { length: readLen - written });
        if (n <= 0 || n > readLen - written) return false;
        written += n;
      }
    }
    await fileIo.fsync(dstFile.fd);
    ok = true;
    return true;
  } catch {
    return false;
  } finally {
    if (srcFile) {
      try { await fileIo.close(srcFile); } catch {}
    }
    if (dstFile) {
      if (!ok) {
        try { await fileIo.truncate(dstFile.fd, 0); } catch {}
      }
      try { await fileIo.close(dstFile); } catch {}
    }
    if (!ok && dstPath.startsWith('/')) {
      try { await fileIo.unlink(dstPath); } catch {}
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

const stagedUploads = new Map<string, string[]>();

export async function clearUpload(id: string): Promise<void> {
  const files = stagedUploads.get(id);
  if (!files) return;
  stagedUploads.delete(id);
  if (!files.length) return;
  for (const path of files) {
    try { await fileIo.unlink(path); } catch {}
  }
  try { await fileIo.rmdir(files[0].slice(0, files[0].lastIndexOf('/'))); } catch {}
}

export async function stageAndSendUris(context: common.Context, peerId: string, uris: string[],
  stillSelected: () => boolean = () => true): Promise<boolean> {
  if (!peerId || !uris.length || uris.length > 20 || !stillSelected()) return false;
  const jobId = makeJobId();
  const stageDir = `${context.cacheDir}/transfer/${jobId}`;
  const sources: string[] = [];
  stagedUploads.set(jobId, sources);
  let queued = false;
  try {
    for (let i = 0; i < uris.length; i++) {
      const name = safeFileNameFromUri(uris[i], i);
      if (i === 0) ensureDir(stageDir);
      const path = `${stageDir}/${i}_${name}`;
      sources.push(path);
      if (!stillSelected() || !await copyUriToFile(uris[i], path, stillSelected)) return false;
    }
    queued = stillSelected() && core.sendFiles(JSON.stringify({ peer: peerId, id: jobId, sources: sources }));
    return queued;
  } finally {
    if (!queued) await clearUpload(jobId);
  }
}

export function sendFileTextToPeer(peerId: string, text: string): boolean {
  if (!peerId || !validTransferText(text)) return false;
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

async function removeDirRecursive(dir: string): Promise<void> {
  try {
    const entries = await fileIo.listFile(dir);
    for (let i = 0; i < entries.length; i++) {
      const child = `${dir}/${entries[i]}`;
      try {
        const st = await fileIo.lstat(child);
        if (st.isDirectory()) {
          await removeDirRecursive(child);
        } else {
          await fileIo.unlink(child);
        }
      } catch {}
    }
    await fileIo.rmdir(dir);
  } catch {}
}

export async function cleanupReceivedDir(context: common.Context, jobId: string): Promise<void> {
  if (!jobId || jobId.includes('/') || jobId.includes('..')) return;
  await removeDirRecursive(`${context.filesDir}/received/${jobId}`);
}

export async function cleanupStaleTransferDirs(context: common.Context, activeJobIds: Set<string> = new Set()): Promise<void> {
  const transferRoot = `${context.cacheDir}/transfer`;
  try {
    const entries = await fileIo.listFile(transferRoot);
    for (let i = 0; i < entries.length; i++) {
      const name = entries[i];
      if (!stagedUploads.has(name) && !activeJobIds.has(name)) {
        await removeDirRecursive(`${transferRoot}/${name}`);
      }
    }
  } catch {}
  const receivedRoot = `${context.filesDir}/received`;
  const cutoffSec = Math.floor(Date.now() / 1000) - 24 * 3600;
  try {
    const entries = await fileIo.listFile(receivedRoot);
    for (let i = 0; i < entries.length; i++) {
      const name = entries[i];
      if (activeJobIds.has(name)) continue;
      const full = `${receivedRoot}/${name}`;
      try {
        const st = await fileIo.lstat(full);
        if (st.mtime > 0 && st.mtime < cutoffSec) {
          await removeDirRecursive(full);
        }
      } catch {}
    }
  } catch {}
}
