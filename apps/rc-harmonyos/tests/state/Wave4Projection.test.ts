import { it } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { runInNewContext } from 'node:vm';
import { MobileUiStrings as Texts } from '../../entry/src/main/ets/v2/ui/MobileUiSpec.ts';
import { localizeNativeMessage } from '../../entry/src/main/ets/v2/ui/UiTextFormat.ts';
import { AppLayer, DeviceItem, isBlockingHint, keepCardOrder, RunningWindowItem, SessionPhase, StreamMeta } from '../../entry/src/main/ets/v2/model/Models.ts';
import { ClipboardPayload, ClipboardSyncLogic } from '../../entry/src/main/ets/v2/state/ClipboardSyncLogic.ts';
import { parsePrefsJson } from '../../entry/src/main/ets/v2/state/PrefsModel.ts';
import { parseFileTransfersPayload } from '../../entry/src/main/ets/v2/state/FileTransfers.ts';

// Run the actual ArkTS adapter. Only platform services are absent: wire replies
// here are recorded inputs to this consumer, not a replacement Rust reducer.
const source = readFileSync(new URL('../../entry/src/main/ets/v2/state/RcAppStore.ets', import.meta.url), 'utf8');
const rpcSent: string[] = [];
const windowEnv = { pageVisible: true, isChinese: false };
const relayRequests: Record<string, unknown>[] = [];
let relayReply: Record<string, unknown> = { ok: true };
const mediaEnded: number[] = [];
let sessionReply: Record<string, unknown> = { ok: true };
const storeClass = source.match(/^export (class RcAppStore\s*\{[\s\S]*?^\})/m)![1].replace(/^(\s*)@Trace /gm, '$1');
const functions = ['asRecord','asArray','readString','readNumber','readBool','parseJsonObject','parseJsonArray','dispatchControl','quoteU64Fields','dispatchU64Command','parseWindowsPayload','parseDevicesPayload']
  .map(name => source.match(new RegExp('^function ' + name + '\\([\\s\\S]*?^\\}', 'm'))![0]).join('\n');
const domains = source.match(/^const RC_(?:DOMAIN|BIN)_.*;$/gm)!.join('\n');
const klass = runInNewContext(stripTypeScriptTypes(domains + '\n' + functions + '\n' + storeClass +
  '\n;({ Store: RcAppStore, parseWindowsPayload, dispatchU64Command })', { mode: 'transform' }), {
    AppLayer, DeviceItem, keepCardOrder, RunningWindowItem, SessionPhase, StreamMeta, isBlockingHint, windowEnv,
    mobileRpc: (request: Record<string, unknown>) => { rpcSent.push(JSON.stringify(request)); return sessionReply; },
    Texts, localizeNativeMessage,
    RcNative: { mediaMarkStreamSwitch() {}, dispatchJson: (raw: string) => rpcSent.push(raw), mediaEnd: (token: number) => mediaEnded.push(token),
      dispatchJsonAsync: async (raw: string) => { relayRequests.push(JSON.parse(raw)); return JSON.stringify(relayReply); } },
  });
