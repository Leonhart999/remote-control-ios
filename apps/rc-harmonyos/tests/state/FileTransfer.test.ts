import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  activeTransferNotification,
  clearTransferCache,
  fileMime,
  isTransferActive,
  isWebLink,
  MAX_TRANSFER_FILE_NAME_LEN,
  parseFilePendingPayload,
  parseFileTransfersPayload,
  sharedText,
  TRANSFER_CACHE_DIR,
  transferFileName,
  transferProgressPercent,
  validTransferText,
} from '../../entry/src/main/ets/v2/state/FileTransfers';
import type { TransferCacheFs, TransferJobSnapshot } from '../../entry/src/main/ets/v2/state/FileTransfers';

const nodeCacheFs: TransferCacheFs = {
  join(base: string, name: string): string {
    return path.join(base, name);
  },
  normalize(p: string): string {
    return path.resolve(p);
  },
  isDirectory(p: string): boolean {
    try {
      return fs.statSync(p).isDirectory();
    } catch {
      return false;
    }
  },
  listNames(dir: string): string[] {
    return fs.readdirSync(dir);
  },
  deleteRecursive(p: string): boolean {
    fs.rmSync(p, { recursive: true, force: true });
    return true;
  },
};

function makeJob(overrides: Partial<TransferJobSnapshot> = {}): TransferJobSnapshot {
  return {
    jobId: 'job-1',
    peerId: 'peer-a',
    direction: 'Receive',
    phase: 'Transferring',
    title: 'archive.zip',
    filesDone: 1,
    filesTotal: 2,
    bytesDone: 500,
    bytesTotal: 1000,
    speedBps: 1024,
    etaSecs: 5,
    primarySavedPath: null,
    savedDir: '/data/storage/el2/base/haps/entry/files/RemoteControl',
    errorMessage: null,
    canRetry: false,
    canCancel: true,
    updatedAtMs: 1700000000000,
    progressLine: '50% · 1.0 KB/s · 5s',
    ...overrides,
  };
}

