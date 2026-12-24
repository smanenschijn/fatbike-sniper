// Co-op relay: puts players in a room and passes their messages on. It knows nothing about the game;
// the host's own game does all the calculating (godot/scripts/net.gd).
//
//   ws://…/coop?v=1          open a new room (you become player 1, the host)
//   ws://…/coop?v=1&room=BKTR  join that room (player 2-4)
//
// Text frames (relay -> player) are JSON:  {t:"room",code,id,players} {t:"join",id} {t:"leave",id} {t:"error",why}
// Binary frames: player -> relay [target id, 0 = everybody else][payload], relay -> player [sender id][payload]
import { createServer } from 'node:http';
import { randomInt } from 'node:crypto';
import { pathToFileURL } from 'node:url';
import { WebSocketServer } from 'ws';

const LETTERS = 'BCDFGHJKLMNPRSTVWXZ'; // no vowels: no accidental words
const MAX_PLAYERS = 4;
const MAX_ROOMS = 500;
const MAX_FRAME = 256 * 1024;
const MAX_BACKLOG = 2 * 1024 * 1024; // someone this far behind is not playing any more
const MAX_FRAMES_PER_SEC = 400;
const HEARTBEAT = 20_000; // also keeps proxies from closing a quiet lobby

export function startRelay(port, host = '127.0.0.1') {
  const rooms = new Map(); // code -> {v, players: Map(id -> ws)}

  const http = createServer((req, res) => {
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ ok: true, rooms: rooms.size }));
  });
  const wss = new WebSocketServer({ server: http, maxPayload: MAX_FRAME, perMessageDeflate: false });

  const tell = (ws, msg) => ws.readyState === ws.OPEN && ws.send(JSON.stringify(msg));
  const refuse = (ws, why) => {
    tell(ws, { t: 'error', why });
    ws.close(4000, why);
  };

  function newCode() {
    for (;;) {
      const code = Array.from({ length: 4 }, () => LETTERS[randomInt(LETTERS.length)]).join('');
      if (!rooms.has(code)) return code;
    }
  }

  wss.on('connection', (ws, req) => {
    ws.on('error', () => {}); // 'close' follows and does the tidying up
    const q = new URL(req.url, 'http://relay').searchParams;
    const v = q.get('v') ?? '';
    let code = (q.get('room') ?? '').toUpperCase();
    let room;
    if (code) {
      room = rooms.get(code);
      if (!room) return refuse(ws, 'unknown');
      if (room.v !== v) return refuse(ws, 'version');
      if (room.players.size >= MAX_PLAYERS) return refuse(ws, 'full');
    } else {
      if (rooms.size >= MAX_ROOMS) return refuse(ws, 'busy');
      code = newCode();
      room = { v, players: new Map() };
      rooms.set(code, room);
    }
    let id = 1;
    while (room.players.has(id)) id++;
    room.players.set(id, ws);
    tell(ws, { t: 'room', code, id, players: [...room.players.keys()] });
    for (const [other, o] of room.players) if (other !== id) tell(o, { t: 'join', id });

    ws.alive = true;
    ws.on('pong', () => (ws.alive = true));

    let second = 0;
    let frames = 0;
    ws.on('message', (data, binary) => {
      ws.alive = true;
      if (!binary || data.length < 2) return;
      const now = Math.floor(Date.now() / 1000);
      if (now !== second) [second, frames] = [now, 0];
      if (++frames > MAX_FRAMES_PER_SEC) return ws.close(4001, 'flood');
      const target = data[0];
      const out = Buffer.from(data);
      out[0] = id;
      for (const [other, o] of room.players) {
        if (other === id || (target !== 0 && target !== other) || o.readyState !== o.OPEN) continue;
        if (o.bufferedAmount > MAX_BACKLOG) o.terminate();
        else o.send(out);
      }
    });

    ws.on('close', () => {
      room.players.delete(id);
      if (id === 1) {
        // the host's game was the game: without it the room is over
        for (const o of room.players.values()) refuse(o, 'host');
        rooms.delete(code);
      } else {
        for (const o of room.players.values()) tell(o, { t: 'leave', id });
      }
    });
  });

  const beat = setInterval(() => {
    for (const ws of wss.clients) {
      if (!ws.alive) {
        // two rounds: loading a square can keep a phone busy for a while
        if (ws.missed) {
          ws.terminate();
          continue;
        }
        ws.missed = true;
      } else {
        ws.missed = false;
      }
      ws.alive = false;
      ws.ping();
    }
  }, HEARTBEAT);
  wss.on('close', () => clearInterval(beat));

  return new Promise((ok, fail) => {
    http.once('error', fail);
    http.listen(port, host, () =>
      ok({
        port: http.address().port,
        rooms,
        close: () => {
          for (const ws of wss.clients) ws.terminate();
          wss.close();
          http.close();
        },
      }),
    );
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { port } = await startRelay(Number(process.env.PORT ?? 8787), process.env.HOST ?? '127.0.0.1');
  console.log(`[coop] relay on port ${port}`);
}
