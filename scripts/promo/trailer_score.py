#!/usr/bin/env python3
"""The film trailer's score, synthesized: drone, heartbeat, braams, trailer drums and risers around a piece of
"Fatbike Flow". Everything sits on the song's grid (92 BPM, F sharp minor), like the cuts in make_trailer.py.
"""
import subprocess
from pathlib import Path

import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

ROOT = Path(__file__).resolve().parents[2]
SR = 48000
BPM = 92
BEAT = 60 / BPM
BAR = 4 * BEAT
SONG = ROOT / "public/audio/fatbike-flow.mp3"
SONG_DROP = 105.81      # where the last chorus comes in, on the beat
rng = np.random.default_rng(7)


def t_(d):
    return np.arange(int(d * SR)) / SR


def filt(x, kind, f, order=2):
    return sosfilt(butter(order, f, kind, fs=SR, output="sos"), x, axis=0)


def env(n, a, r):
    """Attack a, release r (seconds) over n samples."""
    e = np.ones(n)
    na, nr = min(n, int(a * SR)), min(n, int(r * SR))
    e[:na] *= np.linspace(0, 1, na) ** 1.5
    e[n - nr:] *= np.linspace(1, 0, nr) ** 1.5
    return e


def saw(f, t, detune=(0,), bright=30):
    out = np.zeros_like(t)
    for c in detune:
        ff = f * 2 ** (c / 1200)
        ph = rng.random() * 6.28
        for k in range(1, int(min(bright, 9000 / ff)) + 1):
            out += np.sin(2 * np.pi * ff * k * t + ph * k) / k
    return out / len(detune)


def stereo(x, width=0.012):
    d = int(width * SR)
    return np.stack([x, np.concatenate([np.zeros(d), x[:-d]]) * 0.95], 1) if d else np.stack([x, x], 1)


def boom(d=2.8, f0=95, f1=31):
    t = t_(d)
    f = f1 + (f0 - f1) * np.exp(-t * 9)
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 1.7)
    x += filt(rng.standard_normal(len(t)), "low", 900) * np.exp(-t * 16) * 1.3
    return stereo(np.tanh(x * 2.2) * 0.8, 0)


def taiko(v=1.0, f=70):
    t = t_(0.9)
    x = np.sin(2 * np.pi * np.cumsum(f + 60 * np.exp(-t * 35)) / SR) * np.exp(-t * 6.5)
    x += filt(rng.standard_normal(len(t)), "band", (300, 2600)) * np.exp(-t * 38) * 0.9
    return stereo(np.tanh(x * 2) * v * 0.7, 0.004)


def braam(root=46.25, d=2.6, v=1.0, bend=0.0):
    """The trailer horn: stacked detuned saws, a filter that opens on the attack, heavy saturation."""
    t = t_(d)
    x = np.zeros_like(t)
    for mul, a in ((1, 1.0), (2, 0.9), (3, 0.55), (4, 0.45), (6, 0.2)):
        x += a * saw(root * mul * (1 + bend * 0.0), t, (-11, -4, 5, 12), 24)
    dark, mid, open_ = filt(x, "low", 260), filt(x, "low", 900), filt(x, "low", 3200)
    k = np.clip(t / 0.12, 0, 1) * np.exp(-t * 1.5)
    y = dark * 0.9 + mid * k * 0.9 + open_ * k ** 2 * 0.8
    y *= 1 + 0.12 * np.sin(2 * np.pi * 23 * t)       # growl
    y = np.tanh(y * 1.5) * env(len(t), 0.03, d * 0.6)
    return stereo(y * v * 0.62, 0.014)


def riser(d, v=1.0):
    t = t_(d)
    k = t / d
    n = rng.standard_normal(len(t))
    y = filt(n, "band", (400, 1400)) * (1 - k) + filt(n, "band", (1800, 7000)) * k
    f = 185 * 2 ** (k * 2)
    y = y * 0.5 + np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.18 + np.sin(2 * np.pi * np.cumsum(f * 1.498) / SR) * 0.12
    return stereo(y * k ** 2.6 * v * 0.7, 0.009)


def drone(d, root=46.25, v=1.0):
    t = t_(d)
    x = filt(saw(root, t, (-7, 0, 8), 16) + 0.6 * saw(root * 1.5, t, (-5, 6), 10), "low", 210)
    x *= 0.8 + 0.2 * np.sin(2 * np.pi * 0.21 * t)
    return stereo(x * v * 0.3 * env(len(t), 0.9, 0.7), 0.02)


def strings(d, notes, v=1.0, swell=True):
    """High tremolo strings."""
    t = t_(d)
    x = sum(saw(f, t, (-9, 0, 7), 10) for f in notes) / len(notes)
    x = filt(filt(x, "low", 3400), "high", 250) * (0.72 + 0.28 * np.sin(2 * np.pi * 11.5 * t))
    return stereo(x * v * 0.24 * (np.linspace(0.15, 1, len(t)) ** 1.6 if swell else 1) * env(len(t), 0.2, 0.05), 0.017)


def heartbeat(v=1.0):
    t = t_(0.6)
    one = np.sin(2 * np.pi * np.cumsum(42 + 38 * np.exp(-t * 28)) / SR) * np.exp(-t * 13)
    y = one.copy()
    s = int(0.2 * SR)
    y[s:] += one[:-s] * 0.7
    return stereo(np.tanh(y * 1.8) * v * 0.8, 0)


