"""Pixar-style rider faces, sculpted from scratch as ONE signed-distance field.

The v2 heads were spheres stuck together (ball nose, disc lips, box teeth), and even voxel-melted they read as
parts. Here the skin is a single implicit surface: cranium, jaw, muzzle, cheeks, brow, nose and ears are joined
with a *smooth* union (wide blends, like clay pressed together), the eye sockets and the mouth are carved with a
smooth subtraction, and the lids and lips are shells/tubes melted back in. The field is sampled on a numpy grid
and turned into a mesh with surface nets, then relaxed and decimated.

Everything is designed in "head units" (the old hv() frame: x forward, y left, z up, design head radius 0.18,
centre HC), so hair, caps, glasses and the rig keep fitting.

build_face(M, v) -> list of objects (skin, eyes, teeth, tongue, brows, lashes); rider_v2.build_head adds the
facial hair, glasses, earrings and braces and joins them into 'Rider_Head'.

Test:  Blender -b -P blender/head_sdf.py   -> renders/heads_sdf/*.png
"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import crowdkit as ck  # noqa: E402
import lib  # noqa: E402
from build_fatbiker import HC, HS  # noqa: E402

V = Vector
VOXEL = 0.0024          # head units (~2.7 mm)
TARGET_TRIS = 5600


# ----------------------------------------------------------------------------------------- SDF kit
# every function takes points P (N, 3) in head units and returns distances (N,)

def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1 - h) + a * h - k * h * (1 - h)


def smax(a, b, k):
    return -smin(-a, -b, k)


def _rot(P, c, rx=0.0, ry=0.0, rz=0.0):
    """P relative to c, rotated into the primitive's own frame (inverse of rx, then ry, then rz)."""
    Q = P - np.asarray(c, np.float32)
    for ang, (i, j) in ((rz, (0, 1)), (ry, (2, 0)), (rx, (1, 2))):
        if ang:
            ca, sa = math.cos(-ang), math.sin(-ang)
            qi, qj = Q[:, i].copy(), Q[:, j].copy()
            Q[:, i], Q[:, j] = ca * qi - sa * qj, sa * qi + ca * qj
    return Q


def ellipsoid(P, c, r, **rot):
    Q = _rot(P, c, **rot) if rot else P - np.asarray(c, np.float32)
    r = np.asarray(r, np.float32)
    k0 = np.linalg.norm(Q / r, axis=1)
    k1 = np.linalg.norm(Q / (r * r), axis=1)
    return k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)


def sphere(P, c, r):
    return np.linalg.norm(P - np.asarray(c, np.float32), axis=1) - r


def cone(P, a, b, ra, rb):
    """Capsule whose radius goes from ra (at a) to rb (at b)."""
    a, b = np.asarray(a, np.float32), np.asarray(b, np.float32)
    ba = b - a
    t = np.clip(((P - a) @ ba) / float(ba @ ba), 0.0, 1.0)
    return np.linalg.norm(P - (a + t[:, None] * ba), axis=1) - (ra + (rb - ra) * t)


def tube(P, pts, radii):
    """Smooth tube through a polyline with a radius per point."""
    d = None
    for i in range(len(pts) - 1):
        e = cone(P, pts[i], pts[i + 1], radii[i], radii[i + 1])
        d = e if d is None else np.minimum(d, e)
    return d


def bounded(P, lo, hi, f, far=1.0):
    """Evaluate f only inside the box [lo, hi] (speed); elsewhere return `far`."""
    lo, hi = np.asarray(lo, np.float32), np.asarray(hi, np.float32)
    m = np.all((P >= lo) & (P <= hi), axis=1)
    out = np.full(len(P), far, np.float32)
    if m.any():
        out[m] = f(P[m])
    return out


# ----------------------------------------------------------------------------------------- the face

