// Автотест relay-сервера. Запуск: node server/test_relay.js
// Поднимает relay на отдельном порту и проверяет протокол: комнаты, цвета,
// быстрый подбор, отмену поиска, обрыв/переподключение по токену, выход.
const { spawn } = require("child_process");
const path = require("path");
const WebSocket = require("ws");

const PORT = 18081;
const URL = `ws://127.0.0.1:${PORT}`;

let failed = 0;
let checks = 0;
const children = [];

function check(cond, msg) {
  checks++;
  if (!cond) {
    failed++;
    console.log(`  FAIL: ${msg}`);
  }
}

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

function startRelay() {
  return new Promise((resolve, reject) => {
    const proc = spawn(process.execPath, [path.join(__dirname, "relay.js")], {
      env: Object.assign({}, process.env, { PORT: String(PORT) }),
      stdio: ["ignore", "pipe", "pipe"],
    });
    children.push(proc);
    let out = "";
    const onData = (chunk) => {
      out += chunk.toString();
      if (out.includes("listening")) resolve(proc);
    };
    proc.stdout.on("data", onData);
    proc.stderr.on("data", onData);
    proc.on("error", reject);
    setTimeout(() => reject(new Error("relay did not start: " + out)), 5000);
  });
}

/** Клиент с очередью входящих сообщений и ожиданием по предикату. */
class Client {
  constructor() {
    this.messages = [];
    this.waiters = [];
    this.ws = new WebSocket(URL);
    this.ws.on("message", (raw) => {
      const msg = JSON.parse(raw);
      this.messages.push(msg);
      this._flush();
    });
    this.opened = new Promise((res, rej) => {
      this.ws.on("open", res);
      this.ws.on("error", rej);
    });
  }
  _flush() {
    for (let i = 0; i < this.waiters.length; i++) {
      const w = this.waiters[i];
      const idx = this.messages.findIndex(w.pred);
      if (idx >= 0) {
        const msg = this.messages[idx];
        this.messages.splice(idx, 1);
        this.waiters.splice(i, 1);
        clearTimeout(w.timer);
        w.resolve(msg);
        i--;
      }
    }
  }
  wait(pred, timeoutMs = 2000, label = "message") {
    const existing = this.messages.findIndex(pred);
    if (existing >= 0) {
      const msg = this.messages[existing];
      this.messages.splice(existing, 1);
      return Promise.resolve(msg);
    }
    return new Promise((resolve, reject) => {
      const w = { pred, resolve, reject };
      w.timer = setTimeout(() => {
        const i = this.waiters.indexOf(w);
        if (i >= 0) this.waiters.splice(i, 1);
        reject(new Error(`timeout waiting for ${label}`));
      }, timeoutMs);
      this.waiters.push(w);
    });
  }
  send(obj) {
    this.ws.send(JSON.stringify(obj));
  }
  close() {
    this.ws.close();
  }
  terminate() {
    this.ws.terminate();
  }
}

async function openClient() {
  const c = new Client();
  await c.opened;
  return c;
}

