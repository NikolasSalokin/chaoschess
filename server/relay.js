// ChaosChess relay server.
// Pairing by room code / quick match + forwarding JSON messages between two players.
// The server does NOT store game sessions; it only shuttles messages.
//
// Протокол клиент -> сервер:
//   {type:"create", color?:"white"|"black"|"random"} -> {type:"created", code, color, token}
//   {type:"join", code}                              -> {type:"joined", code, color, token}
//   {type:"quick"}                                   -> {type:"queued"} или {type:"matched", code, color, token}
//   {type:"cancel_quick"}
//   {type:"rejoin", code, token}                     -> {type:"rejoined", code, color, token}
//   {type:"leave"}                                   -> сопернику {type:"peer_left"}, комната закрывается
//   move / chat / sync / sync_request                -> пересылаются сопернику
// Сервер -> клиент: created, joined, queued, matched, rejoined, peer_joined,
//   peer_disconnected (соперник пропал, ждём 60с), peer_rejoined, peer_left, error.

const crypto = require("crypto");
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

// Сколько держим комнату, если один из игроков пропал (даём переподключиться).
const RECONNECT_GRACE_MS = 60000;

/** @type {Map<string, {host: WebSocket|null, guest: WebSocket|null, hostColor: "white"|"black", hostToken: string, guestToken: string, graceTimer: any}>} */
const rooms = new Map();

/** Очередь ожидающих быстрого подбора. @type {WebSocket[]} */
const quickQueue = [];

function randomCode() {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // no O/0/I/1
  let code = "";
  for (let i = 0; i < 5; i++) {
    code += alphabet[Math.floor(Math.random() * alphabet.length)];
  }
  return code;
}

function randomToken() {
  return crypto.randomBytes(12).toString("hex");
}

function oppositeColor(color) {
  return color === "white" ? "black" : "white";
}

function send(ws, obj) {
  if (ws && ws.readyState === ws.OPEN) {
    ws.send(JSON.stringify(obj));
  }
}

function roomOf(ws) {
  for (const [code, room] of rooms) {
    if (room.host === ws || room.guest === ws) return code;
  }
  return null;
}

function peerOf(room, ws) {
  return room.host === ws ? room.guest : room.host;
}

function removeFromQueue(ws) {
  const i = quickQueue.indexOf(ws);
  if (i >= 0) quickQueue.splice(i, 1);
}

function clearGrace(room) {
  if (room.graceTimer) {
    clearTimeout(room.graceTimer);
    room.graceTimer = null;
  }
}

function dropRoom(code) {
  const room = rooms.get(code);
  if (!room) return;
  clearGrace(room);
  rooms.delete(code);
  console.log(`[relay] room ${code} closed`);
}

function createRoom(host, hostColor) {
  let code;
  do {
    code = randomCode();
  } while (rooms.has(code));
  const room = {
    host,
    guest: null,
    hostColor,
    hostToken: randomToken(),
    guestToken: "",
    graceTimer: null,
  };
  rooms.set(code, room);
  return { code, room };
}

/** Данные конкретного места (host/guest): код, цвет, токен. */
function seatPayload(room, code, seat) {
  const isHost = seat === "host";
  return {
    code,
    color: isHost ? room.hostColor : oppositeColor(room.hostColor),
    token: isHost ? room.hostToken : room.guestToken,
  };
}

/** Явный выход из комнаты: закрываем её сразу и уведомляем соперника. */
function leavePermanent(ws) {
  removeFromQueue(ws);
  const code = roomOf(ws);
  if (!code) return;
  const room = rooms.get(code);
  const peer = peerOf(room, ws);
  if (peer) send(peer, { type: "peer_left" });
  dropRoom(code);
}

/**
 * Обрыв сокета. Если в комнате остался соперник — даём RECONNECT_GRACE_MS
 * на переподключение по токену, иначе закрываем комнату сразу.
 */
function handleDisconnect(ws) {
  removeFromQueue(ws);
  const code = roomOf(ws);
  if (!code) return;
  const room = rooms.get(code);
  const peer = peerOf(room, ws);
  if (!peer) {
    // В комнате никого не осталось (например, хост ждал соперника).
    dropRoom(code);
    return;
  }
  if (room.host === ws) room.host = null;
  else room.guest = null;
  send(peer, { type: "peer_disconnected" });
  clearGrace(room);
  room.graceTimer = setTimeout(() => {
    const r = rooms.get(code);
    if (!r) return;
    const remaining = r.host || r.guest;
    if (remaining) send(remaining, { type: "peer_left" });
    dropRoom(code);
  }, RECONNECT_GRACE_MS);
  console.log(`[relay] room ${code}: player disconnected, keeping ${RECONNECT_GRACE_MS}ms`);
}

