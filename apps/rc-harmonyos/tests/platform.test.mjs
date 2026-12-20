import assert from 'node:assert/strict';
import test from 'node:test';
import { routeRate, tableHeight, needsTransferTask, shareDraft, shareFileLabel, transferId } from '../entry/src/main/ets/PlatformPolicy.ts';
import { parseFileTransfers, validTransferText } from '../entry/src/main/ets/Remote.ts';

test('text transfers apply the protocol byte limit before queuing', () => {
  for (const text of ['a'.repeat(65536), '文'.repeat(21845) + 'a', '😀'.repeat(16384)]) {
    assert.equal(validTransferText(text), true);
    assert.equal(validTransferText(text + 'a'), false);
    assert.equal(shareDraft([{content:text + 'a'}], 'self'), null);
  }
  for (const text of ['\0', 'a\0b', '\ud800', ' \n']) assert.equal(validTransferText(text), false);
});

test('wire IDs have exactly 32 hex digits and text receipts preserve offer IDs', () => {
  const id = transferId('00000000-DEAD-4EEF-8A00-0000000000AB');
  assert.equal(id, '00000000dead4eef8a000000000000ab');
  assert.throws(() => transferId('deadbeef'));
  const jobs = parseFileTransfers(JSON.stringify({peer:'peer', jobs:[{id, state:'completed', texts:[{id, text:'hello'}, 'legacy']}]})).jobs;
  assert.deepEqual(jobs[0].texts, ['hello', 'legacy']);
  assert.deepEqual(jobs[0].textIds, [id]);
});

test('PCM rate negotiation uses the intersection and respects the renderer limit', () => {
  assert.equal(routeRate([[192000, 96000, 48000], [48000]]), 48000);
  assert.equal(routeRate([[192000, 96000, 48000]]), 96000);
  assert.equal(routeRate([[44100]]), 44100);
  assert.equal(routeRate([]), 48000);
  assert.equal(routeRate([[8000]]), 48000);
});

test('a horizontal hinge leaves the crease free; split windows and vertical folds do not opt in', () => {
  assert.equal(tableHeight(800, 700, 390, 700, 20), 390);
  assert.equal(tableHeight(800, 700, 0, 20, 800), 0);
  assert.equal(tableHeight(300, 700, 140, 700, 20), 0);
  assert.equal(tableHeight(800, 700, 780, 700, 20), 0);
});

test('background grace is bounded and only covers active traffic', () => {
  assert.equal(needsTransferTask(true, false, true, 1e9), true);
  assert.equal(needsTransferTask(false, true, false, 179999), true);
  assert.equal(needsTransferTask(false, true, false, 180000), false);
  assert.equal(needsTransferTask(false, false, true, 0), false);
});

test('share preview names omit authorization parameters, path and misleading bidi controls', () => {
  assert.equal(shareFileLabel('file://media/Photo/a%20b%2Epng?token=x'), 'a b.png');
  assert.equal(shareFileLabel('file://media/Photo/abc%E2%80%AE.exe#frag'), 'abc.exe');
  assert.equal(shareFileLabel('file://media/Photo/%'), '');
});

test('external share drafts accept bounded typed content but not paths, mixed sends or self references', () => {
  const draft = records => shareDraft(records, 'app.self');
  assert.deepEqual(draft([{content:'one'}, {content:'two'}]), {text:'one\ntwo', uris:[]});
  assert.deepEqual(draft([{uri:'file://media/Photo/1.jpg'}]).uris, ['file://media/Photo/1.jpg']);
  for (const uri of ['/data/private', 'file:///data/private', 'file://app.self/data/keys', 'file://other/%2E%2E/keys', 'file://other/%00', 'http://server/file']) {
    assert.equal(draft([{uri}]), null);
  }
  assert.equal(draft([{content:'好'.repeat(22000)}]), null);
  assert.equal(draft(Array(21).fill({content:'file'})), null);
  assert.equal(draft([{content:'file'}, {uri:'file://media/Photo/1.jpg'}]), null);
  assert.equal(draft([{content:'file', uri:'file://media/Photo/1.jpg'}]), null);
});
