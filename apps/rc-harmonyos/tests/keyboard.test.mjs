import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { AutoIme, fullKeyHeight, ModifierLatch } from '../entry/src/main/ets/Keyboard.ts';
import { charToScan, fKeyScan, fullKeyboardRows, keyLegend, SCAN_ALT, SCAN_CAPS, SCAN_CTRL, SCAN_RCTRL,
  SCAN_SHIFT, SCAN_WIN } from '../entry/src/main/ets/Remote.ts';

test('OHOS extension layout and forwarding preserve both IME callbacks through the mobile wrapper', () => {
  const load = p => readFileSync(new URL(p, import.meta.url), 'utf8');
  const engine = load('../../../crates/rc-mobile/src/engine.rs').split('forward_ui! {')[1].split('\n    }')[0];
  const callbacks = load('../../../crates/rc-ios/src/ohos.rs').split('pub struct OhosExtCallbacks {')[1].split('\n}')[0];
  const header = load('../entry/src/main/cpp/ohos_ext.h').split('typedef struct OhosExtCallbacks {')[1].split('\n}')[0];
  const names = [...callbacks.matchAll(/pub (on_\w+): Option</g)].map(m => m[1]);
  assert.deepEqual(names, [...header.matchAll(/\(\*(on_\w+)\)/g)].map(m => m[1]));
  const bridge = load('../entry/src/main/cpp/bridge.cpp');
  const ios = load('../../../crates/rc-ios/src/lib.rs');
  for (const name of ['on_ime_capability', 'on_ime_target']) {
    assert.ok(names.includes(name));
    assert.ok(engine.includes(`${name}(token: u64`));
    assert.ok(ios.includes(`fn ${name}(&self, session_token: u64`));
    assert.ok(bridge.includes(`.${name} = `));
  }
});

test('short windows leave video room and a tabletop keyboard can use the full lower panel', () => {
  assert.ok(fullKeyHeight(800, 360, false) * 6 + 70 <= 360 - 120);
  assert.equal(fullKeyHeight(800, 360, true), 36);
  assert.equal(fullKeyHeight(390, 800, false), 32);
  assert.equal(fullKeyHeight(1024, 768, false), 42);
});

for (const mac of [false, true]) {
  const layout = mac ? 'Mac' : 'PC';
  const rows = fullKeyboardRows(mac);
  const keys = rows.flat();
  const keypad = fullKeyboardRows(mac, true).flat();
  test(`${layout}: Set-1 main keys, extended navigation and distinct numeric keypad`, () => {
    assert.equal(rows.length, 6);
    for (const k of [...keys, ...keypad]) assert.ok(k.scan > 0 && k.weight > 0 && k.label);
    assert.equal(new Set(keys.map(k => k.scan)).size, keys.length);
    assert.equal(new Set(keypad.map(k => k.scan)).size, keypad.length);
    for (const c of 'abcdefghijklmnopqrstuvwxyz0123456789`-=[]\\;\',./') {
      const k = keys.find(key => key.label === c);
      assert.equal(k?.scan, charToScan(c));
      assert.ok(k.shifted);
    }
    for (let n = 1; n <= 12; n++) assert.equal(keys.find(k => k.label === `F${n}`).scan, fKeyScan(n));
    for (const scan of [0x01, 0x0f, 0x1c, 0x39, SCAN_CAPS]) assert.ok(keys.some(k => k.scan === scan));
    for (const scan of [0x0e, 0xe053, 0xe048, 0xe04b, 0xe04d, 0xe050]) assert.ok(keys.find(k => k.scan === scan).repeat);
    for (const scan of [0xe047, 0xe04f, 0xe049, 0xe051, 0xe052, 0xe035, 0x37, 0x4e, 0x4a, 0xe01c]) {
      assert.ok(keypad.some(k => k.scan === scan));
    }
    assert.equal(keypad.find(k => k.label === '0').scan, 0x52);
    assert.equal(keypad.find(k => k.label === '1').scan, 0x4f);
    assert.equal(keypad.find(k => k.label === '9').scan, 0x49);
  });

  test(`${layout}: labeled modifiers and Caps XOR Shift`, () => {
    for (const [scan, label] of [[SCAN_CTRL, mac ? '⌘' : 'Ctrl'], [SCAN_WIN, mac ? '⌃' : 'Win'],
      [SCAN_ALT, mac ? '⌥' : 'Alt'], [SCAN_RCTRL, mac ? '⌘' : 'Ctrl']]) {
      assert.equal(keys.find(k => k.modifier && k.scan === scan)?.label, label);
    }
    const a = keys.find(k => k.label === 'a');
    assert.equal(keyLegend(a, false, false), 'a');
    assert.equal(keyLegend(a, true, false), 'A');
    assert.equal(keyLegend(a, false, true), 'A');
    assert.equal(keyLegend(a, true, true), 'a');
    const zero = keys.find(k => k.label === '0');
    assert.equal(keyLegend(zero, false, true), '0');
    assert.equal(keyLegend(zero, true, true), ')');
  });
}

