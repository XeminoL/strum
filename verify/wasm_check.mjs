import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { resolve } from "node:path";

const CHUNK = 4800;

function readWav(path) {
  const b = readFileSync(path);
  let o = 12, rate = 0, channels = 0, data = null;
  while (o + 8 <= b.length) {
    const id = b.toString("ascii", o, o + 4), n = b.readUInt32LE(o + 4);
    if (id === "fmt ") {
      channels = b.readUInt16LE(o + 10);
      rate = b.readUInt32LE(o + 12);
    } else if (id === "data") {
      data = new Int16Array(b.buffer.slice(b.byteOffset + o + 8, b.byteOffset + o + 8 + n));
    }
    o += 8 + n + (n & 1);
  }
  return { rate, channels, data };
}

const require = createRequire(import.meta.url);
const StrumCore = require(resolve(process.argv[2]));
const core = await StrumCore();
const wav = readWav(process.argv[3]);
const midi = [40, 45, 50, 55, 59, 64].map((m) => 440 * 2 ** ((m - 69) / 12));
core._strum_start(wav.rate, 440, ...midi);
const frames = wav.data.length / wav.channels;
const lines = [];
const t0 = performance.now();
for (let a = 0; a < frames; a += CHUNK) {
  const n = Math.min(CHUNK, frames - a);
  const ptr = core._strum_input(n) >> 1;
  for (let i = 0; i < n; i++) core.HEAP16[ptr + i] = wav.data[(a + i) * wav.channels];
  const count = core._strum_run(n);
  const ev = core._strum_events() >> 2;
  for (let e = 0; e < count; e++) {
    const [kind, s, v, level] = core.HEAP32.subarray(ev + 4 * e, ev + 4 * e + 4);
    lines.push(kind ? `R ${s} ${v} ${level}` : `P ${s} ${v}`);
  }
}
const seconds = (performance.now() - t0) / 1000;
const cycles = core._strum_cycles();
console.error(`audio ${(frames / wav.rate).toFixed(2)} s, wall ${seconds.toFixed(2)} s, ${(cycles / seconds / 1e6).toFixed(2)} M cycles/s, realtime x${(frames / wav.rate / seconds).toFixed(2)}`);
console.log(lines.join("\n"));