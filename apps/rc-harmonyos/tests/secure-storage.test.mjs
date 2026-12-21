import assert from 'node:assert/strict';
import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { registerHooks } from 'node:module';
import { beforeEach, test } from 'node:test';

// No host filesystem or system keystore is accessed. Exercise the production
// migration and HUKS adapter using a private in-memory filesystem and Node's
// AES-GCM implementation in place of the device's HUKS service.
const context = { filesDir: '/fixture' };
let files, aliases, sessions, handles, legacy, started, faults;
const keyName = 'device.key.huks';
const vaultName = 'unlock.vault.huks';
const entry = { hostId: 'desk', secret: 'synthetic-PIN-321', isPin: true, autoUnlock: true, updatedAt: 15 };
const pathName = path => path.replace(/^\/fixture\/?/, '');
const tagNames = ['ALGORITHM', 'KEY_SIZE', 'PURPOSE', 'BLOCK_MODE', 'PADDING', 'AUTH_STORAGE_LEVEL',
  'NONCE', 'ASSOCIATED_DATA', 'AE_TAG'];
const params = options => Object.fromEntries(options.properties.map(p => [p.tag, p.value]));
const huks = {
  HuksTag: Object.fromEntries(tagNames.map(name => ['HUKS_TAG_' + name, name])),
  HuksKeyPurpose: { HUKS_KEY_PURPOSE_ENCRYPT: 1, HUKS_KEY_PURPOSE_DECRYPT: 2 },
  HuksAuthStorageLevel: { HUKS_AUTH_STORAGE_LEVEL_CE: 1, HUKS_AUTH_STORAGE_LEVEL_ECE: 2 },
  HuksKeyAlg: { HUKS_ALG_AES: 20 }, HuksKeySize: { HUKS_AES_KEY_SIZE_256: 256 },
  HuksKeyPadding: { HUKS_PADDING_NONE: 0 }, HuksCipherMode: { HUKS_MODE_GCM: 32 },
  async hasKeyItem(name, options) {
    if (faults.keystore) throw new Error('Keystore unavailable');
    assert.equal(params(options).AUTH_STORAGE_LEVEL, name.includes('device') ? 1 : 2);
    return aliases.has(name);
  },
  async generateKeyItem(name, options) {
    if (faults.keystore) throw new Error('Keystore unavailable');
    assert.ok(!aliases.has(name), 'must not replace an alias');
    assert.deepEqual(params(options), { ALGORITHM: 20, KEY_SIZE: 256, PURPOSE: 3, BLOCK_MODE: 32, PADDING: 0,
      AUTH_STORAGE_LEVEL: name.includes('device') ? 1 : 2 });
    aliases.set(name, randomBytes(32));
  },
  async initSession(name, options) {
    if (!aliases.has(name) || faults.keystore) throw new Error('Key not accessible');
    const handle = Symbol();
    const properties = params(options);
    assert.equal(properties.NONCE.length, 12);
    assert.equal(Buffer.from(properties.ASSOCIATED_DATA).toString(), name);
    assert.equal(properties.AUTH_STORAGE_LEVEL, name.includes('device') ? 1 : 2);
    sessions.set(handle, { key: aliases.get(name), properties });
    return { handle };
  },
  async finishSession(handle, options) {
    const { key, properties: p } = sessions.get(handle);
    if (faults.finish) throw new Error('HUKS failure');
    const encrypt = p.PURPOSE === 1;
    const cipher = (encrypt ? createCipheriv : createDecipheriv)('aes-256-gcm', key, p.NONCE);
    cipher.setAAD(p.ASSOCIATED_DATA);
    if (!encrypt) cipher.setAuthTag(p.AE_TAG);
    const result = [cipher.update(options.inData), cipher.final()];
    if (encrypt) result.push(cipher.getAuthTag());
    sessions.delete(handle);
    return { outData: new Uint8Array(Buffer.concat(result)) };
  },
  async abortSession(handle) { sessions.delete(handle); },
};
const fileIo = {
  OpenMode: { READ_ONLY: 0, WRITE_ONLY: 1, READ_WRITE: 2, CREATE: 64, TRUNC: 512, DIR: 65536, NOFOLLOW: 131072 },
  async listFile() {
    if (faults.list) throw new Error('EIO');
    return [...files.keys()];
  },
  async open(path, mode) {
    const name = pathName(path);
    if (!files.has(name) && name && !(mode & 64)) throw new Error('ENOENT');
    if ((mode & 512) || ((mode & 64) && !files.has(name))) files.set(name, new Uint8Array());
    const file = {
      fd: name,
      tryLock(exclusive) { assert.equal(exclusive, true); },
      async lock(exclusive) { assert.equal(exclusive, true); },
      unlock() {},
    };
    handles.add(file);
    return file;
  },
  async close(file) { handles.delete(file); },
  async stat(name) { return { size: files.get(name).length, isFile: () => true }; },
  async lstat(path) { return this.stat(pathName(path)); },
  async read(name, buffer) {
    const bytes = files.get(name);
    new Uint8Array(buffer).set(bytes);
    return faults.shortRead ? bytes.length - 1 : bytes.length;
  },
  async write(name, buffer) {
    assert.ok(name.endsWith('.huks.tmp'), 'only stage encrypted records');
    const bytes = new Uint8Array(buffer.slice(0));
    if (faults.corruptWrite) bytes[bytes.length - 1] ^= 1;
    files.set(name, bytes);
    return bytes.length;
  },
  async fsync(name) { if (faults.sync === name) throw new Error('No space'); },
  async rename(oldPath, newPath) {
    if (faults.rename) throw new Error('Interrupted before publish');
    files.set(pathName(newPath), files.get(pathName(oldPath)));
    files.delete(pathName(oldPath));
  },
  async unlink(path) {
    if (faults.cleanup) throw new Error('Interrupted after publish');
    files.delete(pathName(path));
  },
};
const preferences = {
  async getPreferences(ctx, options) {
    assert.equal(ctx, context);
    assert.equal(options.name, 'rc_unlock_vault');
    return {
      async has(key) { assert.equal(key, 'entries_v1'); return legacy !== null; },
      async get() { return legacy; },
    };
  },
  async deletePreferences() {
    if (faults.cleanup) throw new Error('Interrupted after publish');
    assert.ok(files.has(vaultName));
    legacy = null;
  },
};
const util = {
  TextEncoder: { create: () => ({ encodeInto: text => new TextEncoder().encode(text) }) },
  TextDecoder: { create: (enc, options) => ({ decodeToString: bytes => new TextDecoder(enc, options).decode(bytes) }) },
};
const cryptoFramework = { createRandom: () => ({ generateRandom: async length => ({ data: new Uint8Array(randomBytes(length)) }) }) };
async function initSecure(dir, tablet, seed) {
  assert.equal(dir, context.filesDir);
  assert.ok(files.has(keyName));
  assert.equal(seed.length, 32);
  started.push({ seed: seed.slice(), view: seed, tablet });
  return '';
}

