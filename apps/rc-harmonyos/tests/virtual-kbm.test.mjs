import assert from 'node:assert/strict';
import test from 'node:test';
import { registerHooks } from 'node:module';
import { DEFAULT_KBM_PROFILES, charToScan, fKeyScan } from '../entry/src/main/ets/Remote.ts';
import {
  KBM_MAX_BYTES, KBM_MAX_CONTROLS, addControl, bindingKeys, controlLabel, encodeKbm,
  fromTemplate, hitControl, kbmBox, kbmScan, makeBinding, moveControl, newControl, parseKbm, withControls,
} from '../entry/src/main/ets/KbmLayout.ts';
import { KbmGyro, KbmInput, gyroActive } from '../entry/src/main/ets/KbmInput.ts';

function androidLayout() {
  return {
    v: 2, name: 'FPS', cameraMode: 'fps_look', sensitivity: 1, opacity: 0.75,
    layouts: {
      landscape: [
        { id: 'wasd', type: 'stick', x: 15, y: 73, haptic: 'light' },
        { id: 'fire', type: 'fire_aim', x: 85, y: 67, scale: 1.35, triggerMode: 'turbo', turboRateHz: 10,
          binding: { mouseAction: 'LMB', label: '' }, haptic: 'strong' },
        { id: 'Space', type: 'key', x: 74, y: 86, binding: { keyIds: ['Space'], label: '' } },
        { id: 'wheel', type: 'wheel', x: 29, y: 47, sectors: [
          { index: 1, binding: { keyIds: ['C', 'Ctrl'] } }, { index: 4, binding: null },
        ] },
      ],
      portrait: [{ id: 'empty', type: 'key', x: 50, y: 50, binding: null }],
    },
  };
}

test('both existing presets keep all scan codes, mouse buttons, and remain immutable while editing', () => {
  for (const preset of DEFAULT_KBM_PROFILES) {
    const original = JSON.stringify(preset);
    const p = fromTemplate(preset);
    assert.equal(p.layouts.landscape.length, preset.buttons.length);
    for (const [i, button] of preset.buttons.entries()) {
      const c = p.layouts.landscape[i];
      if (button.isWasd) assert.equal(c.type, 'stick');
      else if (button.scan) assert.equal(kbmScan(c.binding.keyIds[0]), button.scan);
      else assert.equal(c.binding.mouseAction, ['LMB', 'RMB'][button.mouseButton]);
    }
    assert.equal(encodeKbm(parseKbm(encodeKbm(p))), encodeKbm(p));
    const next = withControls(p, true, []);
    assert.equal(next.layouts.portrait.length, 0);
    assert.deepEqual(next.layouts.landscape, p.layouts.landscape);
    assert.equal(JSON.stringify(preset), original);
  }
  for (const id of '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ') assert.equal(kbmScan(id), charToScan(id));
  for (let f = 1; f <= 12; f++) assert.equal(kbmScan(`F${f}`), fKeyScan(f));
  assert.equal(kbmScan('Up'), 0xe048);
  assert.equal(kbmScan('constructor'), 0);
});

test('Android v2 layout round trip normalizes missing options, explicit empty bindings, and wheel slots', () => {
  const obj = androidLayout();
  obj.id = 'fps';
  obj.builtin = true;
  obj.layouts.landscape[1].binding.label = 'Esc';
  const profile = parseKbm(JSON.stringify(obj));
  assert.equal(profile.gyroMode, 'off');
  assert.equal(profile.gyroSensitivity, 1);
  assert.equal(profile.blankTapMode, 'off');
  assert.equal(profile.id, undefined);
  assert.equal(profile.builtin, undefined);
  assert.equal(controlLabel(profile.layouts.landscape[1]), 'LMB');
  const wheel = profile.layouts.landscape[3];
  assert.equal(wheel.sectors.length, 6);
  assert.equal(wheel.sectors[0].binding, null);
  assert.deepEqual(bindingKeys(wheel.sectors[1].binding), ['Ctrl', 'C']);
  assert.equal(profile.layouts.portrait[0].binding, null);
  assert.deepEqual(parseKbm(encodeKbm(profile)), profile);
});

