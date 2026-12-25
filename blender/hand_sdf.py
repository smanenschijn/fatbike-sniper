"""Hands sculpted as ONE signed-distance surface, like the faces (head_sdf.py): palm, tendons, jointed fingers, thumb,
wrist and forearm are clay pressed together, so there are no seams between them. Used for the first-person hands
(build_weapons.grip_hand) and, smaller and coarser, for the riders' arms (rider_v2.build_arm). No add-ons needed.

Hand frame (metres, life size): the grip is a cylinder of radius r round the y axis.
  x  from the grip to the palm        y  from the index finger to the little finger        z  the way the fingers wrap
Any right-handed or left-handed (x, y, z) in the world gives the matching right or left hand.
"""
import math

import bpy
import numpy as np
from mathutils import Matrix, Vector

import lib
from head_sdf import cone, ellipsoid, smax, smin, sphere, surface_nets

V = Vector
FINGERS = (   # y and lift of the knuckle, z of the knuckle, lengths of the three bones, thickness
    (-0.0320, 0.0000, 0.010, (0.043, 0.027, 0.021), 0.0102),
    (-0.0105, 0.0030, 0.015, (0.047, 0.030, 0.022), 0.0106),
    (0.0105, 0.0015, 0.011, (0.044, 0.028, 0.021), 0.0101),
    (0.0295, -0.0030, 0.003, (0.034, 0.021, 0.018), 0.0089),
)
TINT = 'SkinTint'


def _a(*p):
    return np.array(p, np.float32)


def _step(p, L, R):
    """The next joint: L further round the grip, at distance R from its axis (x, z plane)."""
    d = math.hypot(p[0], p[2])
    c = max(-1.0, min(1.0, (d * d + R * R - L * L) / (2 * d * R)))
    a = math.atan2(p[2], p[0]) + math.acos(c)
    return _a(R * math.cos(a), p[1], R * math.sin(a))


