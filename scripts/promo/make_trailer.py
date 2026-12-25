#!/usr/bin/env python3
"""Cut the film trailer: shots (record_trailer.sh) + titles + score (trailer_score.py) -> promo/trailer/.

    python3 scripts/promo/make_trailer.py [out.mp4]
    python3 scripts/promo/make_trailer.py --sound     # only a new sound track under the existing picture

30 seconds, 1920x1080 with 2.39:1 bars. From the first square on, the cuts sit on the bars of the music (92 BPM).
"""
import subprocess
import sys
import wave
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

import brand
import trailer_score as ts
from trailer_score import BAR, BEAT, SR

ROOT = brand.ROOT
RAW = ROOT / "build/trailer"
FONT = ROOT / "scripts/promo/fonts/Cinzel-ExtraBold.ttf"
FPS, W, H, PH = 30, 1920, 1080, 804
TOP = (H - PH) // 2
TOTAL = 30.0
DUCK, SPEECH = 0.13, 0.75      # the mix under the voice (its bass stays), and the voice itself
ICE = (236, 240, 246)

START = 9.13                        # the first square; everything after it runs on the bars
b = lambda n: START + (n - 4) * BAR  # bar 4..8: the squares, bar 9: the big one
FADE = (b(9) + 2.0, b(9) + 2.9)     # the finale fades to black
TRON = 26.85                        # well after the title has been said: first the dark, then him
# (start, shot, first second of the shot, sound volume); a shot lasts until the next one
CUTS = [
    (0, "ijsje", 0.4, 0.7), (2.15, "wiel", 0.1, 0.9), (3.0, "bende", 0.0, 0.8), (4.45, "sniper", 0.1, 1.0),
    (7.75, "salto", 0.0, 0.8),
    (b(4), "plein_shotgun", 0.1, 0.8), (b(4.5), "plein_langs", 0.1, 0.8),
    (b(5), "donut_markt", 0.1, 0.8), (b(5.5), "donut_boem", 0.05, 0.8),
    (b(6), "wollahbi_sprong", 0.15, 0.8), (b(6.5), "wollahbi_looping", 0.1, 0.8),
    (b(7), "markt_boem", 0.25, 0.8), (b(7.5), "markt_ijs", 0.1, 0.8),
    (b(8), "winter_sprong", 0.1, 0.8), (b(8.5), "winter_kegelen", 0.05, 0.8),
    (b(9), "finale", 0.0, 1.0), (FADE[1] + 0.05, None, 0, 0), (TRON, "tron", 0.1, 1.0), (TRON + 2.65, None, 0, 0),
]
AT = {name: (t, t0) for t, name, t0, _ in CUTS if name}
cue = lambda shot, s: AT[shot][0] + s - AT[shot][1]
CUES = {"wheel": 2.15, "gang": 3.0, "aim": 4.45, "shot": cue("sniper", 1.6), "hit": cue("sniper", 2.33), "salto": 7.75,
        "drop": b(4), "boom": b(9), "title": b(9) + 0.7, "tron": TRON, "step": cue("tron", 1.45), "roar": cue("tron", 1.75), "black": TRON + 2.65}
# the voice-over (trailer_voice.py): when each line starts, and how loud
VOICE = [("zomerdag", 0.4, 0.42), ("kwamen", 2.5, 0.55), ("stoppen", 4.35, 0.55), ("sniper", 7.15, 0.8),
         ("pleinen", b(5) + 0.35, 1.0), ("genade", b(8) + 0.35, 1.0), ("titel", CUES["title"] + 0.15, 1.0), ("wakker", 26.0, 0.85)]