function forwardToPeer(ws, obj) {
  const code = roomOf(ws);
  if (!code) return;
  const room = rooms.get(code);
  const other = peerOf(room, ws);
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
        // Host creates a room and gets its code, color and rejoin token.
        if (roomOf(ws)) return;
        removeFromQueue(ws);
        let hostColor = String(msg.color || "white").toLowerCase();
        if (hostColor !== "white" && hostColor !== "black") {
          hostColor = Math.random() < 0.5 ? "white" : "black";
        }
        const { code, room } = createRoom(ws, hostColor);
        send(ws, Object.assign({ type: "created" }, seatPayload(room, code, "host")));
        console.log(`[relay] room ${code} created (host ${hostColor})`);
        break;
      }

      case "join": {
        // Guest joins by code.
        if (roomOf(ws)) return;
        removeFromQueue(ws);
        const code = String(msg.code || "").toUpperCase().trim();
        const room = rooms.get(code);
        if (!room || room.guest) {
          send(ws, { type: "error", error: "Комната не найдена или занята" });
          return;
        }
        room.guest = ws;
        room.guestToken = randomToken();
        send(ws, Object.assign({ type: "joined" }, seatPayload(room, code, "guest")));
        send(room.host, { type: "peer_joined" });
        console.log(`[relay] room ${code} filled`);
        break;
      }

      case "quick": {
        // Быстрый подбор: первый встаёт в очередь, второй спаривается с ним.
        if (roomOf(ws) || quickQueue.includes(ws)) return;
        let partner = null;
        while (quickQueue.length > 0) {
          const cand = quickQueue.shift();
          if (cand && cand.readyState === cand.OPEN) {
            partner = cand;
            break;
          }
        }
        if (!partner) {
          quickQueue.push(ws);
          send(ws, { type: "queued" });
          console.log("[relay] quick: queued");
          break;
        }
        const hostColor = Math.random() < 0.5 ? "white" : "black";
        const { code, room } = createRoom(partner, hostColor);
        room.guest = ws;
        room.guestToken = randomToken();
        send(partner, Object.assign({ type: "matched" }, seatPayload(room, code, "host")));
        send(ws, Object.assign({ type: "matched" }, seatPayload(room, code, "guest")));
        console.log(`[relay] quick match room ${code} (host ${hostColor})`);
        break;
      }

      case "cancel_quick": {
        removeFromQueue(ws);
        break;
      }

      case "rejoin": {
        // Возврат в комнату по коду и токену (после обрыва соединения).
        if (roomOf(ws)) return;
        removeFromQueue(ws);
        const code = String(msg.code || "").toUpperCase().trim();
        const token = String(msg.token || "");
        const room = rooms.get(code);
        if (!room || !token) {
          send(ws, { type: "error", error: "Комната не найдена" });
          return;
        }
        let seat = null;
        if (room.hostToken === token) seat = "host";
        else if (room.guestToken && room.guestToken === token) seat = "guest";
        if (!seat) {
          send(ws, { type: "error", error: "Не удалось переподключиться" });
          return;
        }
        const old = room[seat];
        if (old && old !== ws) {
          // Старый сокет ещё висит — отцепляем, чтобы его закрытие не тронуло комнату.
          room[seat] = null;
          try { old.close(); } catch { /* ignore */ }
        }
        room[seat] = ws;
        if (room.host && room.guest) clearGrace(room);
        send(ws, Object.assign({ type: "rejoined" }, seatPayload(room, code, seat)));
        const peer = peerOf(room, ws);
        if (peer) send(peer, { type: "peer_rejoined" });
        console.log(`[relay] room ${code}: ${seat} rejoined`);
        break;
      }

      case "leave": {
        leavePermanent(ws);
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

  ws.on("close", () => handleDisconnect(ws));
  ws.on("error", () => handleDisconnect(ws));
});

console.log(`[relay] listening on ws://0.0.0.0:${PORT}`);