class Hand:
    def __init__(self, r, elbow, thumb='wrap', arm=0.1):
        """elbow: where the elbow is, in the hand frame. arm: how much forearm to include."""
        self.r, self.arm = r, arm
        self.fingers = []
        for i, (y, lift, z, bones, rf) in enumerate(FINGERS):
            j = [_a(r + 0.0135 + lift, y, z)]
            for k, L in enumerate(bones):
                R = r + rf * 0.86 if k == 2 else math.hypot(r + rf * 0.82, bones[k + 1] * 0.5 if k == 0 else L * 0.35)
                j.append(_step(j[-1], L, max(R, 0.021)))
            if thumb == 'pinch':   # flat behind whatever is held, not curled back through it
                for k in (2, 3):
                    dz = r + rf * 1.05 - j[k - 1][2]
                    j[k] = j[k - 1] + _a(-math.sqrt(max(0.0, bones[k - 1] ** 2 - dz * dz)), 0, max(-bones[k - 1], dz))
            for k in (1, 2, 3):    # the fingers close towards each other
                j[k][1] = y * (1 - 0.05 * k)
            self.fingers.append((j, rf))
        t1 = _a(r + 0.006, -0.047, -0.040)
        if thumb == 'along':       # flat along the forend, pointing at the muzzle
            t2 = _a((r + 0.012) * math.cos(-1.05), -0.077, (r + 0.012) * math.sin(-1.05))
            t3 = _a((r + 0.009) * math.cos(-1.12), -0.103, (r + 0.009) * math.sin(-1.12))
        elif thumb == 'pinch':     # pressed flat against the near side, opposite the fingers
            t1 = _a(r + 0.006, -0.040, -0.044)
            t2 = _a(r - 0.018, -0.031, -r - 0.0165)
            t3 = _a(r - 0.044, -0.023, -r - 0.0125)
        else:                      # round the other side, resting on the index finger
            t2 = _step(t1 * (1, 1, -1), 0.034, r + 0.0120) * (1, 1, -1)
            t3 = _step(t2 * (1, 1, -1), 0.027, r + 0.0160) * (1, 1, -1)
            t2[1], t3[1] = -0.052, -0.047
        self.thumb = [_a(r + 0.012, -0.021, -0.068), t1, t2, t3]
        self.wrist = _a(r + 0.014, 0.0, -0.080)
        u = np.asarray(elbow, np.float32) - self.wrist
        self.u = u / np.linalg.norm(u)

    # -- pieces
    def finger(self, P, i):
        j, rf = self.fingers[i]
        d = cone(P, j[0], j[1], rf * 1.12, rf * 0.98)
        d = smin(d, cone(P, j[1], j[2], rf * 1.0, rf * 0.9), 0.003)
        d = smin(d, cone(P, j[2], j[3], rf * 0.92, rf * 0.80), 0.003)
        for k, s in ((1, 1.0), (2, 0.86)):   # the joints are a little wider and stand up on the back
            o = j[k] * (1, 0, 1)
            o = o / np.linalg.norm(o)
            d = smin(d, ellipsoid(P, j[k] + o * rf * 0.16, (rf * s, rf * s * 1.1, rf * s)), 0.004)
        for a, b, s in ((j[0], j[1], 1.0), (j[1], j[2], 0.93), (j[2], j[3], 0.9)):   # soft pads on the inside
            m = (a + b) / 2
            n = m * (1, 0, 1)
            d = smin(d, sphere(P, m - n / np.linalg.norm(n) * rf * 0.18, rf * s), 0.005)
        return d

    def thumb_sdf(self, P):
        c, a, b, t = self.thumb
        d = cone(P, c, a, 0.0165, 0.0135)
        d = smin(d, cone(P, a, b, 0.0125, 0.0112), 0.006)
        d = smin(d, cone(P, b, t, 0.0116, 0.0095), 0.004)
        d = smin(d, sphere(P, b, 0.0122), 0.004)
        return smin(d, sphere(P, b + (t - b) * 0.55, 0.0117), 0.004)

    def palm(self, P):
        r, d = self.r, None
        for j, rf in self.fingers:       # one bone per finger fans out from the wrist
            k = j[0]
            b = cone(P, (r + 0.016, k[1] * 0.5, -0.074), k + _a(-0.001, 0, 0), 0.0125, rf * 1.12)
            d = b if d is None else smin(d, b, 0.010)
            d = smin(d, cone(P, (r + 0.0245, k[1] * 0.4, -0.066), k + _a(0.0062, 0, -0.008), 0.0035, 0.0044), 0.006)   # its tendon
            d = smin(d, sphere(P, k + _a(0.0045, 0, 0.001), rf * 0.92), 0.005)                                         # its knuckle
        d = smin(d, ellipsoid(P, (r + 0.010, 0.001, -0.028), (0.0125, 0.036, 0.040)), 0.012)
        d = smin(d, cone(P, (r + 0.010, 0.022, -0.066), (r + 0.007, 0.030, -0.022), 0.0150, 0.0125), 0.012)
        return d

    def forearm(self, P):
        Q = P - self.wrist
        t = Q @ self.u
        Y = _a(0, 1, 0) - self.u * self.u[1]
        Y /= np.linalg.norm(Y)
        X = np.cross(self.u, Y)
        s = np.clip((t + 0.004) / 0.075, 0, 1)
        s = s * s * (3 - 2 * s)
        wide, deep = 0.0262 + 0.0068 * s, 0.0192 + 0.0125 * s     # a flat wrist that rounds out into the arm
        d = (np.sqrt(((Q @ Y) / wide) ** 2 + ((Q @ X) / deep) ** 2) - 1) * np.minimum(wide, deep)
        d = smax(d, t - self.arm, 0.004)
        d = smax(d, -t - 0.022, 0.012)
        return smin(d, sphere(P, self.wrist + self.u * 0.012 + Y * 0.0205 + _a(0.009, 0, 0), 0.0085), 0.012)

    def skin(self, P):
        d = smin(self.palm(P), self.forearm(P), 0.020)
        f = None
        for i in range(4):
            g = self.finger(P, i)
            f = g if f is None else smin(f, g, 0.0016)     # neighbours touch, with a crease between them
        d = smin(d, f, 0.006)
        return smin(d, self.thumb_sdf(P), 0.0035)

    def nails(self):
        """(centre, along the finger, outward, half width) of each nail."""
        out = []
        for (j, rf) in self.fingers:
            d = (j[3] - j[2]) / np.linalg.norm(j[3] - j[2])
            o = j[3] * (1, 0, 1)
            o = o - d * (o @ d)
            o /= np.linalg.norm(o)
            out.append((j[3] - d * 0.0005 + o * rf * 0.80, d, o, rf * 0.60))
        a, b, t = self.thumb[1:]
        d = (t - b) / np.linalg.norm(t - b)
        o = t * (1, 0, 1)
        o = o - d * (o @ d)
        o /= np.linalg.norm(o)
        out.append((t - d * 0.001 + o * 0.0082, d, o, 0.0068))
        return out

    def nail_sdf(self, P, n, grow=0.0):
        c, d, o, w = n
        s = np.cross(d, o)
        Q = np.stack([(P - c) @ d, (P - c) @ s, (P - c) @ o], axis=1)
        e = np.power(np.abs(Q[:, 0] / (w * 1.25 + grow)), 3) + np.power(np.abs(Q[:, 1] / (w + grow)), 3)
        return smax((np.power(np.maximum(e, 1e-9), 1 / 3) - 1) * w, np.abs(Q[:, 2]) - 0.006, 0.001)

    def surface(self, P):
        """The skin with a bed pressed in round every nail."""
        d = self.skin(P)
        for n in self.nails():
            near = np.linalg.norm(P - n[0], axis=1) < 0.02
            if near.any():
                d[near] = smax(d[near], -np.maximum(self.nail_sdf(P[near], n, 0.0007), -(d[near] + 0.0010)), 0.0004)
        return d

    def tint(self, P):
        """How flushed the skin is: knuckles, finger joints and tips."""
        t = np.zeros(len(P), np.float32)
        spots = []
        for j, rf in self.fingers:
            spots += [(j[0] + _a(0.009, 0, 0), 0.010, 0.75), (j[1] * (1.2, 1, 1.2), 0.010, 0.85), (j[2] * (1.15, 1, 1.15), 0.008, 0.6),
                      (j[3], 0.012, 0.9)]
        spots += [(self.thumb[2], 0.012, 0.6), (self.thumb[3], 0.013, 0.9), (self.thumb[1], 0.016, 0.4)]
        for c, w, k in spots:
            t = np.maximum(t, k * np.exp(-np.sum((P - np.asarray(c, np.float32)) ** 2, axis=1) / (w * w)))
        return t

    def bounds(self):
        pts = [p for j, _ in self.fingers for p in j] + self.thumb + [self.wrist, self.wrist + self.u * self.arm]
        pts = np.array(pts)
        return pts.min(axis=0) - 0.045, pts.max(axis=0) + 0.045


