"""Tileable detail map for the ice (godot/scripts/ice.gdshader): R = skate scratches, G = cracks, B = frost clouds.
Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P scripts/gen_ice_tex.py  (Blender brings numpy)"""
import math, random
from pathlib import Path
import bpy
import numpy as np

N = 1024
random.seed(11); rng = np.random.default_rng(11)
OUT = Path(__file__).resolve().parent.parent / 'assets/textures/ice_detail.png'


def scratches():
    im = np.zeros((N, N), np.float32)
    for _ in range(520):      # skate strokes: long shallow arcs, mostly in pairs
        n = random.randint(200, 900)
        a = random.random() * math.tau + np.cumsum(np.full(n, random.gauss(0, 0.0007)))
        x = random.random() * N + np.cumsum(np.cos(a)) * 0.7; y = random.random() * N + np.cumsum(np.sin(a)) * 0.7
        v = random.uniform(0.15, 0.75) * np.minimum(1, np.minimum(np.arange(n), np.arange(n)[::-1]) / 60)
        o = random.uniform(4, 11)
        for k in range(random.choice((1, 1, 2))):
            X, Y = x - np.sin(a) * o * k, y + np.cos(a) * o * k
            ix, iy = np.floor(X).astype(int), np.floor(Y).astype(int); fx, fy = X - ix, Y - iy
            for dx, dy, w in ((0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)), (0, 1, (1 - fx) * fy), (1, 1, fx * fy)):
                np.add.at(im, ((iy + dy) % N, (ix + dx) % N), w * v)
    return np.clip(im, 0, 1)


def cracks():
    pts = rng.random((26, 2)) * N
    allp = np.concatenate([pts + (ox * N, oy * N) for ox in (-1, 0, 1) for oy in (-1, 0, 1)])
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    w = sum(np.sin((xx * fx + yy * fy) * math.tau / N + p) * a for fx, fy, p, a in ((3, 5, 1, 7), (-7, 4, 2, 5), (11, 9, .4, 3), (19, -23, 3, 1.8), (-31, 37, 1, 1)))
    w2 = sum(np.sin((xx * fx + yy * fy) * math.tau / N + p) * a for fx, fy, p, a in ((-4, 5, 2, 7), (6, 7, 1, 5), (-13, 8, 2.4, 3), (23, 17, .3, 1.8), (37, 29, 2, 1)))
    X, Y = xx + w, yy + w2
    f1 = np.full((N, N), 1e9, np.float32); f2 = f1.copy()
    for px, py in allp:
        if px < -N * .4 or px > N * 1.4 or py < -N * .4 or py > N * 1.4: continue
        q = np.hypot(X - px, Y - py); m = q < f1
        f2 = np.where(m, f1, np.minimum(f2, q)); f1 = np.where(m, q, f1)
    e = f2 - f1
    fade = 0.55 + 0.45 * np.sin((xx * 2 + yy) * math.tau / N + 1) * np.sin((yy * 3 - xx) * math.tau / N)
    return np.clip(np.exp(-e / 1.4) + 0.33 * np.exp(-e / 11), 0, 1) * fade


def frost():
    f = np.fft.fftfreq(N) * N; r = np.hypot(*np.meshgrid(f, f)); r[0, 0] = 1
    s = np.fft.fft2(rng.normal(size=(N, N))) * r ** -1.75; s[0, 0] = 0
    v = np.real(np.fft.ifft2(s)); v = (v - v.mean()) / v.std()
    return np.clip(0.5 + v * 0.2, 0, 1)


a = np.stack([scratches(), cracks(), frost()], -1)
img = bpy.data.images.new('ice', N, N, alpha=False)
img.colorspace_settings.name = 'Non-Color'
img.pixels.foreach_set(np.concatenate([a, np.ones((N, N, 1))], -1).astype(np.float32).ravel())
img.filepath_raw = str(OUT); img.file_format = 'PNG'; img.save()
print(OUT)
