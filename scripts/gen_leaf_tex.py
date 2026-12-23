"""A cluster of leaves on one card (assets/textures/leaf_cluster.png), for World.add_leaves.
Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P scripts/gen_leaf_tex.py"""
import math, random
from pathlib import Path
import bpy
import numpy as np
N = 256
random.seed(4)
out = np.zeros((N, N, 4), np.float32); out[..., :3] = 0.35
yy, xx = np.mgrid[0:N, 0:N].astype(np.float32); X = xx / N - 0.5; Y = yy / N - 0.5
leaves = [(random.uniform(-.2, .2), random.uniform(-.2, .2), random.random() * math.tau, random.uniform(.15, .21)) for _ in range(9)]
leaves += [(0.27 * math.cos(a), 0.27 * math.sin(a), a + random.uniform(-.5, .5), random.uniform(.15, .19)) for a in [i * math.tau / 11 for i in range(11)]]
random.shuffle(leaves)
for cx, cy, a, L in leaves:
    u = (X - cx) * math.cos(a) + (Y - cy) * math.sin(a); v = -(X - cx) * math.sin(a) + (Y - cy) * math.cos(a)
    s = np.clip(u / L, -1, 1); w = L * 0.46 * (1 - s ** 2) ** 0.75 * (1 - 0.35 * s)
    m = np.clip((w - np.abs(v)) * N * 0.7, 0, 1) * (np.abs(u) < L)
    vein = np.exp(-(v / 0.0045) ** 2) * 0.22 + 0.1 * np.maximum(0, np.sin((np.abs(v) * 1.2 - u) * 150)) ** 6
    g = np.clip(random.uniform(.45, .85) + 0.28 * np.sign(v) * 0.5 + vein - 0.25 * (np.abs(v) / np.maximum(w, 1e-4)) ** 6, 0, 1)
    for c in range(3): out[..., c] = out[..., c] * (1 - m) + g * m
    out[..., 3] = np.maximum(out[..., 3], m)
img = bpy.data.images.new('leaf', N, N, alpha=True)
img.pixels.foreach_set(out.ravel()); img.filepath_raw = str(Path(__file__).resolve().parent.parent / 'assets/textures/leaf_cluster.png'); img.file_format = 'PNG'; img.save()
