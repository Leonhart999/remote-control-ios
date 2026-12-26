import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { runInNewContext } from 'node:vm';

const src = readFileSync(new URL('../../entry/src/main/ets/v2/ui/FullscreenScreen.ets', import.meta.url), 'utf8');
const toggle = src.match(/private handleThreeFingerKeyboard\(\): void \{([\s\S]*?)\n  \}/)![1];
const hide = src.match(/RemoteDirectImeSink\(\{[\s\S]*?onImeHiddenByUser: \(\): void => \{([\s\S]*?)\n        \},/)![1];
const MorphImeMode = { Direct: 1, None: 0 };

function screen(open: boolean, autoIme: boolean, now = 0) {
  const calls: string[] = [];
  const view = runInNewContext(stripTypeScriptTypes(
    'new class { toggle() {' + toggle + '\n} hide() {' + hide + '\n} }'),
    { MorphImeMode, Date: { now: () => now } });
  Object.assign(view, { inputBarOpen: open, store: { feedbackPrefs: { threeFingerAutoIme: autoIme } },
    morphImeMode: MorphImeMode.Direct, closeInputBar: () => calls.push('close'),
    openInputBar: (m: number) => calls.push(m === MorphImeMode.Direct ? 'direct' : 'bar') });
  return { view, calls };
}

test('three fingers close an open bar, or open a closed bar with the selected IME preference', () => {
  for (const open of [true, false]) for (const auto of [true, false]) {
    const { view, calls } = screen(open, auto);
    view.toggle();
    assert.deepEqual(calls, [open ? 'close' : auto ? 'direct' : 'bar']);
  }
});

test('a keyboard hide closes immediately except during the Direct/Draft handoff', () => {
  for (const [now, until] of [[1000, 0], [1500, 1450], [1250, 1450], [1450, 1450]]) {
    const { view, calls } = screen(true, false, now);
    view.imeSwitchSuppressUntilMs = until;
    view.hide();
    assert.deepEqual(calls, now < until ? [] : ['close']);
  }
});