def mesh(name, verts, quads, xf, mat, tris=None, relax=2):
    """A sculpted piece as a Blender object; xf brings the hand frame to the world."""
    me = bpy.data.meshes.new(name)
    q = quads if xf.determinant() > 0 else quads[:, ::-1]
    me.from_pydata(verts.tolist(), [], q.tolist())
    me.transform(xf)
    me.update()
    me.materials.append(mat)
    o = lib.link(bpy.data.objects.new(name, me))
    if relax:
        sm = o.modifiers.new('relax', 'LAPLACIANSMOOTH')
        sm.lambda_factor = 0.4
        sm.iterations = relax
        sm.use_volume_preserve = True
        sm.use_normalized = True
    if tris:
        d = o.modifiers.new('decimate', 'DECIMATE')
        d.ratio = min(1.0, tris / (2 * len(quads)))
    lib.bake(o)
    o.data.validate()
    o.data.polygons.foreach_set('use_smooth', [True] * len(o.data.polygons))
    return o


def frame(c, px, axis, wrap, scale):
    return Matrix.Translation(c) @ Matrix((px, axis, wrap)).transposed().to_4x4() @ Matrix.Scale(scale, 4)


def grip(c, axis, px, wrap, grip_r, elbow, skin, nail_mat, scale=1.0, thumb='wrap', arm=0.1, tris=6000):
    """A first-person hand round a grip. Returns (objects, wrist, direction of the forearm)."""
    c, axis = V(c), V(axis).normalized()
    px = (V(px) - axis * V(px).dot(axis)).normalized()
    wrap = (V(wrap) - axis * V(wrap).dot(axis) - px * V(wrap).dot(px)).normalized()
    xf = frame(c, px, axis, wrap, scale)
    inv = xf.inverted()
    h = Hand(grip_r / scale, inv @ V(elbow), thumb, arm)
    lo, hi = h.bounds()
    o = mesh('mh_hand', *surface_nets(h.surface, lo, hi, 0.0011), xf, skin, tris)
    P = np.array([inv @ v.co for v in o.data.vertices], np.float32)
    t = h.tint(P)
    at = o.data.color_attributes.new(TINT, 'FLOAT_COLOR', 'POINT')
    at.data.foreach_set('color', np.stack([t, t, t, np.ones_like(t)], axis=1).ravel())
    out = [o]
    for n in h.nails():
        v, q = surface_nets(lambda P: smax(h.nail_sdf(P, n), np.maximum(h.skin(P) - 0.0002, -h.skin(P) - 0.0022), 0.0006),
                            n[0] - 0.013, n[0] + 0.013, 0.0006)
        if len(q):
            out.append(mesh('mh_hand_nail', v, q, xf, nail_mat, 260, relax=1))
    w = xf @ V(h.wrist)
    return out, w, (xf.to_3x3() @ V(h.u)).normalized()
