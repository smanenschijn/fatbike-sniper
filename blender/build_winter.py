"""Build DE ELFBIKETOCHT: a frozen harbour basin in an old Dutch canal town at blue hour (assets/models/winter.glb).

Same frame as the other squares (metres, +Y = ahead, the player sits at B(0, -11.55)). The ice lies at z = 0 (riders
ride at height 0), the snowy quays at z = Q. You sit on the south quay under a parasol with your ice cream (yes, in
winter), looking up the north canal: a white drawbridge outlined in bulbs, and the windmill at the end of it.

  basin        x -26..26, y -9.3..24         north canal  x -8..8,  y 24..82
  west / east canals  |x| 26..76, y -3..9    ring the riders circle: centre (0, 3), the ice sculpture of a fatbike

Named parts the game uses (godot/scripts/winter.gd): Ice_Surface (reflecting ice shader), Mill_Sails (turns),
Snowman_* (shoot them), Fan_* (spectators, they jump), Smoke_* (chimneys), PlayerEye.

Every upward face that has open sky above it gets a layer of snow (snow_cap), so roofs, sills, awnings, lamps and
bridge rails are all covered the same way without modelling it by hand.

Run:  Blender -b -P blender/build_winter.py [-- --no-ao --no-render --shots=01_view,...]
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(__file__))
import lib  # noqa: E402
import build_square as sq  # noqa: E402
import build_dunant as dn  # noqa: E402
import build_oudemarkt as om  # noqa: E402  (terrace guests -> spectators)
from lib import (box, capsule, cyl, ico, join, lathe, material, sphere, tube, torus, text_mesh,  # noqa: E402
                 extrude_profile, instance)

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
V = Vector
rng = random.Random(2026)
M = sq.M
Q = 1.0                      # quay height above the ice
NO_SNOW = []                 # objects that stay bare
TREE_AT = (17.0, 15.5)       # the Christmas tree, on a barge frozen into the ice
STALL_AT = (-17.5, 13.5)     # koek-en-zopie
MILL_AT = (1.5, 92.0)


def make_materials():
    dn.make_materials()
    tex = os.path.join(ROOT, 'assets', 'textures')
    M.update({
        'snow': material('Snow', '#eef4ff', rough=0.85),
        'ice': material('IceSurface', '#a9cfe6', rough=0.08),
        'ice_block': material('IceSculpture', '#a8dcf5', rough=0.06, coat=1.0, emission='#2f8fc8', strength=0.25),
        'win_lit': sq.interior_material('WindowInteriorLit', os.path.join(tex, 'window_interiors.png'), dim=0.42, glow=1.0),
        'shop_lit': sq.interior_material('ShopInteriorLit', os.path.join(tex, 'shop_interiors.png'), dim=0.6, glow=1.6),
        'bulb': material('BulbWarm', '#ffe0a0', rough=0.3, emission='#ffc060', strength=6.0),
        'bulb_r': material('BulbRed', '#ff5040', rough=0.3, emission='#ff2a1a', strength=5.0),
        'bulb_g': material('BulbGreen', '#60ff80', rough=0.3, emission='#25e055', strength=4.0),
        'bulb_b': material('BulbBlue', '#60b0ff', rough=0.3, emission='#2a80ff', strength=5.0),
        'star': material('StarGold', '#ffe28a', rough=0.3, emission='#ffc845', strength=7.0),
        'needle': material('FirNeedles', '#1f5636', rough=0.8),
        'needle_l': material('FirNeedlesLight', '#2f7047', rough=0.8),
        'bauble_r': material('BaubleRed', '#c4161c', rough=0.12, metal=0.7, coat=1.0),
        'bauble_g': material('BaubleGold', '#e8b63a', rough=0.15, metal=1.0),
        'bauble_s': material('BaubleSilver', '#dfe6ee', rough=0.1, metal=1.0),
        'white_paint': material('BridgeWhite', '#f1efe8', rough=0.5),
        'quay_brick': material('QuayBrick', '#6e3f2e', rough=0.9),
        'thatch': material('MillThatch', '#5b4a3a', rough=1.0),
        'mill_green': material('MillGreen', '#1f5a45', rough=0.5),
        'sail_cloth': material('MillCloth', '#d9cdb4', rough=0.9),
        'winterbark': material('WinterBark', '#3d3029', rough=0.95),
        'coal': material('SnowmanCoal', '#17171a', rough=0.8),
        'carrot': material('SnowmanCarrot', '#f07a1c', rough=0.6),
        'orange': material('FabricOrange', '#f08a24', rough=0.8),
        'hull_green': material('HullGreen', '#2f5b3f', rough=0.5, coat=0.6),
        'hull_red': material('HullRed', '#8c2323', rough=0.5, coat=0.6),
        'hull_blue': material('HullBlue', '#24456e', rough=0.5, coat=0.6),
        'deck_wood': material('DeckWood', '#9a7148', rough=0.7),
        'copper_pan': material('CopperPan', '#c9733f', rough=0.2, metal=1.0),
        'soup': material('PeaSoup', '#6f8a2c', rough=0.5),
    })


# ================================================================ facades: lit rooms, gables outlined in bulbs

_card = sq.card
_extrude = sq.extrude_profile
_grng = random.Random(9)


def _lit_card(name, w, h, center, mat, uv, y_off=0.0):
    if mat == M.get('win_int') and _grng.random() < 0.62:
        mat = M['win_lit']
    elif mat == M.get('shop_int'):
        mat = M['shop_lit']
    return _card(name, w, h, center, mat, uv, y_off)


def bulb(p, r=0.055, m='bulb'):
    return ico('bulb', r, p, M[m], subdiv=0)


def along(pts, step):
    """Points every `step` metres along a polyline."""
    out, left = [], 0.0
    for a, b in zip(pts, pts[1:]):
        a, b = V(a), V(b)
        L = (b - a).length
        d = left
        while d < L:
            out.append(a.lerp(b, d / L))
            d += step
        left = d - L
    return out


def _gable(name, pts, th, mat=None, smooth=False):
    g = _extrude(name, pts, th, mat, smooth)
    if name == 'gable' and _grng.random() < 0.6:   # the outline of the gable in warm bulbs
        bs = [bulb((p.x, -0.2, p.z + 0.06), 0.06) for p in along([(x, 0, z) for x, z in pts], 0.42)]
        g = join([g] + bs, name)
    return g


sq.card = _lit_card
sq.extrude_profile = _gable


def row(a, b, facing, depth=9.0, **kw):
    n0, s0 = len(sq.BUILDINGS), len(sq.SIDEWALKS)
    kw.setdefault('shop_chance', 0.5)
    kw['sidewalk'] = False
    sq.row(a, b, facing, depth, **kw)
    for o in sq.BUILDINGS[n0:]:
        o.location.z = Q


# ================================================================ snow

def _weld(src, mats=None):
    bm = bmesh.new()
    bm.from_mesh(src.data)
    bm.transform(src.matrix_world)
    return bm


def occluder_tree(objs):
    verts, polys = [], []
    for o in objs:
        k = len(verts)
        mw = o.matrix_world
        verts += [mw @ v.co for v in o.data.vertices]
        polys += [[k + i for i in p.vertices] for p in o.data.polygons]
    return BVHTree.FromPolygons(verts, polys)


def snow_cap(o, tree, thick=0.13, min_nz=0.42, min_area=0.006, patchy=0.0, grid=0.7, world=True):
    """A layer of snow on every upward face of `o` with open sky above it. World space (or the object's own space for
    instanced props). Returns a mesh object or None."""
    skip = {i for i, m in enumerate(o.data.materials) if m and (m.name.startswith('Bulb') or 'Glass' in m.name)}
    src = bmesh.new()
    src.from_mesh(o.data)
    if world:
        src.transform(o.matrix_world)
    src.normal_update()
    faces = []
    for f in src.faces:
        if f.normal.z < min_nz or f.material_index in skip or f.calc_area() < min_area:
            continue
        c = f.calc_center_median()
        if tree is not None and tree.ray_cast(c + V((0, 0, 0.06)), V((0, 0, 1)), 4.0)[0] is not None:
            continue
        faces.append(f)
    if not faces:
        src.free()
        return None
    bm = bmesh.new()
    for f in faces:   # shrink a little so the layer doesn't z-fight with the side faces
        c = f.calc_center_median()
        vs = [bm.verts.new(v.co) for v in f.verts]
        try:
            nf = bm.faces.new(vs)
        except ValueError:
            continue
    src.free()
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.004)
    for _ in range(4):   # big roof planes: enough points for a soft, uneven layer
        long = [e for e in bm.edges if e.calc_length() > grid * 1.5]
        if not long:
            break
        bmesh.ops.subdivide_edges(bm, edges=long, cuts=1, use_grid_fill=True)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bm.normal_update()
    ret = bmesh.ops.extrude_face_region(bm, geom=list(bm.faces))
    top = [g for g in ret['geom'] if isinstance(g, bmesh.types.BMVert)]
    rim = {v for v in top if any(len(e.link_faces) < 2 or any(abs(f.normal.z) < 0.2 for f in e.link_faces) for e in v.link_edges)}
    for v in top:
        n = 0.5 + 0.5 * noise.noise(v.co * 1.7)
        edge = 0.55 if v in rim else 1.0
        h = thick * edge * (0.75 + 0.6 * n)
        if patchy > 0 and v not in rim:   # bare patches: the layer dips below the tiles, so its edge is a soft contour
            k = (noise.noise(v.co * 0.42) - patchy) * 3.0
            if k > 0:
                h -= min(1.0, k) * (thick + 0.12)
        v.co += V((0, 0, h))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new('Snow_' + o.name)
    bm.to_mesh(me)
    bm.free()
    me.polygons.foreach_set('use_smooth', [True] * len(me.polygons))
    me.materials.append(M['snow'])
    return lib.link(bpy.data.objects.new('Snow_' + o.name, me))


def snowed(parts, name, thick=0.07, **kw):
    """Join parts into a prop template (own space) with its snow already on it."""
    o = join(parts, name)
    bpy.context.view_layer.update()
    s = snow_cap(o, occluder_tree([o]), thick, world=False, grid=0.35, **kw)
    return join([o, s], name) if s else o


def snow_ground(name, x0, y0, x1, y1, z=Q, step=0.9, amp=0.07):
    """A field of trampled snow, its top gently uneven."""
    nx, ny = max(1, round((x1 - x0) / step)), max(1, round((y1 - y0) / step))
    bm = bmesh.new()
    g = []
    for j in range(ny + 1):
        r = []
        for i in range(nx + 1):
            x, y = x0 + (x1 - x0) * i / nx, y0 + (y1 - y0) * j / ny
            h = noise.fractal(V((x * 0.35, y * 0.35, 3.1)), 1.0, 2.0, 3) * amp
            r.append(bm.verts.new((x, y, z + 0.02 + h)))
        g.append(r)
    for j in range(ny):
        for i in range(nx):
            bm.faces.new((g[j][i], g[j][i + 1], g[j + 1][i + 1], g[j + 1][i]))
    return lib.obj_from_bm(bm, name, M['snow'])


# ================================================================ the ice

def ice_surface():
    """One flat sheet over basin and canals (a grid, so the baked AO and the shader have vertices to work with)."""
    bm = bmesh.new()
    for x0, y0, x1, y1 in ((-26, -9.3, 26, 24), (-76, -3, -26, 9), (26, -3, 76, 9), (-8, 24, 8, 86)):
        vs = [bm.verts.new(p) for p in ((x0, y0, 0), (x1, y0, 0), (x1, y1, 0), (x0, y1, 0))]
        bm.faces.new(vs)
    o = lib.obj_from_bm(bm, 'Ice_Surface', M['ice'], smooth=False)
    return o


def quay_walls():
    """Brick quay walls round all the water with a stone coping, iron rings and ladders."""
    segs = [((-26, -9.3), (26, -9.3)), ((26, -9.3), (26, -3)), ((26, -3), (76, -3)), ((76, 9), (26, 9)), ((26, 9), (26, 24)),
            ((26, 24), (8, 24)), ((8, 24), (8, 86)), ((-8, 86), (-8, 24)), ((-8, 24), (-26, 24)), ((-26, 24), (-26, 9)),
            ((-26, 9), (-76, 9)), ((-76, -3), (-26, -3)), ((-26, -3), (-26, -9.3))]
    p = []
    for a, b in segs:
        a, b = V((*a, 0)), V((*b, 0))
        d = (b - a).normalized()
        out = V((d.y, -d.x, 0))   # away from the water
        L = (b - a).length
        ang = math.atan2(d.y, d.x)
        m = (a + b) / 2
        w = box('quay_wall', (L + 0.5, 0.5, Q + 0.6), m + out * 0.25 + V((0, 0, Q / 2 - 0.3)), M['quay_brick'], rot=(0, 0, ang), smooth=False)
        c = box('quay_coping', (L + 0.6, 0.62, 0.14), m + out * 0.24 + V((0, 0, Q - 0.03)), M['stone'], rot=(0, 0, ang), smooth=False)
        p += [w, c]
        n = int(L / 6)
        for i in range(n):
            q = a + d * (L * (i + 0.5) / n)
            p.append(torus('mooring', 0.13, 0.018, q - out * 0.03 + V((0, 0, Q * 0.62)), M['iron'], rot=(math.pi / 2, 0, ang), segU=12, segV=5))
        if L > 20:   # an iron ladder
            q = a + d * (L * 0.27)
            for s in (-0.2, 0.2):
                p.append(tube('ladder', q + d * s - out * 0.06, q + d * s - out * 0.06 + V((0, 0, Q + 0.25)), 0.02, M['iron'], seg=5))
            for k in range(4):
                p.append(tube('rung', q - d * 0.2 - out * 0.06 + V((0, 0, 0.2 + k * 0.25)), q + d * 0.2 - out * 0.06 + V((0, 0, 0.2 + k * 0.25)), 0.015, M['iron'], seg=5))
    return join(p, 'Quay_Walls')


def snow_drifts():
    """Drifts blown up against the quay walls, on the ice."""
    r = random.Random(4)
    p = []
    lines = [((-25.6, -8.8), (-25.6, -3.6)), ((25.6, -8.8), (25.6, -3.6)), ((-25.6, 9.6), (-25.6, 23.4)), ((25.6, 9.6), (25.6, 23.4)),
             ((-25.4, 23.6), (-8.6, 23.6)), ((8.6, 23.6), (25.4, 23.6)), ((-7.6, 25), (-7.6, 80)), ((7.6, 25), (7.6, 80)),
             ((-74, -2.6), (-27, -2.6)), ((-74, 8.6), (-27, 8.6)), ((27, -2.6), (74, -2.6)), ((27, 8.6), (74, 8.6)), ((-25, -8.9), (-5, -8.9)), ((6, -8.9), (25, -8.9))]
    for a, b in lines:
        a, b = V((*a, 0)), V((*b, 0))
        L = (b - a).length
        ang = math.atan2((b - a).y, (b - a).x)
        for i in range(int(L / 1.9)):
            c = a.lerp(b, (i + r.random()) / max(1, int(L / 1.9)))
            p.append(sphere('drift', 1.0, c, M['snow'], scale=(r.uniform(0.9, 2.1), r.uniform(0.4, 0.95), r.uniform(0.12, 0.42)), rot=(0, 0, ang), seg=12, rings=6))
    return join(p, 'Snow_Drifts')


# ================================================================ the drawbridge

def bridge(y=30.0):
    """A 'Magere Brug': an arched deck over the canal, two white gate frames with balance beams, everything in bulbs."""
    W = M['white_paint']
    half, wid = 9.6, 4.4
    dz = lambda x: Q + 2.75 * (1 - (x / half) ** 2) + 0.12
    p = []
    xs = [-half + 2 * half * i / 24 for i in range(25)]
    prof = [(x, dz(x)) for x in xs] + [(x, dz(x) - 0.35) for x in reversed(xs)]
    deck = _extrude('deck', prof, wid, M['deck_wood'])
    deck.location = (0, y, 0)
    p.append(deck)
    for x in (-half + 0.6, half - 0.6):   # brick abutments
        p.append(box('abut', (2.6, wid + 0.5, Q + 0.7), (x, y, (Q + 0.7) / 2), M['quay_brick'], smooth=False))
    for sx in (-5.6, 5.6):   # piers in the ice
        for sy in (-1.6, 0, 1.6):
            p.append(tube('pier', (sx, y + sy, -0.2), (sx * 0.97, y + sy, dz(sx) - 0.3), 0.17, M['wood'], seg=8))
        p.append(tube('pier_x', (sx, y - 1.6, 0.5), (sx, y + 1.6, dz(sx) - 0.6), 0.07, M['wood'], seg=6))
    for sy in (-wid / 2 + 0.12, wid / 2 - 0.12):   # railings following the arch
        for a, b in zip(xs, xs[1:]):
            p.append(tube('rail', (a, y + sy, dz(a) + 1.0), (b, y + sy, dz(b) + 1.0), 0.055, W, seg=6))
            p.append(tube('rail2', (a, y + sy, dz(a) + 0.5), (b, y + sy, dz(b) + 0.5), 0.035, W, seg=5))
        for x in xs[::2]:
            p.append(box('post', (0.09, 0.09, 1.05), (x, y + sy, dz(x) + 0.5), W, smooth=False))
        side = -0.12 if sy < 0 else 0.12
        for q in along([(x, y + sy + side, dz(x) - 0.12) for x in xs], 0.45) + along([(x, y + sy + side, dz(x) + 1.07) for x in xs], 0.6):
            p.append(bulb(q, 0.055))
    for s in (-1, 1):   # the gate frames (hameipoorten) and the balance beams with their counterweights
        x = s * 3.7
        zt = 8.6
        for sy in (-1.75, 1.75):
            p.append(box('hamei', (0.34, 0.34, zt - dz(x)), (x, y + sy, (zt + dz(x)) / 2), W, smooth=False))
            for q in along([(x, y + sy + (-0.23 if sy < 0 else 0.23), dz(x) + 0.6), (x, y + sy + (-0.23 if sy < 0 else 0.23), zt)], 0.5):
                p.append(bulb(q))
            tip, tail = V((s * 0.5, y + sy * 0.8, zt + 0.95)), V((s * 7.6, y + sy * 0.8, zt - 0.55))
            p.append(tube('balance', tip, tail, 0.15, W, r2=0.2, seg=8))
            p.append(tube('chain', tip, (s * 0.6, y + sy * 0.95, dz(0.6)), 0.025, M['iron'], seg=5))
            for q in along([tip + V((0, 0, 0.2)), tail + V((0, 0, 0.24))], 0.5):
                p.append(bulb(q))
        p.append(box('crossbeam', (0.36, 4.3, 0.4), (x, y, zt), W, smooth=False))
        p.append(box('crossbeam2', (0.2, 3.5, 0.2), (x, y, zt - 0.8), W, smooth=False))
        p.append(box('counterweight', (0.6, 3.3, 0.55), (s * 7.5, y, zt - 0.65), W, smooth=False))
        p.append(extrude_profile('pediment', [(-0.9, 0), (0.9, 0), (0, 0.55)], 0.1, W))
        p[-1].rotation_euler = (0, 0, math.pi / 2)
        p[-1].location = (x, y, zt + 0.2)
    return join(p, 'Bridge')


# ================================================================ the windmill

def windmill():
    """A tall stage mill: brick base, thatched octagon, a white-railed stage and the cap. The sails are separate."""
    p = []
    ang = math.pi / 8
    p.append(cyl('base', 5.4, 7.0, (0, 0, 3.5), M['brick_brown'], r2=4.7, seg=8, rot=(0, 0, ang), smooth=False))
    p.append(cyl('stage', 6.9, 0.25, (0, 0, 7.0), M['deck_wood'], seg=16, smooth=False))
    for i in range(16):
        a = i * math.tau / 16
        q, q2 = V((math.cos(a) * 6.7, math.sin(a) * 6.7, 7.1)), V((math.cos(a + math.tau / 16) * 6.7, math.sin(a + math.tau / 16) * 6.7, 7.1))
        p.append(tube('stage_post', q, q + V((0, 0, 1.1)), 0.06, M['white_paint'], seg=5))
        p.append(tube('stage_rail', q + V((0, 0, 1.1)), q2 + V((0, 0, 1.1)), 0.05, M['white_paint'], seg=5))
        p.append(tube('stage_strut', V((math.cos(a) * 4.7, math.sin(a) * 4.7, 5.0)), V((math.cos(a) * 6.5, math.sin(a) * 6.5, 6.9)), 0.09, M['mill_green'], seg=5))
        p += [bulb(q.lerp(q2, k / 3) + V((0, 0, 1.2)), 0.09) for k in range(3)]
    p.append(cyl('body', 4.6, 10.5, (0, 0, 12.3), M['thatch'], r2=2.9, seg=8, rot=(0, 0, ang), smooth=False))
    p.append(cyl('collar', 3.15, 0.35, (0, 0, 17.6), M['white_paint'], seg=8, rot=(0, 0, ang), smooth=False))
    cap = sphere('cap', 3.05, (0, 0.2, 17.7), M['thatch'], scale=(1.0, 1.2, 0.95), seg=20, rings=10)
    p.append(cap)
    p.append(box('capfront', (2.6, 0.5, 2.0), (0, -3.0, 18.6), M['mill_green'], bevel=0.1))
    p.append(box('capboard', (3.0, 0.12, 0.35), (0, -3.32, 17.8), M['white_paint'], smooth=False))
    p.append(tube('axle', (0, -2.6, 19.0), (0, -4.6, 19.25), 0.38, M['iron'], seg=10))
    for z, w in ((2.2, 1.2), (4.9, 0.9), (10.0, 0.9), (13.2, 0.8)):
        r = (5.3 - z * 0.09) if z < 7 else (4.6 - (z - 7) * 0.165)
        for a in (-math.pi / 2, -math.pi / 2 + math.pi / 4, -math.pi / 2 - math.pi / 4):
            c = V((math.cos(a) * r * 0.945, math.sin(a) * r * 0.945, z))
            R = a + math.pi / 2
            p.append(box('millwin', (w, 0.12, w * 1.3), c, M['bulb'] if z > 9 else M['shop_lit'], rot=(0, 0, R), smooth=False))
            f = V((math.cos(a), math.sin(a), 0)) * 0.05
            for d in ((0, 0, w * 0.68), (0, 0, -w * 0.68)):
                p.append(box('millwin_f', (w + 0.2, 0.2, 0.12), c + f + V(d), M['white_paint'], rot=(0, 0, R), smooth=False))
            p.append(box('millwin_m', (0.08, 0.18, w * 1.3), c + f, M['white_paint'], rot=(0, 0, R), smooth=False))
    mill = join(p, 'Windmill')
    # sails: local origin = the hub, spinning round local Y
    s = []
    for k in range(4):
        R = Matrix.Rotation(k * math.pi / 2, 4, 'Y')
        arm = [box('stock', (0.34, 0.3, 11.0), (0, 0, 5.5), M['mill_green'], smooth=False)]
        for i in range(14):
            z = 2.2 + i * 0.64
            arm.append(box('lath', (2.0, 0.06, 0.07), (0.95, 0, z), M['wood_light'], smooth=False))
        for x in (0.75, 1.35, 1.95):
            arm.append(box('batten', (0.07, 0.07, 8.5), (x, 0, 6.35), M['wood_light'], smooth=False))
        arm.append(box('cloth', (1.7, 0.03, 8.3), (1.0, 0.05, 6.35), M['sail_cloth'], smooth=False))
        arm += [bulb(q, 0.1) for q in along([(0, -0.22, 1.2), (0, -0.22, 10.9), (1.95, -0.12, 10.9), (1.95, -0.12, 2.2)], 0.6)]
        o = join(arm, 'arm')
        lib.transform_mesh(o, R)
        s.append(o)
    s.append(sphere('hub', 0.6, (0, -0.1, 0), M['star'], seg=12, rings=8))
    sails = join(s, 'Mill_Sails')
    return mill, sails, V((0, -4.75, 19.27))


# ================================================================ trees

def fir_branch(L, w, r, mat):
    """One drooping fir branch along +X: a spine with rows of needle fans, and snow lying on it."""
    bm = bmesh.new()
    n = 9
    droop = lambda t: -0.55 * L * t * t * 0.55
    for i in range(n):
        t0, t1 = i / n, min(1.0, (i + 1.7) / n)
        ww = w * (1 - t0) ** 0.8 * (1.0 if i else 0.5) + 0.05
        for s in (-1, 1):
            a = bm.verts.new((t0 * L, 0, droop(t0) + 0.05))
            b = bm.verts.new((t1 * L, 0, droop(t1) + 0.05))
            c = bm.verts.new(((t0 + 0.12) * L + ww * 0.55, s * ww, droop(t0) - 0.12 - r.random() * 0.07))
            bm.faces.new((a, b, c) if s < 0 else (a, c, b))
            d = bm.verts.new(((t0 + 0.03) * L + ww * 0.2, s * ww * 0.7, droop(t0) - 0.2))   # a second, lower layer
            bm.faces.new((a, c, d) if s < 0 else (a, d, c))
    o = lib.obj_from_bm(bm, 'branch', mat, smooth=False)
    return o, droop


def christmas_tree(H=12.5, seed=1, lights=True):
    r = random.Random(seed)
    p = [cyl('trunk', 0.24, H * 0.95, (0, 0, H * 0.475), M['winterbark'], r2=0.03, seg=8)]
    tiers = 17
    for k in range(tiers):
        t = k / (tiers - 1)
        z = 1.3 + (H - 1.7) * t
        L = 3.55 * (1 - t) ** 0.88 + 0.28
        n = max(5, round(17 - 11 * t))
        for i in range(n):
            a = (i + 0.5 * (k % 2)) * math.tau / n + r.uniform(-0.12, 0.12)
            ll = L * r.uniform(0.88, 1.08)
            o, droop = fir_branch(ll, 0.5 * (1 - t) + 0.2, r, M['needle' if r.random() < 0.6 else 'needle_l'])
            R = Matrix.Translation((0, 0, z)) @ Matrix.Rotation(a, 4, 'Z')
            lib.transform_mesh(o, R)
            p.append(o)
            if r.random() < 0.62:   # snow on the branch
                tt = r.uniform(0.45, 0.8)
                q = R @ V((tt * ll, 0, droop(tt) + 0.08))
                p.append(sphere('snowlump', 1.0, q, M['snow'], scale=(ll * 0.24 + 0.05, 0.16 + 0.16 * (1 - t), 0.07), rot=(0, 0.45 * tt, a), seg=8, rings=5))
            if lights:
                q = R @ V((ll * 0.97, 0, droop(0.97) - 0.02))
                p.append(bulb(q, 0.07, r.choice(['bulb', 'bulb', 'bulb', 'bulb_r', 'bulb_b', 'bulb_g'])))
                p.append(bulb(R @ V((ll * 0.6, r.uniform(-0.2, 0.2), droop(0.6) + 0.08)), 0.055))
                if r.random() < 0.55:
                    q = R @ V((ll * 0.82, 0, droop(0.82) - 0.24))
                    p.append(sphere('bauble', r.uniform(0.12, 0.18), q, M[r.choice(['bauble_r', 'bauble_r', 'bauble_g', 'bauble_s'])], seg=14, rings=8))
    if lights:
        pts = []
        for i in range(10):
            a = i * math.pi / 5 + math.pi / 2
            rr = 0.85 if i % 2 == 0 else 0.36
            pts.append((math.cos(a) * rr, math.sin(a) * rr))
        st = _extrude('star', pts, 0.2, M['star'])
        st.location = (0, 0, H + 0.45)
        p.append(st)
    return join(p, 'ChristmasTree')


def bare_tree(seed, H=7.5, lights=True):
    """A winter lime without leaves: recursive branches, a line of snow on the flatter ones, bulbs along them."""
    r = random.Random(seed)
    p = []

    def grow(a, d, L, rad, depth):
        b = a + d * L
        p.append(tube('b', a, b, rad, M['winterbark'], r2=rad * 0.68, seg=max(4, 8 - depth * 1), caps=False))
        flat = math.hypot(d.x, d.y)
        if depth >= 2 and flat > 0.45:
            p.append(tube('s', a.lerp(b, 0.1) + V((0, 0, rad * 0.8)), b + V((0, 0, rad * 0.6)), rad * 0.95 + 0.012, M['snow'], r2=rad * 0.6 + 0.008, seg=5))
        if lights and depth in (2, 3):
            for k in range(2):
                p.append(bulb(a.lerp(b, r.random()) + V((0, 0, -rad - 0.04)), 0.045))
        if depth >= 5:
            return
        n = 3 if depth < 2 else (3 if r.random() < 0.35 else 2)
        t0 = r.uniform(0, math.tau)
        x = d.orthogonal().normalized()
        y = d.cross(x)
        for i in range(n):
            aa = t0 + i * math.tau / n + r.uniform(-0.4, 0.4)
            sp = r.uniform(0.42, 0.78)
            nd = (d * math.cos(sp) + (x * math.cos(aa) + y * math.sin(aa)) * math.sin(sp))
            nd.z += 0.16
            grow(b, nd.normalized(), L * r.uniform(0.66, 0.82), rad * 0.62, depth + 1)

    grow(V((0, 0, 0)), V((0.03, 0.02, 1)).normalized(), H * 0.3, 0.2, 0)
    p.append(sphere('foot', 0.7, (0, 0, 0), M['snow'], scale=(1.2, 1.1, 0.25), seg=12, rings=6))
    return join(p, f'WinterTree{seed}')


# ================================================================ props

def prop_lamp_winter():
    p = [cyl('base', 0.2, 0.5, (0, 0, 0.25), M['iron'], seg=12, r2=0.12), tube('pole', (0, 0, 0.5), (0, 0, 4.0), 0.07, M['iron'], r2=0.05, seg=10),
         box('lantern', (0.32, 0.32, 0.45), (0, 0, 4.35), M['bulb'], smooth=False), cyl('roof', 0.33, 0.25, (0, 0, 4.7), M['iron'], seg=4, r2=0.03, rot=(0, 0, math.pi / 4), smooth=False),
         box('lantern_base', (0.36, 0.36, 0.05), (0, 0, 4.12), M['iron'], smooth=False)]
    for s in (-1, 1):
        for t in (-1, 1):
            p.append(tube('corner', (s * 0.17, t * 0.17, 4.12), (s * 0.17, t * 0.17, 4.6), 0.015, M['iron'], seg=4))
    # a fir wreath with a red bow
    for i in range(18):
        a = i * math.tau / 18
        p.append(ico('fir', 0.1, (math.cos(a) * 0.34, -0.1, 3.3 + math.sin(a) * 0.34), M['needle'], subdiv=1, scale=(1, 0.7, 1)))
        if i % 3 == 0:
            p.append(bulb((math.cos(a) * 0.34, -0.2, 3.3 + math.sin(a) * 0.34), 0.035))
    for s in (-1, 1):
        p.append(sphere('bow', 0.13, (s * 0.12, -0.2, 2.96), M['bauble_r'], scale=(1.1, 0.5, 0.7), seg=10, rings=6))
        p.append(box('ribbon', (0.09, 0.02, 0.34), (s * 0.08, -0.2, 2.76), M['fab_red'], rot=(0, s * 0.3, 0), smooth=False))
    return snowed(p, 'WinterLamp', 0.08)


def snowman(seed):
    r = random.Random(seed)
    p = [sphere('s1', 0.55, (0, 0, 0.45), M['snow'], scale=(1, 1, 0.9), seg=20, rings=12), sphere('s2', 0.4, (0.02, 0, 1.12), M['snow'], seg=18, rings=10),
         sphere('s3', 0.28, (0.03, 0, 1.66), M['snow'], seg=18, rings=10)]
    p.append(cyl('nose', 0.05, 0.36, (0.44, 0, 1.66), M['carrot'], rot=(0, math.pi / 2, 0), r2=0.006, seg=8))
    for s in (-1, 1):
        p.append(sphere('eye', 0.04, (0.27, s * 0.1, 1.75), M['coal'], seg=8, rings=5))
        a, b = V((0, s * 0.36, 1.2)), V((0.12, s * 0.85, 1.5 + r.uniform(-0.2, 0.2)))
        p.append(tube('arm', a, b, 0.022, M['winterbark'], seg=5))
        for d in (-0.12, 0.05, 0.16):
            p.append(tube('finger', b, b + V((0.05, s * 0.12, d)), 0.012, M['winterbark'], seg=4))
    for i in range(5):
        a = -0.55 + i * 0.27
        p.append(sphere('mouth', 0.022, (0.265, math.sin(a) * 0.14, 1.585 - math.cos(a) * 0.05), M['coal'], seg=6, rings=4))
    for z in (0.95, 1.12, 1.28):
        p.append(sphere('button', 0.035, (0.42 - abs(z - 1.12) * 0.15, 0, z), M['coal'], seg=8, rings=5))
    sc = 'orange' if seed % 2 else 'fab_red'
    p.append(torus('scarf', 0.25, 0.07, (0.02, 0, 1.42), M[sc], segU=20, segV=8))
    p.append(box('scarf_end', (0.05, 0.15, 0.5), (0.3, 0.16, 1.18), M[sc], rot=(0, -0.2, 0.1), bevel=0.02))
    if seed % 3 == 0:   # a bike helmet: somebody has to
        p.append(sphere('helmet', 0.3, (0, 0, 1.76), M['fab_blue'], scale=(1.12, 0.95, 0.75), seg=16, rings=8))
        for k in (-0.1, 0, 0.1):
            p.append(box('helmet_v', (0.5, 0.035, 0.05), (0.0, k, 1.975 - abs(k) * 0.4), M['coal'], smooth=False))
    else:
        p.append(cyl('hat_brim', 0.33, 0.04, (0, 0, 1.87), M['coal'], seg=18))
        p.append(cyl('hat', 0.21, 0.36, (0, 0, 2.05), M['coal'], seg=18, r2=0.23))
        p.append(cyl('hat_band', 0.225, 0.07, (0, 0, 1.93), M[sc], seg=18))
    return join(p, f'SnowmanTmpl{seed}')


def boat(name, hull, L=7.5, Wd=2.4, lights=True):
    """A canal boat frozen in: a lofted hull with a rubbing strake, cabin, a string of bulbs from bow to stern."""
    bm = bmesh.new()
    rows = []
    N = 16
    for i in range(N + 1):
        t = i / N
        x = (t - 0.5) * L
        w = Wd / 2 * (1 - abs(2 * t - 1) ** 2.6) ** 0.55 if 0 < t < 1 else 0.03
        sh = 0.75 + 0.35 * (2 * t - 1) ** 2
        rows.append([bm.verts.new((x, s * w * k, z)) for s, k, z in ((-1, 1.0, sh), (-1, 0.92, 0.25), (-1, 0.6, -0.15), (1, 0.6, -0.15), (1, 0.92, 0.25), (1, 1.0, sh))])
    for a, b in zip(rows, rows[1:]):
        for j in range(5):
            bm.faces.new((a[j], b[j], b[j + 1], a[j + 1]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    h = lib.obj_from_bm(bm, 'hull', M[hull])
    sol = h.modifiers.new('sol', 'SOLIDIFY')
    sol.thickness = 0.07
    p = [h, box('deck', (L * 0.84, Wd * 0.86, 0.06), (0, 0, 0.62), M['deck_wood'], smooth=False),
         box('cabin', (L * 0.42, Wd * 0.68, 0.95), (-L * 0.08, 0, 1.1), M['white_paint'], bevel=0.05),
         box('cabin_roof', (L * 0.46, Wd * 0.76, 0.09), (-L * 0.08, 0, 1.62), M[hull], bevel=0.03)]
    for s in (-1, 1):
        for k in range(3):
            p.append(box('port', (0.5, 0.05, 0.42), (-L * 0.08 + (k - 1) * L * 0.13, s * Wd * 0.342, 1.18), M['bulb'], smooth=False))
        for i in range(0, N):
            t0, t1 = i / N, (i + 1) / N
            f = lambda t: V(((t - 0.5) * L, s * (Wd / 2 * max(0.0, 1 - abs(2 * t - 1) ** 2.6) ** 0.55 + 0.03), 0.75 + 0.35 * (2 * t - 1) ** 2))
            p.append(tube('strake', f(t0), f(t1), 0.055, M['white_paint'], seg=6))
        p.append(torus('fender', 0.2, 0.08, (L * 0.2, s * (Wd / 2 + 0.08), 0.45), M['rubber'], rot=(math.pi / 2, 0, 0), segU=16, segV=8))
    p.append(cyl('pipe', 0.1, 0.8, (-L * 0.2, 0.3, 2.0), M['iron'], seg=10))
    p.append(tube('mast', (L * 0.2, 0, 0.6), (L * 0.2, 0, 4.3), 0.06, M['wood_light'], seg=8))
    if lights:
        for a, b in (((L * 0.2, 0, 4.25), (L * 0.49, 0, 1.15)), ((L * 0.2, 0, 4.25), (-L * 0.49, 0, 1.15))):
            p.append(tube('stay', a, b, 0.012, M['iron'], seg=4))
            p += [bulb(q, 0.06) for q in along([a, b], 0.42)]
    return snowed(p, name, 0.1)


def koek_en_zopie():
    """The hot pea soup stall on the ice: a timber hut with a counter, copper pans, a menu, skates on the wall."""
    p = [box('floor', (4.6, 2.9, 0.14), (0, 0, 0.07), M['deck_wood'], smooth=False), box('back', (4.4, 0.1, 2.6), (0, 1.3, 1.4), M['wood'], smooth=False)]
    for i in range(12):
        p.append(box('plank', (0.34, 0.05, 2.6), (-2.02 + i * 0.367, 1.36, 1.4), M['wood_light' if i % 2 else 'wood'], smooth=False))
    for s in (-1, 1):
        p.append(box('side', (0.1, 2.6, 2.6), (s * 2.2, 0, 1.4), M['wood'], smooth=False))
        p.append(box('post', (0.16, 0.16, 2.7), (s * 2.2, -1.3, 1.4), M['wood_light'], smooth=False))
        p.append(box('roof', (2.75, 3.6, 0.1), (s * 1.18, -0.1, 3.12), M['wood_light'], rot=(0, s * 0.42, 0), smooth=False))
        p.append(extrude_profile('gablet', [(-2.25, 0), (2.25, 0), (0, 0.98)], 0.06, M['wood']))
        p[-1].location = (0, s * 1.33, 2.68)
    p.append(box('counter', (4.3, 0.6, 0.08), (0, -1.25, 1.12), M['wood_light'], bevel=0.02))
    for i in range(13):
        p.append(box('front', (0.32, 0.05, 1.0), (-2.0 + i * 0.334, -1.3, 0.62), M['fab_red' if i % 2 else 'white'], smooth=False))
    for x, c in ((-1.4, 'soup'), (-0.7, 'soup')):   # pans on the counter
        p.append(cyl('pan', 0.26, 0.34, (x, -1.2, 1.33), M['copper_pan'], seg=20))
        p.append(torus('pan_rim', 0.26, 0.018, (x, -1.2, 1.5), M['copper_pan'], segU=20, segV=6))
        p.append(cyl('soup', 0.24, 0.02, (x, -1.2, 1.46), M[c], seg=20))
        p.append(tube('ladle', (x + 0.05, -1.2, 1.46), (x + 0.28, -1.25, 1.85), 0.013, M['chrome'], seg=5))
    for i in range(6):
        p.append(cyl('mug', 0.055, 0.12, (0.05 + i * 0.17, -1.3 + 0.1 * (i % 2), 1.22), M['white' if i % 2 else 'fab_orange'], seg=10))
    for i in range(4):
        p.append(box('koek', (0.3, 0.16, 0.09), (1.35 + 0.17 * (i % 2), -1.2 + 0.05 * i, 1.2 + 0.09 * (i // 2)), M['wood'], bevel=0.02))
    p.append(box('sign', (3.9, 0.1, 0.62), (0, -1.55, 2.95), M['fab_red'], bevel=0.03))
    p.append(text_mesh('signtext', 'KOEK & ZOPIE', 0.42, (0, -1.63, 2.93), mat=M['white'], extrude=0.02))
    p.append(box('board', (0.75, 0.05, 1.0), (2.75, -1.5, 0.75), M['sign_black'], rot=(-0.15, 0, -0.2), smooth=False))
    for i, t in enumerate(('SNERT 3,-', 'CHOCO 2,-', 'IJS 1,-')):
        p.append(text_mesh('menu', t, 0.13, (2.75 + 0.01 * i, -1.56 - 0.0 + 0.03 * i - 0.02, 1.05 - i * 0.24), rot=(math.pi / 2 - 0.15, 0, -0.2), mat=M['white'], extrude=0.008))
    for q in along([(-2.45, -1.75, 2.45), (0, -1.9, 3.62), (2.45, -1.75, 2.45)], 0.3):
        p.append(bulb(q, 0.055))
    p.append(box('glow', (4.0, 0.06, 0.12), (0, 1.1, 2.55), M['bulb'], smooth=False))
    p.append(cyl('stovepipe', 0.11, 1.3, (1.3, 0.6, 3.6), M['iron'], seg=10))
    for i in range(4):   # skates hanging on the side wall
        p.append(box('skate', (0.05, 0.3, 0.12), (2.29, -0.7 + i * 0.42, 1.7), M['wood_light'], bevel=0.02))
        p.append(box('blade', (0.012, 0.42, 0.05), (2.29, -0.7 + i * 0.42, 1.6), M['chrome'], smooth=False))
    return snowed(p, 'KoekEnZopie', 0.14)


def banner(y=30.0):
    """The banner on the drawbridge: IT GIET OAN!, the words every skater waits for."""
    f = y - 2.3
    p = [box('banner', (8.6, 0.1, 1.55), (0, f, 6.35), M['fab_blue'], bevel=0.03),
         box('banner_t', (8.7, 0.13, 0.1), (0, f, 7.13), M['white'], smooth=False), box('banner_b', (8.7, 0.13, 0.1), (0, f, 5.57), M['white'], smooth=False)]
    p.append(text_mesh('giet', 'IT GIET OAN!', 1.0, (0, f - 0.08, 6.55), mat=M['white'], extrude=0.03))
    p.append(text_mesh('sub', 'DE ELFBIKETOCHT', 0.36, (0, f - 0.08, 5.87), mat=M['fab_yellow'], extrude=0.02))
    for sx in (-3.75, 3.75):   # red pompeblêden, the hearts of the Frisian flag
        pts = []
        for i in range(24):
            a = i * math.tau / 24
            pts.append((0.3 * math.sin(a) ** 3, 0.28 * (13 * math.cos(a) - 5 * math.cos(2 * a) - 2 * math.cos(3 * a) - math.cos(4 * a)) / 16))
        h = _extrude('pomp', pts, 0.05, M['fab_red'])
        h.location = (sx, f - 0.08, 6.4)
        p.append(h)
        p.append(tube('rope', (sx, f, 7.1), (sx, y - 1.75, 8.6), 0.02, M['iron'], seg=4))
    p += [bulb(q, 0.065) for q in along([(-4.35, f - 0.08, 7.25), (4.35, f - 0.08, 7.25)], 0.36) + along([(-4.35, f - 0.08, 5.45), (4.35, f - 0.08, 5.45)], 0.36)]
    return join(p, 'FinishBanner')


def ice_sculpture():
    """The centrepiece: a fatbike carved from ice, doing a wheelie on a block, with a plaque."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, 'assets', 'models', 'riders.glb'))
    new = [o for o in bpy.data.objects if o not in before]
    bike = next(o for o in new if o.name.split('.')[0] == 'Bike')
    bpy.context.view_layer.update()
    inv = bike.matrix_world.inverted()
    parts = []
    for o in [bike] + list(bike.children_recursive):
        if o.type != 'MESH' or 'Basket' in o.name:
            continue
        me = o.data.copy()
        me.transform(inv @ o.matrix_world)
        me.materials.clear()
        me.materials.append(M['ice_block'])
        me.polygons.foreach_set('material_index', [0] * len(me.polygons))
        for l in list(me.color_attributes):
            me.color_attributes.remove(l)
        parts.append(lib.link(bpy.data.objects.new('icebike', me)))
    b = join(parts, 'icebike')
    tris = sum(len(pl.vertices) - 2 for pl in b.data.polygons)
    if tris > 14000:
        dm = b.modifiers.new('dec', 'DECIMATE')
        dm.ratio = 14000 / tris
        lib.bake(b)
        if not b.data.materials:
            b.data.materials.append(M['ice_block'])
        b.data.materials[0] = M['ice_block']
    for o in new:
        bpy.data.objects.remove(o, do_unlink=True)
    lib.transform_mesh(b, Matrix.Translation((-0.55, 0, 1.12)) @ Matrix.Rotation(-0.62, 4, 'Y') @ Matrix.Translation((0.35, 0, 0)) @ Matrix.Scale(1.7, 4))
    p = [b, box('block', (2.6, 1.5, 0.95), (0, 0, 0.47), M['ice_block'], bevel=0.09), box('block2', (3.2, 2.1, 0.4), (0, 0, 0.2), M['ice_block'], bevel=0.08),
         cyl('foot', 2.5, 0.16, (0, 0, 0.06), M['snow'], seg=24, r2=2.1)]
    r = random.Random(2)
    for i in range(16):
        a = i * math.tau / 16 + r.uniform(-0.1, 0.1)
        p.append(sphere('foot_l', 1.0, (math.cos(a) * 2.1, math.sin(a) * 2.1, 0.02), M['snow'], scale=(r.uniform(0.3, 0.6), r.uniform(0.3, 0.6), r.uniform(0.15, 0.3)), seg=10, rings=6))
    p.append(box('plaque', (1.7, 0.05, 0.5), (0, -0.79, 0.55), M['gold'], bevel=0.02))
    p.append(text_mesh('plaque_t', 'VOOR DE VERLOREN HELM', 0.12, (0, -0.83, 0.55), mat=M['coal'], extrude=0.006))
    return join(p, 'IceSculpture')