it('quality summary uses this session’s stream size and software encoder, not desktop geometry', () => {
  const store = Object.assign(Object.create(klass.Store.prototype), { activeSessionToken: 7, streamMeta: new StreamMeta() });
  const info = (patch: object) => store.handleStatePatch(3, JSON.stringify({ token: 7, ...patch }));
  assert.equal(store.streamMeta.softwareEncoder, false);
  const src = readFileSync(new URL('../../entry/src/main/ets/v2/ui/FullscreenControlCenter.ets', import.meta.url), 'utf8');
  const getter = src.match(/^  get streamSummaryLabel\([\s\S]*?^  \}/m)![0];
  const panel = runInNewContext(stripTypeScriptTypes('new class {\n' + getter + '\n}'));
  Object.assign(panel, { activeMonitor: null, stats: { fps: 15, kbps: 2400 }, env: { isChinese: true } });
  const label = () => { panel.streamMeta = store.streamMeta; return panel.streamSummaryLabel; };
  assert.equal(label(), '— · 15 fps · 2.4 Mbps');
  panel.activeMonitor = { width: 3840, height: 2160 };
  assert.equal(label(), '3840×2160 · 15 fps · 2.4 Mbps');
  info({ width: 1280, height: 720, software_encoder: true });
  assert.equal(label(), '1280×720 · 15 fps · 2.4 Mbps · 软编');
  panel.env.isChinese = false;
  info({ token: 6, width: 1920, height: 1080 });
  assert.equal(label(), '1280×720 · 15 fps · 2.4 Mbps · SW encode');
  info({ width: 720, height: 1280 });
  assert.equal(label(), '720×1280 · 15 fps · 2.4 Mbps');
  info({ width: 720, height: 0 });
  assert.equal(label(), '3840×2160 · 15 fps · 2.4 Mbps');
});
it('projects the relay snapshot including disabled, pending, null and zero without counting rows', () => {
  const store = Object.assign(Object.create(klass.Store.prototype), { devices: [] });
  const states = ['home', 'on', 'pdown', 'down', 'fail', 'wait', 'off'];
  const relays = states.map((state, i) => ({
    url: 'https://r' + i, host: 'r' + i, enabled: state !== 'off', primary: state === 'pdown', state,
    rtt_ms: i === 0 ? 0 : (i === 1 ? 32 : null), via: state === 'pdown' ? 'r1' : null, pending_remove: i === 4,
  }));
  store.handleStatePatch(1, JSON.stringify({ public_relays: true, relay_probe_running: true,
    own_relay_count: 5, own_relays: [...relays, 'old-string'] }));
  assert.equal(store.publicRelays, true);
  assert.equal(store.relayProbeRunning, true);
  assert.equal(store.ownRelayCount, 5);
  assert.deepEqual(JSON.parse(JSON.stringify(store.ownRelays)), relays.map(r => ({
    url: r.url, host: r.host, enabled: r.enabled, primary: r.primary, state: r.state,
    rttMs: r.rtt_ms, via: r.via, pendingRemove: r.pending_remove,
  })));
  store.handleStatePatch(1, JSON.stringify({ public_relays: false, relay_probe_running: false,
    own_relay_count: 0, own_relays: [relays[6]] }));
  assert.equal(store.ownRelayCount, 0, 'a disabled row must not unlock relay-only mode');
  assert.equal(store.ownRelays.length, 1);
  assert.equal(store.publicRelays, false);
  assert.equal(store.relayProbeRunning, false);
});

it('sends the seven relay-only async RPCs, preserves watch order and displays actual claim results', async () => {
  const notices: string[] = [];
  const store = Object.assign(Object.create(klass.Store.prototype), {
    showToast: (message: string) => notices.push(message), relayProbeRequest: Promise.resolve(),
  });
  const url = 'https://test.invalid';
  await store.setPublicRelays(false);
  await store.setOwnRelayEnabled(url, true);
  await store.setPrimaryRelay(url);
  await store.setPrimaryRelay('');
  await store.removeOwnRelay(url);
  await store.undoRemoveOwnRelay(url);
  await Promise.all([store.probeOwnRelays(true), store.probeOwnRelays(), store.probeOwnRelays(false)]);
  relayReply = { ok: false, error: 'relay codes only' };
  assert.equal(await store.claimOwnRelay('  device-code  '), false);
  relayReply = { ok: true, url, host: 'test.invalid' };
  assert.equal(await store.claimOwnRelay('  relay-code  '), true);
  assert.deepEqual(relayRequests, [
    { op: 'set_public_relays', enabled: false }, { op: 'set_own_relay_enabled', url, enabled: true },
    { op: 'set_primary_relay', url }, { op: 'set_primary_relay', url: '' },
    { op: 'remove_own_relay', url }, { op: 'undo_remove_own_relay', url },
    ...[true, null, false].map(watch => ({ op: 'probe_own_relays', watch })),
    { op: 'claim_own_relay', code: 'device-code' }, { op: 'claim_own_relay', code: 'relay-code' },
  ]);
  assert.deepEqual(notices, ['relay codes only', Texts.settingsRelayAddedPrefix(false) + 'test.invalid']);
});

