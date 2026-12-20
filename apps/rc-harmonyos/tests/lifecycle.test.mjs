import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { registerHooks, stripTypeScriptTypes } from 'node:module';
import { afterEach, beforeEach, test } from 'node:test';
import { setImmediate as flush } from 'node:timers/promises';

const backgroundTaskManager = {};
const wantAgent = { OperationType: { START_ABILITY: 1 }, WantAgentFlags: { UPDATE_PRESENT_FLAG: 1 } };
const PiPWindow = { PiPTemplateType: { VIDEO_LIVE: 1 }, PiPState: { ABOUT_TO_START: 1, STARTED: 2, STOPPED: 3, ERROR: 4 } };
const systemShare = {};
const userAuth = {
  UserAuthType: { FINGERPRINT: 1, FACE: 2, PIN: 3 }, AuthTrustLevel: { ATL1: 1 }, UserAuthResultCode: { SUCCESS: 0 },
};
const cryptoFramework = { createRandom: () => ({ generateRandomSync: n => ({data:new Uint8Array(n)}) }) };
globalThis.lifecycleKit = { backgroundTaskManager, wantAgent, PiPWindow, systemShare, userAuth, cryptoFramework };
const hooks = registerHooks({
  resolve(name, ctx, next) {
    if (name.startsWith('@kit.')) return {url:'fixture:lifecycle', shortCircuit:true};
    if (name === './PlatformPolicy') return next('./PlatformPolicy.ts', ctx);
    return next(name, ctx);
  },
  load(url, ctx, next) {
    if (url === 'fixture:lifecycle') return { format:'module', shortCircuit:true,
      source: 'export const {backgroundTaskManager, wantAgent, PiPWindow, systemShare, userAuth, cryptoFramework, common, Want} = globalThis.lifecycleKit;' };
    if (url.endsWith('.ets')) return { format:'module', shortCircuit:true,
      source:stripTypeScriptTypes(readFileSync(new URL(url), 'utf8')) };
    return next(url, ctx);
  },
});
const { TransferTask } = await import('../entry/src/main/ets/TransferTask.ts');
const { PreviewWindow } = await import('../entry/src/main/ets/PreviewWindow.ets');
const { receiveShare } = await import('../entry/src/main/ets/ShareInbox.ets');
const { LocalAuth } = await import('../entry/src/main/ets/LocalAuth.ts');
hooks.deregister();
delete globalThis.lifecycleKit;

let events, task;
const ctx = { abilityInfo: {bundleName:'test', name:'Main'} };
beforeEach(t => {
  t.mock.timers.enable({apis:['Date', 'setTimeout', 'setInterval'], now:1000000});
  events = [];
  wantAgent.getWantAgent = async a => { assert.equal(a.wants[0].bundleName, 'test'); return {}; };
  backgroundTaskManager.startBackgroundRunning = async (_, modes) => { assert.deepEqual(modes, ['dataTransfer']); events.push('start'); };
  backgroundTaskManager.stopBackgroundRunning = async () => { events.push('stop'); };
  task = new TransferTask();
  task.attach(ctx, () => events.push('denied'), () => events.push('tick'));
});
afterEach(() => { task.dispose(); delete globalThis.AppStorage; });

test('background activity monitor releases an idle transfer immediately', async t => {
  task.update(false, true, true);
  await flush();
  task.update(false, true, false);
  t.mock.timers.tick(1000);
  task.update(false, false, false);
  await flush();
  t.mock.timers.tick(180000);
  assert.deepEqual(events, ['start', 'tick', 'stop']);
});

test('resume cancels the old deadline; a new hidden interval has exactly three minutes', async t => {
  task.update(true, false, true);
  await flush();
  task.update(true, false, false);
  t.mock.timers.tick(5000);
  task.update(true, false, true);
  t.mock.timers.tick(180000);
  task.update(true, false, false);
  t.mock.timers.tick(179999);
  assert.equal(events.includes('stop'), false);
  t.mock.timers.tick(1);
  await flush();
  assert.deepEqual(events.filter(x => x !== 'tick'), ['start', 'stop']);
  task.update(true, false, true);
  await flush();
  assert.equal(events.at(-1), 'start');
});