test('share code rejects malformed JSON, escaped duplicate fields, oversized UTF-8 and deep nesting', () => {
  const raw = JSON.stringify(androidLayout());
  for (const bad of ['', null, 7, 'null', '[]', '{', raw + '{}', raw + 'text',
    raw.replace('"v":2', '"v":1,"\\u0076":2'),
    raw.replace('"type":"stick"', '"type":"key","type":"stick"'),
    raw.replace('"x":15', '"x":1e400'), raw.replace('"x":15', '"x":NaN'),
    raw.replace('"name":"FPS"', '"name":"\\ud800"'),
    raw.replace('"v":2', '"__proto__":{},"v":2'),
    raw.replace('"v":2', '"v":2,"id":' + '['.repeat(20) + ']'.repeat(20)),
    ' '.repeat(KBM_MAX_BYTES) + raw, raw.replace('FPS', '汉字').padEnd(KBM_MAX_BYTES, ' '),
  ]) assert.equal(parseKbm(bad), null);
  const escaped = androidLayout();
  escaped.name = '标题 {"name":"test"} \\';
  assert.equal(parseKbm(JSON.stringify(escaped)).name, escaped.name);
});

test('wrong types, duplicate IDs, unsupported commands, forged combos, invalid rates and bounds fail atomically', () => {
  for (const modify of [
    p => p.v = 1, p => p.v = '2', p => p.name = 'a\u202eb', p => p.name = 'a'.repeat(33),
    p => p.id = { cmd: 'x' }, p => p.builtin = 1, p => p.hapticLevel = 'unknown',
    p => p.gyroMode = 'background', p => p.gyroSensitivity = 3.1, p => p.cameraMode = 'cmd',
    p => p.opacity = 0, p => p.blankTapMode = 'yes', p => p.layouts.portrait = {},
    (p, c) => c.push(c[0]), (p, c) => c[1].id = ' ', (p, c) => c[1].type = 'macro',
    (p, c) => c[0].x = 99, (p, c) => c[0].y = '70', (p, c) => c[1].scale = 9,
    (p, c) => c[0].haptic = 'max', (p, c) => c[1].triggerMode = 'forever',
    (p, c) => c[1].turboRateHz = 3, (p, c) => c[1].turboRateHz = 13, (p, c) => c[1].turboRateHz = 6.5,
    (p, c) => c[1].binding.scan = 30, (p, c) => c[1].binding.mouseAction = 'None',
    (p, c) => c[1].binding.keyIds = ['A'], (p, c) => c[2].binding.keyIds = ['Esc', 'Esc'],
    (p, c) => c[2].binding.keyIds = ['Alt', 'Q', 'W', 'E', 'R'], (p, c) => c[2].binding.keyIds = ['LMB'],
    (p, c) => c[2].binding.keyIds = ['constructor'], (p, c) => c[2].binding.keyIds = [],
    (p, c) => delete c[2].binding, (p, c) => c[3].sectors[0].index = 6,
    (p, c) => c[3].sectors[0].index = 4, (p, c) => c[3].sectors[1].binding = { action: 'run' },
    p => p.layouts.portrait = Array.from({ length: 25 }, (_, i) => newControl('k' + i, 'key')),
  ]) {
    const p = androidLayout();
    modify(p, p.layouts.landscape);
    assert.equal(parseKbm(JSON.stringify(p)), null, String(modify));
  }
});

test('add, remove, rebind, and drag clamp to the actual drawing area with stable identifiers', () => {
  const items = [];
  for (let i = 0; i < KBM_MAX_CONTROLS; i++) items.push(addControl(items, 'key'));
  assert.equal(new Set(items.map(c => c.id)).size, KBM_MAX_CONTROLS);
  assert.equal(addControl(items, 'wheel'), null);
  const [removed] = items.splice(5, 1);
  const wheel = addControl(items, 'wheel');
  assert.equal(wheel.id, removed.id);
  assert.equal(wheel.sectors.length, 6);
  assert.deepEqual(bindingKeys(makeBinding(['RMB', 'Alt', 'Ctrl'])), ['Ctrl', 'Alt', 'RMB']);
  assert.equal(makeBinding(['RMB', 'A']), null);
  const c = newControl('key', 'key');
  const moved = moveControl(c, -100, 1200, 320, 200);
  assert.deepEqual(kbmBox(moved, 320, 200), { cx: 24, cy: 176, size: 48 });
  assert.deepEqual(kbmBox(moved, 20, 20), { cx: 10, cy: 10, size: 20 });
  assert.equal(moveControl(c, NaN, 0, 1, 1), c);
  assert.equal(c.x, 50);
  const top = newControl('top', 'key');
  assert.equal(hitControl([c, top], 160, 100, 320, 200, ''), top);
  assert.equal(hitControl([c, top], 160, 100, 320, 200, c.id), c);
  assert.equal(hitControl([c, top], 1, 1, 320, 200, ''), null);
});

