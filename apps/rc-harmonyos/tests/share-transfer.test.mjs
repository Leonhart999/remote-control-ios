import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';
import { randomUUID } from 'node:crypto';
import { beforeEach, test } from 'node:test';
import { validTransferText } from '../entry/src/main/ets/Remote.ts';

const ctx = {cacheDir:'/sandbox/cache'};
const src = 'file://photos/media/one%20file.jpg?grant=synthetic';
const input = Buffer.alloc(550000);
for (let i=0; i<input.length; i++) input[i] = i % 241;
const files = new Map();
let writes, sent, openHandles, allow;
const fileIo = {
  OpenMode:{READ_ONLY:1, CREATE:2, WRITE_ONLY:4, TRUNC:8},
  accessSync:() => true,
  async open(path,flags) {
    if (flags === 1 && path !== src) throw Error('access denied');
    if (flags !== 1) files.set(path,Buffer.alloc(0));
    openHandles++;
    return {fd:{path,pos:0}};
  },
  async read(fd,chunk) {
    const n = Math.min(input.length-fd.pos,chunk.byteLength);
    new Uint8Array(chunk).set(input.subarray(fd.pos,fd.pos+n));
    fd.pos+=n;
    return n;
  },
  async write(fd,chunk,{length}) {
    writes++;
    const n = Math.min(31001,length);
    files.set(fd.path,Buffer.concat([files.get(fd.path),Buffer.from(chunk,0,n)]));
    return n;
  },
  async fsync() {},
  async truncate() {},
  async close() { openHandles--; },
  async unlink(path) { files.delete(path); },
  async rmdir() {},
};
const sendFiles = str => { sent.push(JSON.parse(str)); return allow; };
globalThis.transferKit = { fileIo, util:{generateRandomUUID:randomUUID, TextEncoder:{create:() => { const e = new globalThis.TextEncoder(); return { encodeInto: s => e.encode(s) }; }}}, sendFiles, validTransferText };
const hooks = registerHooks({
  resolve(name,ctx,next) {
    if (name === './PlatformPolicy') return next('./PlatformPolicy.ts',ctx);
    if (name.startsWith('@kit.') || ['libentry.so','./Remote','./SecureStorage'].includes(name)) {
      return {url:'fixture:transfer',shortCircuit:true};
    }
    return next(name,ctx);
  },
  load(url,ctx,next) {
    if (url !== 'fixture:transfer') return next(url,ctx);
    return {format:'module',shortCircuit:true,source:`export const {fileIo,util,sendFiles,common,pasteboard,picker,image,
      photoAccessHelper,connection,vibrator,HapticLevel,validTransferText,EasyTierRoomStore,initSecureCore,UnlockVault,UnlockVaultEntry} = globalThis.transferKit;`};
  },
});
const { stageAndSendUris, clearUpload } = await import('../entry/src/main/ets/Services.ts');
hooks.deregister();
delete globalThis.transferKit;
beforeEach(() => { writes=0; sent=[]; openHandles=0; allow=true; files.clear(); });

test('upload staging handles short writes and partial final chunks without leaking URI parameters', async () => {
  assert.equal(await stageAndSendUris(ctx,'peer',[src]),true);
  assert.equal(sent.length,1);
  const {id,sources} = sent[0];
  assert.match(id,/^[a-f0-9]{32}$/);
  assert.equal(sources[0],`${ctx.cacheDir}/transfer/${id}/0_one file.jpg`);
  assert.deepEqual(files.get(sources[0]),input);
  assert.equal(openHandles,0);
  assert.ok(writes>3);
  await clearUpload('different');
  assert.equal(files.size,1);
  await clearUpload(id);
  assert.equal(files.size,0);
});

test('a declined queue, canceled share or unreadable item cannot leave a staged upload',async () => {
  assert.equal(await stageAndSendUris(ctx,'peer',[src,'file://missing/item']),false);
  assert.equal(files.size,0);
  writes=0;
  assert.equal(await stageAndSendUris(ctx,'peer',[src],()=>writes===0),false);
  assert.equal(files.size,0);
  assert.equal(sent.length,0);
  allow=false;
  assert.equal(await stageAndSendUris(ctx,'peer',[src]),false);
  assert.equal(sent.length,1);
  assert.equal(files.size,0);
  assert.equal(openHandles,0);
});
