import json
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from scipy.io import wavfile

SPAN = 0.88
TAIL = 0.12
SPREAD_MAX = 8.0
MIN_ACTIVE = 3
PER_FILE = 12
WORKERS = 2
SEED = 1025
SPLIT = {"train": ("00", "01", "02"), "test": ("03", "04", "05")}


def cents(a, b):
    return 1200 * np.log2(a / b)


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def windows(jams):
    d = json.loads(jams.read_text())
    notes = [a for a in d["annotations"] if a["namespace"] == "note_midi"]
    contours = [a for a in d["annotations"] if a["namespace"] == "pitch_contour"]
    starts = sorted({round(n["time"] + 0.08, 3) for s in range(6) for n in notes[s]["data"]})
    out = []
    for t0 in starts:
        t1 = t0 + SPAN
        active = []
        for s in range(6):
            for n in notes[s]["data"]:
                if n["time"] <= t0 and n["time"] + n["duration"] >= t1:
                    t = np.array(contours[s]["data"]["time"])
                    f = np.array([v["frequency"] for v in contours[s]["data"]["value"]])
                    sel = (t >= t0) & (t <= t1) & (f > 0)
                    if sel.sum() > 20:
                        seg = f[sel]
                        if cents(np.percentile(seg, 90), np.percentile(seg, 10)) < SPREAD_MAX:
                            active.append((s, round(n["value"]), float(np.median(seg))))
        if len(active) >= MIN_ACTIVE:
            out.append((t0, active))
    return out


def measure(binary, x, fs, t0, active, tmp):
    targets = [hz(40 + 5 * s) for s in range(6)]
    for s, m, _ in active:
        targets[s] = hz(m)
    a, b = int(t0 * fs), int((t0 + SPAN + TAIL) * fs)
    path = Path(tmp) / f"w{a}.wav"
    wavfile.write(path, fs, x[a:b])
    res = subprocess.run([binary, str(path), "0", "-", ",".join(f"{t:.6f}" for t in targets)],
                         capture_output=True, text=True, check=True)
    path.unlink()
    block = round(0.02 * fs)
    got = {}
    for line in res.stdout.splitlines():
        p = line.split()
        if p[0] == "R" and int(p[1]) >= 44 * block and int(p[2]) not in got:
            got[int(p[2])] = (int(p[3]) / 100.0, int(p[4]))
    rows = []
    for s, m, truth in active:
        if s not in got:
            rows.append({"string": s, "error": None, "level": None, "short": len(x[a:b]) / fs})
            continue
        c, level = got[s]
        rows.append({"string": s, "error": c - cents(truth, hz(m)), "level": level})
    return rows


def main():
    binary, micdir, anndir, split = str(Path(sys.argv[1]).resolve()), Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4]
    rng = np.random.default_rng(SEED)
    jobs = []
    for wav in sorted(micdir.glob("*_mic.wav")):
        if wav.name[:2] not in SPLIT[split]:
            continue
        wins = windows(anndir / wav.name.replace("_mic.wav", ".jams"))
        rng.shuffle(wins)
        jobs += [(wav, t0, active) for t0, active in wins[:PER_FILE]]
    cache = {}
    with tempfile.TemporaryDirectory() as tmp:
        def one(job):
            wav, t0, active = job
            if wav not in cache:
                cache[wav] = wavfile.read(wav)
            fs, x = cache[wav]
            return measure(binary, x, fs, t0, active, tmp)

        with ThreadPoolExecutor(WORKERS) as pool:
            rows = [r for part in pool.map(one, jobs) for r in part]
    missing = [r for r in rows if r["error"] is None]
    rows = [r for r in rows if r["error"] is not None]
    e = np.abs([r["error"] for r in rows])
    print(f"== mic {split}: {len(jobs)} windows, {len(rows)} strings, {len(missing)} without an answer")
    for r in missing:
        print(f"  no answer: string {r['string']}, audio {r['short']:.2f} s")
    print(f"all       median {np.median(e):.2f}  p90 {np.percentile(e, 90):.2f}  within3 {np.mean(e < 3):.3f}  within5 {np.mean(e < 5):.3f}")
    for s in range(6):
        es = np.abs([r["error"] for r in rows if r["string"] == s])
        if len(es):
            print(f"  string {s}  n {len(es)}  median {np.median(es):.2f}  p90 {np.percentile(es, 90):.2f}")
    levels = [r["level"] for r in rows]
    print(f"level of sounding strings: median {np.median(levels):.0f}, p95 {np.percentile(levels, 95):.0f}, max {max(levels)}")
    (micdir.parent / f"mic_{split}_rows.json").write_text(json.dumps(rows))


main()