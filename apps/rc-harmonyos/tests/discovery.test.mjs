import assert from 'node:assert/strict';
import { createSocket } from 'node:dgram';
import { once } from 'node:events';
import test from 'node:test';
import { DISCOVERY_PORT, discoveryQuery, DiscoveryResults } from './Discovery.ts';

const address = '192.168.1.20';
const id = 'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c';
const results = () => new DiscoveryResults(bytes => new TextDecoder().decode(bytes));

// 对应 rc-net 的 answer_packet_round_trips_and_decodes_legacy 测试向量。
function answer(name = '书房', form = 2) {
  const text = new TextEncoder().encode(name);
  return Uint8Array.from([...Buffer.from(`5243443102${id}3039`, 'hex'), text.length, ...text, form]);
}

test('anonymous RCD1 query and UDP destination', () => {
  assert.equal(DISCOVERY_PORT, 47821);
  assert.equal(Buffer.from(discoveryQuery()).toString('hex'), '5243443101');
});

test('UTF-8 name, big-endian service port and optional form', () => {
  const data = answer();
  const expected = { id, name: '书房', address, port: 12345, form: 2 };
  assert.deepEqual(results().accept(data.buffer, address), expected);
  assert.deepEqual(results().accept(data.slice(0, -1).buffer, address), { ...expected, form: 0 });
  assert.equal(results().accept(answer('').buffer, address).name, '');
  assert.equal(results().accept(answer('a'.repeat(64)).buffer, address).name.length, 64);
});

test('reject truncated replies, bad magic, wrong type, zero port and overlong names', () => {
  const scan = results();
  const data = answer();
  for (let n = 0; n < data.length - 1; n++) {
    assert.equal(scan.accept(data.slice(0, n).buffer, address), undefined);
  }
  for (const [i, v] of [[0, 1], [3, 50], [4, 1], [39, 9]]) {
    const bad = data.slice();
    bad[i] = v;
    assert.equal(scan.accept(bad.buffer, address), undefined);
  }
  assert.equal(scan.accept(data.fill(0, 37, 39).buffer, address), undefined);
  assert.equal(scan.accept(answer('a'.repeat(65)).buffer, address), undefined);
});

test('deduplicate per search by device ID, not name or address', () => {
  const scan = results();
  const data = answer('Computer\n\u202e');
  assert.equal(scan.accept(data.buffer, address).name, 'Computer');
  assert.equal(scan.accept(data.buffer, '192.168.1.21'), undefined);
  assert.ok(results().accept(data.buffer, address));
  data[5]++;
  assert.ok(scan.accept(data.buffer, address));
});

test('limit each search to 64 distinct results', () => {
  const scan = results();
  const data = answer();
  for (let i = 0; i <= 64; i++) {
    data[5] = i;
    assert.equal(Boolean(scan.accept(data.buffer, address)), i < 64);
  }
});

test('local desktop answers the app query on loopback', { skip: process.env.RC_LOOPBACK !== '1' }, async () => {
  const udp = createSocket('udp4');
  try {
    const reply = once(udp, 'message', { signal: AbortSignal.timeout(2500) });
    udp.send(new Uint8Array(discoveryQuery()), DISCOVERY_PORT, '127.0.0.1');
    const [data, from] = await reply;
    assert.equal(from.address, '127.0.0.1');
    assert.equal(from.port, DISCOVERY_PORT);
    const host = results().accept(Uint8Array.from(data).buffer, from.address);
    assert.ok(host && host.id.length === 64 && host.port > 0);
  } finally {
    udp.close();
  }
});