def snow_bump():
    """A kicker of packed snow: riders take off on either side."""
    prof = [(-2.6, 0), (-0.75, 0.82), (-0.35, 0.9), (0.35, 0.9), (0.75, 0.82), (2.6, 0)]
    o = _extrude('bump', prof, 3.4, M['snow'])
    p = [o]
    r = random.Random(8)
    for s in (-1, 1):
        for i in range(6):
            p.append(sphere('bump_l', 1.0, (-2 + i * 0.8, s * 1.75, 0), M['snow'], scale=(0.6, 0.4, 0.25 + 0.55 * (1 - abs(i - 2.5) / 2.5)), seg=10, rings=6))
        for x in (-0.9, 0.9):
            p.append(tube('flagpole', (x, s * 1.75, 0), (x, s * 1.75, 1.9), 0.025, M['fab_orange'], seg=6))
            p.append(extrude_profile('pennant', [(0, 0), (0.45, -0.13), (0, -0.28)], 0.015, M['fab_orange']))
            p[-1].location = (x, s * 1.75, 1.88)
    return join(p, 'SnowBump')


def gift(r):
    s = r.uniform(0.28, 0.6)
    h = s * r.uniform(0.6, 1.1)
    c, b = r.choice([('fab_red', 'gold'), ('fab_blue', 'white'), ('fab_green', 'fab_red'), ('fab_orange', 'white'), ('white', 'fab_red')])
    return [box('gift', (s, s, h), (0, 0, h / 2), M[c], bevel=0.02), box('rib', (s + 0.02, 0.07, h + 0.02), (0, 0, h / 2), M[b], smooth=False),
            box('rib', (0.07, s + 0.02, h + 0.02), (0, 0, h / 2), M[b], smooth=False),
            sphere('bow', 0.09, (0.07, 0, h + 0.05), M[b], scale=(1.3, 0.7, 0.8), seg=10, rings=5), sphere('bow', 0.09, (-0.07, 0, h + 0.05), M[b], scale=(1.3, 0.7, 0.8), seg=10, rings=5)]