test('an in-flight grant is stopped after dispose and a late WantAgent cannot start a hidden task', async () => {
  const waiting = Promise.withResolvers();
  wantAgent.getWantAgent = () => waiting.promise;
  task.update(true, false, true);
  task.update(true, false, false);
  waiting.resolve({});
  await flush();
  assert.deepEqual(events, []);
  const start = Promise.withResolvers();
  backgroundTaskManager.startBackgroundRunning = () => { events.push('start'); return start.promise; };
  task.update(true, false, true);
  await flush();
  task.dispose();
  start.resolve();
  await flush();
  assert.deepEqual(events, ['start', 'stop']);
});

test('a denial is not retried in a tight loop; stop errors have bounded retries', async t => {
  const start = backgroundTaskManager.startBackgroundRunning;
  backgroundTaskManager.startBackgroundRunning = async () => { throw Error(); };
  task.update(true, false, true);
  await flush();
  task.update(true, false, true);
  task.update(true, false, false);
  backgroundTaskManager.startBackgroundRunning = start;
  task.update(true, false, true);
  await flush();
  backgroundTaskManager.stopBackgroundRunning = async () => { events.push('stop'); throw Error(); };
  task.dispose();
  await flush();
  for (let i = 0; i < 5; i++) { t.mock.timers.tick(5000); await flush(); }
  assert.deepEqual(events, ['denied', 'start', 'stop', 'stop', 'stop', 'stop']);
});

test('PiP uses one surface, ignores late creation and returns control only once', async () => {
  let listener;
  const ctrl = {
    on: (_, cb) => { listener = cb; }, off: () => {}, startPiP: async () => { events.push('start'); listener(1); },
    stopPiP: async () => events.push('stop'), updateContentSize: (w,h) => events.push([w,h]),
  };
  const view = new PreviewWindow(), surface = {};
  const start = () => view.start(ctx, surface, 16/9, active => events.push(active), () => events.push('failed'));
  const waiting = Promise.withResolvers();
  PiPWindow.create = () => waiting.promise;
  const late = start();
  view.close();
  waiting.resolve(ctrl);
  await late;
  assert.deepEqual(events, []);
  PiPWindow.create = async args => { assert.equal(args.componentController, surface); return ctrl; };
  await Promise.all([start(), start()]);
  listener(2);
  view.resize(1920, 1080);
  listener(3);
  listener(1);
  assert.deepEqual(events, ['start', true, [1920,1080], false]);
});

test('system shares ignore superseded requests, non-share Wants and late errors after cancellation', async () => {
  const store = new Map();
  globalThis.AppStorage = { get:k => store.get(k), setOrCreate:(k,v) => store.set(k,v) };
  const want = {action:'ohos.want.action.sendData', peer:'external'};
  const old = Promise.withResolvers();
  systemShare.getSharedData = () => old.promise;
  const first = receiveShare(want,'test');
  systemShare.getSharedData = async () => ({getRecords:() => [{content:'new'}]});
  await receiveShare(want,'test');
  old.resolve({getRecords:() => [{content:'old'}]});
  await first;
  await receiveShare({action:'ohos.want.action.home'},'test');
  assert.deepEqual(JSON.parse(store.get('incomingShare')).draft,{text:'new',uris:[]});
  systemShare.getSharedData = async () => { throw Error(); };
  const pending = receiveShare(want,'test');
  store.set('incomingShare','');
  await pending;
  assert.equal(store.get('incomingShare'),'');
});

test('UserAuth ignores stale success after cancel, timeout, or a new prompt', async t => {
  const auth = new LocalAuth();
  const listeners = [];
  userAuth.getAvailableStatus = () => {};
  userAuth.getUserAuthInstance = params => {
    assert.equal(params.challenge.length,32);
    return {on:(_, cb) => listeners.push(cb), off:()=>{}, cancel:()=>{}, start:()=>{}};
  };
  const a = auth.confirm(false);
  const b = auth.confirm(true);
  listeners[0].onResult({result:0});
  listeners[1].onResult({result:0});
  assert.equal(await a, false);
  assert.equal(await b, true);
  const c = auth.confirm(true);
  t.mock.timers.tick(60000);
  listeners[2].onResult({result:0});
  assert.equal(await c, false);
  userAuth.getAvailableStatus = () => { throw Error(); };
  assert.equal(await auth.confirm(false), false);
});
