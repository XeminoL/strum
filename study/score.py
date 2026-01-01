import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from scipy.io import wavfile

import reference

SETTLE = 0.05
WINDOW_BLOCKS = 40 + 4
WORKERS = 2


def first_report(lines, fs, block, last_onset):
    need = (last_onset + SETTLE) * fs + WINDOW_BLOCKS * block
    out = {}
    for line in lines:
        part = line.split()
        if part[0] != "R":
            continue
        n, s, c, level = int(part[1]), int(part[2]), int(part[3]), int(part[4])
        if n >= need and s not in out:
            out[s] = (c / 100.0, level, n / fs - last_onset)
    return out


def run(binary, wav, channel):
    res = subprocess.run([binary, str(wav), str(channel)], capture_output=True, text=True, check=True)
    return res.stdout.splitlines()


def float_report(wav, channel, fs, last_onset):
    _, data = wavfile.read(wav)
    x = data[:, channel].astype(np.float64)
    for t_end, row in reference.analyze(x, fs):
        if t_end - reference.WINDOW * reference.BLOCK_SECONDS - 4 * reference.BLOCK_SECONDS >= last_onset + SETTLE:
            return row
    return None


def case_rows(binary, folder, case, with_float):
    wav = folder / f"{case['name']}.wav"
    fs = case["fs"]
    block = round(reference.BLOCK_SECONDS * fs)
    poly = first_report(run(binary, wav, 0), fs, block, case["last_onset"])
    fl = float_report(wav, 0, fs, case["last_onset"]) if with_float else None
    rows = []
    for st in case["strings"]:
        s = st["string"]
        alone = first_report(run(binary, wav, s + 1), fs, block, case["last_onset"])
        rows.append({
            "case": case["name"], "string": s, "truth": st["cents"],
            "poly": poly[s][0], "alone": alone[s][0], "level": poly[s][1], "latency": poly[s][2],
            "float": fl[s] if fl else None,
        })
    return rows


def summary(rows, label):
    def stats(e):
        e = np.abs(np.asarray(e))
        return f"median {np.median(e):.2f}  p90 {np.percentile(e, 90):.2f}  within3 {np.mean(e < 3):.3f}  within5 {np.mean(e < 5):.3f}"

    print(f"== {label}: {len(rows)} strings, {len({r['case'] for r in rows})} strums")
    print("alone       ", stats([r["alone"] - r["truth"] for r in rows]))
    print("strum       ", stats([r["poly"] - r["truth"] for r in rows]))
    print("strum-alone ", stats([r["poly"] - r["alone"] for r in rows]))
    if rows[0]["float"] is not None:
        print("float strum ", stats([r["float"] - r["truth"] for r in rows]))
        print("fixed-float ", stats([r["poly"] - r["float"] for r in rows]))
    for s in range(6):
        sel = [r for r in rows if r["string"] == s]
        print(f"  string {s}  strum", stats([r["poly"] - r["truth"] for r in sel]))
    lat = [r["latency"] for r in rows]
    print(f"answer after last string: {np.median(lat):.2f} s median")


def main():
    binary, root, split = str(Path(sys.argv[1]).resolve()), Path(sys.argv[2]), sys.argv[3]
    with_float = len(sys.argv) > 4 and sys.argv[4] == "float"
    cases = json.loads((root / f"{split}.json").read_text())
    with ThreadPoolExecutor(WORKERS) as pool:
        parts = list(pool.map(lambda c: case_rows(binary, root / split, c, with_float), cases))
    rows = [r for p in parts for r in p]
    summary(rows, split)
    (root / f"{split}_rows.json").write_text(json.dumps(rows, indent=1))


main()