class Face:
    """The design of one face (head units). Every part is a method so the materials can ask for it too."""

    def __init__(self, v):
        self.f = v['sex'] == 'f'
        self.age = v['age']
        self.big = v.get('build') == 'big'
        f, age = self.f, self.age
        self.er = 0.05 if age == 'teen' else 0.047                      # eyeball radius
        self.eyes = [(s, np.array((0.122, s * 0.066, 0.03), np.float32)) for s in (-1, 1)]
        self.nose_r = 0.034 if f else (0.05 if age == 'senior' else 0.044)
        self.nose_tip = np.array((0.212 if not f else 0.2, 0.0, -0.022), np.float32)
        # mouth: a wide, slightly open snarl with the corners pulled down
        self.mc = np.array((0.178, 0.0, -0.112), np.float32)
        self.mw = 0.06 if f else 0.074
        self.mh = 0.02 if f else 0.022

    # -- big shapes
    def skull(self, P):
        f, big = self.f, self.big
        d = ellipsoid(P, (0.0, 0, 0.0), (0.18, 0.166 * (0.97 if f else 1), 0.189))   # = the old head sphere (hair fits)
        jaw = (0.12, 0.13, 0.09) if f else ((0.145, 0.178, 0.118) if big else (0.135, 0.158, 0.105))
        d = smin(d, ellipsoid(P, (0.035, 0, -0.088), jaw), 0.07)
        chin = (0.042, 0.055, 0.04) if f else (0.05, 0.072, 0.048)
        d = smin(d, ellipsoid(P, (0.15, 0, -0.165 if not big else -0.17), chin), 0.04)
        if self.big:   # double chin / jowls
            d = smin(d, ellipsoid(P, (0.07, 0, -0.18), (0.08, 0.12, 0.05)), 0.05)
        # muzzle: the rounded block the mouth sits in
        d = smin(d, ellipsoid(P, (0.13, 0, -0.098), (0.075, 0.105 if not f else 0.09, 0.066)), 0.045)
        for s in (-1, 1):   # round apple cheeks
            d = smin(d, ellipsoid(P, (0.112, s * 0.088, -0.03), (0.055, 0.058, 0.05)), 0.04)
        # heavy, angry brow: two bars that dip toward the nose
        for s in (-1, 1):
            th = 0.016 if f else 0.022
            d = smin(d, cone(P, (0.158, s * 0.012, 0.058), (0.13, s * 0.118, 0.088), th, th * 0.8), 0.03)
        # neck (world capsule (0,0,1.31)-(0.045,0,1.45), r 0.06-0.08)
        nr = (0.06 if f else (0.08 if big else 0.07)) / HS
        a = (np.array((0.0, 0, 1.25)) - np.array(HC)) / HS
        b = (np.array((0.045, 0, 1.45)) - np.array(HC)) / HS
        d = smin(d, cone(P, a, b, nr, nr * 0.97), 0.03)
        return d

    def nose(self, P):
        t, r = self.nose_tip, self.nose_r
        d = cone(P, (0.158, 0, 0.05), t + np.array((-0.012, 0, 0.012)), 0.014, r * 0.62)
        d = smin(d, ellipsoid(P, t, (r * 0.95, r * 0.9, r * 0.85)), 0.02)
        for s in (-1, 1):   # nostril wings
            d = smin(d, sphere(P, t + np.array((-0.026, s * 0.036, -0.012)), r * 0.5), 0.016)
        return d

    def nostrils(self, P):
        t = self.nose_tip
        return np.minimum(*(ellipsoid(P, t + np.array((-0.008, s * 0.018, -0.036)), (0.011, 0.0075, 0.0085)) for s in (-1, 1)))

    def ears(self, P):
        d = None
        ez = 1.15 if self.age == 'senior' else 1.0
        for s in (-1, 1):
            c = (-0.012, s * 0.166, -0.008)
            e = ellipsoid(P, c, (0.036, 0.022, 0.058 * ez), rz=s * 0.35, rx=s * -0.15)
            bowl = ellipsoid(P, (-0.004, s * 0.182, -0.008), (0.022, 0.012, 0.038 * ez), rz=s * 0.35)
            e = smax(e, -bowl, 0.006)
            d = e if d is None else np.minimum(d, e)
        return d

    # -- carved features
    def sockets(self, P):
        return np.minimum(*(sphere(P, c, self.er + 0.005) for _, c in self.eyes))

    def lids(self, P):
        """Upper lid: a shell over the eyeball, lowered to an angry slant (inner corner low); lower lid: a thin rim."""
        er, out = self.er, None
        squint = 0.12 if self.f else 0.02
        for s, c in self.eyes:
            Q = P - c
            shell = np.abs(np.linalg.norm(Q, axis=1) - (er + 0.0045)) - 0.0042
            # lid edge: q.z = h + slope * q.y*s (q.y*s < 0 is the inner corner, toward the nose)
            ys = Q[:, 1] * s
            up = smax(shell, -(Q[:, 2] - (er * squint + 0.45 * ys)), 0.004)
            lo = np.abs(np.linalg.norm(Q, axis=1) - (er + 0.003)) - 0.003
            lo = smax(lo, Q[:, 2] - (-er * 0.62 + 0.12 * ys), 0.004)
            fwd = -Q[:, 0] - er * 0.2          # only the front of the eye
            up, lo = smax(up, fwd, 0.01), smax(lo, fwd, 0.01)
            e = np.minimum(up, lo)
            if self.age == 'senior':
                e = smin(e, ellipsoid(P, c + np.array((0.012, 0, -er * 0.95)), (0.024, 0.04, 0.014)), 0.01)
            out = e if out is None else np.minimum(out, e)
        return out

    def _mouth_loop(self, n=24):
        """Points round the mouth opening (on the muzzle surface) and the lip radius at each."""
        pts, rad = [], []
        for i in range(n + 1):
            a = 2 * math.pi * i / n
            ca, sa = math.cos(a), math.sin(a)
            y = (self.mw + 0.004) * ca
            frown = -0.016 * ca * ca                        # corners down
            z = self.mc[2] + (self.mh + 0.006) * sa + frown
            if sa > 0:                                      # snarl: the upper lip lifts on one side
                z += 0.01 * max(0.0, -ca) * sa
            x = self.mc[0] + 0.022 - 0.045 * ca * ca        # wraps round the muzzle
            pts.append((x, y, z))
            thick = (0.0105 if sa > 0 else 0.0135) * (1.25 if self.f else 1.0)
            rad.append(0.0045 + (thick - 0.0045) * abs(sa) ** 0.6)
        return pts, rad

    def lip_zone(self, P):
        """Where the lip colour goes, as a 2-D band (seen from the front) round the mouth loop: a clean outline."""
        pts, rad = self._mouth_loop(96)
        L = np.array(pts, np.float32)[:-1, 1:]
        R = np.array(rad, np.float32)[:-1]
        d = np.linalg.norm(P[:, None, 1:] - L[None], axis=2)
        i = np.argmin(d, axis=1)
        out = d[np.arange(len(P)), i] - R[i] * 0.7
        return smax(out, -(P[:, 0] - (self.mc[0] - 0.02)), 0.002)

    def lips(self, P):
        lo, hi = self.mc - (0.08, 0.1, 0.06), self.mc + (0.06, 0.1, 0.05)
        pts, rad = self._mouth_loop()
        return bounded(P, lo, hi, lambda Q: tube(Q, pts, rad))

    def cavity(self, P):
        c = self.mc + np.array((-0.01, 0, -0.004))
        snarl = 0.006 * np.clip(-(P[:, 1] / self.mw), 0, 1)
        Q = P.copy()
        Q[:, 2] -= snarl
        return ellipsoid(Q, c, (0.05, self.mw * 0.93, self.mh + 0.002))

    def skin(self, P):
        d = self.skull(P)
        d = smin(d, self.nose(P), 0.028)
        d = smin(d, self.ears(P), 0.012)
        d = smax(d, -self.sockets(P), 0.012)
        d = smin(d, self.lids(P), 0.006)
        d = smax(d, -self.cavity(P), 0.008)
        d = smin(d, self.lips(P), 0.007)
        d = smax(d, -self.nostrils(P), 0.004)
        return d

    def stubble(self, P):
        reg = P[:, 2] - (-0.0 - 0.3 * np.clip(P[:, 0], 0, None))
        reg = smax(reg, -(P[:, 0] + 0.04), 0.01)
        reg = smax(reg, -(self.lip_zone(P) - 0.003), 0.004)
        return smax(reg, -(P[:, 2] + 0.25 - 0.1 * np.clip(P[:, 0], 0, None)), 0.015)

    def beard(self, P, thick):
        """A shell over the jaw (sideburns to chin), clear of the mouth, that thins out to nothing at its edges."""
        sk = self.skin(P)
        reg = P[:, 2] - (-0.0 - 0.3 * np.clip(P[:, 0], 0, None))                      # sideburn -> mouth corner
        reg = smax(reg, -(P[:, 0] + 0.04), 0.01)                                        # not behind the ears
        reg = smax(reg, -(self.lips(P) - 0.012), 0.008)                                 # around the mouth
        reg = smax(reg, -(P[:, 2] + 0.225 - 0.3 * np.clip(P[:, 0], 0, None)), 0.015)    # under the jaw
        w = np.clip(-reg / 0.03, 0.0, 1.0)
        w = w * w * (3 - 2 * w)
        # locks that run down from the sideburns to the chin
        a = np.arctan2(P[:, 1], P[:, 0] + 0.02)
        lump = 0.0045 * (np.abs(np.sin(a * 15 + 0.5 * np.sin(P[:, 2] * 45))) ** 0.6 - 0.6)
        return smax(smax(sk - (thick + lump) * w + 0.001, -(sk + 0.006), 0.0006), reg, 0.002)

    # -- separate pieces inside the mouth
    def teeth(self, P):
        out = None
        for zc, h, w in ((0.0085, 0.009, 0.92), (-0.0095, 0.008, 0.84)):
            c = self.mc + np.array((-0.03, 0, zc))
            shell = np.abs(ellipsoid(P, c, (0.045, self.mw * w, 0.05))) - 0.004
            band = np.abs(P[:, 2] - (self.mc[2] + zc)) - h
            front = -(P[:, 0] - (c[0] + 0.01))
            e = smax(smax(shell, band, 0.003), front, 0.003)
            e = e + 0.0018 * (1 - np.abs(np.sin(P[:, 1] * math.pi / 0.019))) ** 6     # gaps between the teeth
            out = e if out is None else np.minimum(out, e)
        return out

    def tongue(self, P):
        return ellipsoid(P, self.mc + np.array((-0.022, 0, -0.012)), (0.035, self.mw * 0.7, 0.012))


