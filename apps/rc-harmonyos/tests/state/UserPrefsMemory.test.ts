import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  FullscreenOrientation,
  fullscreenOrientationFromPref,
  QualityPrefs,
  TouchMode,
  touchModeFromPref,
  VdisplayPref,
} from '../../entry/src/main/ets/v2/model/Models.ts';
import { deviceQualityPrefix, parsePrefsJson, sanitizeQualityPrefs, serializePrefsJson } from '../../entry/src/main/ets/v2/state/PrefsModel.ts';

import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { runInNewContext } from 'node:vm';
import * as models from '../../entry/src/main/ets/v2/model/Models.ts';
import { KBM_DEFAULT_PROFILE_ID, KbmPillPositions } from '../../entry/src/main/ets/v2/input/VirtualKbmModels.ts';
import { activeTransferNotification } from '../../entry/src/main/ets/v2/state/FileTransfers.ts';

// Execute the production store's initializers and full disconnect path without an ArkUI device.
// Native disconnect, platform service timing, and the separate cursor/stats sinks stay outside this test.
const source = readFileSync(new URL('../../entry/src/main/ets/v2/state/RcAppStore.ets', import.meta.url), 'utf8');
const storeClass = source.match(/^export (class RcAppStore\s*\{[\s\S]*?^\})/m);
assert.ok(storeClass, 'production RcAppStore');
let nativePrefsRpc: (cmd: Record<string, unknown>) => unknown;
const roomEffects: unknown[] = [];
const HeadlessRcAppStore = runInNewContext(stripTypeScriptTypes(
  storeClass[1].replace(/^(\s*)@Trace /gm, '$1') + '\nRcAppStore', { mode: 'transform' },
), {
  ...models, KBM_DEFAULT_PROFILE_ID, KbmPillPositions, activeTransferNotification,
  mobileRpc: (cmd: Record<string, unknown>) => nativePrefsRpc(cmd),
  appPrefsStore: { loadDeviceQualityPrefs: () => new QualityPrefs(),
    writeRoomPrefs: async (...args: unknown[]) => { roomEffects.push(['persist', ...args]); } },
  sealRoomCode: async (json: string) => { roomEffects.push(['seal', json]); return 'vault-envelope'; },
  dispatchControlResp: (cmd: {op: string, code: string}) => { roomEffects.push([cmd.op, cmd.code]); return {ok: true}; },
  readBool: (reply: Record<string, unknown>, key: string) => reply[key] === true,
  defaultModelName: () => 'test', RcNative: { disconnect() {} },
  hostCursorStore: { reset() {} }, liveStatsStore: { reset() {} },
  SessionService: { STOP_DELAY_MS: 0 }, setTimeout: () => 0,
});
describe('state/UserPrefsMemoryTest', () => {
  it('migrates legacy code without stale fields resurrecting it on an ordinary save', () => {
    const code = 'rcet1:' + Buffer.from(JSON.stringify({
      n: 'test', s: 'not-a-credential', p: ['tcp://127.0.0.1:11010'],
    })).toString('base64url');
    const before = parsePrefsJson(JSON.stringify({ easyTierCode: code, easyTierEnabled: false, sibling: { count: 7 } }));
    assert.equal(before.legacyEasyTierCode, code);
    assert.equal(before.rawFields.has('easyTierCode'), false);
    const pending = JSON.parse(serializePrefsJson(before.snapshot, before.rawFields, before.legacyEasyTierCode));
    assert.equal(pending.easyTierCode, code);
    before.rawFields.set('easyTierCode', code);
    before.rawFields.set('easyTierCodeEnc', 'test-envelope');
    const after = parsePrefsJson(serializePrefsJson(before.snapshot, before.rawFields));
    const saved = JSON.parse(serializePrefsJson(after.snapshot.copy({ deviceName: 'edited' }), after.rawFields, after.legacyEasyTierCode));
    assert.ok(!('easyTierCode' in saved));
    assert.equal(saved.easyTierCodeEnc, 'test-envelope');
    assert.equal(saved.easyTierEnabled, false);
    assert.deepEqual(saved.sibling, { count: 7 });
    assert.equal(saved.deviceName, 'edited');
  });

  it('writes device IPv6 through the mobile preference RPC and follows its snapshot', () => {
    const store = new HeadlessRcAppStore();
    const calls: unknown[] = [];
    nativePrefsRpc = cmd => {
      calls.push(JSON.parse(JSON.stringify(cmd)));
      return cmd.op === 'set_mobile_pref' ? {ok: true} : {
        migrated: true, prefs: {easytier_ipv6: false, clipboard_sync_enabled: true,
          touch_mode: TouchMode.Trackpad, fullscreen_orientation: FullscreenOrientation.Auto},
      };
    };
    store.setEasyTierIpv6(false);
    assert.deepEqual(calls, [{op: 'set_mobile_pref', setting: {easytier_ipv6: false}}, {op: 'get_mobile_prefs'}]);
    assert.equal(store.easyTierIpv6, false);
    assert.equal(store.clipboardSyncEnabled, true);
  });

  it('applies full JSON only after secure persistence and stops without replacing the saved room', async () => {
    const store = new HeadlessRcAppStore();
    const room = { name: '测试'.repeat(400), secret: 'synthetic only', secure_mode: true,
      peers: [{uri: 'tcp://127.0.0.1:1', public_key: null}] };
    const json = JSON.stringify(room);
    roomEffects.length = 0;
    await Promise.all([store.setEasyTier(room, true), store.setEasyTier(null, false)]);
    assert.deepEqual(roomEffects, [['seal', json], ['persist', 'vault-envelope', true, true],
      ['set_easytier', json], ['persist', undefined, false, false], ['set_easytier', '']]);
    assert.equal(store.easyTier.enabled, false);
    assert.equal(store.easyTier.room, room);
  });

  it('touchModePrefRoundTrips', () => {
    assert.equal(touchModeFromPref(TouchMode.Direct), TouchMode.Direct);
    assert.equal(touchModeFromPref(TouchMode.Trackpad), TouchMode.Trackpad);
    assert.equal(touchModeFromPref(null), TouchMode.Trackpad);
    assert.equal(touchModeFromPref('unknown'), TouchMode.Trackpad);
  });

  it('fullscreenOrientationPrefRoundTrips', () => {
    assert.equal(
      fullscreenOrientationFromPref(FullscreenOrientation.Landscape),
      FullscreenOrientation.Landscape,
    );
    assert.equal(
      fullscreenOrientationFromPref(FullscreenOrientation.Portrait),
      FullscreenOrientation.Portrait,
    );
    assert.equal(
      fullscreenOrientationFromPref(FullscreenOrientation.Auto),
      FullscreenOrientation.Auto,
    );
    assert.equal(fullscreenOrientationFromPref(null), FullscreenOrientation.Auto);
    assert.equal(fullscreenOrientationFromPref('bogus'), FullscreenOrientation.Auto);
  });

  it('disconnectPreservesGlobalUserPreferencesAndClearsPerHostQuality', () => {
    const cleared = new HeadlessRcAppStore();
    assert.equal(cleared.easyTierIpv6, true);
    Object.assign(cleared, {
      easyTierIpv6: false,
      touchMode: TouchMode.Direct,
      fullscreenOrientation: FullscreenOrientation.Landscape,
      quality: new QualityPrefs({
        resPreset: 720,
        fpsPreset: 30,
        mbpsPreset: 5,
        relayOnly: true,
        showStatsHud: true,
      }),
    });

    cleared.disconnectSession();

    // Global preferences survive disconnect / reconnect
    assert.equal(cleared.easyTierIpv6, false);
    assert.equal(cleared.touchMode, TouchMode.Direct);
    assert.equal(cleared.fullscreenOrientation, FullscreenOrientation.Landscape);
    assert.equal(cleared.quality.showStatsHud, true);

    // Per-host quality overrides clear until next device loads its own
    assert.equal(cleared.quality.resPreset, 0);
    assert.equal(cleared.quality.fpsPreset, 0);
    assert.equal(cleared.quality.mbpsPreset, 0);
    assert.equal(cleared.quality.relayOnly, false);
  });

  it('privacyPermissionAndNoticeNeverCarryOverToAnotherHost', () => {
    const next = new HeadlessRcAppStore();
    assert.equal(next.privacyAllowed, false);
    assert.equal(next.vdisplayPref.privacyOverlay, true);
    Object.assign(next, {
      privacyAllowed: true,
      privacyScreen: true,
      privacyPhysical: true,
      pendingPrivacy: false,
      privacyNotice: 'host notice',
      vdisplayPref: new VdisplayPref({ privacyOverlay: false }),
    });
    next.disconnectSession();

    assert.equal(next.privacyAllowed, false);
    assert.equal(next.privacyScreen, false);
    assert.equal(next.privacyPhysical, false);
    assert.equal(next.vdisplayPref.privacyOverlay, true);
    assert.equal(next.pendingPrivacy, null);
    assert.equal(next.privacyNotice, '');
  });

  it('restores each frame rate preset and falls back to Auto for unlisted rates', () => {
    for (const fps of [0, 15, 30, 60, 90, 120, 144]) {
      assert.equal(sanitizeQualityPrefs(720, fps, 5, false, false).fpsPreset, fps);
    }
    assert.equal(sanitizeQualityPrefs(720, 24, 5, false, false).fpsPreset, 0);
  });

  it('restores each bitrate cap, including 2 Mbps, and rejects unlisted caps', () => {
    for (const mbps of [0, 2, 5, 10, 20, 40, 80]) {
      assert.equal(sanitizeQualityPrefs(720, 30, mbps, false, false).mbpsPreset, mbps);
    }
    assert.equal(sanitizeQualityPrefs(720, 30, 3, false, false).mbpsPreset, 0);
  });

  it('keeps the relay-only and stats HUD switches apart', () => {
    const relay = sanitizeQualityPrefs(720, 30, 5, true, false);
    assert.deepEqual([relay.relayOnly, relay.showStatsHud], [true, false]);
    const hud = sanitizeQualityPrefs(720, 30, 5, false, true);
    assert.deepEqual([hud.relayOnly, hud.showStatsHud], [false, true]);
  });

  it('deviceQualityPrefixIsStableAndTrimmed', () => {
    assert.equal(deviceQualityPrefix('abc123'), 'dev_abc123_');
    assert.equal(deviceQualityPrefix('  abc123  '), 'dev_abc123_');
  });
});
