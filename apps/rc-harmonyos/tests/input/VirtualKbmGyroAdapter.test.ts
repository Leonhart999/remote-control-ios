import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { runInNewContext } from 'node:vm';

test('the sensor adapter sends raw samples only while aiming, and rejects retired subscriptions', () => {
  const src = readFileSync(new URL('../../entry/src/main/ets/v2/input/VirtualKbmGyroController.ets', import.meta.url), 'utf8');
  const calls: unknown[] = [];
  const sample = (t: number) => ({ timestamp: t, x: 1, y: 2, z: 3 });
  let listener: (s: ReturnType<typeof sample>) => void;
  const sensor = { SensorId: { GYROSCOPE: 7 }, getSensorListSync: () => [{ sensorId: 7 }],
    on(_id: number, cb: typeof listener) { listener = cb; }, off(_id: number, cb: typeof listener) { assert.equal(cb, listener); } };
  const RcNative = { dispatchJson: (s: string) => { calls.push(JSON.parse(s)); return '{"ok":true}'; },
    feedGyro: (...args: number[]) => calls.push(args) };
  const Gyro = runInNewContext(stripTypeScriptTypes(src.replace(/^import .*$/gm, '').replace('export class', 'class')) +
    '\nVirtualKbmGyroController', { RcNative, sensor });
  let aim = false;
  const g = new Gyro(() => aim);
  g.start(8, 1, 0);
  listener!(sample(1e7));
  assert.deepEqual(calls, []);
  aim = true;
  listener!(sample(2e7)); listener!(sample(3e7));
  const old = listener!;
  g.start(8, 1, 2);
  listener!(sample(4e7));
  g.stop(); old(sample(5e7));
  g.start(9, 2, 3);
  old(sample(6e7));
  listener!(sample(8e7)); listener!(sample(9e7));
  aim = false;
  listener!(sample(10e7)); listener!(sample(11e7));
  assert.deepEqual(calls, [
    { op: 'set_gyro', token: 8, mode: 'mouse', sensitivity: 1 }, [8, 1, 2, 3, 0.01, 0],
    [8, 1, 2, 3, 0.01, 2], { op: 'set_gyro', token: 8, mode: 'off', sensitivity: 1 },
    { op: 'set_gyro', token: 9, mode: 'mouse', sensitivity: 2 }, [9, 1, 2, 3, 0.01, 3],
    { op: 'set_gyro', token: 9, mode: 'off', sensitivity: 2 },
  ]);
});