# ----------------------------------------------------------------------------------------- meshing

def surface_nets(sdf, lo, hi, h):
    """Mesh the zero level of sdf over the box [lo, hi] with spacing h. Returns (verts, quads) in head units."""
    lo, hi = np.asarray(lo, np.float32), np.asarray(hi, np.float32)
    n = np.ceil((hi - lo) / h).astype(int) + 1
    axes = [lo[i] + h * np.arange(n[i], dtype=np.float32) for i in range(3)]
    G = np.stack(np.meshgrid(*axes, indexing='ij'), axis=-1).reshape(-1, 3)
    F = np.empty(len(G), np.float32)
    step = 2_000_000
    for i in range(0, len(G), step):
        F[i:i + step] = sdf(G[i:i + step])
    F = F.reshape(n)
    F[0, :, :] = F[-1, :, :] = F[:, 0, :] = F[:, -1, :] = F[:, :, 0] = F[:, :, -1] = 1.0   # closed surface
    inside = F < 0
    corners = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    cnt = np.zeros(n - 1, np.int8)
    for (i, j, k) in corners:
        cnt += inside[i:n[0] - 1 + i, j:n[1] - 1 + j, k:n[2] - 1 + k]
    active = (cnt > 0) & (cnt < 8)
    ci = np.argwhere(active)
    vid = np.full(n - 1, -1, np.int64)
    vid[tuple(ci.T)] = np.arange(len(ci))
    # vertex = mean of the edge crossings in the cell
    acc = np.zeros((len(ci), 3), np.float32)
    num = np.zeros(len(ci), np.float32)
    val = {c: F[ci[:, 0] + c[0], ci[:, 1] + c[1], ci[:, 2] + c[2]] for c in corners}
    for a in corners:
        for ax in range(3):
            if a[ax]:
                continue
            b = list(a)
            b[ax] = 1
            b = tuple(b)
            fa, fb = val[a], val[b]
            m = (fa < 0) != (fb < 0)
            t = fa[m] / (fa[m] - fb[m])
            p = np.tile(np.asarray(a, np.float32), (m.sum(), 1))
            p[:, ax] += t
            acc[m] += p
            num[m] += 1
    verts = lo + (ci + acc / num[:, None]) * h
    quads = []
    for ax in range(3):
        u, w = (ax + 1) % 3, (ax + 2) % 3
        sl = [slice(None)] * 3
        sl[ax] = slice(0, n[ax] - 1)
        s0 = inside[tuple(sl)]
        sl[ax] = slice(1, n[ax])
        s1 = inside[tuple(sl)]
        e = np.argwhere(s0 != s1)
        e = e[(e[:, u] > 0) & (e[:, w] > 0) & (e[:, u] < n[u] - 1) & (e[:, w] < n[w] - 1)]
        out = s0[tuple(e.T)]                    # inside -> outside along +ax: normal +ax
        q = []
        for du, dw in ((-1, -1), (0, -1), (0, 0), (-1, 0)):
            c = e.copy()
            c[:, u] += du
            c[:, w] += dw
            q.append(vid[tuple(c.T)])
        q = np.stack(q, axis=1)
        q[~out] = q[~out][:, ::-1]
        quads.append(q)
    return verts, np.concatenate(quads)