def tree_barge():
    """The flat barge the Christmas tree stands on, frozen into the basin, heaped with presents."""
    r = random.Random(6)
    p = [box('barge', (7.6, 5.4, 0.75), (0, 0, 0.3), M['hull_red'], bevel=0.12), box('barge_deck', (7.2, 5.0, 0.08), (0, 0, 0.7), M['deck_wood'], smooth=False),
         cyl('tub', 1.0, 0.8, (0, 0, 1.1), M['wood'], seg=16, r2=1.12), torus('tub_ring', 1.08, 0.035, (0, 0, 1.3), M['iron'], segU=24, segV=6)]
    for i in range(20):
        a = i * math.tau / 20 + r.uniform(-0.1, 0.1)
        rr = r.uniform(1.5, 2.3)
        for g in gift(r):
            c = V((math.cos(a) * rr * 1.25, math.sin(a) * rr, 0.74))
            g.location = g.location + c if False else (V(g.location) + c)
            p.append(g)
    p += [bulb(q, 0.07, m) for q, m in zip(along([(-3.85, -2.75, 0.6), (3.85, -2.75, 0.6), (3.85, 2.75, 0.6), (-3.85, 2.75, 0.6), (-3.85, -2.75, 0.6)], 0.5),
                                            ['bulb', 'bulb_r', 'bulb', 'bulb_g'] * 14)]
    return snowed(p, 'TreeBarge', 0.08)


