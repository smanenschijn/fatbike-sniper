"""Hair sculpted on the head (signed distances, like head_sdf.py) instead of cut-out shells: it swells up from the skin
at a real hairline, runs over the ears to the nape, and has locks that follow the way it is combed.

build(M, v) -> list of objects for every style except the curls (broccoli and perm stay in rider_v2._curls).
Head units, see head_sdf.py. Under a cap the hair lies flat.
"""
import math

import numpy as np
from mathutils import Vector

import lib
from build_fatbiker import HS, hv
from head_sdf import Face, bounded, cone, ellipsoid, smax, smin, sphere, surface_nets, to_object, tube

V = Vector
VOXEL = 0.0030
STYLES = ('short', 'buzz', 'long', 'ponytail', 'bun', 'manbun', 'pigtails', 'bob', 'horseshoe', 'fade')
# the lowest hair along the side of the head: (x, z) from the forehead over the temple, sideburn and ear to the nape
LINE = ((-0.20, -0.125), (-0.09, -0.115), (-0.062, -0.075), (-0.045, 0.015), (-0.03, 0.05), (0.004, 0.052), (0.022, 0.02),
        (0.034, -0.012), (0.046, -0.012), (0.056, 0.035), (0.08, 0.082), (0.11, 0.108), (0.15, 0.118), (0.2, 0.122))
LINE_BOB = ((-0.20, -0.175), (0.0, -0.17), (0.045, -0.16), (0.062, -0.10), (0.078, 0.02), (0.10, 0.092), (0.15, 0.112), (0.2, 0.116))
LINE_HORSESHOE = ((-0.20, -0.12), (-0.09, -0.11), (-0.062, -0.07), (-0.045, 0.015), (-0.03, 0.048), (0.004, 0.05),
                  (0.022, 0.02), (0.034, -0.012), (0.046, -0.008), (0.052, 0.05), (0.06, 0.2), (0.2, 0.3))
#          thickness, lock depth, locks round the head, where the locks come together
LOOK = {'short': (0.0130, 0.0040, 17, (-0.45, 0.10, 0.9)), 'buzz': (0.0045, 0.0, 0, (0, 0, 1)), 'fade': (0.0040, 0.0, 0, (0, 0, 1)),
        'long': (0.0190, 0.0042, 15, (0.15, 0.12, 1.0)), 'ponytail': (0.0125, 0.0032, 19, (-0.185, 0, 0.075)),
        'bun': (0.0125, 0.0034, 19, (-0.07, 0, 0.2)), 'manbun': (0.0120, 0.0034, 18, (-0.16, 0, 0.13)),
        'pigtails': (0.0125, 0.0030, 18, (0.02, 0, 1.0)), 'bob': (0.0200, 0.0038, 16, (0.1, 0.05, 1.0)),
        'horseshoe': (0.0150, 0.0045, 24, (-0.3, 0, 1.0))}


