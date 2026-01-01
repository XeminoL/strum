const NAMES = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"];
const STRIPE = 32;
const TUNED = 2;
const FLOOR_START = 20;
const FLOOR_FALL = 0.05;
const ABOVE_FLOOR = 3;
const LEVEL_SPREAD = 6;
const AGREE_CENTS = 4;
const HOLD_MS = 4000;
const SAMPLE = "sample.wav";
const SAMPLE_TRUTH = "sample.json";

const neck = document.getElementById("neck");
const statusLine = document.getElementById("status");
const loadLine = document.getElementById("load");
const listenButton = document.getElementById("listen");
const sampleButton = document.getElementById("sample");
const tuningSelect = document.getElementById("tuning");
const a4Input = document.getElementById("a4");

const worker = new Worker("chip.js");
let ctx = null;
let tap = null;
let mic = null;
let source = null;
let rows = [];
let audioSeconds = 0;
let busySeconds = 0;

function midiHz(m) {
  return 440 * 2 ** ((m - 69) / 12);
}

function midiName(m) {
  return NAMES[m % 12] + (Math.floor(m / 12) - 1);
}

function tuning() {
  return tuningSelect.value.split(",").map(Number);
}

function buildNeck() {
  neck.replaceChildren();
  rows = tuning().map((m, s) => {
    const row = document.createElement("div");
    row.className = "string";
    row.innerHTML = `<span class="name"></span><div class="band"><div class="stripes"></div></div><span class="read"><span class="cents">-</span></span>`;
    row.querySelector(".name").textContent = midiName(m);
    row.querySelector(".band").style.setProperty("--gauge", `${(5 - s) * 0.5}px`);
    neck.prepend(row);
    return {
      row, stripes: row.querySelector(".stripes"), cents: row.querySelector(".cents"),
      heardAt: 0, phase: 0, floor: FLOOR_START, last: null,
    };
  });
}

function showCents(r, c) {
  const sign = c > 0 ? "+" : c < 0 ? "\u2212" : "";
  const word = Math.abs(c) < TUNED ? "" : c > 0 ? " sharp" : " flat";
  r.cents.textContent = `${sign}${Math.abs(c).toFixed(1)}`;
  r.cents.title = `${Math.abs(c).toFixed(1)} cents${word}`;
  r.row.classList.toggle("tuned", Math.abs(c) < TUNED);
}

function onEvents(ev) {
  const results = [];
  for (let i = 0; i < ev.length; i += 4) {
    const kind = ev[i], s = ev[i + 1], v = ev[i + 2], level = ev[i + 3];
    if (kind === 0) rows[s].phase = v / 65536;
    else results.push({ s, cents: v / 100, level });
  }
  if (!results.length) return;
  const loudest = Math.min(...results.map((r) => r.level));
  const now = performance.now();
  for (const r of results) {
    const row = rows[r.s];
    row.floor = Math.max(r.level, row.floor - FLOOR_FALL);
    const loud = r.level <= row.floor - ABOVE_FLOOR && r.level <= loudest + LEVEL_SPREAD;
    const steady = row.last !== null && Math.abs(r.cents - row.last) < AGREE_CENTS;
    row.last = loud ? r.cents : null;
    if (loud && steady) {
      row.heardAt = now;
      showCents(row, r.cents);
    }
  }
}

function frame() {
  const now = performance.now();
  for (const r of rows) {
    const heard = now - r.heardAt < HOLD_MS;
    r.row.classList.toggle("heard", heard);
    r.stripes.style.opacity = heard ? 1 : 0;
    r.stripes.style.backgroundPositionX = `${(r.phase * STRIPE).toFixed(2)}px`;
    if (!heard && r.heardAt) {
      r.cents.textContent = "-";
      r.row.classList.remove("tuned");
      r.heardAt = 0;
    }
  }
  requestAnimationFrame(frame);
}

worker.onmessage = (msg) => {
  const m = msg.data;
  if (m.events) {
    onEvents(m.events);
    audioSeconds += m.samples / ctx.sampleRate;
    busySeconds += m.busy / 1000;
    loadLine.textContent = `chip clock work: ${(busySeconds / audioSeconds * 100).toFixed(0)}% of real time`;
  }
};

async function ensureAudio() {
  if (ctx) return;
  ctx = new AudioContext();
  await ctx.audioWorklet.addModule("capture.js");
  tap = new AudioWorkletNode(ctx, "capture", { numberOfInputs: 1, numberOfOutputs: 0 });
  tap.port.onmessage = (msg) => worker.postMessage({ audio: msg.data }, [msg.data.buffer]);
}

function restartChip() {
  if (!ctx) return;
  const a4 = Number(a4Input.value) || 440;
  worker.postMessage({ start: true, rate: ctx.sampleRate, a4, targets: tuning().map(midiHz) });
  audioSeconds = busySeconds = 0;
}

function stopInputs() {
  if (mic) {
    mic.mediaStream.getTracks().forEach((t) => t.stop());
    mic.disconnect();
    mic = null;
    listenButton.classList.remove("on");
    listenButton.textContent = "Use microphone";
  }
  if (source) {
    source.onended = null;
    source.stop();
    source.disconnect();
    source = null;
    sampleButton.classList.remove("on");
  }
  for (const r of rows) r.row.querySelector(".truth")?.remove();
}

listenButton.onclick = async () => {
  if (mic) {
    stopInputs();
    statusLine.textContent = "Microphone off.";
    return;
  }
  try {
    await ensureAudio();
    stopInputs();
    const stream = await navigator.mediaDevices.getUserMedia({
      audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false },
    });
    await ctx.resume();
    restartChip();
    mic = ctx.createMediaStreamSource(stream);
    mic.connect(tap);
    listenButton.classList.add("on");
    listenButton.textContent = "Stop microphone";
    statusLine.textContent = "Listening. Strum all open strings once and let them ring.";
  } catch (e) {
    statusLine.textContent = `No microphone: ${e.message}`;
  }
};

sampleButton.onclick = async () => {
  await ensureAudio();
  stopInputs();
  tuningSelect.value = "40,45,50,55,59,64";
  a4Input.value = 440;
  buildNeck();
  await ctx.resume();
  restartChip();
  const [buf, truth] = await Promise.all([
    fetch(SAMPLE).then((r) => r.arrayBuffer()).then((b) => ctx.decodeAudioData(b)),
    fetch(SAMPLE_TRUTH).then((r) => r.json()),
  ]);
  source = ctx.createBufferSource();
  source.buffer = buf;
  source.connect(tap);
  source.connect(ctx.destination);
  source.onended = () => {
    sampleButton.classList.remove("on");
    source = null;
  };
  truth.cents.forEach((c, s) => {
    const t = document.createElement("span");
    t.className = "truth";
    t.textContent = `set to ${c > 0 ? "+" : "\u2212"}${Math.abs(c).toFixed(1)}`;
    rows[s].row.querySelector(".read").append(t);
  });
  sampleButton.classList.add("on");
  statusLine.textContent = "A real strum from GuitarSet with each string retuned by a known amount. Small grey numbers are the true offsets.";
  source.start();
};

tuningSelect.onchange = () => {
  buildNeck();
  restartChip();
};

a4Input.onchange = restartChip;

buildNeck();
requestAnimationFrame(frame);