def fence(L=3.0):
    p = [tube('top', (-L / 2, 0, 1.05), (L / 2, 0, 1.05), 0.025, M['chrome'], seg=6), tube('bot', (-L / 2, 0, 0.2), (L / 2, 0, 0.2), 0.02, M['chrome'], seg=6)]
    for i in range(11):
        x = -L / 2 + L * i / 10
        p.append(tube('bar', (x, 0, 0.0 if i in (0, 10) else 0.2), (x, 0, 1.05), 0.014 if i not in (0, 10) else 0.025, M['chrome'], seg=5))
    return join(p, 'CrowdFence')


def string_lights(a, b, sag, name='StringLights'):
    a, b = V(a), V(b)
    pt = lambda t: a.lerp(b, t) - V((0, 0, sag * 4 * t * (1 - t)))
    p = [tube('cable', pt(i / 20), pt((i + 1) / 20), 0.012, M['iron'], seg=4) for i in range(20)]
    n = int((b - a).length / 0.75)
    cols = ['bulb', 'bulb', 'bulb_r', 'bulb', 'bulb', 'bulb_g', 'bulb', 'bulb', 'bulb_b']
    p += [sphere('b', 0.085, pt((k + 0.5) / n) - V((0, 0, 0.1)), M[cols[k % len(cols)]], seg=6, rings=4) for k in range(n)]
    return join(p, name)