def _smooth(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def locks(P, pole, n):
    """0 in the grooves, 1 on the ridges of n locks (each split in two) that run away from `pole`."""
    a = np.asarray(pole, np.float32)
    a = a / np.linalg.norm(a)
    e1 = np.cross(a, (0.0, 1.0, 0.0))
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(a, e1)
    u, w, h = P @ e1, P @ e2, P @ a
    phi = np.arctan2(w, u) + 0.10 * np.sin(h * 26 + 1.3) + 0.05 * np.sin(np.arctan2(w, u) * 5)
    g = np.abs(np.sin(phi * n / 2)) ** 0.55 * 0.72 + np.abs(np.sin(phi * n + 0.7)) ** 0.6 * 0.28
    return 1 - (1 - g) * _smooth(np.hypot(u, w) / 0.09)      # smooth at the pole


class Hair:
    def __init__(self, v):
        self.F = Face(dict(v, facial=None))
        self.style = s = v['hair'] if v['hair'] in STYLES else 'fade'
        self.cap = v.get('cap')
        self.T, self.amp, self.n, self.pole = LOOK[s]
        self.line = {'bob': LINE_BOB, 'horseshoe': LINE_HORSESHOE}.get(s, LINE)
        if s == 'long':
            self.line = tuple((x, z if x > 0.03 else min(z, -0.10)) for x, z in LINE)

    def region(self, P):
        xs, zs = zip(*self.line)
        x = P[:, 0]
        z = (np.interp(x - 0.006, xs, zs) + np.interp(x, xs, zs) + np.interp(x + 0.006, xs, zs)) / 3
        return (z - P[:, 2]) * 0.8 + 0.003 * np.sin(P[:, 1] * 70 + P[:, 0] * 50)

    def scalp(self, P):
        d = self.F.skull(P)
        if self.style == 'bob':
            d = smin(d, ellipsoid(P, (-0.025, 0, -0.075), (0.172, 0.180, 0.150)), 0.03)
        return d

    def cover(self, P):
        t = _smooth(-self.region(P) / 0.022)
        g = locks(P, self.pole, self.n) if self.amp else 0.5 + 0.5 * np.sin(P[:, 0] * 260) * np.sin(P[:, 1] * 240) * np.sin(P[:, 2] * 250)
        amp = self.amp or 0.0010
        T = np.full(len(P), self.T, np.float32)
        if self.cap in ('back', 'front', 'flat'):     # flat under the cap
            T = 0.0025 + (T - 0.0025) * (1 - _smooth((P[:, 2] + 0.10 * P[:, 0] * (1 if self.cap == 'flat' else -1) - 0.015) / 0.05))
            amp = np.minimum(amp, T * 0.35)
        thick = -0.006 + (T + 0.006 - amp * (1 - g)) * t
        d = self.scalp(P)
        out = d - thick
        if self.style in ('bob', 'long'):
            return smax(out, self.region(P) - 0.004, 0.008)
        out = smax(out, -(d + 0.012), 0.002)
        return smax(out, self.region(P) - 0.002, 0.002)      # nothing under the face: it would close the mouth

    def tail(self, P):
        """Whatever hangs off the head."""
        s, d = self.style, None
        if s == 'ponytail':
            pts = [(-0.178, 0, 0.07), (-0.222, 0, 0.075), (-0.258, 0, 0.03), (-0.268, 0, -0.05), (-0.255, 0, -0.13), (-0.232, 0, -0.205)]
            d = _soft_tube(P, pts, (0.024, 0.036, 0.047, 0.047, 0.035, 0.006))
            d = d + 0.0045 * (1 - np.abs(np.sin(P[:, 1] * 105 + 0.9 * np.sin(P[:, 2] * 22))) ** 0.6)
        elif s in ('bun', 'manbun'):
            r = 0.066 if s == 'bun' else 0.050
            a = np.asarray(self.pole, np.float32)
            a = a / np.linalg.norm(a)
            c = a * ((0.232 if s == 'bun' else 0.224))
            Q = P - c
            h = Q @ a
            e1 = np.cross(a, (0, 1, 0))
            e1 /= np.linalg.norm(e1)
            q1, q2 = Q @ e1, Q @ np.cross(a, e1)
            rr = np.hypot(q1, q2)
            swirl = np.abs(np.sin(np.arctan2(q2, q1) * 2.5 + rr * 75)) ** 0.6
            d = np.sqrt(rr ** 2 + (h / 0.82) ** 2) - r + 0.0055 * (1 - swirl) * _smooth(rr / 0.02)
        elif s == 'pigtails':
            for sd in (-1, 1):
                a, b = np.array((-0.05, sd * 0.163, -0.045)), np.array((-0.062, sd * 0.232, -0.36))
                for k in range(3):          # a real three-strand braid
                    pts, rad = [], []
                    for i in range(34):
                        u = i / 33
                        w = 2 * math.pi * (u * 3.2 + k / 3)
                        f = 1 - 0.35 * u
                        pts.append(a + (b - a) * u + np.array((math.sin(w) * 0.017, math.sin(2 * w) * 0.0085, 0)) * f)
                        rad.append(0.0175 * f)
                    lo, hi = np.min(pts, axis=0) - 0.03, np.max(pts, axis=0) + 0.03
                    e = bounded(P, lo, hi, lambda Q: tube(Q, pts, rad), 0.05)
                    d = e if d is None else np.minimum(d, e)
                d = np.minimum(d, cone(P, b + (0, 0, 0.004), b + (0.004, sd * 0.01, -0.055), 0.016, 0.004))
        elif s == 'long':
            wave = 0.010 * np.sin(P[:, 2] * 30 + 1.0)
            Q = P + np.stack([np.zeros(len(P)), wave * np.sign(P[:, 1]) * _smooth(np.abs(P[:, 1]) / 0.05), np.zeros(len(P))], axis=1)
            d = ellipsoid(Q, (-0.105, 0, -0.10), (0.082, 0.165, 0.215))
            for sd in (-1, 1):
                d = smin(d, _soft_tube(Q, [(-0.005, sd * 0.158, 0.0), (0.0, sd * 0.183, -0.10), (0.012, sd * 0.176, -0.21), (0.03, sd * 0.150, -0.285)],
                                       (0.030, 0.036, 0.030, 0.005)), 0.03)
            strand = np.abs(np.sin(np.arctan2(Q[:, 1], -Q[:, 0] + 0.03) * 8.5)) ** 0.6
            d = d + 0.0065 * (1 - strand) * _smooth((0.06 - P[:, 2]) / 0.1)
            tips = P[:, 2] + 0.285 + 0.018 * np.abs(np.sin(np.arctan2(Q[:, 1], -Q[:, 0] + 0.03) * 8.5))
            d = smax(d, -tips, 0.02)
        return d

    def fringe(self, P):
        """A swept fringe for the loose styles."""
        if self.cap or self.style not in ('long', 'bob'):
            return None
        d = _soft_tube(P, [(0.075, -0.075, 0.150), (0.140, -0.005, 0.135), (0.150, 0.070, 0.100), (0.105, 0.135, 0.050)],
                       (0.026, 0.030, 0.024, 0.005))
        return d + 0.004 * (1 - np.abs(np.sin((P[:, 2] + 0.45 * P[:, 1]) * 105)) ** 0.6)

    def __call__(self, P):
        d = self.cover(P)
        t = self.tail(P)
        if t is not None:
            d = smin(d, t, 0.022 if self.style == 'long' else 0.004)
        f = self.fringe(P)
        return d if f is None else smin(d, f, 0.010)


def _soft_tube(P, pts, rad):
    d = None
    pts = [np.array(p, np.float32) for p in pts]
    for i in range(len(pts) - 1):
        e = cone(P, pts[i], pts[i + 1], rad[i], rad[i + 1])
        d = e if d is None else smin(d, e, 0.015)
    return d


def build(M, v):
    H = Hair(v)
    s = H.style
    lo, hi = [-0.225, -0.215, -0.16], [0.215, 0.215, 0.225]
    tris = {'buzz': 2200, 'fade': 1800, 'horseshoe': 2200, 'short': 3000}.get(s, 4400)
    if s == 'ponytail':
        lo[0], lo[2] = -0.33, -0.23
    elif s in ('bun', 'manbun'):
        lo[0], hi[2] = -0.29, 0.31
    elif s == 'pigtails':
        lo[1], hi[1], lo[2] = -0.29, 0.29, -0.44
    elif s == 'long':
        lo[2] = -0.34
    p = [to_object('hair', *surface_nets(H, lo, hi, VOXEL), [M['fade'] if s == 'fade' else M['hair']], relax=1, tris=tris)]
    T = lib.torus
    if s == 'ponytail':
        p.append(T('tie', 0.031 * HS, 0.010 * HS, hv(-0.197, 0, 0.075), M['cap'], rot=(0, math.pi / 2, 0), segU=20, segV=8))
    elif s in ('bun', 'manbun'):
        a = V(H.pole).normalized()
        o = T('tie', (0.047 if s == 'bun' else 0.036) * HS, 0.009 * HS, (0, 0, 0), M['cap'], segU=24, segV=8)
        p.append(lib.orient_basis(o, lib.basis((0, 1, 0), a), hv(*(a * 0.192))))
    elif s == 'pigtails':
        for sd in (-1, 1):
            p.append(T('tie', 0.020 * HS, 0.008 * HS, hv(-0.062, sd * 0.232, -0.358), M['cap'], segU=16, segV=8))
    return p
