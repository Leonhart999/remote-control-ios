import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import {
  audioStatusSummary,
  charToScan,
  ClipboardDeduper,
  computePanClamp,
  defaultAudioState,
  defaultEasyTierPublicUrls,
  defaultFeedbackPrefs,
  deviceStatus,
  encodeEasyTierRoom,
  fKeyScan,
  formatBytes,
  hasHoldCueWarning,
  isEasyTierRoomCode,
  keepCardOrder,
  monitorKindLabel,
  monitorShortRes,
  nextHapticLevel,
  normalized,
  normalizePhoneDisplaySpec,
  pairingCandidate,
  parseAudioState,
  parseEasyTierRoomJson,
  parseFileTransfers,
  parseMonitors,
  parsePendingOffer,
  parseVdisplayPref,
  parseWindows,
  scanCode,
  screenToRemoteNorm,
  validTransferText,
  VDISP_KIND_AUTO,
  VDISP_KIND_PERSISTENT,
  VDISP_KIND_TEMP,
  vdisplaySpecValid,
} from '../entry/src/main/ets/Remote.ts';

test('code entry and QR accept one bare code, never embedded instructions', () => {
  for (const code of ['rc1Aaz29', 'rcr1zZA19']) assert.equal(pairingCandidate(` \n${code}\t`), code);
  for (const code of ['rc1', 'rcr1', 'rc1A0', 'rc1I', 'rc1l', 'rcr1O', 'rc1A\nrc1B', 'rc1A\x00B',
    'https://example.org/rc1A', 'rc1' + '1'.repeat(4094), 'RC1A']) assert.equal(pairingCandidate(code), '');
});

test('pointer coordinates saturate within the displayed viewport', () => {
  assert.equal(normalized(-1, 500), 0);
  assert.equal(normalized(250, 500), 32768);
  assert.equal(normalized(501, 500), 65535);
  assert.equal(normalized(100, 0), 0);
  assert.equal(normalized(NaN, 500), 0);
});

test('hardware PC keys include modifiers, punctuation and extended codes', () => {
  for (const [key, scan] of [[2000, 11], [2001, 2], [2012, 0xe048], [2017, 30], [2042, 44],
    [2048, 54], [2054, 28], [2055, 14], [2064, 53], [2070, 1], [2071, 0xe053], [2072, 29],
    [2073, 0xe01d], [2083, 0xe052], [2090, 59], [2101, 88], [2, 0]]) assert.equal(scanCode(key), scan);
  assert.equal(fKeyScan(1), 0x3b);
  assert.equal(fKeyScan(10), 0x44);
  assert.equal(fKeyScan(11), 0x57);
  assert.equal(fKeyScan(12), 0x58);
  assert.equal(fKeyScan(13), 0);
  assert.equal(charToScan('a'), 0x1e);
  assert.equal(charToScan('Z'), 0x2c);
  assert.equal(charToScan('0'), 0x0b);
  assert.equal(charToScan(' '), 0x39);
});

test('a nearby device may still be using a relay', () => {
  const host = { status: 'online', on_lan: true, path: 'relay', rtt_ms: 31 };
  assert.match(deviceStatus(host), /relay · 31 ms/);
  assert.match(deviceStatus({ ...host, path: 'public' }), /public/);
  assert.match(deviceStatus({ ...host, path: 'direct' }), /LAN/);
  assert.equal(deviceStatus({ ...host, status: 'refused', error: 'Denied' }), 'Denied');
});

test('monitors, windows, audio, and vdisplayPref JSON parsers normalize wire schemas', () => {
  const mons = parseMonitors(JSON.stringify([{
    index: 0, name: 'Main', id: 'm1', width: 2560, height: 1440, primary: true,
    is_virtual: true, kind: VDISP_KIND_AUTO, dpi_percent: 150, dpi_steps: [100, 125, 150],
  }]));
  assert.equal(mons.length, 1);
  assert.equal(mons[0].isVirtual, true);
  assert.equal(mons[0].dpiPercent, 150);
  assert.equal(monitorShortRes(3840, 2160), '4K');
  assert.equal(monitorShortRes(2560, 1440), '1440p');
  assert.equal(monitorKindLabel(VDISP_KIND_PERSISTENT, true), 'Persistent');
  assert.equal(monitorKindLabel(VDISP_KIND_TEMP, false), '临时');

  const wins = parseWindows(JSON.stringify([
    { hwnd: 101, app_key: 'code', app_name: 'VS Code', title: 'main.rs', monitor: 0, minimized: false, rx: 0.1, ry: 0.2, rw: 0.8, rh: 0.7 },
    { hwnd: 202, app_key: 'term', app_name: 'Terminal', title: 'bash', monitor: 1, minimized: true },
  ]));
  assert.equal(wins[0].hwnd, '101');
  const ordered = keepCardOrder(['202', '101'], wins);
  assert.deepEqual(ordered.map(w => w.hwnd), ['202', '101']);

  const audio = parseAudioState(JSON.stringify({ enabled: true, volume: 80, channels: 2, lossless: true, active_rate_hz: 48000, host_volume: 0 }));
  assert.match(audioStatusSummary(audio, true), /Lossless PCM · Stereo · 48 kHz · Host muted/);
  assert.match(audioStatusSummary({ ...defaultAudioState(), enabled: false }, false), /未传回本机/);

  const pref = parseVdisplayPref(JSON.stringify({ last_display_id: 'v1', auto_privacy: true, lock_on_disconnect: true, remember_monitor_dpi: true }));
  assert.equal(pref.lastDisplayId, 'v1');
  assert.equal(pref.autoPrivacy, true);
  assert.equal(pref.lockOnDisconnect, true);
});