def tick(v=1.0):
    t = t_(0.08)
    return stereo(np.sin(2 * np.pi * 2900 * t) * np.exp(-t * 110) * v * 0.3 + filt(rng.standard_normal(len(t)), "high", 5000) * np.exp(-t * 220) * v * 0.3, 0.001)


def reverse(x):
    return x[::-1].copy()


def reverb(x, secs=2.6, wet=0.25):
    t = t_(secs)
    ir = np.stack([filt(rng.standard_normal(len(t)), "low", 5200) for _ in range(2)], 1) * np.exp(-t * 6.9 / secs)[:, None]
    ir /= np.sqrt((ir ** 2).sum(0))
    y = np.stack([fftconvolve(x[:, c], ir[:, c])[: len(x)] for c in range(2)], 1)
    return x + y * wet


def load(path, start=0.0, dur=None):
    cmd = ["ffmpeg", "-v", "error", "-ss", str(start)] + (["-t", str(dur)] if dur else []) + ["-i", str(path), "-ac", "2", "-ar", str(SR), "-f", "f32le", "-"]
    return np.frombuffer(subprocess.run(cmd, capture_output=True, check=True).stdout, np.float32).reshape(-1, 2).astype(float)


class Mix:
    def __init__(self, secs):
        self.x = np.zeros((int(secs * SR), 2))

    def add(self, at, y, gain=1.0):
        i = int(at * SR)
        if i < 0:
            y, i = y[-i:], 0
        n = min(len(y), len(self.x) - i)
        if n > 0:
            self.x[i:i + n] += y[:n] * gain


def score(total, c):
    """c: the cue times from make_trailer.py (seconds)."""
    m = Mix(total)
    # a quiet afternoon, with something underneath
    m.add(0, drone(c["shot"], v=0.75))
    m.add(0.0, strings(c["wheel"], (739.99, 880.0), 0.35))
    m.add(c["wheel"] - 1.3, riser(1.3, 0.35))
    m.add(c["wheel"], boom(), 0.8)
    m.add(c["wheel"], braam(46.25, 2.2, 0.55))
    m.add(c["gang"], boom(), 0.75)
    m.add(c["gang"], braam(36.71 * 1.0, 2.0, 0.65))       # D
    m.add(c["wheel"], strings(c["aim"] - c["wheel"], (369.99, 440.0, 554.37), 0.8))
    # holding your breath
    for i in range(3):
        m.add(c["aim"] + 0.12 + i * BEAT * 0.8, heartbeat(0.75 + 0.1 * i))
    for i in range(6):
        m.add(c["aim"] + 0.1 + i * BEAT / 2, tick(0.5))
    # the hit, and the climb to the drop
    m.add(c["hit"], boom(3.2, 120, 28), 1.0)
    m.add(c["hit"], braam(46.25, 2.4, 0.8))
    m.add(c["salto"], braam(55.0, 1.4, 0.6))
    m.add(c["drop"] - 1.9, riser(1.9, 0.75))
    for i, v in enumerate((0.45, 0.55, 0.7, 0.9)):
        m.add(c["drop"] - BEAT + i * BEAT / 4, taiko(v, 80 + i * 6))
    # five squares, one bar each
    n = round((c["boom"] - c["drop"]) / BAR)
    song = load(SONG, SONG_DROP, n * BAR + 0.4)
    song = filt(song, "high", 60) * 1.0
    song[-int(0.4 * SR):] *= np.linspace(1, 0, int(0.4 * SR))[:, None]
    m.add(c["drop"], song, 0.78)
    roots = (46.25, 36.71, 55.0, 41.2, 36.71)              # F# D A E D
    for b in range(n):
        s = c["drop"] + b * BAR
        m.add(s, boom(2.2), 0.62)
        m.add(s, braam(roots[b % 5], 1.9, 0.42 + 0.05 * b))
        m.add(s + 2 * BEAT, boom(1.4, 110, 38), 0.45)
        for q, v in ((0, 1), (0.75, 0.5), (1.5, 0.6), (2, 0.9), (2.75, 0.5), (3, 0.6), (3.5, 0.75)):
            m.add(s + q * BEAT, taiko(v * (0.55 + 0.06 * b)))
    m.add(c["boom"] - BAR, riser(BAR, 0.6))
    for i in range(8):
        m.add(c["boom"] - BEAT + i * BEAT / 8, taiko(0.35 + i * 0.07, 90))
    # everything goes up, then nothing
    m.add(c["boom"], boom(3.4, 130, 27), 1.1)
    m.add(c["boom"], braam(46.25, 3.0, 0.95))
    m.add(c["title"], boom(2.6), 0.8)
    m.add(c["title"], braam(36.71, 2.2, 0.6))
    # him
    m.add(c["tron"] - 0.1, drone(c["black"] - c["tron"] + 0.1, 34.65, 1.3))
    m.add(c["tron"] + 0.3, strings(c["roar"] - c["tron"] - 0.3, (739.99, 783.99), 0.55))
    m.add(c["tron"] - 1.4, heartbeat(0.7))                 # in the dark
    m.add(c["tron"] + 0.35, heartbeat(0.9))
    m.add(c["step"], boom(1.6, 100, 26), 1.0)
    m.add(c["roar"], braam(34.65, c["black"] - c["roar"] + 0.3, 1.0))
    m.add(c["roar"], braam(36.71 * 2, c["black"] - c["roar"] + 0.3, 0.5))
    m.add(c["black"], boom(1.2, 90, 25), 0.9)
    return reverb(m.x, 2.4, 0.2)