globalThis.credentialFixture = { huks, fileIo, preferences, util, cryptoFramework, initSecure };
const hooks = registerHooks({
  resolve(specifier, ctx, next) {
    if (specifier === './HuksStorage') return next('./HuksStorage.ts', ctx);
    if (specifier.startsWith('@kit.') || specifier === 'libentry.so' || specifier === './Remote') {
      return { url: 'fixture:credential', shortCircuit: true };
    }
    return next(specifier, ctx);
  },
  load(url, ctx, next) {
    if (url !== 'fixture:credential') return next(url, ctx);
    const source = 'export const { huks, fileIo, preferences, util, cryptoFramework, initSecure, common, UnlockVaultMeta } = globalThis.credentialFixture;';
    return { format: 'module', shortCircuit: true, source };
  },
});
const { initSecureCore, UnlockVault } = await import('../entry/src/main/ets/SecureStorage.ts');
hooks.deregister();
delete globalThis.credentialFixture;

beforeEach(() => {
  files = new Map();
  aliases = new Map();
  sessions = new Map();
  handles = new Set();
  started = [];
  legacy = null;
  faults = {};
});

test('a fresh identity is sealed before use and reused across concurrent starts', async () => {
  assert.deepEqual(await Promise.all([initSecureCore(context, true), initSecureCore(context, false)]), ['', '']);
  assert.deepEqual(started[0].seed, started[1].seed);
  assert.equal(started[0].tablet, true);
  assert.equal(started[1].tablet, false);
  assert.deepEqual(started[0].view, new Uint8Array(32));
  assert.equal(aliases.size, 1);
  assert.ok(!files.has('device.key') && !files.has('device.key.tmp'));
  assert.equal(files.get(keyName).length, 1 + 12 + 32 + 16);
  assert.equal(Buffer.from(files.get(keyName)).indexOf(started[0].seed), -1);
  assert.equal(handles.size, 0);
});

