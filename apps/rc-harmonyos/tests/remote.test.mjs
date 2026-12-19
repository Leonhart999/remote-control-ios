import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { pairingCandidate, normalized, scanCode, deviceStatus } from '../entry/src/main/ets/Remote.ts';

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
});

test('a nearby device may still be using a relay', () => {
  const host = { status: 'online', on_lan: true, path: 'relay', rtt_ms: 31 };
  assert.match(deviceStatus(host), /relay · 31 ms/);
  assert.match(deviceStatus({ ...host, path: 'public' }), /public/);
  assert.match(deviceStatus({ ...host, path: 'direct' }), /LAN/);
  assert.equal(deviceStatus({ ...host, status: 'refused', error: 'Denied' }), 'Denied');
});

test('Node-API exports and mandatory Rust callbacks match the declared bridge', () => {
  const load = p => readFileSync(new URL(p, import.meta.url), 'utf8');
  const cpp = load('../entry/src/main/cpp/bridge.cpp');
  const dts = load('../entry/src/main/cpp/types/libentry/Index.d.ts');
  const rust = load('../../../crates/rc-ios/src/lib.rs').split('pub struct RcCallbacks {')[1].split('\n}')[0];
  const expected = [...dts.matchAll(/export const (\w+):/g)].map(m => m[1]).sort();
  const actual = [...cpp.matchAll(/\{"(\w+)", /g)].map(m => m[1]).sort();
  assert.deepEqual(actual, expected);
  for (const [, field] of rust.matchAll(/pub (on_\w+): extern/g)) {
    assert.ok(cpp.includes(`c.${field} = `), field);
  }
});
