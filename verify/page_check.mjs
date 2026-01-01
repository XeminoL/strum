import { spawn } from "node:child_process";
import { createServer } from "node:http";
import { mkdtempSync, readFileSync, rmSync, writeFileSync, mkdirSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { extname, join, resolve, normalize } from "node:path";

const EDGE = process.env.EDGE || "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe";
const ROOT = resolve(process.argv[2] || "browser");
const FRAMES = process.argv[3] ? resolve(process.argv[3]) : null;
const WIDTH = 760;
const HEIGHT = 560;
const RUN_MS = 4200;
const FRAME_MS = 80;
const CLEANUP_MS = 30000;
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".wav": "audio/wav", ".json": "application/json" };

const server = createServer((req, res) => {
  const path = normalize(join(ROOT, decodeURIComponent(new URL(req.url, "http://x").pathname)));
  const file = path.endsWith("\\") || path.endsWith("/") ? join(path, "index.html") : path;
  if (!file.startsWith(ROOT) || !existsSync(file)) {
    res.writeHead(404).end();
    return;
  }
  res.writeHead(200, { "Content-Type": TYPES[extname(file)] || "application/octet-stream" }).end(readFileSync(file));
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const url = `http://127.0.0.1:${server.address().port}/`;

const profile = mkdtempSync(join(tmpdir(), "strum-edge-"));
const edge = spawn(EDGE, [
  "--headless=new", "--remote-debugging-port=0", `--user-data-dir=${profile}`, "--no-first-run",
  "--autoplay-policy=no-user-gesture-required", "--use-fake-ui-for-media-stream", "--mute-audio",
  `--window-size=${WIDTH},${HEIGHT}`, "about:blank",
]);
const wsUrl = await new Promise((ok, bad) => {
  let text = "";
  edge.stderr.on("data", (d) => {
    text += d;
    const m = text.match(/DevTools listening on (ws:\S+)/);
    if (m) ok(m[1]);
  });
  setTimeout(() => bad(new Error("edge did not start")), 20000);
});

const ws = new WebSocket(wsUrl);
await new Promise((ok) => ws.addEventListener("open", ok));
let id = 0;
const waiting = new Map();
ws.addEventListener("message", (e) => {
  const m = JSON.parse(e.data);
  if (m.id && waiting.has(m.id)) {
    waiting.get(m.id)(m);
    waiting.delete(m.id);
  }
});
const send = (method, params = {}, sessionId) => new Promise((ok) => {
  const n = ++id;
  waiting.set(n, ok);
  ws.send(JSON.stringify({ id: n, method, params, sessionId }));
});

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
const { result: { sessionId } } = await send("Target.attachToTarget", { targetId, flatten: true });
const page = (method, params) => send(method, params, sessionId);
const evaluate = async (expr) => (await page("Runtime.evaluate", { expression: expr, awaitPromise: true, returnByValue: true })).result.result.value;

await page("Emulation.setDeviceMetricsOverride", { width: WIDTH, height: HEIGHT, deviceScaleFactor: 1, mobile: false });
await page("Page.enable");
await page("Page.navigate", { url });
await new Promise((ok) => setTimeout(ok, 1500));
await evaluate(`document.getElementById("sample").click()`);

if (FRAMES) mkdirSync(FRAMES, { recursive: true });
const t0 = Date.now();
let frame = 0;
while (Date.now() - t0 < RUN_MS) {
  if (FRAMES) {
    const shot = await page("Page.captureScreenshot", { format: "png" });
    writeFileSync(join(FRAMES, `f${String(frame++).padStart(4, "0")}.png`), Buffer.from(shot.result.data, "base64"));
  }
  await new Promise((ok) => setTimeout(ok, FRAME_MS));
}

const state = await evaluate(`[...document.querySelectorAll(".string")].reverse().map((r) => ({
  name: r.querySelector(".name").textContent,
  shown: r.querySelector(".cents").textContent,
  truth: r.querySelector(".truth") ? r.querySelector(".truth").textContent : null,
  heard: r.classList.contains("heard"),
}))`);
const load = await evaluate(`document.getElementById("load").textContent`);
const status = await evaluate(`document.getElementById("status").textContent`);
console.log(JSON.stringify({ state, load, status, frames: frame }, null, 1));

ws.close();
edge.kill();
server.close();
const until = Date.now() + CLEANUP_MS;
while (existsSync(profile) && Date.now() < until) {
  try {
    rmSync(profile, { recursive: true, force: true });
  } catch {
    await new Promise((ok) => setTimeout(ok, 1000));
  }
}
if (existsSync(profile)) console.error(`could not remove ${profile}`);