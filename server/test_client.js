// Detailed smoke test: guest opens first so it's ready when host gets code.
const WebSocket = require("ws");
const URL = "ws://127.0.0.1:8081";
const wait = (ms) => new Promise(r => setTimeout(r, ms));

function open(name) {
  return new Promise((res, rej) => {
    const ws = new WebSocket(URL);
    ws.on("open", () => { console.log(name, "opened"); res(ws); });
    ws.on("error", (e) => { console.log(name, "ERROR", e.message); rej(e); });
    ws.on("close", (c, r) => console.log(name, "CLOSED", c, r));
  });
}

async function main() {
  const guest = await open("guest");
  guest.on("message", (raw) => {
    const m = JSON.parse(raw);
    console.log("GUEST recv:", JSON.stringify(m));
    if (m.type === "joined") {
      host.send(JSON.stringify({ type: "move", from: [0, 6], to: [0, 4] }));
    }
  });

  const host = await open("host");
  host.on("message", (raw) => {
    const m = JSON.parse(raw);
    console.log("HOST recv:", JSON.stringify(m));
    if (m.type === "created") {
      guest.send(JSON.stringify({ type: "join", code: m.code }));
    }
  });
  host.send(JSON.stringify({ type: "create" }));

  await wait(1500);
  host.close();
  guest.close();
  process.exit(0);
}
main();