def to_object(name, verts, quads, mats, relax=2, tris=None, assign=None):
    world = np.asarray(HC, np.float32) + verts * HS
    me = bpy.data.meshes.new(name)
    me.from_pydata(world.tolist(), [], quads.tolist())
    me.update()
    o = lib.link(bpy.data.objects.new(name, me))
    for m in mats:
        me.materials.append(m)
    if relax:
        sm = o.modifiers.new('relax', 'LAPLACIANSMOOTH')
        sm.lambda_factor = 0.5
        sm.iterations = relax
        sm.use_volume_preserve = True
        sm.use_normalized = True
    if tris:
        d = o.modifiers.new('decimate', 'DECIMATE')
        d.ratio = min(1.0, tris / (2 * len(quads)))
    lib.bake(o)
    for field, mat_i in assign or ():
        cut_contour(o, field, mat_i)
    o.data.validate()   # drop the odd degenerate face the decimate/contour cut can leave
    for p in o.data.polygons:
        p.use_smooth = True
    return o


def cut_contour(o, field, mat_i):
    """Split the mesh exactly along field == 0 and give the faces where field < 0 material mat_i, so material
    borders follow the sculpt (clean lip line) instead of zig-zagging along polygons."""
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(o.data)
    co = np.array([v.co for v in bm.verts], np.float32)
    g = field((co - np.asarray(HC, np.float32)) / HS)
    val = {v: float(x) for v, x in zip(bm.verts, g)}
    new = set()
    for e in list(bm.edges):
        a, b = e.verts
        fa, fb = val[a], val[b]
        if (fa < 0) != (fb < 0):
            t = fa / (fa - fb)
            if 0.02 < t < 0.98:
                ne, nv = bmesh.utils.edge_split(e, a, t)
                val[nv] = 0.0
                new.add(nv)
            else:
                v0 = a if t <= 0.02 else b
                val[v0] = 0.0
                new.add(v0)
    for f in list(bm.faces):
        vs = [v for v in f.verts if v in new]
        if len(vs) == 2 and not any(e for e in vs[0].link_edges if e.other_vert(vs[0]) is vs[1]):
            bmesh.ops.connect_verts(bm, verts=vs)
    for f in bm.faces:
        if sum(val[v] for v in f.verts) / len(f.verts) < 0:
            f.material_index = mat_i
    bm.to_mesh(o.data)
    bm.free()