test('legacy identity, interrupted publish and cleanup preserve the exact original seed', async () => {
  const seed = new Uint8Array(randomBytes(32));
  files.set('device.key', seed);
  files.set('store.json', new Uint8Array([1, 2]));
  faults.rename = true;
  assert.ok(await initSecureCore(context, false));
  assert.equal(started.length, 0);
  assert.ok(files.has('device.key') && files.has(keyName + '.tmp'));
  faults = { cleanup: true };
  assert.ok(await initSecureCore(context, false));
  assert.ok(files.has('device.key') && files.has(keyName));
  faults = {};
  assert.equal(await initSecureCore(context, false), '');
  assert.deepEqual(started[0].seed, seed);
  assert.ok(!files.has('device.key'));
  assert.deepEqual(files.get('store.json'), new Uint8Array([1, 2]));
});

test('never create a new identity for invalid legacy input, I/O errors or orphaned state', async () => {
  files.set('device.key', new Uint8Array(31));
  assert.ok(await initSecureCore(context, false));
  files.set('device.key', new Uint8Array(32));
  assert.ok(await initSecureCore(context, false));
  files.set('device.key', new Uint8Array(randomBytes(32)));
  faults.shortRead = true;
  assert.ok(await initSecureCore(context, false));
  files.clear();
  faults = { list: true };
  assert.ok(await initSecureCore(context, false));
  faults = {};
  files.set('store.json.bad.1', new Uint8Array([0]));
  assert.ok(await initSecureCore(context, false));
  files.clear();
  legacy = JSON.stringify({ desk: entry });
  assert.ok(await initSecureCore(context, false));
  assert.equal(aliases.size, 0);
  assert.equal(started.length, 0);
});

test('concurrent vault migration is not mistaken for a fresh installation with a missing identity', async () => {
  legacy = JSON.stringify({ desk: entry });
  const [error, meta] = await Promise.all([initSecureCore(context, false), UnlockVault.listMeta(context)]);
  assert.ok(error);
  assert.equal(meta.length, 1);
  assert.ok(files.has(vaultName));
  assert.ok(!files.has(keyName));
  assert.equal(started.length, 0);
});

test('protected identity errors cannot fall back to a leftover device.key or regenerate an alias', async () => {
  assert.equal(await initSecureCore(context, false), '');
  const original = files.get(keyName).slice();
  files.set('device.key', started[0].seed.slice());
  files.get(keyName)[20] ^= 1;
  assert.ok(await initSecureCore(context, false));
  assert.equal(sessions.size, 0);
  files.set(keyName, original);
  files.get('device.key')[3] ^= 1;
  assert.ok(await initSecureCore(context, false));
  files.delete('device.key');
  files.delete(keyName);
  assert.ok(await initSecureCore(context, false));
  files.set(keyName + '.tmp', new Uint8Array(0));
  assert.ok(await initSecureCore(context, false));
  files.delete(keyName + '.tmp');
  files.set(keyName, original);
  aliases.clear();
  assert.ok(await initSecureCore(context, false));
  assert.equal(aliases.size, 0);
  assert.equal(started.length, 1);
});