describe('FileTransfer', () => {
  it('startupCleanupLeavesActiveTransfersAndOtherCachesAlone', () => {
    const tmpRoot: string = fs.mkdtempSync(path.join(os.tmpdir(), 'rc-ft-cache-'));
    try {
      const transferDir: string = path.join(tmpRoot, TRANSFER_CACHE_DIR);
      const otherDir: string = path.join(tmpRoot, 'other_cache');
      fs.mkdirSync(transferDir, { recursive: true });
      fs.mkdirSync(otherDir, { recursive: true });

      const activeFile: string = path.join(transferDir, 'active.bin');
      const staleFile: string = path.join(transferDir, 'stale.bin');
      const staleSubDir: string = path.join(transferDir, 'stale_dir');
      const otherFile: string = path.join(otherDir, 'keep.txt');

      fs.writeFileSync(activeFile, 'active');
      fs.writeFileSync(staleFile, 'stale');
      fs.mkdirSync(staleSubDir, { recursive: true });
      fs.writeFileSync(path.join(staleSubDir, 'nested.bin'), 'nested');
      fs.writeFileSync(otherFile, 'other');

      clearTransferCache(tmpRoot, new Set<string>([activeFile]), nodeCacheFs);

      assert.strictEqual(fs.existsSync(activeFile), true);
      assert.strictEqual(fs.existsSync(staleFile), false);
      assert.strictEqual(fs.existsSync(staleSubDir), false);
      assert.strictEqual(fs.existsSync(otherFile), true);
    } finally {
      fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
  });

  it('transferTextUsesUtf8BytesAndRejectsInvalidInput', () => {
    const rockets: string = '🚀'.repeat(16384); // 16384 * 4 = 65536 UTF-8 bytes
    assert.strictEqual(validTransferText(rockets), true);
    assert.strictEqual(validTransferText(rockets + 'x'), false);
    assert.strictEqual(validTransferText('\uD800'), false);
    assert.strictEqual(validTransferText('a\u0000b'), false);
    assert.strictEqual(validTransferText('  \n'), false);
  });

  it('onlyCompleteWebLinksCanBeOpened', () => {
    assert.strictEqual(isWebLink('https://example.com/a:b?q=中文'), true);
    assert.strictEqual(isWebLink('HTTP://localhost:8080/'), true);
    assert.strictEqual(isWebLink('https://[::1]/'), true);

    assert.strictEqual(isWebLink('https://'), false);
    assert.strictEqual(isWebLink('https:///path'), false);
    assert.strictEqual(isWebLink('see https://example.com'), false);
    assert.strictEqual(isWebLink('https://a\n'), false);
    assert.strictEqual(isWebLink('https://a b'), false);
    assert.strictEqual(isWebLink('https://a\\b'), false);
    assert.strictEqual(isWebLink('https://user@host'), false);
    assert.strictEqual(isWebLink('https://a:70000'), false);
    assert.strictEqual(isWebLink('file:///tmp'), false);
    assert.strictEqual(isWebLink('intent://host'), false);
  });

  it('shareIntentPrefersStreamsAndPreservesTextOnce', () => {
    assert.strictEqual(sharedText('android.intent.action.SEND', true, 'hello', 'clip'), null);
    assert.strictEqual(sharedText('android.intent.action.SEND', false, 'hello', 'clip'), 'hello');
    assert.strictEqual(sharedText('android.intent.action.SEND', false, '   ', 'clip'), 'clip');
    assert.strictEqual(sharedText('android.intent.action.SEND', false, null, '  \n'), null);
    assert.strictEqual(sharedText('android.intent.action.VIEW', false, 'hello', 'clip'), null);
  });

  it('sanitizesDisplayNameWithoutLosingTheExtension', () => {
    const longStem: string = 'a'.repeat(160);
    const sanitized: string = transferFileName(`/tmp/evil/${longStem}:bad?.APK`);
    assert.ok(sanitized.length <= MAX_TRANSFER_FILE_NAME_LEN);
    assert.ok(sanitized.endsWith('.APK'));
    assert.strictEqual(sanitized.includes('/'), false);
    assert.strictEqual(sanitized.includes(':'), false);
    assert.strictEqual(sanitized.includes('?'), false);

    assert.strictEqual(transferFileName('...'), 'file');
    assert.strictEqual(fileMime('test.APK'), 'application/vnd.android.package-archive');
  });

  it('parsesIncomingTextFromFilePendingPayload', () => {
    const raw: string = JSON.stringify({
      type: 'text',
      peer: 'peer-1',
      text: 'https://example.com/demo',
      updated_at_ms: 1700000000123,
    });
    const parsed = parseFilePendingPayload(raw);
    assert.deepStrictEqual(parsed, {
      peer: 'peer-1',
      text: 'https://example.com/demo',
      updatedAtMs: 1700000000123,
    });

    assert.strictEqual(parseFilePendingPayload(JSON.stringify({ type: 'file', peer: 'peer-1', text: 'x' })), null);
    assert.strictEqual(parseFilePendingPayload(JSON.stringify({ type: 'text', peer: 'peer-1', text: '' })), null);
  });

  it('parsesRustTransferSnapshotArrayDirectly', () => {
    const raw: string = JSON.stringify([
      {
        job_id: 'j1',
        peer_id: 'peer-1',
        direction: 'Receive',
        phase: 'Reconnecting',
        title: 'photos.zip',
        files_done: 2,
        files_total: 5,
        bytes_done: 256,
        bytes_total: 1024,
        speed_bps: 0,
        eta_secs: null,
        primary_saved_path: null,
        saved_dir: '/files/RemoteControl',
        error_message: null,
        can_retry: false,
        can_cancel: true,
        updated_at_ms: 100,
        progress_line: '25% · Reconnecting',
      },
      {
        job_id: 'j2',
        peer_id: 'peer-1',
        direction: 'Receive',
        phase: 'Completed',
        title: 'report.pdf',
        files_done: 1,
        files_total: 1,
        bytes_done: 2048,
        bytes_total: 2048,
        speed_bps: 2048,
        eta_secs: 0,
        primary_saved_path: '/files/RemoteControl/report.pdf',
        saved_dir: '/files/RemoteControl',
        error_message: null,
        can_retry: false,
        can_cancel: false,
        updated_at_ms: 200,
        progress_line: '100% · 2.0 KB',
      },
      {
        job_id: 'j3',
        peer_id: 'peer-2',
        direction: 'Send',
        phase: 'Failed',
        title: 'video.mp4',
        files_done: 0,
        files_total: 1,
        bytes_done: 0,
        bytes_total: 4096,
        speed_bps: 0,
        eta_secs: null,
        primary_saved_path: null,
        saved_dir: null,
        error_message: 'connection reset',
        can_retry: true,
        can_cancel: false,
        updated_at_ms: 300,
        progress_line: 'Failed',
      },
    ]);

    const jobs = parseFileTransfersPayload(raw);
    assert.ok(jobs !== null);
    assert.strictEqual(jobs.length, 3);
    assert.strictEqual(jobs[0].phase, 'Reconnecting');
    assert.strictEqual(jobs[0].canCancel, true);
    assert.strictEqual(jobs[0].progressLine, '25% · Reconnecting');
    assert.strictEqual(jobs[1].primarySavedPath, '/files/RemoteControl/report.pdf');
    assert.strictEqual(jobs[2].canRetry, true);
    assert.strictEqual(jobs[2].errorMessage, 'connection reset');

    assert.deepStrictEqual(parseFileTransfersPayload('[]'), []);
    assert.strictEqual(parseFileTransfersPayload('{}'), null);
  });

  it('computesActiveStateProgressPercentAndNotificationFromRustSnapshots', () => {
    assert.strictEqual(isTransferActive('Preparing'), true);
    assert.strictEqual(isTransferActive('Transferring'), true);
    assert.strictEqual(isTransferActive('Reconnecting'), true);
    assert.strictEqual(isTransferActive('Completed'), false);
    assert.strictEqual(isTransferActive('Cancelled'), false);
    assert.strictEqual(isTransferActive('Failed'), false);

    assert.strictEqual(transferProgressPercent(makeJob({ bytesDone: 250, bytesTotal: 1000 })), 25);
    assert.strictEqual(transferProgressPercent(makeJob({ phase: 'Completed', bytesDone: 0, bytesTotal: 0 })), 100);
    assert.strictEqual(transferProgressPercent(makeJob({ bytesDone: 0, bytesTotal: 0, filesDone: 1, filesTotal: 4 })), 25);

    const active1 = makeJob({ title: 'clip.mp4', progressLine: '60% · 10 MB/s · 4s' });
    const done = makeJob({ jobId: 'job-2', phase: 'Completed' });
    assert.deepStrictEqual(activeTransferNotification([done]), null);
    assert.deepStrictEqual(activeTransferNotification([done, active1]), {
      title: 'clip.mp4',
      text: '60% · 10 MB/s · 4s',
    });

    const active2 = makeJob({ jobId: 'job-3', phase: 'Reconnecting', title: 'docs.zip', progressLine: '10% · Reconnecting' });
    assert.deepStrictEqual(activeTransferNotification([active1, active2]), {
      title: 'clip.mp4 (+1)',
      text: '60% · 10 MB/s · 4s',
    });
  });
});