def face_centres(o):
    """Polygon centres in head units."""
    c = np.array([p.center for p in o.data.polygons], np.float32)
    return (c - np.asarray(HC, np.float32)) / HS


def wpos(p):
    return HC + V(tuple(float(x) for x in p)) * HS


# ----------------------------------------------------------------------------------------- build

def build_face(M, v):
    F = Face(v)
    female = F.f
    verts, quads = surface_nets(F.skin, (-0.21, -0.23, -0.27), (0.27, 0.23, 0.215), VOXEL)
    # material borders: lips (women only; the men's lips are skin, Pixar-style), mouth interior, nostrils
    assign = [(lambda C: smax(F.cavity(C) - 0.004, C[:, 0] - F.mc[0], 0.002), 1),
              (lambda C: smax(F.nostrils(C) - 0.002, C[:, 2] - (F.nose_tip[2] - 0.03), 0.002), 1)]
    if v.get('facial') == 'stubble':
        assign.insert(0, (F.stubble, 2))
    if female:
        assign.insert(0, (lambda C: smax(F.lip_zone(C), -(F.cavity(C) - 0.004), 0.001), 2))
    skin = to_object('skin', verts, quads, [M['skin'], M['mouth'], M['lips'] if female else M['skin_dark']],
                     relax=2, tris=TARGET_TRIS, assign=assign)
    p = [skin]
    facial = v.get('facial')
    if facial == 'beard':
        bv, bq = surface_nets(lambda P: F.beard(P, 0.016), (-0.08, -0.22, -0.26), (0.26, 0.22, 0.03), VOXEL)
        p.append(to_object('beard', bv, bq, [M['hair']], relax=2, tris=2200))

    facial_hair(M, F, v, p)
    tv, tq = surface_nets(F.teeth, F.mc - (0.08, 0.09, 0.04), F.mc + (0.04, 0.09, 0.04), VOXEL * 0.6)
    p.append(to_object('teeth', tv, tq, [M['teeth']], relax=1, tris=900))
    gv, gq = surface_nets(F.tongue, F.mc - (0.07, 0.07, 0.04), F.mc + (0.03, 0.07, 0.02), VOXEL)
    p.append(to_object('tongue', gv, gq, [M['tongue']], relax=1, tris=300))

    # big glossy eyes: white ball, large iris + pupil looking straight ahead, a glint
    er = F.er * HS
    for s, c in F.eyes:
        e = wpos(c)
        p.append(lib.sphere('eye', er, e, M['eye'], seg=22, rings=11))
        fwd = V((1, -s * 0.06, 0)).normalized()
        p.append(lib.sphere('iris', er * 0.6, e + fwd * er * 0.83, M['iris'], scale=(0.32, 1, 1), seg=18, rings=8))
        p.append(lib.sphere('pupil', er * 0.32, e + fwd * er * 0.96, M['pupil'], scale=(0.25, 1, 1), seg=12, rings=6))
        p.append(lib.sphere('glint', er * 0.11, e + fwd * er * 0.99 + V((0, s * er * 0.22, er * 0.24)), M['eye'],
                            seg=8, rings=4))
        # brows: tufts riding on the brow ridge, thick at the nose
        th = 0.55 if female else (0.8 if F.age == 'teen' else 1.0)
        bp = [on_surface(F, 0.014 * s, 0.064, 0.004), on_surface(F, 0.062 * s, 0.09, 0.004),
              on_surface(F, 0.112 * s, 0.092, 0.002)]
        p.append(ck.sweep('brow', bp, lambda t, a, th=th: lib_ellipse(0.011 * HS * (1 - 0.45 * t),
                                                                       0.017 * HS * th * (1 - 0.5 * t))(a),
                          M['brow'], seg=12, samples=12, up=V((0, 0, 1))))
        if female:   # lashes flicking out at the outer corner
            for i in range(3):
                fy = 0.4 + i * 0.2
                a = e + V((er * math.sqrt(max(0.05, 1 - fy * fy - 0.25)) + 0.006, s * er * fy, er * (0.14 + 0.45 * fy) + 0.004))
                p.append(ck.sweep('lash', [a, a + V((0.006, s * 0.012, 0.006)) * HS, a + V((0.006, s * 0.024, 0.016)) * HS],
                                  lambda t, a2: 0.004 * HS * (1 - 0.7 * t), M['pupil'], seg=6, samples=6))
    return p