@lru_cache(None)
def tracked(text, size, spacing, color=ICE):
    """Wide capitals, brushed from light to grey, with a dark halo so they read on any shot."""
    f = ImageFont.truetype(str(FONT), size)
    gap = size * spacing
    w = int(sum(f.getlength(c) + gap for c in text) - gap)
    pad = size
    mask = Image.new("L", (w + 2 * pad, size * 2 + pad), 0)
    d, x = ImageDraw.Draw(mask), pad
    for c in text:
        d.text((x, pad // 2 + size // 4), c, font=f, fill=255)
        x += f.getlength(c) + gap
    box = mask.getbbox()
    ramp = np.ones((mask.height, mask.width))
    k = np.clip((np.arange(mask.height) - box[1]) / (box[3] - box[1]), 0, 1)[:, None]
    ramp = ramp * (1.0 - 0.32 * k)
    rgb = np.stack([ramp * c for c in color], 2).astype(np.uint8)
    img = Image.fromarray(np.dstack([rgb, np.array(mask)]), "RGBA")
    halo = Image.new("RGBA", mask.size, (0, 0, 0, 255))
    soft = np.maximum(np.array(mask.filter(ImageFilter.GaussianBlur(size * 0.28)), float) * 1.5, np.array(mask.filter(ImageFilter.GaussianBlur(5)), float))
    halo.putalpha(Image.fromarray(np.clip(soft * 0.85, 0, 255).astype(np.uint8)))
    halo.alpha_composite(img)
    return halo


@lru_cache(None)
def title_card():
    lg = brand.drop_shadow(brand.logo(430), offset=(0, 14))
    sub = tracked("SPEEL NU GRATIS IN JE BROWSER", 56, 0.14)
    img = Image.new("RGBA", (max(lg.width, sub.width) + 20, lg.height + sub.height + 6), (0, 0, 0, 0))
    img.alpha_composite(lg, ((img.width - lg.width) // 2, 0))
    img.alpha_composite(sub, ((img.width - sub.width) // 2, lg.height + 6))
    return img


# (from, to, image, height of its middle in the picture 0..1, how it comes in, zoom per second)
line = lambda text, size=96, sp=0.24: lambda: tracked(text, size, sp)
TEXTS = [
    (0.3, 2.05, line("EEN RUSTIGE ZOMERDAG…"), 0.82, "fade", 0.03),
    (2.45, 4.4, line("TOTDAT ZIJ KWAMEN"), 0.84, "fade", 0.05),
    (7.8, b(4) - 0.05, line("ÉÉN TERRAS. ÉÉN SNIPER."), 0.84, "fade", 0.05),
    (b(4), b(5) - 0.55, line("’T PLEINTJE", 104), 0.82, "slam", 0.03),
    (b(5), b(6) - 0.55, line("HENRI DONUTPLEIN", 104), 0.82, "slam", 0.03),
    (b(6), b(7) - 0.55, line("WOLLAHBI", 104), 0.82, "slam", 0.03),
    (b(7), b(8) - 0.55, line("OUDE MARKT", 104), 0.82, "slam", 0.03),
    (b(8), b(9) - 0.55, line("DE ELFBIKETOCHT", 104), 0.82, "slam", 0.03),
    (CUES["title"], FADE[1], title_card, 0.5, "slam", 0.035),
]

yy, xx = np.mgrid[0:PH, 0:W]
VIGNETTE = (1 - 0.3 * np.clip(((xx / W - 0.5) ** 2 * 1.5 + (yy / PH - 0.5) ** 2 * 1.3) * 2.0, 0, 1) ** 1.2)[..., None].astype(np.float32)
SHADE = (1 - 0.6 * np.clip((yy / PH - 0.55) / 0.3, 0, 1))[..., None].astype(np.float32)   # under the titles
GRAIN = np.random.default_rng(3).normal(0, 1, (PH + 64, W + 64)).astype(np.float32)


def grade(a, shot):
    """Film look: a gentle S-curve, warm lights and cooler shadows."""
    a = a.astype(np.float32) / 255
    y = a.mean(2, keepdims=True)
    a = a + 0.16 * (a * a * (3 - 2 * a) - a) * 2
    if shot != "tron":
        a = a + (1 - y) ** 2 * np.array([-0.018, 0.0, 0.022], np.float32) + y ** 2 * np.array([0.02, 0.004, -0.025], np.float32)
    return a * VIGNETTE


def frame(i):
    t = i / FPS
    n = max(k for k, c in enumerate(CUTS) if t >= c[0] - 1e-6 - 0.5 / FPS)
    start, shot, t0, _ = CUTS[n]
    age = t - start
    if shot is None:
        a = np.zeros((PH, W, 3), np.float32)
    else:
        d = RAW / shot
        k = int((d / "first.txt").read_text()) - 1 + round((max(age, 0) + t0) * FPS)
        if shot == "sniper" and k == 111:   # the scope is still up while the bullet camera has started
            k = 110
        im = Image.open(d / f"f{k:08d}.png").convert("RGB")
        if n >= 5 and shot != "tron":     # every hit of the montage punches in a little
            z = 1 + 0.05 * np.exp(-age * 11)
            w, h = W / z, PH / z
            im = im.resize((W, PH), Image.BICUBIC, box=((W - w) / 2, (PH - h) / 2, (W + w) / 2, (PH + h) / 2))
        a = grade(np.asarray(im), shot)
        if n >= 5 and shot != "tron" and age < 0.1:
            a = a + (0.38 if start in (b(4), b(9)) else 0.2) * (1 - max(age, 0) / 0.1)
    if t < 0.5:
        a = a * (t / 0.5)
    if FADE[0] < t and shot == "finale":
        k = np.clip((t - FADE[0]) / (FADE[1] - FADE[0]), 0, 1)
        a = a * (1 - k)
    for t1, t2, make, ypos, *_ in TEXTS:
        if t1 <= t < t2 and ypos > 0.6:
            a = a * (1 + (SHADE - 1) * min(1, (t - t1) / 0.25, (t2 - t) / 0.2))
    gx, gy = (i * 37) % 64, (i * 23) % 64
    if shot:
        a = a + GRAIN[gy:gy + PH, gx:gx + W, None] * 0.006
    pic = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))
    for t1, t2, make, ypos, how, zoom in TEXTS:
        if not t1 <= t < t2:
            continue
        img, s = make(), t - t1
        z = 1 + zoom * s
        al = min(1, s / 0.35, (t2 - t) / 0.2)
        if how == "slam":
            z += 0.55 * np.exp(-s * 16)
            al = min(1, (s + 0.034) / 0.07, (t2 - t) / 0.2)
            if make is title_card:
                al = min(1, (s + 0.034) / 0.07, (t2 - t) / 0.7)
        fit = min(1, W * 0.86 / (img.width * (1 + zoom * (t2 - t1))))
        g = img.resize((int(img.width * z * fit), int(img.height * z * fit)), Image.BICUBIC)
        if al < 1:
            g.putalpha(g.getchannel("A").point(lambda v: int(v * al)))
        x, y = (W - g.width) // 2, int(PH * ypos - g.height / 2)
        pic.paste(g, (x, y), g)
    out = Image.new("RGB", (W, H))
    out.paste(pic, (0, TOP))
    return out


def voice(n):
    """The spoken lines, and how far the rest has to step back for them (1 = not at all)."""
    v, back = np.zeros((n, 2)), np.ones(n)
    for name, at, vol in VOICE:
        x = ts.load(ROOT / f"scripts/promo/voice/{name}.flac")
        i = int(at * SR)
        x = x[: n - i]
        v[i:i + len(x)] += x * vol
        loud = np.flatnonzero(np.abs(x).max(1) > 0.2)[-1] / SR
        t = np.arange(n) / SR
        back = np.minimum(back, np.interp(t, [at - 0.12, at, at + loud, at + loud + 0.2], [1, DUCK, DUCK, 1]))
    return v, back[:, None]


def sound():
    m = ts.score(TOTAL, CUES)
    fx = np.zeros_like(m)
    for n, (start, shot, t0, vol) in enumerate(CUTS):
        if not shot:
            continue
        end = CUTS[n + 1][0]
        tail = 0.25 if shot not in ("finale", "tron") else 0.0
        first = int((RAW / shot / "first.txt").read_text()) - 1
        x = ts.load(RAW / shot / "f.wav", first / FPS + t0, end - start + tail)
        x[: int(0.01 * SR)] *= np.linspace(0, 1, int(0.01 * SR))[:, None]
        k = int((tail or 0.02) * SR)
        x[-k:] *= np.linspace(1, 0, k)[:, None]
        i = int(start * SR)
        x = x[: len(fx) - i]
        fx[i:i + len(x)] += x * vol
    out = m * 0.62 + fx * 1.0
    t = np.arange(len(out)) / SR
    end = np.interp(t, [0, CUES["black"], TOTAL - 0.02, TOTAL], [1, 1, 0.12, 0])
    out *= end[:, None]
    # quiet stays quiet: one fixed gain and a soft limiter, no automatic levelling
    out *= np.interp(t, [0, CUES["wheel"], CUES["drop"] - 0.05, CUES["drop"]], [0.55, 0.6, 0.8, 1])[:, None]
    out = out / np.abs(out).max()
    v, back = voice(len(out))
    bass = ts.filt(out, "low", 150)
    out = np.tanh((bass * (0.45 + 0.55 * back) + (out - bass) * back + v * SPEECH) * 1.7) / np.tanh(1.7) * 0.84
    p = RAW / "mix.wav"
    with wave.open(str(p), "wb") as w:
        w.setnchannels(2), w.setsampwidth(2), w.setframerate(SR)
        w.writeframes((out * 32767).astype("<i2").tobytes())
    return p


def main():
    args = [a for a in sys.argv[1:] if a != "--sound"]
    out = Path(args[0]) if args else ROOT / "promo/trailer/fatbike-sniper-trailer.mp4"
    out.parent.mkdir(parents=True, exist_ok=True)
    wav = sound()
    if "--sound" in sys.argv:
        new = out.with_suffix(".new.mp4")
        subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", str(out), "-i", str(wav), "-map", "0:v", "-map", "1:a", "-c:v", "copy", "-ar", "48000",
                        "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", "-t", str(TOTAL), str(new)], check=True)
        new.replace(out)
        return
    p = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                          "-i", str(wav), "-ar", "48000", "-c:v", "libx264", "-preset", "medium", "-crf", "26",
                          "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", "-t", str(TOTAL), str(out)], stdin=subprocess.PIPE)
    for i in range(round(TOTAL * FPS)):
        p.stdin.write(frame(i).tobytes())
    p.stdin.close()
    if p.wait():
        sys.exit("ffmpeg failed")
    print(f"{out}  ({out.stat().st_size / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