test('one-shot modifier is consumed once; double-tap lock keeps ownership across shortcuts', () => {
  const wire = [];
  const mods = new ModifierLatch((scan, down) => wire.push(down ? scan : -scan));
  mods.toggle(SCAN_CTRL, 1000);
  mods.toggle(SCAN_CTRL, 1240);
  mods.toggle(SCAN_SHIFT, 1400);
  mods.tap(0x2e, [SCAN_CTRL]);
  assert.deepEqual(wire, [SCAN_CTRL, SCAN_SHIFT, 0x2e, -0x2e, -SCAN_SHIFT]);
  assert.deepEqual(mods.sticky, []);
  assert.deepEqual(mods.locked, [SCAN_CTRL]);
  mods.tap(0x2f, [SCAN_CTRL]);
  mods.toggle(SCAN_CTRL, 2100);
  assert.deepEqual(wire.slice(-3), [0x2f, -0x2f, -SCAN_CTRL]);
  assert.deepEqual(mods.locked, []);
});

test('late second tap cancels; right Command owns shortcuts; focus or connection loss clears both states', () => {
  const wire = [];
  const mods = new ModifierLatch((scan, down) => wire.push(down ? scan : -scan));
  mods.toggle(SCAN_ALT, 0);
  mods.toggle(SCAN_ALT, 381);
  mods.toggle(SCAN_RCTRL, 1000);
  mods.tap(0x2e, [SCAN_CTRL]);
  assert.deepEqual(wire, [SCAN_ALT, -SCAN_ALT, SCAN_RCTRL, 0x2e, -0x2e, -SCAN_RCTRL]);
  mods.toggle(SCAN_SHIFT, 1200);
  mods.toggle(SCAN_SHIFT, 1300);
  mods.toggle(SCAN_CTRL, 1500);
  mods.release();
  mods.release();
  assert.deepEqual(wire.slice(-4), [SCAN_SHIFT, SCAN_CTRL, -SCAN_SHIFT, -SCAN_CTRL]);
  mods.toggle(SCAN_ALT, 2000);
  mods.release(true);
  assert.equal(wire.at(-1), SCAN_ALT);
  assert.deepEqual(mods.sticky.concat(mods.locked), []);
});

test('only the latest matching, unexpired single tap can open IME, at most once', () => {
  const ime = new AutoIme();
  assert.equal(ime.tap(0, false, false), 0);
  assert.equal(ime.receive(0, 99, 20, false), 'none');
  const old = ime.tap(100, true, false);
  const fresh = ime.tap(110, true, false);
  assert.notEqual(old, fresh);
  assert.equal(ime.receive(old, 12, 150, false), 'none');
  assert.equal(ime.receive(fresh, 12, 910, false), 'open');
  assert.equal(ime.receive(fresh, 0, 910, true), 'none');
  assert.equal(ime.receive(ime.tap(1000, true, true), 0, 1801, true), 'none');
  assert.equal(ime.receive(ime.tap(2000, true, true), 0, 1999, true), 'none');
  assert.equal(ime.receive(ime.tap(2100, true, true), 0, 2200, true), 'close');
});

test('blur restores a pre-existing bar; dismissal suppresses only the same field', () => {
  const ime = new AutoIme();
  const reply = (field, open) => ime.receive(ime.tap(1000, true, open), field, 1200, true);
  assert.equal(reply(12, false), 'open');
  assert.equal(reply(21, true), 'open');
  assert.equal(reply(0, true), 'hide');
  assert.equal(reply(42, false), 'open');
  ime.manual();
  assert.equal(reply(42, false), 'none');
  assert.equal(reply(43, false), 'open');
  ime.manual();
  assert.equal(reply(0, false), 'none');
  assert.equal(reply(43, false), 'open');
});

test('system dismissal closes only an automatically opened bar and suppresses a repeated receipt', () => {
  const ime = new AutoIme();
  assert.equal(ime.receive(ime.tap(0, true, false), 5, 10, false), 'open');
  assert.equal(ime.dismiss(), 'close');
  assert.equal(ime.receive(ime.tap(20, true, false), 5, 30, false), 'none');
  assert.equal(ime.receive(ime.tap(40, true, false), 7, 50, true), 'open');
  assert.equal(ime.dismiss(), 'hide');
  assert.equal(ime.dismiss(), 'hide');
});

test('manual, a new gesture, background and same-token takeover invalidate pending focus events', () => {
  const ime = new AutoIme();
  assert.equal(ime.tap(100, true, true), 0, 'manual IME');
  for (const action of ['manual', 'cancelTap', 'reset']) {
    const stale = ime.tap(100, true, false);
    ime[action]();
    assert.equal(ime.receive(stale, 5, 200, false), 'none');
    const next = ime.tap(300, true, false);
    assert.notEqual(next, stale);
    assert.equal(ime.receive(stale, 5, 400, false), 'none');
    assert.equal(ime.receive(next, 5, 400, false), 'open');
    assert.equal(ime.reset(), 'close');
  }
});