# ================================================================ assembly

def build():
    lib.reset_scene()
    make_materials()
    sq.BUILDINGS.clear()
    sq.SIDEWALKS.clear()
    sq.rng.seed(77)
    root = lib.empty('Square')
    G = {k: lib.empty(k, parent=root) for k in ('Ground', 'Buildings', 'Props', 'Markers')}
    add = lambda o, g='Props': (lib.set_parent(o, G[g]), o)[1]

    # --- ground
    ice = add(ice_surface(), 'Ground')
    walls = quay_walls()
    lib.box_uv(walls, 2.0)
    add(walls, 'Ground')
    snow = [snow_ground('sg', -76, -34, 76, -9.7), snow_ground('sg', -76, -9.7, -26.4, -3.4), snow_ground('sg', 26.4, -9.7, 76, -3.4),
            snow_ground('sg', -76, 9.4, -26.4, 28), snow_ground('sg', 26.4, 9.4, 76, 28), snow_ground('sg', -76, 24.4, -8.4, 40, step=1.1), snow_ground('sg', 8.4, 24.4, 76, 40, step=1.1),
            snow_ground('sg', -20, 40, -8.4, 86, step=1.1), snow_ground('sg', 8.4, 40, 20, 86, step=1.1), snow_ground('sg', -70, 86, 70, 130, step=3.0, amp=0.5)]
    add(join(snow, 'Ground_Snow'), 'Ground')
    add(snow_drifts(), 'Ground')

    # --- canal houses on every quay
    D = 9.0
    row((-28.6, 27.6), (-11.0, 27.6), (0, -1), D, floors=(3, 4), prefix='Noord')
    row((11.0, 27.6), (28.6, 27.6), (0, -1), D, floors=(3, 4), prefix='Noord')
    row((-11.0, 37.5), (-11.0, 82), (1, 0), D, floors=(3, 4), shop_chance=0.25, prefix='Gracht')
    row((11.0, 37.5), (11.0, 82), (-1, 0), D, floors=(3, 4), shop_chance=0.25, prefix='Gracht')
    row((-29.2, 12.2), (-29.2, 27.6), (1, 0), D, floors=(2, 4), prefix='West')
    row((29.2, 12.2), (29.2, 27.6), (-1, 0), D, floors=(2, 4), prefix='Oost')
    row((-38.4, 12.2), (-76, 12.2), (0, -1), D, floors=(2, 4), shop_chance=0.2, prefix='WestG')
    row((38.4, 12.2), (76, 12.2), (0, -1), D, floors=(2, 4), shop_chance=0.2, prefix='OostG')
    row((-29.2, -6.2), (-76, -6.2), (0, 1), D, floors=(2, 4), shop_chance=0.2, prefix='WestG')
    row((29.2, -6.2), (76, -6.2), (0, 1), D, floors=(2, 4), shop_chance=0.2, prefix='OostG')
    row((-76, -6.2), (-76, 12.2), (1, 0), D, floors=(3, 4), shop_chance=0.0, prefix='Cap')
    row((76, -6.2), (76, 12.2), (-1, 0), D, floors=(3, 4), shop_chance=0.0, prefix='Cap')
    row((-28, -17.5), (28, -17.5), (0, 1), D, floors=(2, 4), shop_chance=0.8, prefix='Zuid')
    for o in sq.BUILDINGS:
        add(o, 'Buildings')
    ch = sq.church()
    ch.location = (ch.location.x * 0 + 27, 62, Q)
    add(ch, 'Buildings')

    mill, sails, hub = windmill()
    mill.location = (*MILL_AT, Q)
    sails.location = V((*MILL_AT, Q)) + hub
    sails.rotation_euler = (0, 0.4, 0)
    lib.box_uv(mill, 2.0)
    add(mill, 'Buildings'); add(sails, 'Buildings')
    br = bridge()
    lib.box_uv(br, 2.0)
    add(br, 'Buildings')

    # --- on the ice
    add(banner())
    sc = ice_sculpture(); sc.location = (0, 3, 0); sc.rotation_euler = (0, 0, 0.35); add(sc)
    barge = tree_barge(); barge.location = (*TREE_AT, 0); barge.rotation_euler = (0, 0, 0.18); add(barge)
    xt = christmas_tree(); xt.location = (*TREE_AT, 1.35); add(xt)
    st = koek_en_zopie(); st.location = (*STALL_AT, 0); st.rotation_euler = (0, 0, 0.62); add(st)
    templates = []

    def T(o):
        templates.append(o)
        return o
    P = lambda src, name, loc, rz=0.0, s=1.0: add(instance(src, name, loc, rz, s))
    bump = T(snow_bump())
    P(bump, 'SnowBump_W', (-16.2, 2.4, 0), 0.0); P(bump, 'SnowBump_E', (16.4, 2.8, 0), 0.0)
    for name, hull, x, y, rz, L in (('BoatA', 'hull_green', -23.6, -6.6, 1.5, 6.0), ('BoatB', 'hull_blue', 24.0, 18.0, 1.62, 7.5), ('BoatC', 'hull_red', -6.3, 46, 1.57, 8.0),
                                    ('BoatD', 'hull_green', 6.3, 60, 1.57, 8.0), ('BoatE', 'hull_blue', 40, 7.3, 0.03, 8.0), ('BoatF', 'hull_red', -44, 7.4, 3.1, 8.0)):
        b = boat(name, hull, L); b.location = (x, y, 0.02); b.rotation_euler = (0.03, 0, rz); add(b)

    # --- quays: trees, lamps, benches, parked bikes, people
    trees = [T(bare_tree(3)), T(bare_tree(11)), T(bare_tree(19, 6.5))]
    for i, (x, y) in enumerate(((-22, 25.6), (-14.5, 25.7), (14.0, 25.7), (22.5, 25.6), (-27.6, 13.5), (27.7, 13.0), (-27.7, 20.5), (27.7, 21.0), (-9.4, 41), (9.4, 44), (-9.4, 53), (9.4, 57),
                                (-9.4, 66), (9.4, 71), (-14, -13.8), (13.5, -13.6), (-40, 10.6), (-52, 10.6), (40, 10.6), (53, 10.6), (-46, -4.7), (47, -4.7))):
        P(trees[i % 3], f'WTree_{i}', (x, y, Q), rng.uniform(0, 6.28), rng.uniform(0.85, 1.1))
    lamp = T(prop_lamp_winter())
    for i, (x, y) in enumerate(((-18.3, 25.0), (18.3, 25.0), (-9.0, 25.0), (9.0, 25.0), (-27.0, 9.9), (27.0, 9.9), (-26.9, -4.2), (26.9, -4.2), (-9.0, 48), (9.0, 50), (-9.0, 62), (9.0, 65), (-9.0, 76),
                                (9.0, 78), (-8.5, -10.6), (9.0, -10.6), (-20, -10.6), (20, -10.6), (-38, 9.9), (-56, 9.9), (38, 9.9), (56, 9.9), (-38, -4), (38, -4), (-56, -4), (56, -4))):
        P(lamp, f'WLamp_{i}', (x, y, Q))
    bench = T(snowed([sq.prop_bench()], 'WBench', 0.08))
    for x, y, rz in ((-11.8, 25.8, 0), (11.9, 25.8, 0), (-27.7, 17, math.pi / 2), (27.7, 17, -math.pi / 2)):
        P(bench, 'WBench_i', (x, y, Q), rz)
    bikes = [T(snowed([sq.prop_omafiets(f)], f'WBike_{f}', 0.045, min_nz=0.3)) for f in ('bike_black', 'bike_green', 'bike_red')]
    for i in range(15):
        P(bikes[i % 3], 'WBike_i', (-26 + i * 0.75 if i < 7 else 13 + (i - 7) * 0.7, 26.6, Q), math.pi / 2 + rng.uniform(-0.15, 0.15))
    for i in range(8):
        P(bikes[i % 3], 'WBike_i', (-6.5 - i * 0.65, -11.0, Q), math.pi / 2 + rng.uniform(-0.12, 0.12))
    snowmen = [T(snowman(k)) for k in (1, 2, 3)]
    for i, (x, y, z) in enumerate(((-9.5, 14.5, 0), (10.4, 11.0, 0), (-21.5, 3.6 + 4.6, 0), (21.8, -5.8, 0), (-12.6, -5.6, 0), (12.6, -6.2, 0), (-6.4, 21.8, 0), (6.6, 21.6, 0), (-24.6, 25.4, Q), (20.4, 25.0, Q))):
        P(snowmen[i % 3], f'Snowman_{i}', (x, y, z), math.atan2(-11.55 - y, -x) + rng.uniform(-0.3, 0.3), rng.uniform(0.9, 1.15))
    fen = T(fence())
    for x in (-21, -17.9, -14.8, 12.0, 15.1, 18.2, 21.3):
        P(fen, 'CrowdFence_i', (x, 24.75, Q))
    for s in (-1, 1):
        for y in (12.2, 15.3, 18.4, 21.5):
            P(fen, 'CrowdFence_i', (s * 26.7, y, Q), math.pi / 2)
    om.GUEST_POSES = [('Stand', 10), ('Shout', 18), ('Shout', 24), ('Stand', 40), ('Shout', 30)]
    om.GUEST_TOPS = ['#ff7a00', '#ff8c1a', '#c8302a', '#2b5a8c', '#ff7a00', '#e9e9ec', '#2d6a45', '#f4cf3a', '#7a5cff']
    fans = om.make_guests(12, 1700)
    for g in fans:
        T(g)
    k = 0
    for x in [-22.2 + i * 1.05 for i in range(9)] + [11.0 + i * 1.05 for i in range(11)]:
        P(fans[k % 12], f'Fan_{k:02d}', (x + rng.uniform(-0.2, 0.2), 25.4 + rng.uniform(-0.1, 0.5), Q - 0.17), -math.pi / 2 + rng.uniform(-0.4, 0.4), rng.uniform(0.92, 1.06)); k += 1
    for s in (-1, 1):
        for y in [11.6 + i * 1.15 for i in range(9)]:
            P(fans[k % 12], f'Fan_{k:02d}', (s * (27.3 + rng.uniform(0, 0.4)), y, Q - 0.17), (0 if s < 0 else math.pi) + rng.uniform(-0.4, 0.4), rng.uniform(0.92, 1.06)); k += 1
    P(fans[3], f'Fan_{k:02d}', (STALL_AT[0] + 0.1, STALL_AT[1] + 0.3, 0.14 - 0.17), -math.pi / 2 + 0.62)

    # --- your terrace on the south quay
    table, chair = sq.prop_table(), sq.prop_chair()
    par = sq.prop_parasol('fab_red')
    for t in (table, chair, par):
        T(t)
    ts, cs = T(snowed([sq.prop_table()], 'WTable', 0.06)), T(snowed([sq.prop_chair()], 'WChair', 0.05))
    for x in (-5.4, -3.4, 3.2, 5.2):
        P(ts, 'WTable_i', (x, -11.1, Q))
        for s in (-1, 1):
            P(cs, 'WChair_i', (x + s * 0.6, -11.1 + rng.uniform(-0.1, 0.1), Q), 0 if s < 0 else math.pi)
    small = T(sq.prop_table(0.23, 'PlayerTableMesh'))
    P(small, 'Player_Table', (-0.38, -11.0, Q)); P(chair, 'Player_Chair', (0, -11.55, Q), math.pi / 2)
    P(par, 'Player_Parasol', (-1.5, -11.9, Q)); P(par, 'Parasol_2', (4.2, -11.7, Q), 0.4)

    # --- strings of light across the basin
    z = Q + 6.3
    masts = [(-25.4, 9.8), (25.4, 9.8), (-25.4, -4.0), (25.4, -4.0), (-8.8, 24.9), (8.8, 24.9)]
    for i, (x, y) in enumerate(masts):
        add(join([tube('mast', (x, y, Q - 0.1), (x, y, z + 0.2), 0.07, M['iron'], r2=0.05, seg=8), sphere('ball', 0.13, (x, y, z + 0.25), M['star'], seg=10, rings=6)], f'LightMast_{i}'))
    for i, (a, b, sag) in enumerate((((-25.4, 9.8), (-8.8, 24.9), 1.6), ((25.4, 9.8), (8.8, 24.9), 1.6), ((-8.8, 24.9), (8.8, 24.9), 1.0), ((-25.4, -4.0), (-25.4, 9.8), 0.9), ((25.4, -4.0), (25.4, 9.8), 0.9),
                                     ((-25.4, 9.8), (25.4, 9.8), 1.5))):
        add(string_lights((*a, z), (*b, z), sag, f'StringLights_{i}'))
    for i, y in enumerate((42, 52, 62, 72)):
        add(string_lights((-10.9, y, Q + 7), (10.9, y + 2, Q + 7), 1.3, f'StringLights_N{i}'))
    for i, x in enumerate((-36, -46, -57, 36, 46, 57)):
        add(string_lights((x, -6.1, Q + 6.5), (x + 1, 12.1, Q + 6.5), 1.2, f'StringLights_S{i}'))

    # --- snow on everything that has open sky above it
    bpy.context.view_layer.update()
    blds = [o for o in root.children_recursive if o.type == 'MESH' and o.parent == G['Buildings'] and not o.name.startswith('Mill_')]
    tree = occluder_tree(blds)
    ns = 0
    for o in blds:
        s = snow_cap(o, tree, 0.17 if o.name != 'Bridge' else 0.1, patchy=0.33, min_nz=0.3)
        if s:
            add(s, 'Buildings'); ns += len(s.data.polygons)
    w = snow_cap(walls, occluder_tree([walls]), 0.09)
    if w:
        add(w, 'Ground')
    fa = bpy.data.objects['FinishBanner']
    w = snow_cap(fa, occluder_tree([fa]), 0.1)
    if w:
        add(w)
    print(f'[winter] snow polys on buildings: {ns}')
    for t in templates:
        t.location = (0, 0, -100)

    # --- markers
    mk = {'PlayerEye': (0, -11.55, Q + 1.2), 'Square_Center': (0, 3, 0), 'Smoke_Stall': (STALL_AT[0] + 0.7, STALL_AT[1] + 1.25, 4.3)}
    r = random.Random(12)
    for i, o in enumerate([b for b in sq.BUILDINGS if r.random() < 0.3][:10]):
        top = max((o.matrix_world @ V(c)).z for c in o.bound_box)
        c = sum((o.matrix_world @ V(c) for c in o.bound_box), V()) / 8
        mk[f'Smoke_{i}'] = (c.x, c.y, top + 0.1)
    for name, loc in mk.items():
        lib.empty(name, loc, parent=G['Markers'])
    return root, templates


