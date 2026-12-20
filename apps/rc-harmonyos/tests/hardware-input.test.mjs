import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';
import test from 'node:test';
import {
  GP_A, GP_B, GP_DPAD_LEFT, GP_DPAD_RIGHT, GP_DPAD_UP, GP_GUIDE, GP_LTHUMB, GP_RTHUMB, GP_Y,
} from '../entry/src/main/ets/Remote.ts';

// Node requires .ts whereas the production import must be extensionless in ArkTS.
const file = new URL('../entry/src/main/ets/HardwareInput.ts', import.meta.url);
const hooks = registerHooks({
  resolve(name, context, next) {
    if (context.parentURL === file.href && name === './Remote') return next('./Remote.ts', context);
    return next(name, context);
  },
});
const { NativeContacts, PenInput, PhysicalGamepads, RelativeMouse, WindowCursorLock } = await import(file);
hooks.deregister();

test('relative mouse prefers raw counts even at a fixed cursor and never double-counts movement', () => {
  const mouse = new RelativeMouse();
  assert.deepEqual(mouse.move(10, 30, 9, -7), [9, -7]);
  assert.deepEqual(mouse.move(10, 30, -5, 0), [-5, 0]);
  assert.deepEqual(mouse.move(40, 50, 3, 1), [3, 1]);
  assert.deepEqual(mouse.move(44, 45, 0, 0), [4, -5]);
  assert.deepEqual(mouse.move(44, 45, 45000, -45000), [32767, -32768]);
});

test('bounded relative fallback keeps subpixels and resets the baseline on leave or mode changes', () => {
  const mouse = new RelativeMouse();
  assert.deepEqual(mouse.move(100, 90), [0, 0]);
  assert.deepEqual(mouse.move(100.5, 89.25), [0, 0]);
  assert.deepEqual(mouse.move(101.25, 88.75, NaN, 0), [1, -1]);
  mouse.reset();
  assert.deepEqual(mouse.move(250, 500), [0, 0]);
  assert.deepEqual(mouse.move(250.75, 499.25), [0, 0]);
});

test('failed locks do not claim ownership; unlock failures can retry until the OS drops focus', () => {
  const calls = [];
  let allowed = false;
  const lock = new WindowCursorLock((id, on) => { calls.push([id, on]); return allowed; });
  assert.equal(lock.acquire(-1), false);
  assert.equal(lock.acquire(7), false);
  assert.equal(lock.locked, false);
  allowed = true;
  assert.equal(lock.acquire(8), true);
  assert.equal(lock.acquire(9), false);
  allowed = false;
  assert.equal(lock.release(false), false);
  assert.equal(lock.locked, true);
  assert.equal(lock.release(true), true);
  assert.equal(lock.locked, false);
  assert.equal(lock.release(false), true);
  assert.deepEqual(calls, [[7, true], [8, true], [8, false], [8, false]]);
});

test('pen hover never presses, tip is not a barrel button, and tool changes apply to the next stroke', () => {
  const frames = [];
  const pen = new PenInput((...args) => frames.push(args));
  pen.sample(0, -1, 20, 30, 1, 110, -94, false);
  pen.sample(1, 5, 21, 32, 0, 0, 4.4, false);
  pen.sample(0, -1, 20, 30, 1, 0, 0, true);
  pen.sample(2, 5, 23, 34, 0.25, 0, 1, true);
  pen.sample(3, 5, 24, 35, 0.5, 0, 1, true);
  pen.sample(1, 6, 33, 43, 2, 0, 0, true);
  pen.cancel();
  pen.cancel();
  pen.sample(2, 6, 44, 44, 1, 0, 0, false);
  assert.equal(pen.writing, false);
  assert.deepEqual(frames, [
    [0, 20, 30, 0, 90, -90, 0], [1, 21, 32, 0, 0, 4, 0], [2, 23, 34, 256, 0, 1, 0],
    [3, 24, 35, 0, 0, 1, 0], [1, 33, 43, 1024, 0, 0, 2], [4, 33, 43, 0, 0, 0, 2],
  ]);
});

