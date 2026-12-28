import test from 'node:test';
import assert from 'node:assert/strict';
import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { mkdtempSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import path from 'node:path';
import { peerLine, preservedPrefsFields, restoreRoom, RoomRpc } from '../../entry/src/main/ets/v2/state/EasyTierPrefs.ts';
import type { EasyTierStorage } from '../../entry/src/main/ets/v2/state/EasyTierPrefs.ts';

const wire = { n: '', s: 'synthetic-test-only', p: ['tcp://127.0.0.1:11010'] };
wire.n = 't'.repeat(379 - Buffer.byteLength(JSON.stringify(wire)));
const code = 'rcet1:' + Buffer.from(JSON.stringify(wire)).toString('base64url');
const legacyRoom = { name: wire.n, secret: wire.s, peers: [{ uri: wire.p[0], public_key: null }], secure_mode: false };
const key = randomBytes(32);
async function seal(value: string): Promise<string> {
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  return Buffer.concat([iv, cipher.update(value), cipher.final(), cipher.getAuthTag()]).toString('base64');
}
async function open(value: string): Promise<string> {
  const bytes = Buffer.from(value, 'base64');
  const cipher = createDecipheriv('aes-256-gcm', key, bytes.subarray(0, 12));
  cipher.setAuthTag(bytes.subarray(-16));
  return Buffer.concat([cipher.update(bytes.subarray(12, -16)), cipher.final()]).toString();
}

function fixture(t: { after: (fn: () => void) => void }) {
  const dir = mkdtempSync(path.join(import.meta.dirname, '.room-test-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const file = path.join(dir, 'prefs.json');
  writeFileSync(file, JSON.stringify({ easyTierCode: code, easyTierEnabled: false, future: { untouched: 7 } }));
  const read = () => JSON.parse(readFileSync(file, 'utf8'));
  const store: EasyTierStorage = {
    readRoomPrefs() {
      const r = read();
      return { encrypted: r.easyTierCodeEnc ?? '', legacy: r.easyTierCode, enabled: r.easyTierEnabled };
    },
    async writeRoomPrefs(encrypted, enabled, removeLegacy) {
      const r = read();
      const fields = new Map<string, Object>(Object.entries(r));
      if (enabled !== undefined) fields.set('easyTierEnabled', enabled);
      if (encrypted !== undefined) fields.set('easyTierCodeEnc', encrypted);
      writeFileSync(file, JSON.stringify(preservedPrefsFields(fields, removeLegacy ? undefined : r.easyTierCode)));
    },
  };
  return { store, read };
}

const decode = (value: string) => value === code || value === JSON.stringify(legacyRoom) ? legacyRoom : null;

test('512 ASCII bytes, checked persisted ciphertext, disabled room and unknown fields survive', async (t) => {
  assert.equal(Buffer.byteLength(code, 'ascii'), 512);
  const { store, read } = fixture(t);
  const readBack = async (blob: string) => {
    assert.equal(read().easyTierCodeEnc, blob);
    assert.equal(read().easyTierCode, code);
    return open(blob);
  };
  assert.deepEqual(await restoreRoom(store, seal, readBack, decode), legacyRoom);
  const final = read();
  assert.equal(await open(final.easyTierCodeEnc), JSON.stringify(legacyRoom));
  assert.ok(!('easyTierCode' in final));
  assert.ok(!JSON.stringify(final).includes(code));
  assert.equal(final.easyTierEnabled, false);
  assert.deepEqual(final.future, { untouched: 7 });
  await store.writeRoomPrefs(undefined, true, false);
  await store.writeRoomPrefs(undefined, false, false);
  assert.equal(read().easyTierCodeEnc, final.easyTierCodeEnc);
  assert.deepEqual(await restoreRoom(store, seal, open, decode), legacyRoom);
});

test('a stale native compact reply cannot replace the original stored room', async (t) => {
  const { store, read } = fixture(t);
  const rpc = new RoomRpc(() => ({ ok: true, room: wire }));
  await assert.rejects(restoreRoom(store, seal, open, value => rpc.decode(value)));
  assert.equal(read().easyTierCode, code);
  assert.equal(read().easyTierCodeEnc, undefined);
});

test('already encrypted old code is rewritten as full JSON and remains disabled', async (t) => {
  const { store, read } = fixture(t);
  await store.writeRoomPrefs(await seal(code), false, true);
  assert.deepEqual(await restoreRoom(store, seal, open, decode), legacyRoom);
  assert.equal(await open(read().easyTierCodeEnc), JSON.stringify(legacyRoom));
  assert.equal(read().easyTierEnabled, false);
});

test('full UTF-8 room, all pins and secure mode survive storage without QR encoding', async (t) => {
  const { store, read } = fixture(t);
  const room = { name: '测试房间'.repeat(90), secret: '测试🔒',
    peers: [{uri: 'tcp://127.0.0.1:11', public_key: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='},
      {uri: 'tcp://127.0.0.1:12', public_key: null}], secure_mode: true,
    relay_peer: { uri: 'tcp://127.0.0.1:13', public_key: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=' } };
  const json = JSON.stringify(room);
  assert.ok(Buffer.byteLength(json, 'utf8') > 512);
  const encrypted = await seal(json);
  await store.writeRoomPrefs(encrypted, true, true);
  const calls: string[] = [];
  const rpc = new RoomRpc((cmd) => {
    calls.push(String(cmd.op));
    assert.equal(cmd.code, json);
    return { ok: true, room };
  });
  assert.deepEqual(await restoreRoom(store, seal, open, s => rpc.decode(s)), room);
  assert.deepEqual(calls, ['decode_room']);
  assert.equal(read().easyTierCodeEnc, encrypted);
  assert.ok(!JSON.stringify(read()).includes('测试'));
  assert.equal(peerLine(room.peers[0]), room.peers[0].uri + '#pubkey=' + room.peers[0].public_key);
  assert.equal(peerLine(room.peers[1]), room.peers[1].uri);
});

test('optional relay is parsed as one whole address, separate from discovery', () => {
  const ops: string[] = [];
  const relay = { uri: 'tcp://127.0.0.1:12', public_key: null };
  const rpc = new RoomRpc(cmd => {
    ops.push(String(cmd.op));
    assert.deepEqual(cmd.peers, [relay.uri]);
    return { ok: true, peers: [relay] };
  });
  assert.equal(rpc.parseRelayPeer('   '), undefined);
  assert.equal(rpc.parseRelayPeer(' tcp://127.0.0.1:12 '), relay);
  assert.deepEqual(ops, ['parse_room_peers']);
});

test('normalization cannot silently drop the selected relay or pin', () => {
  const relay = { uri: 'tcp://127.0.0.1:12', public_key: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=' };
  const requested = { ...legacyRoom, secure_mode: true, relay_peer: relay };
  for (const changed of [undefined, null, { ...relay, public_key: null }, { ...relay, uri: legacyRoom.peers[0].uri }]) {
    const rpc = new RoomRpc(() => ({ ok: true, room: { ...requested, relay_peer: changed } }));
    assert.throws(() => rpc.normalize(requested), /relay_peer\.mismatch/);
  }
  assert.deepEqual(new RoomRpc(() => ({ ok: true, room: requested })).normalize(requested), requested);
});

test('a rejected native peer parse or oversized QR is never silently retried', () => {
  const ops: string[] = [];
  const rpc = new RoomRpc(cmd => {
    ops.push(String(cmd.op));
    return { ok: false, field: cmd.op === 'encode_room' ? 'code' : 'peers.public_key' };
  });
  assert.throws(() => rpc.parsePeers(['tcp://127.0.0.1:11#pubkey=invalid']), /peers\.public_key/);
  assert.throws(() => rpc.encode(legacyRoom), /code/);
  assert.deepEqual(ops, ['parse_room_peers', 'encode_room']);
});

test('ordinary serialization cannot revive a stale legacy field', () => {
  const stale = new Map<string, Object>([['easyTierCode', code], ['future', 42]]);
  assert.deepEqual(preservedPrefsFields(stale), { future: 42 });
  assert.deepEqual(preservedPrefsFields(stale, code), { easyTierCode: code, future: 42 });
});

for (const phase of ['seal', 'first flush', 'read-back', 'wrong room', 'cleanup flush']) {
  test('legacy is retained after failed ' + phase + ' and next launch retries', async (t) => {
    const { store, read } = fixture(t);
    const put = store.writeRoomPrefs;
    store.writeRoomPrefs = async (enc, enabled, remove) => {
      if ((enc !== undefined && phase === 'first flush') || (remove && phase === 'cleanup flush')) throw Error('storage unavailable');
      return put(enc, enabled, remove);
    };
    const encrypt = async (data: string) => { if (phase === 'seal') throw Error('locked'); return seal(data); };
    const decrypt = async (data: string) => {
      if (phase === 'read-back') throw Error('locked');
      return phase === 'wrong room' ? 'other' : open(data);
    };
    await assert.rejects(restoreRoom(store, encrypt, decrypt, decode));
    assert.equal(read().easyTierCode, code);
    await store.writeRoomPrefs(undefined, undefined, false);
    assert.equal(read().easyTierCode, code);
    store.writeRoomPrefs = put;
    assert.deepEqual(await restoreRoom(store, seal, open, decode), legacyRoom);
    assert.ok(!('easyTierCode' in read()));
  });
}
