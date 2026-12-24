import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import WebSocket from 'ws';
import { startRelay } from './relay.js';

let relay;
before(async () => (relay = await startRelay(0)));
after(() => relay.close());

/** A player whose incoming frames can be awaited one by one. */
function player(query) {
  const ws = new WebSocket(`ws://127.0.0.1:${relay.port}/coop?${query}`);
  const got = [];
  const waiting = [];
  ws.on('message', (d, bin) => {
    const m = bin ? [...d] : JSON.parse(d);
    waiting.length ? waiting.shift()(m) : got.push(m);
  });
  return {
    ws,
    got,
    next: () => (got.length ? Promise.resolve(got.shift()) : new Promise((r) => waiting.push(r))),
    closed: new Promise((r) => ws.on('close', r)),
  };
}

test('host opens a room, guest joins, messages go to the right people', async () => {
  const a = player('v=1');
  const { code, id } = await a.next();
  assert.match(code, /^[A-Z]{4}$/);
  assert.equal(id, 1);
  const b = player(`v=1&room=${code.toLowerCase()}`);
  assert.deepEqual(await b.next(), { t: 'room', code, id: 2, players: [1, 2] });
  assert.deepEqual(await a.next(), { t: 'join', id: 2 });
  const c = player(`v=1&room=${code}`);
  await c.next();
  await a.next();
  await b.next();
  a.ws.send(Buffer.from([0, 7, 8])); // everybody else
  assert.deepEqual(await b.next(), [1, 7, 8]);
  assert.deepEqual(await c.next(), [1, 7, 8]);
  c.ws.send(Buffer.from([1, 9])); // only the host
  assert.deepEqual(await a.next(), [3, 9]);
  assert.equal(b.got.length, 0);
  b.ws.close();
  assert.deepEqual(await a.next(), { t: 'leave', id: 2 });
  a.ws.close();
  assert.deepEqual(await c.next(), { t: 'leave', id: 2 });
  assert.deepEqual(await c.next(), { t: 'error', why: 'host' });
  await c.closed;
  assert.equal(relay.rooms.has(code), false);
});

test('unknown room, other version and a full room are refused', async () => {
  assert.equal((await player('v=1&room=QQQQ').next()).why, 'unknown');
  const a = player('v=1');
  const { code } = await a.next();
  assert.equal((await player(`v=2&room=${code}`).next()).why, 'version');
  for (let i = 0; i < 3; i++) await player(`v=1&room=${code}`).next();
  assert.equal((await player(`v=1&room=${code}`).next()).why, 'full');
  a.ws.close();
});