SHOTS = {
    '01_view': ((0, -11.55, Q + 1.2), (0, 6, 2.0), 20),
    '02_left': ((0, -11.55, Q + 1.2), (-12, 0, 2.2), 20),
    '03_right': ((0, -11.55, Q + 1.2), (12, 0, 2.6), 20),
    '04_over': ((0, -34, 30), (0, 16, 0), 24),
    '05_bridge': ((3, 12, 1.7), (-1, 40, 6), 26),
    '06_tree': ((6, 3, 1.7), (17, 15.5, 6), 24),
    '07_stall': ((-9, 4, 1.7), (-17.5, 13.5, 1.8), 32),
}


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    root, templates = build()
    if '--no-ao' not in argv:
        import bake_ao
        bake_ao.SKIP = bake_ao.SKIP + ('StringLights', 'Snowman', 'Fan_', 'Mill_Sails', 'ChristmasTree', 'IceSculpture', 'LightMast')
        bake_ao.bake(root, 'winter', os.path.join(ROOT, 'assets', 'textures'), (-76.0, -34.0, 152.0, 164.0), templates,
                     ground_prefix=('Ice_',), size=4096, ground_size=2048, samples=40, bld_chunks=1, join=True)
    objs = [root] + list(root.children_recursive)
    print(f'[winter] objects: {len(objs)}, triangles: {lib.tri_count([o for o in objs if o.type == "MESH"])}')
    out = os.path.join(ROOT, 'assets', 'models', 'winter.glb')
    if '--no-export' not in argv:
        lib.export_glb(out, objs)
        print(f'[winter] exported {out} ({os.path.getsize(out) / 1e6:.1f} MB)')
    for t in templates:
        t.hide_render = True
    if '--no-render' in argv:
        return
    scene = bpy.context.scene
    lib.preview_stage(scene, size=(1280, 720))
    bpy.data.objects['PreviewGround'].hide_render = True
    bpy.data.objects['Fill'].hide_render = True
    bg = next(n for n in scene.world.node_tree.nodes if n.type == 'BACKGROUND')
    bg.inputs['Color'].default_value = (*lib.hex_rgb('#6f86c8'), 1)
    bg.inputs['Strength'].default_value = 0.5
    sun = bpy.data.objects['Sun']
    sun.data.color = lib.hex_rgb('#ffb08a')
    sun.data.energy = 1.2
    rdir = os.path.join(ROOT, 'renders', 'winter')
    os.makedirs(rdir, exist_ok=True)
    want = next((a.split('=', 1)[1].split(',') for a in argv if a.startswith('--shots=')), list(SHOTS))
    for n in want:
        loc, tgt, lens = SHOTS[n]
        lib.render(scene, lib.camera('Cam_' + n, loc, tgt, lens), os.path.join(rdir, n + '.png'))


if __name__ == '__main__':
    main()