function rig() {
  const events = [];
  const timers = new Map();
  let timer = 0;
  const input = new KbmInput({
    scan: kbmScan,
    key: (code, down) => events.push(['k', code, down]),
    button: (id, down) => events.push(['b', id, down]),
    wheel: delta => events.push(['w', delta]),
    delta: (x, y) => events.push(['m', x, y]),
    later: (run, ms) => { timers.set(++timer, { run, ms }); return timer; },
    cancel: id => timers.delete(id),
  });
  const profile = fromTemplate(DEFAULT_KBM_PROFILES[0]);
  const down = (id, c, x = 50, y = 50) => {
    input.down(id, x, y, c, { cx: 50, cy: 50, size: 100 }, profile);
  };
  const tick = () => {
    const [id, task] = timers.entries().next().value;
    timers.delete(id);
    task.run();
    return task.ms;
  };
  return { input, profile, events, timers, down, tick };
}

test('WASD and independent controls share key ownership; release clears all active contacts and toggles', () => {
  const { input, events, profile, down } = rig();
  const key = newControl('w', 'key');
  key.binding = makeBinding(['W']);
  down(1, newControl('stick', 'stick'), 50, 0);
  down(2, key);
  input.move(1, 100, 0, profile);
  input.finish(2, false);
  assert.deepEqual(events, [['k', 17, true], ['k', 32, true]]);
  input.move(1, 50, 50, profile);
  assert.deepEqual(events.slice(-2), [['k', 17, false], ['k', 32, false]]);
  const aim = newControl('aim', 'key');
  aim.binding = makeBinding(['Ctrl', 'RMB']);
  aim.triggerMode = 'toggle';
  down(3, aim);
  input.finish(3, false);
  assert.equal(input.aiming(), true);
  input.release();
  input.release();
  assert.equal(input.aiming(), false);
  assert.deepEqual(input.pressed(), []);
  assert.deepEqual(events.slice(-4), [['k', 29, true], ['b', 1, true], ['b', 1, false], ['k', 29, false]]);
});

test('turbo uses distinct press and gap edges, sustains gyro aim, and ignores old callbacks after focus loss', () => {
  const { input, events, timers, down, tick } = rig();
  const fire = newControl('fire', 'fire_aim');
  fire.triggerMode = 'turbo';
  fire.turboRateHz = 8;
  down(9, fire);
  assert.equal(input.aiming(), true);
  const hold = tick();
  assert.equal(input.aiming(), true);
  assert.equal(hold + tick(), 125);
  const stale = timers.values().next().value.run;
  input.release();
  assert.equal(input.aiming(), false);
  assert.equal(timers.size, 0);
  assert.deepEqual(events, [['b', 0, true], ['b', 0, false], ['b', 0, true], ['b', 0, false]]);
  down(9, fire);
  stale();
  assert.equal(timers.size, 1);
  tick();
  const gap = timers.values().next().value.run;
  input.finish(9, false);
  gap();
  assert.equal(timers.size, 0);
  assert.equal(events.length, 6);
});

test('wheel selection and cancellation, fire / look dragging, and mouse scroll tap respect ownership', () => {
  const { input, events, down, profile, tick, timers } = rig();
  const wheel = newControl('wheel', 'wheel');
  down(1, wheel);
  input.move(1, 50, 5, profile);
  assert.equal(input.wheel.index, 0);
  input.release();
  assert.deepEqual(events, []);
  down(1, wheel);
  input.move(1, 50, 5, profile);
  input.finish(1, false);
  assert.deepEqual(events, [['k', 2, true]]);
  assert.equal(tick(), 60);
  assert.deepEqual(events, [['k', 2, true], ['k', 2, false]]);
  down(2, newControl('fire', 'fire_aim'));
  input.move(2, 70, 40, profile);
  input.finish(2, false);
  assert.deepEqual(events.slice(-3), [['b', 0, true], ['m', 20, -10], ['b', 0, false]]);
  const scroll = newControl('scroll', 'key');
  scroll.binding = makeBinding(['Ctrl', 'WheelDown']);
  scroll.triggerMode = 'tap';
  down(3, scroll);
  input.finish(3, false);
  const stale = timers.values().next().value.run;
  input.release();
  stale();
  assert.equal(timers.size, 0);
  assert.deepEqual(events.slice(-3), [['k', 29, true], ['w', -120], ['k', 29, false]]);
});