test('failed first key operations leave the legacy seed intact and can be retried', async () => {
  const seed = new Uint8Array(randomBytes(32));
  files.set('device.key.tmp', seed);
  faults.keystore = true;
  assert.ok(await initSecureCore(context, false));
  faults = { finish: true };
  assert.ok(await initSecureCore(context, false));
  assert.equal(sessions.size, 0);
  assert.deepEqual(files.get('device.key.tmp'), seed);
  faults = {};
  assert.equal(await initSecureCore(context, false), '');
  assert.deepEqual(started[0].seed, seed);
  assert.ok(!files.has('device.key.tmp'));
});

test('vault migrates only after read-back, retries cleanup and returns metadata without secrets', async () => {
  legacy = JSON.stringify({ desk: entry });
  faults.cleanup = true;
  await assert.rejects(UnlockVault.listMeta(context));
  assert.ok(legacy && files.has(vaultName));
  faults = {};
  const { secret, ...meta } = entry;
  assert.deepEqual(await UnlockVault.listMeta(context), [meta]);
  assert.equal(legacy, null);
  assert.deepEqual(await UnlockVault.get(context, 'desk'), entry);
  assert.equal(Buffer.from(files.get(vaultName)).indexOf(secret), -1);
  const oldNonce = files.get(vaultName).slice(1, 13);
  assert.equal(await UnlockVault.setAuto(context, 'desk', false), true);
  assert.notDeepEqual(files.get(vaultName).slice(1, 13), oldNonce);
  assert.equal((await UnlockVault.get(context, 'desk')).autoUnlock, false);
});

test('corrupt v1 data cannot be replaced or leaked in an error', async () => {
  for (const invalid of ['', 'null', '[]', 'bad-' + entry.secret, JSON.stringify({ other: entry }),
    JSON.stringify({ desk: { ...entry, autoUnlock: 'no' } })]) {
    legacy = invalid;
    await assert.rejects(UnlockVault.save(context, 'desk', 'changed', true, true), error => !error.message.includes(entry.secret));
    assert.equal(legacy, invalid);
    assert.ok(!files.has(vaultName));
  }
});

test('tampered or keyless vault never uses legacy data or overwrites protected entries', async () => {
  await UnlockVault.save(context, 'desk', entry.secret, true, true);
  const bytes = files.get(vaultName);
  legacy = JSON.stringify({ desk: entry });
  for (const at of [0, 1, 14, bytes.length - 1]) {
    bytes[at] ^= 1;
    await assert.rejects(UnlockVault.get(context, 'desk'));
    await assert.rejects(UnlockVault.remove(context, 'desk'));
    assert.equal(files.get(vaultName), bytes);
    bytes[at] ^= 1;
  }
  assert.ok(legacy);
  aliases.clear();
  await assert.rejects(UnlockVault.save(context, 'new', '1234', true, false));
  assert.equal(aliases.size, 0);
  assert.equal(sessions.size, 0);
});

test('failed updates preserve the committed vault; parallel mutations are serialized', async () => {
  assert.deepEqual(await UnlockVault.listMeta(context), []);
  assert.equal(await UnlockVault.save(context, '', 'x', false, true), false);
  assert.equal(await UnlockVault.save(context, '__proto__', 'x', false, true), false);
  assert.equal(await UnlockVault.setAuto(context, 'absent', true), false);
  assert.equal(await UnlockVault.remove(context, 'absent'), true);
  const secret = 'Synthetîc-测试-\"';
  await Promise.all(['one', 'two', 'three'].map(id => UnlockVault.save(context, id, secret, false, true)));
  assert.equal((await UnlockVault.listMeta(context)).length, 3);
  const original = files.get(vaultName).slice();
  for (const fault of [{ sync: vaultName + '.tmp' }, { corruptWrite: true }, { rename: true }, { keystore: true }]) {
    faults = fault;
    await assert.rejects(UnlockVault.remove(context, 'one'));
    assert.deepEqual(files.get(vaultName), original);
  }
  faults = {};
  assert.equal((await UnlockVault.get(context, 'one')).secret, secret);
  await UnlockVault.remove(context, 'one');
  assert.equal(await UnlockVault.get(context, 'one'), null);
  assert.equal(handles.size, 0);
});
