import json
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import resample

OPEN_MIDI = (40, 45, 50, 55, 59, 64)
MAX_FRET = 12
SETTLE = 0.10
NEED = 1.30
SPREAD_MAX = 6.0
LENGTH = 1.6
LEAD = 0.15
TAIL = 0.2
STAGGER = (0.006, 0.025)
DETUNE = 30.0
PEAK = 0.5
STRUMS = 120
SEED = 1025
SPLIT = {"train": ("00", "01", "02"), "test": ("03", "04", "05")}


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def cents(a, b):
    return 1200 * np.log2(a / b)


def load_notes(jams):
    d = json.loads(jams.read_text())
    notes = [a for a in d["annotations"] if a["namespace"] == "note_midi"]
    contours = [a for a in d["annotations"] if a["namespace"] == "pitch_contour"]
    out = []
    for s in range(6):
        t = np.array(contours[s]["data"]["time"])
        f = np.array([v["frequency"] for v in contours[s]["data"]["value"]])
        found = []
        for n in notes[s]["data"]:
            t0, dur, m = n["time"], n["duration"], round(n["value"])
            fret = m - OPEN_MIDI[s]
            if dur < NEED or not 0 <= fret <= MAX_FRET:
                continue
            sel = (t >= t0 + SETTLE) & (t <= t0 + NEED) & (f > 0)
            if sel.sum() < 20:
                continue
            seg = f[sel]
            if cents(np.percentile(seg, 90), np.percentile(seg, 10)) > SPREAD_MAX:
                continue
            found.append((t0, float(np.median(seg))))
        out.append(found)
    return out


def gather(hexdir, anndir, players):
    pool = [[] for _ in range(6)]
    rate = None
    for wav in sorted(hexdir.glob("*_hex_cln.wav")):
        if wav.name[:2] not in players:
            continue
        found = load_notes(anndir / wav.name.replace("_hex_cln.wav", ".jams"))
        if not any(found):
            continue
        fs, data = wavfile.read(wav)
        rate = rate or fs
        assert fs == rate
        n = int(LENGTH * fs)
        for s in range(6):
            for t0, f_seg in found[s]:
                a = int(t0 * fs)
                seg = data[a:a + n, s]
                if len(seg) == n:
                    pool[s].append({"file": wav.name[:-12], "t0": round(t0, 3), "hz": f_seg, "audio": seg.astype(np.float64)})
    return pool, rate


def shifted(item, fs, f_target):
    n_out = int(LENGTH * fs)
    n_in = int(round(n_out * f_target / item["hz"]))
    return resample(item["audio"][:n_in], n_out), n_in / n_out


def main():
    hexdir, anndir, outdir = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    wanted = sys.argv[4:] or list(SPLIT)
    for split, players in SPLIT.items():
        if split not in wanted:
            continue
        rng = np.random.default_rng([SEED, len(split), ord(split[1])])
        (outdir / split).mkdir(parents=True, exist_ok=True)
        pool, fs = gather(hexdir, anndir, players)
        print(split, "pool", [len(p) for p in pool])
        cases = []
        for i in range(STRUMS):
            stems = np.zeros((int((LENGTH + LEAD + TAIL) * fs), 6))
            strings = []
            onset = LEAD
            for s in range(6):
                item = pool[s][rng.integers(len(pool[s]))]
                d = float(rng.uniform(-DETUNE, DETUNE))
                y, actual = shifted(item, fs, hz(OPEN_MIDI[s]) * 2 ** (d / 1200))
                a = int(onset * fs)
                stems[a:a + len(y), s] = y
                strings.append({"string": s, "onset": round(onset, 4), "cents": cents(item["hz"] * actual, hz(OPEN_MIDI[s])),
                                "source": item["file"], "t0": item["t0"]})
                last = onset
                onset += float(rng.uniform(*STAGGER))
            mix = stems.sum(axis=1)
            out = np.column_stack([mix, stems]) * (PEAK / np.max(np.abs(mix)))
            name = f"{split}_{i:03d}"
            wavfile.write(outdir / split / f"{name}.wav", fs, np.round(out * 32767).astype(np.int16))
            cases.append({"name": name, "fs": int(fs), "last_onset": round(last, 4), "strings": strings})
        (outdir / f"{split}.json").write_text(json.dumps(cases, indent=1))
        print(split, len(cases))


main()