def facial_hair(M, F, v, p):
    """Moustache / goatee sweeps laid on the sculpted skin (beard volume and stubble zone are done above)."""
    facial = v.get('facial')
    mz = float(F.mc[2])
    top = mz + F.mh + 0.017                       # just above the upper lip
    if facial in ('moustache', 'beard'):          # a proper walrus
        w = 0.02 if facial == 'moustache' else 0.016
        for s in (-1, 1):
            mp = [on_surface(F, 0, top + 0.004, 0.008), on_surface(F, s * 0.045, top - 0.002, 0.008),
                  on_surface(F, s * 0.082, top - 0.03, 0.006)]
            p.append(ck.sweep('moustache', mp, lambda t, a, w=w: lib_ellipse(w * HS * (1 - 0.5 * t), 0.013 * HS)(a),
                              M['hair'], seg=12, samples=12, up=V((0, 0, 1))))
    elif facial == 'goatee':
        gp = [on_surface(F, 0, mz - 0.05, 0.008), on_surface(F, 0, mz - 0.075, 0.008), on_surface(F, 0, mz - 0.092, 0.0)]
        p.append(ck.sweep('goatee', gp, lambda t, a: lib_ellipse(0.028 * HS * (1 - 0.4 * t), 0.014 * HS)(a), M['hair'],
                          seg=14, samples=10, up=V((1, 0, 0))))
        for s in (-1, 1):   # thin moustache running down into the goatee
            mp = [on_surface(F, 0, top, 0.004), on_surface(F, s * 0.06, top - 0.012, 0.004),
                  on_surface(F, s * 0.07, mz - 0.045, 0.004)]
            p.append(ck.sweep('moustache', mp, lambda t, a: 0.0065 * HS * (1 - 0.3 * t), M['hair'], seg=8, samples=10))