test('gyro maps all four rotations, rejects invalid samples, carries fractions, limits stalls and resets', () => {
  const gyro = new KbmGyro();
  const output = [];
  const sample = (ns, x, y, rotation, sensitivity = 1) => {
    gyro.sample(ns, x, y, 0, rotation, sensitivity, (dx, dy) => output.push([dx, dy]));
  };
  for (let r = 0; r <= 3; r++) {
    sample(1, 1, 2, r);
    sample(10000001, 1, 2, r);
  }
  assert.deepEqual(output, [[-8, -4], [-4, 8], [8, 4], [4, -8]]);
  gyro.reset();
  sample(1, 0, 1, 0);
  sample(10000001, 0, 0.01, 0);
  sample(20000001, NaN, 0, 0);
  sample(10000000, 0, 1, 0);
  assert.equal(output.length, 4);
  for (let i = 1; i <= 3; i++) sample(10000001 + i * 10000000, 0, 0.1, 0);
  assert.deepEqual(output.at(-1), [-1, 0]);
  gyro.reset();
  sample(1, 0, 1, 2);
  sample(1000000001, 0, 1, 2, 5);
  assert.deepEqual(output.at(-1), [63, 0]);
  assert.equal(gyroActive('off', true, true), false);
  assert.equal(gyroActive('always', false, true), false);
  assert.equal(gyroActive('always', true, false), true);
  assert.equal(gyroActive('aim_or_fire', true, false), false);
  assert.equal(gyroActive('aim_or_fire', true, true), true);
});

// Substitute only the HarmonyOS kit boundary. Exercise the production store and
// sensor lifecycle rather than copying their implementation into a test fixture.
test('Preferences recovery, rollback, sensor registration and stale sample fencing', async () => {
  const hooks = registerHooks({
    resolve(specifier, context, next) {
      if (specifier.startsWith('@kit.')) return { shortCircuit: true, url: 'kbm:mock-kits' };
      if (specifier === './KbmLayout' || specifier === './KbmInput') return next(specifier + '.ts', context);
      return next(specifier, context);
    },
    load(url, context, next) {
      if (url !== 'kbm:mock-kits') return next(url, context);
      return { shortCircuit: true, format: 'module',
        source: 'export const preferences = {}, display = {}, sensor = { SensorId: { GYROSCOPE: 2 } };' };
    },
  });
  try {
    const { preferences, sensor, display } = await import('kbm:mock-kits');
    const { KbmStore, KbmDevice } = await import('../entry/src/main/ets/KbmDevice.ts');
    const data = new Map();
    let fail = false;
    preferences.getPreferencesSync = () => ({
      getSync: (k, fallback) => data.get(k) ?? fallback,
      putSync: (k, v) => data.set(k, v),
      flush: async () => { if (fail) throw new Error('disk full'); },
    });
    const store = new KbmStore({});
    const profile = fromTemplate(DEFAULT_KBM_PROFILES[0]);
    assert.equal(store.custom(), null);
    await store.save(profile);
    const reopened = new KbmStore({});
    assert.equal(reopened.selected(), 2);
    assert.deepEqual(reopened.custom(), profile);
    await reopened.select(1);
    fail = true;
    await assert.rejects(reopened.save({ ...profile, gyroMode: 'always' }));
    assert.equal(store.selected(), 1);
    assert.deepEqual(store.custom(), profile);
    data.set('custom_v2', '{broken');
    assert.equal(reopened.custom(), null);

    let rotation = 0;
    const listeners = new Set();
    const displayListeners = new Set();
    sensor.getSingleSensorSync = () => ({});
    sensor.on = (type, cb, options) => {
      assert.equal(type, 2);
      assert.equal(options.interval, 'game');
      listeners.add(cb);
    };
    sensor.off = (type, cb) => listeners.delete(cb);
    display.getDefaultDisplaySync = () => ({ rotation });
    display.on = (event, cb) => displayListeners.add(cb);
    display.off = (event, cb) => displayListeners.delete(cb);
    const output = [];
    const device = new KbmDevice((x, y) => output.push([x, y]));
    const sample = timestamp => ({ x: 1, y: 0, z: 0, timestamp });
    device.open();
    device.sync(true, 1);
    device.sync(true, 1);
    assert.equal(listeners.size, 1);
    const first = [...listeners][0];
    first(sample(1));
    first(sample(10000001));
    rotation = 1;
    for (const cb of displayListeners) cb(0);
    first(sample(20000001));
    first(sample(30000001));
    assert.deepEqual(output, [[0, -4], [-4, 0]]);
    device.stop();
    assert.equal(listeners.size + displayListeners.size, 0);
    device.sync(true, 1);
    first(sample(40000001));
    first(sample(50000001));
    assert.equal(output.length, 2);
    device.close();
    device.sync(true, 1);
    assert.equal(listeners.size + displayListeners.size, 0);
    sensor.on = () => { throw new Error('no gyroscope'); };
    const unsupported = new KbmDevice(() => assert.fail('Unexpected motion'));
    unsupported.open();
    unsupported.sync(true, 1);
    assert.equal(unsupported.available, false);
    assert.equal(listeners.size + displayListeners.size, 0);
  } finally {
    hooks.deregister();
  }
});
