#!/usr/bin/env python3
"""The dark voice-over of the film trailer: Supertonic 3 speech (MIT, sherpa-onnx), pitched down and roughened.

    pip install "sherpa-onnx<2" numpy scipy
    python3 scripts/promo/trailer_voice.py MODEL_DIR [line…]

MODEL_DIR is the unpacked sherpa-onnx-supertonic-3-tts-int8-2026-05-11 from the tts-models release of
github.com/k2-fsa/sherpa-onnx. The chosen takes are in scripts/promo/voice/, so make_trailer.py
does not need the model. No two takes are the same: listen before you replace one.
"""
import subprocess
import sys
from pathlib import Path

import numpy as np
from scipy.signal import butter, fftconvolve, resample, sosfilt

SR = 44100
OUT = Path(__file__).parent / "voice"
# name: (text, longest it may last in seconds, language if not Dutch)
LINES = {
    "zomerdag": ("Een rustige zomerdag.", 2.0),
    "kwamen": ("Totdat zij kwamen.", 1.9),
    "stoppen": ("Iemand moest ze stoppen.", 1.65),
    "sniper": ("Eén terras. Eén sniper.", 1.85),
    "pleinen": ("Vijf pleinen.", 1.5),
    "genade": ("Geen genade.", 1.5),
    "titel": ("Fat bike sniper.", 1.45, "en"),
    "wakker": ("Maar iets ergers wordt wakker.", 1.9),
}
LOWER = 2 ** (-3 / 12)      # three semitones down, throat and all


def engine(d, threads=2):
    import sherpa_onnx as so
    f = lambda n: f"{d}/{n}"
    return so.OfflineTts(so.OfflineTtsConfig(model=so.OfflineTtsModelConfig(supertonic=so.OfflineTtsSupertonicModelConfig(
        f("duration_predictor.int8.onnx"), f("text_encoder.int8.onnx"), f("vector_estimator.int8.onnx"), f("vocoder.int8.onnx"),
        f("tts.json"), f("unicode_indexer.bin"), f("voice.bin")), num_threads=threads)))


def trim(x, floor=0.02):
    on = np.flatnonzero(np.abs(x) > floor * np.abs(x).max())
    return x[max(0, on[0] - 400): on[-1] + 1500]


def say(tts, text, longest, lang="nl", sid=9, speed=0.85):
    """Raw speech, spoken faster where needed so that it still fits after it is slowed down."""
    import sherpa_onnx as so
    for _ in range(4):
        c = so.GenerationConfig()
        c.sid, c.speed, c.num_steps, c.extra = sid, speed, 16, {"lang": lang}
        g = tts.generate(text, c)
        x = trim(np.array(g.samples))
        secs = len(x) / g.sample_rate / LOWER
        if secs <= longest:
            break
        speed *= secs / longest * 1.03
    return x


def band(x, kind, f, order=2):
    return sosfilt(butter(order, f, kind, fs=SR, output="sos"), x)


def darken(x):
    """Lower, with an octave below it, chest, a little grit, and a big dark room (returns stereo)."""
    low = resample(x, int(len(x) / LOWER))
    low = band(low / np.abs(low).max(), "high", 45)
    # an octave down at the same length: overlapping grains read at half speed
    n, hop = 3528, 882
    win, sub = np.hanning(n), np.zeros(len(low) + n)
    src = np.pad(low, (0, n))
    for i in range(0, len(low) - n // 2, hop):
        g = np.interp(np.arange(n) / 2 + n / 4, np.arange(n), src[i:i + n])
        sub[i:i + n] += g * win / 2
    sub = band(sub[: len(low)], "low", 420)
    v = low + 0.4 * sub + 0.45 * band(low, "band", (80, 190)) + 0.35 * band(low, "band", (2200, 5500))
    env = np.sqrt(np.maximum(band(v * v, "low", 9, 1), 1e-7))
    v = v * (np.maximum(env, 0.03) ** -0.45)          # even level: every syllable close to the ear
    v = np.tanh(v / np.abs(v).max() * 2.0)
    r = np.random.default_rng(5)
    m = int(1.7 * SR)
    room = r.normal(0, 1, (m, 2)) * np.exp(-np.arange(m) / SR * 4.2)[:, None]
    room[: int(0.03 * SR)] = 0
    dry = np.pad(v, (0, m - 1))
    wet = np.stack([band(band(fftconvolve(v, room[:, c]), "low", 2400), "high", 160) for c in (0, 1)], 1)
    out = dry[:, None] + wet * 0.16 * np.sqrt((v ** 2).mean() / (wet[: len(v)] ** 2).mean()) * 1.6
    return out / np.abs(out).max() * 0.9


def save(name, y):
    OUT.mkdir(exist_ok=True)
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-f", "s16le", "-ar", str(SR), "-ac", "2", "-i", "-", str(OUT / f"{name}.flac")],
                   input=(y * 32767).astype("<i2").tobytes(), check=True)


if __name__ == "__main__":
    voice = engine(sys.argv[1])
    for name in sys.argv[2:] or LINES:
        save(name, darken(say(voice, *LINES[name])))
        print(name)