async function main() {
  await startRelay();

  // --- Комната по коду: цвет хоста, вход гостя, пересылка ходов, выход ---
  console.log("Тест: комната по коду (цвет, вход, ход, выход)");
  {
    const host = await openClient();
    host.send({ type: "create", color: "black" });
    const created = await host.wait((m) => m.type === "created", 2000, "created");
    check(typeof created.code === "string" && created.code.length === 5, "код комнаты 5 символов");
    check(created.color === "black", "хост выбрал чёрных");
    check(typeof created.token === "string" && created.token.length > 0, "выдан токен");

    const bad = await openClient();
    bad.send({ type: "join", code: "ZZZZZ" });
    const err = await bad.wait((m) => m.type === "error", 2000, "error");
    check(/не найдена/i.test(err.error), "ошибка входа в несуществующую комнату");
    bad.close();

    const guest = await openClient();
    guest.send({ type: "join", code: created.code.toLowerCase() });
    const joined = await guest.wait((m) => m.type === "joined", 2000, "joined");
    check(joined.code === created.code, "гость получил тот же код");
    check(joined.color === "white", "цвет гостя противоположный");
    check(typeof joined.token === "string" && joined.token !== created.token, "у гостя свой токен");
    const pj = await host.wait((m) => m.type === "peer_joined", 2000, "peer_joined");
    check(pj != null, "хост узнал о входе гостя");

    host.send({ type: "move", from: [0, 6], to: [0, 4], promotion: "" });
    const mv = await guest.wait((m) => m.type === "move", 2000, "move");
    check(mv.from[0] === 0 && mv.from[1] === 6 && mv.to[1] === 4, "ход переслан гостю");

    host.send({ type: "leave" });
    await guest.wait((m) => m.type === "peer_left", 2000, "peer_left");
    check(true, "явный выход уведомил соперника");
    guest.close();
    host.close();
  }

  // --- Случайный цвет ---
  console.log("Тест: create random");
  {
    const c = await openClient();
    c.send({ type: "create", color: "random" });
    const created = await c.wait((m) => m.type === "created", 2000, "created");
    check(created.color === "white" || created.color === "black", "случайный цвет — white/black");
    c.close();
  }

  // --- Быстрый подбор ---
  console.log("Тест: быстрый подбор");
  let quickCode, quickGuestToken, quickGuestColor, quickHost, quickGuest;
  {
    const a = await openClient();
    a.send({ type: "quick" });
    await a.wait((m) => m.type === "queued", 2000, "queued");
    check(true, "первый встал в очередь");

    const b = await openClient();
    b.send({ type: "quick" });
    const [ma, mb] = await Promise.all([
      a.wait((m) => m.type === "matched", 2000, "matched A"),
      b.wait((m) => m.type === "matched", 2000, "matched B"),
    ]);
    check(ma.code === mb.code, "оба получили один код комнаты");
    check(ma.color !== mb.color, "цвета противоположные");
    check(ma.token !== mb.token, "токены разные");
    quickCode = ma.code;
    quickHost = a;
    quickGuest = b;
    quickGuestToken = mb.token;
    quickGuestColor = mb.color;
    quickHost.send({ type: "move", from: [1, 1], to: [1, 2], promotion: "" });
    const mv = await b.wait((m) => m.type === "move", 2000, "move quick");
    check(mv.from[1] === 1, "ход переслан после быстрого подбора");
  }

  // --- Отмена поиска ---
  console.log("Тест: отмена быстрого поиска");
  {
    const a = await openClient();
    a.send({ type: "quick" });
    await a.wait((m) => m.type === "queued", 2000, "queued A");
    a.send({ type: "cancel_quick" });
    await sleep(100);
    const b = await openClient();
    b.send({ type: "quick" });
    const q = await b.wait((m) => m.type === "queued", 2000, "queued B");
    check(q != null, "после отмены новый игрок ждёт, а не спаривается");
    b.send({ type: "cancel_quick" });
    a.close();
    b.close();
  }

  // --- Обрыв и переподключение по токену ---
  console.log("Тест: обрыв соединения и rejoin по токену");
  {
    quickGuest.terminate();
    const pd = await quickHost.wait((m) => m.type === "peer_disconnected", 2000, "peer_disconnected");
    check(pd != null, "хост получил peer_disconnected");

    const back = await openClient();
    back.send({ type: "rejoin", code: quickCode, token: quickGuestToken });
    const rj = await back.wait((m) => m.type === "rejoined", 2000, "rejoined");
    check(rj.code === quickCode, "rejoined вернул код");
    check(rj.color === quickGuestColor, "rejoined вернул цвет гостя");
    check(rj.token === quickGuestToken, "rejoined вернул тот же токен");
    const pr = await quickHost.wait((m) => m.type === "peer_rejoined", 2000, "peer_rejoined");
    check(pr != null, "хост получил peer_rejoined");

    quickHost.send({ type: "move", from: [2, 2], to: [2, 3], promotion: "" });
    const mv = await back.wait((m) => m.type === "move", 2000, "move after rejoin");
    check(mv.from[0] === 2, "ход дошёл до переподключившегося гостя");

    const bad = await openClient();
    bad.send({ type: "rejoin", code: quickCode, token: "wrong-token" });
    const err = await bad.wait((m) => m.type === "error", 2000, "rejoin error");
    check(err != null, "неверный токен отклонён");
    bad.close();
    back.close();
    quickHost.close();
  }

  // --- Комната без соперника закрывается при обрыве хоста ---
  console.log("Тест: обрыв одинокого хоста закрывает комнату");
  {
    const host = await openClient();
    host.send({ type: "create" });
    const created = await host.wait((m) => m.type === "created", 2000, "created");
    host.terminate();
    await sleep(150);
    const guest = await openClient();
    guest.send({ type: "join", code: created.code });
    const err = await guest.wait((m) => m.type === "error", 2000, "error closed room");
    check(/не найдена/i.test(err.error), "комната одинокого хоста закрыта");
    guest.close();
  }
}

main()
  .then(() => {
    for (const p of children) p.kill();
    if (failed === 0) {
      console.log(`OK: все ${checks} проверок relay прошли`);
      process.exit(0);
    } else {
      console.log(`ПРОВАЛ: ${failed} из ${checks} проверок`);
      process.exit(1);
    }
  })
  .catch((err) => {
    console.error("ОШИБКА:", err.message);
    for (const p of children) p.kill();
    process.exit(1);
  });
