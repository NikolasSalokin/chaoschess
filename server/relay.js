// ChaosChess relay server.
// Pairing by room code + forwarding JSON messages between two players.
// The server does NOT store game sessions; it only shuttles messages.

const { WebSocketServer } = require("ws");

const PORT = process.env.PORT || 8081;
const wss = new WebSocketServer({ port: PORT });

// Keepalive: ping every 25s so throttled/proxied connections don't drop idle.
// If a client misses two pings in a row, terminate it.
const PING_INTERVAL_MS = 25000;
let isAlive = new WeakMap();

function pingAll() {
  for (const ws of wss.clients) {
    if (ws.readyState !== ws.OPEN) continue;
    if (!isAlive.get(ws)) {
      // Missed the previous ping -> connection is dead.
      ws.terminate();
      continue;
    }
    isAlive.set(ws, false);
    try { ws.ping(); } catch { /* ignore */ }
  }
}

wss.on("connection", (ws) => {
  isAlive.set(ws, true);
  ws.on("pong", () => { isAlive.set(ws, true); });
});

setInterval(pingAll, PING_INTERVAL_MS);

/** @type {Map<string, {host: WebSocket, guest: WebSocket|null}>} */
const rooms = new Map();

function randomCode() {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // no O/0/I/1
  let code = "";
  for (let i = 0; i < 5; i++) {
    code += alphabet[Math.floor(Math.random() * alphabet.length)];
  }
  return code;
}

function send(ws, obj) {
  if (ws.readyState === ws.OPEN) {
    ws.send(JSON.stringify(obj));
  }
}

function roomOf(ws) {
  for (const [code, room] of rooms) {
    if (room.host === ws || room.guest === ws) return code;
  }
  return null;
}

function leaveRoom(ws) {
  const code = roomOf(ws);
  if (!code) return;
  const room = rooms.get(code);
  const other = room.host === ws ? room.guest : room.host;
  if (other) send(other, { type: "peer_left" });
  rooms.delete(code);
  console.log(`[relay] room ${code} closed`);
}

function forwardToPeer(ws, obj) {
  const code = roomOf(ws);
  if (!code) return;
  const room = rooms.get(code);
  const other = room.host === ws ? room.guest : room.host;
  if (other) send(other, obj);
}

wss.on("connection", (ws) => {
  ws.on("message", (raw) => {
    let msg;
    try {
      msg = JSON.parse(raw);
    } catch {
      return;
    }

    switch (msg.type) {
      case "create": {
        // Host creates a room and gets its code.
        if (roomOf(ws)) return;
        let code;
        do {
          code = randomCode();
        } while (rooms.has(code));
        rooms.set(code, { host: ws, guest: null });
        send(ws, { type: "created", code });
        console.log(`[relay] room ${code} created`);
        break;
      }

      case "join": {
        // Guest joins by code.
        if (roomOf(ws)) return;
        const code = String(msg.code || "").toUpperCase().trim();
        const room = rooms.get(code);
        if (!room || room.guest) {
          send(ws, { type: "error", error: "Комната не найдена или занята" });
          return;
        }
        room.guest = ws;
        send(ws, { type: "joined", code });
        send(room.host, { type: "peer_joined" });
        console.log(`[relay] room ${code} filled`);
        break;
      }

      case "move":
      case "chat":
      case "sync":
      case "sync_request":
        // Anything else is just relayed to the other player.
        forwardToPeer(ws, msg);
        break;

      default:
        break;
    }
  });

  ws.on("close", () => leaveRoom(ws));
  ws.on("error", () => leaveRoom(ws));
});

console.log(`[relay] listening on ws://0.0.0.0:${PORT}`);