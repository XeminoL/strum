importScripts("strum_core.js");

const BATCH = 1200;

let core = null;
let pending = [];
let filled = 0;
let started = false;

function run() {
  const n = filled;
  const ptr = core._strum_input(n) >> 1;
  let o = 0;
  for (const part of pending) {
    for (let i = 0; i < part.length; i++) {
      const v = Math.max(-1, Math.min(1, part[i]));
      core.HEAP16[ptr + o++] = Math.round(v * 32767);
    }
  }
  pending = [];
  filled = 0;
  const t0 = performance.now();
  const count = core._strum_run(n);
  const busy = performance.now() - t0;
  const ev = core._strum_events() >> 2;
  postMessage({ events: core.HEAP32.slice(ev, ev + 4 * count), samples: n, busy });
}

onmessage = async (msg) => {
  const m = msg.data;
  if (m.start) {
    core = core || (await StrumCore());
    const block = core._strum_start(m.rate, m.a4, ...m.targets);
    pending = [];
    filled = 0;
    started = true;
    postMessage({ ready: true, block });
  } else if (m.audio && started) {
    pending.push(m.audio);
    filled += m.audio.length;
    if (filled >= BATCH) run();
  }
};