it('a focused, visible desktop owns the current session even when remoteLocked is true', () => {
  const store = Object.assign(Object.create(klass.Store.prototype), { activeSessionToken: 7, layer: AppLayer.Fullscreen,
    sessionPhase: SessionPhase.Connected, hintCode: 0, hasFirstFrame: true, remoteLocked: false });
  store.setDesktopInteractive(true);
  store.onWindowFocusChanged(true);
  assert.equal(store.desktopInputActive, true);
  for (const token of [0, 6, 7]) {
    store.handleStatePatch(12, JSON.stringify({ op: 'lock_state', token, locked: true }));
    assert.equal(store.remoteLocked, token === 7);
    assert.equal(store.desktopInputActive, true);
  }
  store.onWindowFocusChanged(false);
  assert.equal(store.desktopInputActive, false);
  store.onWindowFocusChanged(true);
  windowEnv.pageVisible = false;
  assert.equal(store.desktopInputActive, false);
  windowEnv.pageVisible = true;
  for (const [field, value] of Object.entries({ activeSessionToken: 8, hasFirstFrame: false, hintCode: 4,
    createDisplayOpen: true, layer: AppLayer.Hub, sessionPhase: SessionPhase.Paused })) {
    const old = store[field];
    store[field] = value;
    assert.equal(store.desktopInputActive, false, field);
    store[field] = old;
  }
  store.setDesktopInteractive(false);
  assert.equal(store.desktopInputActive, false);
});
it('late A presentation and session-null events cannot retarget or close B', () => {
  const store = Object.create(klass.Store.prototype);
  Object.assign(store, { activeSessionToken: 102, layer: AppLayer.Hub, controlPage: null });
  store.applyView({ layer: 'fullscreen', session: { token: 101, page: 'files' } });
  assert.equal(store.layer, AppLayer.Hub);
  store.applyView({ layer: 'fullscreen', session: { token: 102, page: 'audio', unlock: 'unlocked' } });
  assert.equal(store.controlPage, 'audio');
  store.applyView({ layer: 'devices', session: null });
  assert.equal(store.layer, AppLayer.Fullscreen);
});
it('keeps uint64 identity across the old numeric RPC and the new string UI boundary', () => {
  const win = klass.parseWindowsPayload(String.raw`[{"hwnd":18446744073709551615,"title":"quoted \"hwnd\":42"},{"hwnd":18446744073709551614},{"hwnd":"0"}]`);
  assert.deepEqual(Array.from(win, (w: RunningWindowItem) => w.id), ['18446744073709551615','18446744073709551614','0']);
  assert.equal(win[0].title, 'quoted "hwnd":42');
  assert.deepEqual(keepCardOrder([win[1].id, win[0].id], win), [win[2], win[1], win[0]]);
  klass.dispatchU64Command({ op: 'focus_window', hwnd: win[0].id });
  assert.equal(rpcSent.at(-1), '{"op":"focus_window","hwnd":18446744073709551615}');
});
it('uses the projected credential eligibility for new and updated device rows', () => {
  const src = readFileSync(new URL('../../entry/src/main/ets/v2/ui/AutoUnlockSettingsCard.ets', import.meta.url), 'utf8');
  const getter = src.match(/^  get eligibleComputers\([\s\S]*?^  \}/m)![0];
  const panel = runInNewContext(stripTypeScriptTypes('new class {\n' + getter + '\n}'));
  const store = Object.assign(Object.create(klass.Store.prototype), { devices: [] });
  for (const enabled of [true, false]) {
    store.handleStatePatch(1, JSON.stringify({ devices: [
      { id: 'mac', remembered: true, unlock_settings: false },
      { id: 'pc', remembered: true, unlock_settings: enabled },
    ] }));
    panel.devices = store.devices;
    assert.deepEqual(Array.from(panel.eligibleComputers, (d: DeviceItem) => d.id), enabled ? ['pc'] : []);
  }
});
it('acks the exact clipboard fingerprint only after a successful write to this session', async () => {
  const src = readFileSync(new URL('../../entry/src/main/ets/v2/state/ClipboardSyncManager.ets', import.meta.url), 'utf8');
  const manager = src.match(/^export (class ClipboardSyncManager\s*\{[\s\S]*?^\})/m)![1];
  const board = { setData: async () => {}, getChangeCount: () => 1, on() {}, off() {} };
  const Sync = runInNewContext(stripTypeScriptTypes(manager + '\nClipboardSyncManager', { mode: 'transform' }), {
    ClipboardPayload, ClipboardSyncLogic,
    pasteboard: { getSystemPasteboard: () => board, createData: () => ({}) },
  });
  const sync = new Sync(() => true, () => {}, () => {});
  const store = Object.assign(Object.create(klass.Store.prototype), { activeSessionToken: 7, clipboardSync: sync });
  const deliver = () => store.handleNativeBinary(4, 7, '{"format":1,"fingerprint":18446744073709551615}', new Uint8Array([97]).buffer);
  const count = rpcSent.length;
  sync.session(7);
  deliver();
  assert.equal(rpcSent.length, count);
  sync.focused = true;
  board.setData = async () => { throw new Error('denied'); };
  await assert.rejects(sync.writeRemoteToSystem(7, sync.logic.pendingRemote), /denied/);
  assert.equal(rpcSent.length, count);
  board.setData = async () => { sync.session(8); };
  assert.equal(await sync.writeRemoteToSystem(7, sync.logic.pendingRemote), false);
  assert.equal(rpcSent.length, count);
  sync.session(7);
  sync.focused = false;
  deliver();
  sync.focused = true;
  board.setData = async () => {};
  assert.equal(await sync.writeRemoteToSystem(7, sync.logic.pendingRemote), true);
  assert.deepEqual(rpcSent.slice(count), ['{"op":"clipboard_applied","token":7,"fingerprint":18446744073709551615}']);
});
it('projects file rows by kind and Rust order, without confusing a latest text with its namesake job', () => {
  const store = Object.create(klass.Store.prototype);
  store.allJobs = new Map(['1','2','3','4'].map(id => [id, { jobId: id }]));
  store.allTexts = new Map([['4', { id: '4', text: 'local only' }]]);
  store.applyFileRows([['text','4'],['job','4'],['job','3'],['job','2'],['job','1']]);
  assert.deepEqual(Array.from(store.fileTransfers, (j: {jobId: string}) => j.jobId), ['4','3','2','1']);
  assert.equal(store.receivedTexts[0].text, 'local only');
  store.applyFileRows([['text','4'],['job','3']]);
  assert.equal(store.fileTransfers.length, 1);
  assert.equal(store.allJobs.size, 4);
});
const fileActions = readFileSync(new URL('../../entry/src/main/ets/v2/ui/FileActions.ets', import.meta.url), 'utf8');
const devices = readFileSync(new URL('../../entry/src/main/ets/v2/ui/DevicesScreen.ets', import.meta.url), 'utf8');
const homeGetters = ['homeRows', 'visibleLastReceivedFile'].map(name =>
  fileActions.match(new RegExp('^  get ' + name + '\\([\\s\\S]*?^  \\}', 'm'))![0]).join('\n');