def lib_ellipse(w, h):
    return lambda a: 1.0 / math.sqrt((math.cos(a) / w) ** 2 + (math.sin(a) / h) ** 2)


def on_surface(F, y, z, lift=0.0):
    """World point on the skin straight in front of (y, z), pushed out by `lift` (head units)."""
    xs = np.linspace(0.3, 0.0, 301, dtype=np.float32)
    P = np.stack([xs, np.full_like(xs, y), np.full_like(xs, z)], axis=1)
    d = F.skin(P)
    i = int(np.argmax(d < 0))
    return wpos((xs[i] + lift, y, z))


# ----------------------------------------------------------------------------------------- test

def _test():
    import time
    import build_riders as br
    import rider_v2 as r2
    lib.reset_scene()
    M = br.mats()
    ids = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else ['V01', 'V04', 'V05', 'V07', 'V09', 'V03']
    roots = []
    for i, vid in enumerate(ids):
        v = next(x for x in br.VARIANTS if x['id'] == vid)
        t = time.time()
        root = lib.empty('Rider_' + vid)
        for o in (r2.build_head(M, v), r2.build_hair(M, v)):
            if o is not None:
                lib.set_parent(o, root)
        print(f'[head_sdf] {vid}: {time.time() - t:.1f}s, head {lib.tri_count([o for o in root.children if o.name.startswith("Rider_Head")])} tris')
        roots.append(root)
    br.preview_colors([lib_root for lib_root in roots])
    scene = bpy.context.scene
    lib.preview_stage(scene, size=(1800, 800))
    out = os.path.join(os.path.dirname(HERE), 'renders', 'heads_sdf')
    os.makedirs(out, exist_ok=True)
    mid = (len(ids) - 1) * 0.55 / 2
    for i, r in enumerate(roots):
        r.location = (0, i * 0.55, 0)
    lib.render(scene, lib.camera('Cam_row', (1.2 + 0.78 * len(ids), mid, 1.62), (0.1, mid, 1.5), 50), os.path.join(out, 'row.png'))
    scene.render.resolution_x, scene.render.resolution_y = 1000, 1000
    for i, vid in enumerate(ids):
        for j, r in enumerate(roots):
            for o in [r] + list(r.children_recursive):
                o.hide_render = j != i
        y = i * 0.55
        lib.render(scene, lib.camera('Cam_q' + vid, (0.95, y - 0.55, 1.62), (0.12, y, 1.53), 70),
                   os.path.join(out, vid + '_34.png'))
        if i < 2:
            lib.render(scene, lib.camera('Cam_s' + vid, (0.15, y - 1.1, 1.52), (0.15, y, 1.5), 60),
                       os.path.join(out, vid + '_side.png'))


if __name__ == '__main__':
    _test()
