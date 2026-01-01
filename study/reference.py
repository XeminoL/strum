import numpy as np

OPEN_MIDI = (40, 45, 50, 55, 59, 64)
HARMONICS = (1, 2)
BLOCK_SECONDS = 0.02
STAGES = 2
TAPS = 3
WINDOW = 40
UPDATE = 5


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def block_length(fs):
    return int(round(BLOCK_SECONDS * fs))


def smoothed_blocks(x, fs, f):
    n = block_length(fs)
    k = len(x) // n
    t = np.arange(k * n) / fs
    z = (x[: k * n] * np.exp(-2j * np.pi * f * t)).reshape(k, n).sum(axis=1)
    for _ in range(STAGES):
        z = np.concatenate([np.zeros(TAPS - 1, complex), z])
        z = np.convolve(z, np.ones(TAPS), mode="valid")
    return z


def slope(z):
    ph = np.unwrap(np.angle(z))
    w = np.abs(z) ** 2
    t = np.arange(len(z), dtype=float)
    s0, s1, s2 = w.sum(), (w * t).sum(), (w * t * t).sum()
    sy, sty = (w * ph).sum(), (w * t * ph).sum()
    den = s0 * s2 - s1 * s1
    b = (s0 * sty - s1 * sy) / den
    a = (s2 * sy - s1 * sty) / den
    chi = (w * (ph - a - b * t) ** 2).sum()
    return b, den / max(chi, 1e-30)


def analyze(x, fs, targets=None, harmonics=HARMONICS, window=WINDOW, update=UPDATE):
    targets = targets or [hz(m) for m in OPEN_MIDI]
    n = block_length(fs)
    tb = n / fs
    per = {}
    for s, f0 in enumerate(targets):
        for h in harmonics:
            per[s, h] = smoothed_blocks(x, fs, h * f0)
    k = len(next(iter(per.values())))
    out = []
    for end in range(window, k + 1, update):
        row = []
        for s, f0 in enumerate(targets):
            num = den = 0.0
            for h in harmonics:
                b, w = slope(per[s, h][end - window:end])
                c = 1200 * np.log2(1 + b / (2 * np.pi * tb * h * f0))
                num += c * w * h * h
                den += w * h * h
            row.append(num / den if den > 0 else 0.0)
        out.append((end * tb, row))
    return out