const Home = runInNewContext(stripTypeScriptTypes('class Home {\n' + homeGetters + '\n}; Home', { mode: 'transform' }));

it('renders just the first three mixed Rust entries and keeps the full history', () => {
  const store = Object.create(klass.Store.prototype);
  store.allJobs = new Map(['4','3','2','1'].map(id => [id, { jobId: id }]));
  store.allTexts = new Map([['4', { id: '4', text: 'newest' }]]);
  store.applyFileRows([['text','4'],['job','4'],['job','3'],['job','2'],['job','1']]);
  const home = Object.assign(new Home(), { rows: store.fileRows });
  assert.deepEqual(Array.from(home.homeRows, (r: { key: string }) => r.key), ['text:4','job:4','job:3']);
  assert.deepEqual(Array.from(store.fileRows, (r: { key: string }) => r.key), ['text:4','job:4','job:3','job:2','job:1']);
  assert.match(devices, /FilePendingRows\(\{\s*devices: this.store.devices,\s*rows: this.store.fileRows,/);
  assert.match(fileActions, /Repeat<FileViewRow>\(this.homeRows\)/);
});

it('matches the visible delivery by job, not by its directory or first saved file', () => {
  const file = { jobId: 'recv', uri: '/out/D/x.txt', name: 'x.txt' };
  const home = Object.assign(new Home(), { rows: [{ job: { jobId: 'recv', primarySavedPath: '/out/D' } }], lastReceivedFile: file });
  assert.equal(home.visibleLastReceivedFile, null);
  home.rows = [{ job: { jobId: 'other', primarySavedPath: file.uri } }];
  assert.equal(home.visibleLastReceivedFile, file);
  home.rows = [{ text: {} }, { text: {} }, { text: {} }];
  assert.equal(home.visibleLastReceivedFile, null, 'do not append a fourth home row');
  assert.match(source, /const path = job\.savedFilePaths\?\.\[0\][\s\S]*?this\.lastReceivedFile = \{\s*jobId: job\.jobId,[\s\S]*?uri: path,/);
  assert.match(fileActions, /onAction: \(\) => this\.onOpenFile\(file\)/);
  assert.match(fileActions, /receivedFile: this\.lastReceivedFile\?\.jobId === ri\.item\.job\.jobId \? this\.lastReceivedFile : null/);
  assert.match(fileActions, /\(\) => this\.onOpenFile\(this\.receivedFile!\)/);
});

it('both device-page folder actions route to the local receive folder', () => {
  assert.match(fileActions, /this\.openAction\(Texts\.filesFileOpenDir\(this\.env\.isChinese\), \(\) => this\.onOpenDir\(\)\)/);
  assert.match(fileActions, /private openAction\([^]*?\.onClick\(\(\) => \{\s*this\.onHaptic\(\);\s*action\(\);/);
  assert.match(fileActions, /CompactFileTransferRow\(\{[^}]*?onOpenDir: \(\) => this\.onOpenDir\(\)/);
  assert.match(fileActions, /text: Texts\.filesFileOpenDir\(this\.env\.isChinese\),[^}]*?onAction: \(\) => this\.onOpenDir\(\)/);
  assert.match(devices.match(/FilePendingRows\(\{[\s\S]*?\n\s*\}\)/)![0], /onOpenDir: \(\) => this\.store\.openReceiveFolder\(\)/);
});

it('monitor selection clears Rust focus, and a queued or fresh window report cannot select the old card', () => {
  const store = Object.create(klass.Store.prototype);
  const hubSource = readFileSync(new URL('../../entry/src/main/ets/v2/ui/HubScreen.ets', import.meta.url), 'utf8');
  const tap = hubSource.match(/^  private handleWindowCardTap\([\s\S]*?^  \}/m)![0];
  const Hub = runInNewContext(stripTypeScriptTypes('class Hub {\n' + tap + '\n}; Hub', { mode: 'transform' }));
  const windows_json = '[{"hwnd":37,"monitor":0,"title":"A"}]';
  Object.assign(store, { activeSessionToken: 73, currentMonitorIndex: 0, monitors: [{id:'a', index:0},{id:'b', index:1}],
    windows: klass.parseWindowsPayload(windows_json), layer: AppLayer.Hub, pendingWindowThumbs: new Map(), windowThumbs: new Map() });
  store.activeWindow = store.windows[0];
  const start = rpcSent.length;
  sessionReply = { ok: true, index: 1 };
  store.selectMonitor(1);
  assert.deepEqual(rpcSent.slice(start).map(s => JSON.parse(s)), [
    {op:'ui_session', token:73, event:{action:'resolve_display', id:'b'}},
    {op:'ui_session', token:73, event:{action:'focus', hwnd:'0'}}, {op:'select_monitor', index:1},
  ]);
  for (const hwnd of ['37', '0']) {
    store.handleStatePatch(5, JSON.stringify({ token:73, windows_json, view:{ session:{ token:73, hwnd } } }));
    assert.equal(store.activeWindow, null);
  }
  const hub = Object.assign(new Hub(), { store, lastTapWindowId:'37', lastTapMs:0, onHaptic() {},
    onEnterFullscreen() { assert.fail('single tap after a monitor switch must preview'); } });
  hub.handleWindowCardTap(store.windows[0]);
  assert.equal(store.activeWindow.id, '37');
  assert.deepEqual(JSON.parse(rpcSent.at(-1)!), {op:'focus_window_for_preview', token:73, hwnd:37});
  sessionReply = { ok: true };
});

it('does not invent a saved-file manifest on replay or for a directory-only completion', () => {
  const jobs = parseFileTransfersPayload(JSON.stringify([
    { job_id: '1', primary_saved_path: 'old', phase: 'Completed' },
    { job_id: '2', saved_file_paths: [], phase: 'Completed' },
    { job_id: '3', saved_file_paths: ['a (1).png', 'b.png'], phase: 'Completed' },
  ]))!;
  assert.equal(jobs[0].savedFilePaths, undefined);
  assert.deepEqual(jobs[1].savedFilePaths, []);
  assert.deepEqual(jobs[2].savedFilePaths, ['a (1).png', 'b.png']);
});

it('a finish with a commit value sends once; preview, late disposal and replayed views do not', () => {
  const store = Object.create(klass.Store.prototype);
  Object.assign(store, { activeSessionToken: 11, layer: AppLayer.Fullscreen });
  const commits: number[] = [];
  store.commitVolume = (_control: string, value: number) => commits.push(value);
  const stages: string[] = [];
  const replies = [{ ok: true, preview: 39 }, { ok: true, preview: 42 }, { ok: true, commit: 42 }, { ok: true, commit: null }];
  store.sessionUi = (ev: { stage: string }) => { stages.push(ev.stage); return replies.shift(); };
  store.editVolume('volume', 'preview', 39);
  store.editVolume('volume', 'preview', 42);
  assert.deepEqual(commits, []);
  store.editVolume('volume', 'finish');
  store.editVolume('volume', 'dispose');
  store.applyView({ layer: 'fullscreen', session: { token: 11, page: 'root' } });
  assert.deepEqual(stages, ['preview','preview','finish','dispose']);
  assert.deepEqual(commits, [42]);
});

it('migration sends only the named scalars and includes a disconnected device with an explicit zero override', () => {
  const prefs = readFileSync(new URL('../../entry/src/main/ets/v2/state/AppPrefs.ets', import.meta.url), 'utf8');
  const method = prefs.match(/^  migrateMobilePrefs\([\s\S]*?^  \}/m)![0];
  const id = 'a'.repeat(64);
  const sent: Record<string, unknown>[] = [];
  const App = runInNewContext(stripTypeScriptTypes('class App {\n' + method + '\n}; App', { mode: 'transform' }), {
    QUALITY_PREFS_STORE: 'rc_quality_prefs', PREFS_KEY_JSON: 'prefs_json',
    parsePrefsJson,
    getPrefsStoreSync: (_ctx: object, name: string) => name === 'rc_quality_prefs'
      ? { getAllSync: () => ({ ['dev_' + id + '_fps']: 0, unrelated: 'synthetic-only' }) }
      : { getSync: (key: string) => key === 'hub_fling_v2' },
    mobileRpc: (req: Record<string, unknown>) => { sent.push(req); return {ok: true, migrated: false}; },
  });
  const app = new App();
  app.main = () => ({ getSync: () => JSON.stringify({ touchMode: 'direct', clipboardSyncEnabled: false, unrelated: 'synthetic-only' }) });
  app.migrateMobilePrefs({});
  const migration = JSON.parse(JSON.stringify(sent[1]));
  assert.deepEqual(migration.peers, [id]);
  assert.deepEqual(migration.values['rc_app_prefs/prefs_json'], {touchMode:'direct', clipboardSyncEnabled:false});
  assert.deepEqual(migration.values.rc_quality_prefs, {['dev_' + id + '_fps']: 0});
  assert.equal(migration.values.rc_onboarding_v2.seen_hub_fling_v2, true);
  assert.ok(!JSON.stringify(migration).includes('synthetic-only'));
});

it('explicit disconnect ends only the accepted native decoder token; a stale rejection leaves it running', () => {
  const store = Object.create(klass.Store.prototype);
  Object.assign(store, { activeSessionToken: 102, sessionPhase: SessionPhase.Connected, layer: AppLayer.Fullscreen });
  // Full local-reset preservation already runs in the frozen UserPrefsMemory test.
  store.resetSessionStateInternal = () => { store.activeSessionToken = 0; };
  sessionReply = { ok: false };
  store.disconnectSession();
  assert.equal(store.activeSessionToken, 102);
  assert.deepEqual(mediaEnded, []);
  sessionReply = { ok: true };
  store.disconnectSession();
  assert.deepEqual(JSON.parse(rpcSent.at(-1)!), { op: 'ui_disconnect', token: 102 });
  assert.deepEqual(mediaEnded, [102]);
  assert.equal(store.activeSessionToken, 0);
  assert.equal(store.layer, AppLayer.Devices);
});