test('virtual display specs, file transfers, zoom/pan, clipboard deduper, and haptics', () => {
  const spec = normalizePhoneDisplaySpec(1320, 2848, 120);
  assert.deepEqual(spec, { width: 2848, height: 1320, hz: 120 });
  assert.equal(vdisplaySpecValid(1920, 1080, 60), true);
  assert.equal(vdisplaySpecValid(800, 600, 60), false);

  const offer = parsePendingOffer(JSON.stringify({ peer: 'p1', batch: 'b1', count: 2, bytes: 1536, confirm: true, textCount: 0 }), 1000);
  assert.equal(offer.count, 2);
  assert.equal(formatBytes(1536), '1.5 KB');
  assert.equal(validTransferText('hello'), true);
  assert.equal(validTransferText('   '), false);

  const transfers = parseFileTransfers(JSON.stringify({ peer: 'p1', jobs: [{ id: 'j1', direction: 'recv', state: 'completed', done: 100, total: 100, paths: ['/a/b.txt'] }] }));
  assert.equal(transfers.jobs.length, 1);
  assert.equal(transfers.jobs[0].paths[0], '/a/b.txt');

  assert.deepEqual(computePanClamp(1, 1000, 500, 50, 50), [0, 0]);
  assert.deepEqual(computePanClamp(2, 1000, 500, 900, -900), [500, -250]);
  assert.deepEqual(screenToRemoteNorm(500, 250, 1000, 500, 2, 0, 0), [32768, 32768]);

  const dedup = new ClipboardDeduper();
  assert.equal(dedup.shouldAcceptRemote('txt:hi'), true);
  assert.equal(dedup.shouldAcceptRemote('txt:hi'), false);
  assert.equal(dedup.shouldSendLocal('txt:hi', false), false);
  assert.equal(dedup.shouldSendLocal('txt:hi', true), true);

  assert.equal(nextHapticLevel('off'), 'light');
  assert.equal(nextHapticLevel('strong'), 'off');
  const fb = defaultFeedbackPrefs();
  assert.equal(hasHoldCueWarning(fb), false);
  assert.equal(hasHoldCueWarning({ ...fb, trackpadHoldRing: false, trackpadHaptic: 'off' }), true);
});

test('Node-API exports and mandatory Rust callbacks match the declared bridge', () => {
  const load = p => readFileSync(new URL(p, import.meta.url), 'utf8');
  const cpp = load('../entry/src/main/cpp/bridge.cpp');
  const dts = load('../entry/src/main/cpp/types/libentry/Index.d.ts');
  const rust = load('../../../crates/rc-ios/src/lib.rs').split('pub struct RcCallbacks {')[1].split('\n}')[0];
  const ohosRust = load('../../../crates/rc-ios/src/ohos.rs').split('pub struct OhosExtCallbacks {')[1].split('\n}')[0];
  const expected = [...dts.matchAll(/export const (\w+):/g)].map(m => m[1]).sort();
  const actual = [...cpp.matchAll(/\{"(\w+)", /g)].map(m => m[1]).sort();
  assert.deepEqual(actual, expected);
  for (const [, field] of rust.matchAll(/pub (on_\w+): extern/g)) {
    assert.ok(cpp.includes(`c.${field} = `), field);
  }
  for (const [, field] of ohosRust.matchAll(/pub (on_\w+): extern/g)) {
    assert.ok(cpp.includes(`ext.${field} = `), field);
  }
});

test('EasyTier room code encoding, parsing, and QR detection match canonical rcet1 format', () => {
  const code = encodeEasyTierRoom({
    name: '  home-lan  ',
    password: 'secret',
    peers: [' tcp://x:1 ', '', 'tcp://x:1'],
  });
  assert.equal(code, 'rcet1:eyJuIjoiaG9tZS1sYW4iLCJzIjoic2VjcmV0IiwicCI6WyJ0Y3A6Ly94OjEiXX0');
  assert.equal(isEasyTierRoomCode(code), true);
  assert.equal(pairingCandidate(`  ${code}\n`), code);
  assert.equal(pairingCandidate(`prefix ${code} suffix`), code);
  assert.equal(isEasyTierRoomCode(`${code}=`), false);
  assert.equal(defaultEasyTierPublicUrls().length, 4);

  const parsed = parseEasyTierRoomJson(JSON.stringify({ n: 'home-lan', s: 'secret', p: ['tcp://x:1'] }));
  assert.deepEqual(parsed, { name: 'home-lan', password: 'secret', peers: ['tcp://x:1'] });
  assert.equal(parseEasyTierRoomJson(''), null);
  assert.equal(parseEasyTierRoomJson('{bad'), null);
});