test('native contacts use stable slots and send released points even if omitted from the live touch list', () => {
  const fingers = new NativeContacts();
  fingers.point(23, 1, 50, 60);
  assert.deepEqual([...fingers.finish(false)], [0, 1, 50, 60]);
  fingers.point(513, 1, 10, 20);
  assert.deepEqual([...fingers.finish(false)], [0, 2, 50, 60, 1, 1, 10, 20]);
  fingers.point(23, 3, 55, 66);
  assert.deepEqual([...fingers.finish(false)], [0, 3, 55, 66, 1, 2, 10, 20]);
  assert.deepEqual([...fingers.finish(true)], [1, 4, 10, 20]);
  fingers.point(513, 2, 22, 23);
  assert.equal(fingers.finish(false), undefined);
  assert.equal(fingers.active, false);
});

test('gamepad keys preserve keyboard arrows and separate digital and analog D-pad / trigger state', () => {
  const frames = [];
  const pads = new PhysicalGamepads((...args) => frames.push(args));
  assert.equal(pads.key(2, 2012, true, false), false);
  assert.equal(pads.key(2, 2017, true, false), false);
  assert.equal(pads.key(99, 2301, false, true), true);
  assert.equal(frames.length, 0);
  pads.key(3, 2301, true, true);
  pads.key(3, 2301, true, true);
  assert.deepEqual(frames, [[0, 1, GP_A, 0, 0, 0, 0, 0, 0]]);
  pads.key(3, 2012, true, true);
  pads.key(3, 2309, true, true);
  pads.axes(3, { hatX: -1, hatY: -1, gas: 1.2, brake: 0.5 });
  assert.deepEqual(frames.at(-1), [0, 1, GP_A | GP_DPAD_UP | GP_DPAD_LEFT, 255, 255, 0, 0, 0, 0]);
  pads.key(3, 2012, false, true);
  pads.key(3, 2309, false, true);
  assert.deepEqual(frames.at(-1), [0, 1, GP_A | GP_DPAD_UP | GP_DPAD_LEFT, 128, 255, 0, 0, 0, 0]);
  pads.axes(3, { hatX: 1, hatY: 0, gas: -1 });
  assert.deepEqual(frames.at(-1), [0, 1, GP_A | GP_DPAD_RIGHT, 128, 0, 0, 0, 0, 0]);
});

test('gamepad axes handle sparse updates, dead zone, vertical inversion and API 23 right-stick axes', () => {
  const frames = [];
  const pads = new PhysicalGamepads((...args) => frames.push(args));
  pads.axes(9, { x: 1, y: -1, z: -0.02, rz: 1 });
  assert.deepEqual(frames.at(-1), [0, 1, 0, 0, 0, 32767, 32767, 0, -32767]);
  pads.axes(9, { rx: -1, ry: -1, rz: 0, y: NaN });
  assert.deepEqual(frames.at(-1), [0, 1, 0, 0, 0, 32767, 32767, -32767, 32767]);
  pads.axes(9, { x: 0, y: 0, rx: 0, ry: 0 });
  assert.deepEqual(frames.at(-1), [0, 1, 0, 0, 0, 0, 0, 0, 0]);
});

test('four slots remain stable across unplug, mask updates, duplicates and focus loss', () => {
  const frames = [];
  const pads = new PhysicalGamepads((...args) => frames.push(args));
  for (const [id, key] of [[10, 2302], [20, 2305], [30, 2314], [40, 2315], [50, 2313]]) {
    pads.key(id, key, true, true);
  }
  assert.deepEqual(frames.map(row => row.slice(0, 3)), [
    [0, 1, GP_B], [1, 3, GP_Y], [2, 7, GP_LTHUMB], [3, 15, GP_RTHUMB],
  ]);
  pads.remove(20);
  pads.remove(20);
  assert.deepEqual(frames.at(-1), [1, 13, 0, 0, 0, 0, 0, 0, 0]);
  pads.key(50, 2313, true, true);
  assert.deepEqual(frames.at(-1), [1, 15, GP_GUIDE, 0, 0, 0, 0, 0, 0]);
  pads.release();
  pads.release();
  pads.key(50, 2313, false, true);
  assert.equal(frames.length, 7);
  assert.deepEqual(frames.at(-1), [0, 0, 0, 0, 0, 0, 0, 0, 0]);
  pads.key(40, 2301, true, true);
  assert.deepEqual(frames.at(-1), [0, 1, GP_A, 0, 0, 0, 0, 0, 0]);
});
