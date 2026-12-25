"""Build the Oude Markt in Enschede at dusk: the last square of the campaign and La Stoeris' home turf.

The layout is the real one: every building footprint comes from OpenStreetMap (blender/data/oudemarkt_osm.json,
(c) OpenStreetMap contributors, ODbL), turned into the game's shared frame. The player sits on a terrace on the
north side of the square (in front of the bars round Molly Malone) and looks south-south-east, like the photo
the user picked: the Grote Kerk's sandstone tower front-left with its nave running away to the left, the
Brandmonument ahead, the row of cafes with their awnings on the right, the Oude Markt running on south to the
green lantern of the Sint Jacobus. Fatbikes are banned here. Nobody cares.

Frame (metres, +Y = ahead, like every square): real point P (x east, y north, from the data file) maps to
X = (P - SEAT) . RIGHT,  Y = (P - SEAT) . AHEAD - 11.55, with the player at (0, -11.55) looking +Y.

Run:  Blender -b -P blender/build_oudemarkt.py [-- --no-ao] [--no-render] [--shots=a,b]
"""
import json
import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(__file__))
import lib  # noqa: E402
import textures  # noqa: E402
import build_square as sq  # noqa: E402
import build_dunant as dn  # noqa: E402
import build_interiors as interiors  # noqa: E402
from lib import box, capsule, cyl, ico, join, material, sphere, torus, tube, extrude_profile, instance  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
V = Vector
rng = random.Random(1862)   # the year Enschede burned down (the Brandmonument remembers it)
M = sq.M

DATA = json.load(open(os.path.join(os.path.dirname(__file__), 'data', 'oudemarkt_osm.json')))
SEAT_REAL = V((-44.0, 40.0))
LOOK = math.radians(165.0)               # compass bearing of "ahead": south-south-east
AHEAD = V((math.sin(LOOK), math.cos(LOOK)))
RIGHT = V((math.cos(LOOK), -math.sin(LOOK)))
EYE = V((0.0, -11.55, 1.2))


def G(p):
    """Real metres (x east, y north) -> game frame."""
    d = V((p[0], p[1])) - SEAT_REAL
    return V((d.dot(RIGHT), d.dot(AHEAD) - 11.55))


FONT_SIGN = os.path.join(ROOT, 'godot', 'assets', 'fonts', 'Bangers-Regular.ttf')
FONT_NEON = os.path.join(ROOT, 'godot', 'assets', 'fonts', 'Nunito.ttf')


# ================================================================ materials

def make_materials():
    textures.SPECS.update({
        # Bentheimer sandstone ashlar: big honey-grey blocks, some darkened by two centuries of weather
        'zandsteen': lambda r: textures.bricks(r, 2.4, 0.8, 0.4, 0.014,
                                               [textures.srgb(c) for c in ('#b9a882', '#c4b48f', '#a8977a', '#bcae8f', '#9c8d73',
                                                                            '#cbbd99', '#a79c86', '#8c806b', '#b3a07a')],
                                               textures.srgb('#cfc5ae'), var=0.1, bevel=0.08),
        # the tower: golden Bentheimer sandstone in rough, uneven courses; the nave: the greyer stone
        'zandsteen_geel': lambda r: textures.bricks(r, 2.4, 0.8, 0.4, 0.024,
                                                    [textures.srgb(c) for c in ('#b59a68', '#c2a873', '#a48a5b', '#b8a07a', '#93794e',
                                                                                 '#c9b285', '#a5926f', '#857048', '#ae9466', '#7e6d52')],
                                                    textures.srgb('#8f8268'), offset=0.37, var=0.16, bevel=0.25),
        'zandsteen_grijs': lambda r: textures.bricks(r, 2.4, 0.6, 0.3, 0.018,
                                                     [textures.srgb(c) for c in ('#8f8470', '#9a8d75', '#7f7562', '#a39780', '#857a66',
                                                                                  '#958a78', '#766d5c')],
                                                     textures.srgb('#8a826f'), offset=0.41, var=0.12, bevel=0.2),
        'leien': lambda r: textures.roof_tiles(r, [textures.srgb(c) for c in ('#3e434b', '#363a42', '#474c54', '#31353c')], cols=10, rows=14),
        # the cafe row's dark red-brown brick (photo 7)
        'brick_kater': lambda r: textures.bricks(r, 2.0, 0.2222, 0.0625, 0.011,
                                                 [textures.srgb(c) for c in ('#6a2e22', '#5c281e', '#743526', '#4f241b', '#66301f')],
                                                 textures.srgb('#8e8172')),
        # the Oude Markt's paving; the game replaces it with grey herringbone (KlinkersOudeMarkt in godot/scripts/world.gd)
        'klinkers_om': lambda r: textures.bricks(r, 2.0, 0.2, 0.1, 0.008,
                                                 [textures.srgb(c) for c in ('#6e3a2e', '#5e3328', '#7a4434', '#664038', '#583530', '#734a3e', '#5a3f3a')],
                                                 textures.srgb('#8d8273'), var=0.07, bevel=0.25, rotate=True),
    })
    textures.NORMAL_STRENGTH['leien'] = 6
    dn.make_materials()
    tx = textures.ensure(os.path.join(ROOT, 'assets', 'textures'))
    tex_dir = os.path.join(ROOT, 'assets', 'textures')
    t = lambda name, key, rough=0.85, ns=1.0: lib.tex_material(name, *tx[key], rough=rough, normal_strength=ns)
    neon = lambda name, col, s=3.2: material(name, col, rough=0.3, emission=col, strength=s)
    M.update({
        'zandsteen': t('Zandsteen', 'zandsteen', 0.9, 1.0),
        'zandsteen_geel': t('ZandsteenGeel', 'zandsteen_geel', 0.9, 1.4),
        'zandsteen_grijs': t('ZandsteenGrijs', 'zandsteen_grijs', 0.9, 1.3),
        'zandsteen_trim': material('ZandsteenTrim', '#c8b48c', rough=0.85),
        'zandsteen_dark': material('ZandsteenDark', '#8a7a60', rough=0.9),
        'monument_stone': material('MonumentStone', '#a88b7c', rough=0.85),
        'bronze_patina': material('BronzePatina', '#4a5444', rough=0.45, metal=0.7),
        'asphalt': material('Asphalt', '#3b3a3d', rough=0.9),
        'bikelane': material('BikeLaneRed', '#6a3a35', rough=0.9),
        'road_white': material('RoadWhite', '#e8e6df', rough=0.7),
        'grass_om': material('GrassOM', '#4f8a3a', rough=0.95),
        'brick_katerrood': t('BrickKater', 'brick_kater', 0.85, 1.0),
        'veranda_dark': material('VerandaDark', '#26221f', rough=0.5, metal=0.4),
        'flag_red_om': material('FlagRedOM', '#c7182a', rough=0.8, sheen=0.4),
        'beer': material('Beer', '#e8a42a', rough=0.1, emission='#c97a10', strength=0.4),
        'foam': material('BeerFoam', '#fbf5e6', rough=0.6),
        'globe': material('GlobeLamp', '#fff1cf', rough=0.2, emission='#ffd890', strength=4.0),
        'leien': t('Leien', 'leien', 0.5, 1.0),
        'slate_trim': material('LeiTrim', '#2b2f35', rough=0.4, metal=0.3),
        'klinkers_om': t('KlinkersOudeMarkt', 'klinkers_om', 0.85, 1.2),
        'goot': material('GootSteen', '#8f8c86', rough=0.85),
        'win_lit': sq.interior_material('WindowInteriorLit', os.path.join(tex_dir, 'window_interiors.png'), dim=0.42, glow=1.0),
        'shop_lit': sq.interior_material('ShopInteriorLit', os.path.join(tex_dir, 'shop_interiors.png'), dim=0.6, glow=1.6),
        'neon_pink': neon('NeonPink', '#ff4fc0'), 'neon_blue': neon('NeonBlue', '#3fc8ff'),
        'neon_green': neon('NeonGreen', '#4dff7c'), 'neon_yellow': neon('NeonYellow', '#ffd24a'),
        'neon_red': neon('NeonRed', '#ff3045'), 'neon_purple': neon('NeonPurple', '#b25cff'),
        'neon_orange': neon('NeonOrange', '#ff8a1f'), 'neon_white': neon('NeonWhite', '#fff1dc', 2.4),
        'bulb': material('StringBulb', '#ffe6b0', rough=0.3, emission='#ffcf80', strength=8.0),
        'heater_glow': material('HeaterGlow', '#ff7a30', rough=0.5, emission='#ff5a1a', strength=6.0),
        'clock_lit': material('ClockLit', '#fff6dc', rough=0.4, emission='#ffe9b8', strength=2.5),
        'chair_orange': material('ChairOrange', '#e2702a', rough=0.5),
        'chair_black': material('ChairBlack', '#232427', rough=0.5, metal=0.2),
        'table_wood': material('TableWood', '#8a6240', rough=0.7),
        'barrel': material('BarrelWood', '#7a5233', rough=0.75),
        'parasol_cream': material('ParasolCream', '#efe6d2', rough=0.85, sheen=0.4),
        'parasol_red': material('ParasolRed', '#b8262b', rough=0.85, sheen=0.4),
        'parasol_black': material('ParasolBlack', '#2a2a2c', rough=0.85, sheen=0.4),
        'ls_orange': material('StoerisOrange', '#ff6410', rough=0.45, coat=0.4),
        'ls_orange_glow': material('StoerisOrangeGlow', '#ff7a2a', rough=0.4, emission='#ff6a10', strength=4.0),
        'ls_dark': material('StoerisDark', '#262626', rough=0.4),
        'shutter_metal': material('RollerShutter', '#9ea1a6', rough=0.45, metal=0.6),
        'sign_disc': material('SignDiscWhite', '#f7f7f2', rough=0.4),
        'sign_red_ring': material('SignRedRing', '#d4202a', rough=0.4),
        'sign_black_glyph': material('SignGlyph', '#151515', rough=0.5),
        'pole_grey': material('PoleGrey', '#6f7377', rough=0.4, metal=0.6),
        'brick_dark': material('BrickDarkPaint', '#2d2f33', rough=0.6),
        'plaster_pink': material('PlasterPink', '#e9cfc6', rough=0.9),
        'plaster_grey': material('PlasterGreyOM', '#c9c5bd', rough=0.9),
        'plaster_ochre': material('PlasterOchre', '#e3c88f', rough=0.9),
        'wash_pink': _wash_mat('NeonWash_Pink', '#ff3fb4'), 'wash_purple': _wash_mat('NeonWash_Purple', '#9a4dff'),
        'wash_blue': _wash_mat('NeonWash_Blue', '#3f8cff'), 'wash_warm': _wash_mat('NeonWash_Warm', '#ffb060'),
        'wash_green': _wash_mat('NeonWash_Green', '#3fff9a'),
        'pool_warm': _wash_mat('LightPool_Warm', '#ffb35a'), 'pool_pink': _wash_mat('LightPool_Pink', '#ff4fc0'),
        'pool_orange': _wash_mat('LightPool_Orange', '#ff6a10'),
    })


def _wash_mat(name, col):
    """Fake light: a colour whose strength lives in the vertex colour's grey ('Col'). The game draws it additively
    (world.gd), so it brightens whatever is behind it: a facade washed by uplights, a pool under a lamp."""
    import crowdkit as ck
    m = material(name, col, rough=1.0, emission=col, strength=1.0)
    m['wash'] = True
    return ck.use_ao(m)


def _font(path):
    for f in bpy.data.fonts:
        if f.filepath == path:
            return f
    return bpy.data.fonts.load(path)


def text(name, body, size, loc, mat, font=FONT_SIGN, rot=(math.pi / 2, 0, 0), extrude=0.015, align='CENTER'):
    """lib.text_mesh with a font of our own (the HUD's OFL fonts: Bangers for signs, Nunito for neon)."""
    cu = bpy.data.curves.new(name, 'FONT')
    cu.body = body
    cu.size = size
    cu.extrude = extrude
    cu.align_x = align
    cu.align_y = 'CENTER'
    cu.font = _font(font)
    cu.resolution_u = 3   # glyph curves: a few segments are plenty at sign size (12 made every sign ~20k triangles)
    tmp = lib.link(bpy.data.objects.new(name + '_curve', cu))
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
    bpy.data.objects.remove(tmp)
    me.materials.clear()
    me.materials.append(mat)
    o = lib.link(bpy.data.objects.new(name, me))
    return lib.place(o, loc, rot)


def text_width(o):
    bpy.context.view_layer.update()
    xs = [v.co.x for v in o.data.vertices]
    return (max(xs) - min(xs)) if xs else 0.0


def fit_text(name, body, max_w, size, loc, mat, font=FONT_SIGN, extrude=0.015):
    o = text(name, body, size, loc, mat, font=font, extrude=extrude)
    w = text_width(o)
    if w > max_w:
        k = max_w / w
        o.scale = (k, k, k)
    return o


def grid_quad(name, w, h, center_x, y, z0, mat, alpha, nx=6, nz=4):
    """A vertical quad in the facade plane (facing -Y), subdivided, with vertex alpha = alpha(u, v) in 0..1."""
    bm = bmesh.new()
    col = bm.loops.layers.color.new('Col')
    verts = [[bm.verts.new((center_x - w / 2 + w * i / nx, y, z0 + h * j / nz)) for j in range(nz + 1)] for i in range(nx + 1)]
    for i in range(nx):
        for j in range(nz):
            f = bm.faces.new((verts[i][j], verts[i + 1][j], verts[i + 1][j + 1], verts[i][j + 1]))
            f.normal_update()
            if f.normal.y > 0:
                f.normal_flip()
            for loop in f.loops:
                u = (loop.vert.co.x - (center_x - w / 2)) / w
                v = (loop.vert.co.z - z0) / h
                a = max(0.0, min(1.0, alpha(u, v)))
                loop[col] = (a, a, a, 1.0)   # glTF drops the alpha: the strength rides in the grey
    return lib.obj_from_bm(bm, name, mat, smooth=False)


def ground_pool(name, c, r, mat, strength=0.8, seg=20, z=0.025, sx=1.0, sy=1.0):
    """A disc of fake light on the ground: bright in the middle, fading to nothing at the rim."""
    bm = bmesh.new()
    col = bm.loops.layers.color.new('Col')
    cv = bm.verts.new((c[0], c[1], z))
    ring = [bm.verts.new((c[0] + math.cos(2 * math.pi * i / seg) * r * sx, c[1] + math.sin(2 * math.pi * i / seg) * r * sy, z)) for i in range(seg)]
    mid = [bm.verts.new((c[0] + math.cos(2 * math.pi * i / seg) * r * sx * 0.45, c[1] + math.sin(2 * math.pi * i / seg) * r * sy * 0.45, z)) for i in range(seg)]
    for i in range(seg):
        j = (i + 1) % seg
        for vs, alphas in (((cv, mid[i], mid[j]), (1.0, 0.55, 0.55)), ((mid[i], ring[i], ring[j], mid[j]), (0.55, 0.0, 0.0, 0.55))):
            f = bm.faces.new(vs)
            f.normal_update()
            if f.normal.z < 0:
                f.normal_flip()
            amap = dict(zip(vs, alphas))
            for loop in f.loops:
                k = amap[loop.vert] * strength
                loop[col] = (k, k, k, 1.0)
    return lib.obj_from_bm(bm, name, mat, smooth=False)


# ================================================================ the OSM city

def _ccw(pts):
    a = sum(pts[i].x * pts[(i + 1) % len(pts)].y - pts[(i + 1) % len(pts)].x * pts[i].y for i in range(len(pts)))
    return pts if a > 0 else list(reversed(pts))


def _simplify(pts, tol=0.35):
    """Drop nearly collinear vertices (OSM splits long walls into many short pieces)."""
    out = list(pts)
    changed = True
    while changed and len(out) > 3:
        changed = False
        for i in range(len(out)):
            a, b, c = out[i - 1], out[i], out[(i + 1) % len(out)]
            ab, ac = b - a, c - a
            if ac.length < 1e-6:
                continue
            dist = abs(ab.x * ac.y - ab.y * ac.x) / ac.length
            if dist < tol and (b - a).dot(c - b) > 0:
                out.pop(i)
                changed = True
                break
    return out


# OSM outlines that reach over a lane the campaign walks down: keep the part on the side of `keep`
CUTS = {
    545168541: [((-0.3, -46.0), (3.2, -30.0), (10.0, -38.0))],   # the row's west tip covers the Oude Markt's south lane
}
# the ring boulevard between Wollahbi's park and the old town (OSM Noorderhagen), and the street into the square
NOORDERHAGEN = [(-75.0, -79.5), (-62.9, -82.6), (-44.2, -90.0), (-30.0, -94.6), (-17.8, -98.2), (-5.0, -100.9), (23.1, -104.4),
                (32.7, -104.9), (44.0, -103.3), (56.9, -99.5), (66.0, -94.5)]
BOLWERK = [(-17.8, -98.2), (-11.7, -73.5), (-5.6, -48.9), (-3.0, -40.0), (-1.0, -30.0), (-0.6, -20.0)]


def _clip_half(pts, a, b, keep):
    """Sutherland-Hodgman: the part of polygon pts on keep's side of the line a-b."""
    a, b, keep = V(a), V(b), V(keep)
    d = b - a
    side = lambda p: d.x * (p.y - a.y) - d.y * (p.x - a.x)
    sk = 1.0 if side(keep) > 0 else -1.0
    out = []
    for i in range(len(pts)):
        P, Q = pts[i], pts[(i + 1) % len(pts)]
        sp, sq_ = side(P) * sk, side(Q) * sk
        if sp >= 0:
            out.append(P)
        if (sp >= 0) != (sq_ >= 0):
            t = sp / (sp - sq_)
            out.append(P.lerp(Q, t))
    return out


def load_buildings():
    blds = []
    for b in DATA['buildings']:
        pts = _ccw(_simplify([G(q) for q in b['pts']]))
        for a_, b_, k_ in CUTS.get(b['id'], []):
            pts = _ccw(_simplify(_clip_half(pts, a_, b_, k_)))
        if len(pts) < 3:
            continue
        c = sum(pts, V((0, 0))) / len(pts)
        if not (-110 < c.x < 110 and -103 < c.y < 135):   # nothing south of the Noorderhagen: the campaign walks in there
            continue
        blds.append({'id': b['id'], 'osm': b, 'pts': pts, 'c': c, 'church': b.get('building') == 'church'})
    return blds


def edge_arrays(blds):
    a, b = [], []
    for bi, bd in enumerate(blds):
        P = bd['pts']
        for i in range(len(P)):
            a.append((P[i].x, P[i].y))
            b.append((P[(i + 1) % len(P)].x, P[(i + 1) % len(P)].y))
    return np.array(a), np.array(b)


def visible(EA, EB, p, q):
    """2D: does the segment p->q cross no building wall? (p, q: arrays)"""
    d = q - p
    e = EB - EA
    den = d[0] * e[:, 1] - d[1] * e[:, 0]
    with np.errstate(divide='ignore', invalid='ignore'):
        t = ((EA[:, 0] - p[0]) * e[:, 1] - (EA[:, 1] - p[1]) * e[:, 0]) / den
        u = ((EA[:, 0] - p[0]) * d[1] - (EA[:, 1] - p[1]) * d[0]) / den
    hit = (np.abs(den) > 1e-9) & (t > 0.001) & (t < 0.999) & (u > 0.0) & (u < 1.0)
    return not hit.any()


# where you can stand and look from: the seat, the square, the side streets and the walk in from the north
VANTAGE = [(0, -11.55), (0, 5), (8, 20), (-5, 28), (15, 2), (-18, 5), (5, 42), (2, 65), (4, 90), (20, -5), (40, -9),
           (-30, 10), (-55, 16), (-75, 20), (-1, -28), (-6, -45), (-10, -60), (-14, -75), (-45, 0), (25, 40),
           # the campaign's way in: the Noorderhagen boulevard and the Bolwerkstraat
           (-17.8, -106), (-45, -96), (-65, -88), (0, -108), (25, -110), (48, -108), (-15, -88), (-9, -62)]


def facade_edges(blds):
    EA, EB = edge_arrays(blds)
    vp = [np.array(v, float) for v in VANTAGE]
    for bd in blds:
        P = bd['pts']
        bd['fronts'] = []
        for i in range(len(P)):
            a, b = P[i], P[(i + 1) % len(P)]
            d = b - a
            L = d.length
            if L < 2.4:
                continue
            n = V((d.y, -d.x)) / L
            seen = 0
            for k in (0.25, 0.5, 0.75):
                q = a + d * k + n * 0.6
                qa = np.array((q.x, q.y))
                if any(np.hypot(*(qa - v)) < 140 and visible(EA, EB, v, qa) for v in vp):
                    seen += 1
            if seen >= 2:
                bd['fronts'].append((a, b, n))


# ================================================================ facades
# local frame like build_square.house: facade at y = 0 facing -Y, x in [0, w], z up. The walls themselves are the
# extruded footprint, so these are the parts in front of / on top of them.

GF, FH = 4.3, 3.15

NAMES = {  # OSM name -> (sign text, kind) ; the cafes get a nod, not their real name
    'Molly Malone': ('DOLLY MALONE', 'irish'), 'Jolly Jug': ('JOLLY MUG', 'bar'), 'De Muur': ('DE MUUR', 'snack'),
    'Pool-Lounge Cafe The Bridge': ('THE BRIDGE', 'bar'), 'Camel': ('CAMEL', 'bar'), 'Famly': ('FAMLY', 'bar'),
    'Concordia': ('CONCORDIA', 'culture'), 'Samsam': ('BAMBAM', 'cafe'), 'Aspen Valley': ('ASPEN VALLEI', 'cafe'),
    'Proeflokaal Enschede': ('PROEFLOKAAL', 'cafe'), 'De Buurvrouw': ('DE BUURVROUW', 'bar'),
    'De Kater': ('DE KATER', 'cafe'), 'Fabels': ('FABELS', 'cafe'), 'Bluff': ('BLUFF', 'bar'),
    'Bar Bistro Loev': ('BISTRO LOEF', 'cafe'), 'NOVI': ('NOVA', 'cafe'), 'Danel Optiek': ('OPTIEK', 'shop'),
    "'t Gat in de Markt": ("'T GAT IN DE MARKT", 'cafe'), 'Moeke': ('MOEKE', 'snack'), 'Geldmaat': ('GELDAUTOMAAT', 'shop'),
    'Crash Vinyl + Booze': ('CRASH', 'bar'), 'THE GRANT.': ('THE GRANT', 'cafe'), 'CopaCabana': ('COPA', 'bar'),
    'Friends Backstage': ('BACKSTAGE', 'bar'), 'Sage': ('SALIE', 'cafe'), 'Ji-Nos': ('JI-NOS', 'snack'),
    '71 Tattoo': ('TATTOO', 'shop'), 'La Stans': ('LA STANS', 'cafe'), 'Confetti': ('CONFETTI', 'shop'),
    'De Pimpelaar': ('DE PIMPELAAR', 'bar'), 'Blue Sakura': ('SAKURA', 'cafe'), 'De Beiaard': ('DE BEIAARD', 'cafe'),
    'Alphons Ariëns': (None, 'house'),
}
NEON_COLS = ['neon_pink', 'neon_blue', 'neon_green', 'neon_yellow', 'neon_purple', 'neon_red']
WASH_FOR = {'neon_pink': 'wash_pink', 'neon_purple': 'wash_purple', 'neon_blue': 'wash_blue', 'neon_green': 'wash_green',
            'neon_yellow': 'wash_warm', 'neon_red': 'wash_pink', 'neon_orange': 'wash_warm'}
WALLS_OM = ['brick_red', 'brick_red', 'brick_brown', 'brick_brown', 'brick_yellow', 'plaster_white', 'plaster_cream',
            'plaster_grey', 'plaster_white', 'stucco', 'plaster_pink', 'plaster_ochre']


def lit_window(xc, zc, ww, wh, frame, lit, shutters=None):
    p = sq.window(xc, zc, ww, wh, frame, shutters)
    if lit:
        p[0].data.materials[0] = M['win_lit']
    return p


def awning_parts(x0, x1, top, c1, c2, depth=1.6, ang=24):
    p = []
    a = math.radians(ang)
    aw = x1 - x0
    k = max(4, int(aw / 0.36))
    for i in range(k):
        x = x0 + aw * (i + 0.5) / k
        m = M[c1 if i % 2 == 0 else c2]
        p.append(box('awning', (aw / k + 0.002, depth, 0.03), (x, -depth / 2 * math.cos(a) - 0.1, top - depth / 2 * math.sin(a)), m, rot=(a, 0, 0), smooth=False))
        p.append(box('valance', (aw / k + 0.002, 0.02, 0.26), (x, -depth * math.cos(a) - 0.11, top - depth * math.sin(a) - 0.13), m, smooth=False))
    for s in (x0 + 0.1, x1 - 0.1):
        p.append(tube('awning_arm', (s, -0.1, top - 0.8), (s, -depth * math.cos(a) - 0.1, top - depth * math.sin(a)), 0.018, M['iron'], seg=6))
    return p


def cafe_front(w, spec):
    """A lit cafe or shop at street level: big windows with the warm room behind, the name on a fascia board,
    maybe an awning, a neon sign and lamps either side of the door."""
    p = []
    name, kind, frame = spec.get('sign'), spec['kind'], spec['pui']
    gf = GF
    p.append(box('pui', (w - 0.24, 0.12, gf - 0.3), (w / 2, -0.06, (gf - 0.3) / 2), M[frame], smooth=False))
    door_w = 1.15
    left_door = spec.get('door_left', rng.random() < 0.4)
    dx = 0.45 + door_w / 2 if left_door else w - 0.45 - door_w / 2
    gx0, gx1 = (dx + door_w / 2 + 0.25, w - 0.4) if left_door else (0.4, dx - door_w / 2 - 0.25)
    interior = {'cafe': 'EETCAFE', 'bar': 'BAR', 'irish': 'BAR', 'snack': 'SNACKBAR', 'culture': 'BOEKHANDEL',
                'shop': spec.get('shop_kind', 'BOETIEK'), 'bikes': 'FIETSEN'}.get(kind, 'EETCAFE')
    uv = interiors.shop_uv(interior)
    gz0, gz1 = 0.55, gf - 1.0
    if gx1 - gx0 > 0.8:
        p.append(sq.card('etalage', gx1 - gx0, gz1 - gz0, ((gx0 + gx1) / 2, -0.13, (gz0 + gz1) / 2), M['shop_lit'], uv))
        nb = max(1, int((gx1 - gx0) / 1.25))
        for i in range(1, nb):
            x = gx0 + (gx1 - gx0) * i / nb
            p.append(box('mullion', (0.07, 0.07, gz1 - gz0), (x, -0.16, (gz0 + gz1) / 2), M[frame], smooth=False))
        p.append(box('transom', (gx1 - gx0, 0.07, 0.07), ((gx0 + gx1) / 2, -0.16, gz1 - 0.55), M[frame], smooth=False))
        p.append(box('sill', (gx1 - gx0 + 0.12, 0.2, 0.09), ((gx0 + gx1) / 2, -0.18, gz0 - 0.04), M['stone'], smooth=False))
    u0, v0, u1, v1 = uv
    p.append(sq.card('door', door_w, 2.5, (dx, -0.13, 1.25 + 0.02), M['shop_lit'], (u0 + (u1 - u0) * 0.7, v0, u1, v0 + (v1 - v0) * 0.8)))
    for s in (-1, 1):
        p.append(box('doorpost', (0.09, 0.09, 2.6), (dx + s * (door_w / 2 + 0.045), -0.16, 1.3), M[frame], smooth=False))
        if kind != 'shop':
            lamp = V((dx + s * (door_w / 2 + 0.35), -0.2, 2.75))
            p.append(box('walllamp', (0.16, 0.16, 0.26), lamp, M['lamp_glow'], smooth=False))
            p.append(box('walllamp_cap', (0.22, 0.22, 0.05), lamp + V((0, 0, 0.15)), M['iron'], smooth=False))
    p.append(box('doorhead', (door_w + 0.2, 0.09, 0.1), (dx, -0.16, 2.6), M[frame], smooth=False))
    # the fascia board with the name
    fz = gf - 0.5
    if name:
        board = spec.get('board', rng.choice(['sign_black', 'sign_green', 'sign_red', 'sign_blue', 'brick_dark']))
        p.append(box('fascia', (w - 0.4, 0.1, 0.62), (w / 2, -0.15, fz), M[board], smooth=False))
        lt = spec.get('letters', 'gold' if rng.random() < 0.5 else 'white')
        p.append(fit_text('signtext', name, w - 1.0, 0.44, (w / 2, -0.21, fz), M[lt]))
    if spec.get('awning'):
        c1, c2 = spec['awning']
        p += awning_parts(0.3, w - 0.3, gf - 0.95, c1, c2, depth=spec.get('awning_depth', 1.7))
    return p


def veranda(w, spec):
    """The fixed terrace veranda of photo 7: a dark canopy on slim posts, a lacy cast-iron frieze under its edge,
    lights underneath and the cafe's name in neon standing on top."""
    v = spec['veranda']
    p = []
    D, Z = 3.4, 3.35
    p.append(box('ver_roof', (w - 0.2, D, 0.12), (w / 2, -D / 2, Z), M['veranda_dark'], rot=(math.radians(-4), 0, 0), smooth=False))
    p.append(box('ver_fascia', (w - 0.2, 0.08, 0.42), (w / 2, -D, Z - 0.05), M['veranda_dark'], smooth=False))
    n = max(2, int(w / 3.0))
    for k in range(n + 1):
        x = 0.25 + (w - 0.5) * k / n
        p.append(tube('ver_post', (x, -D + 0.05, 0), (x, -D + 0.05, Z - 0.2), 0.05, M['veranda_dark'], seg=8))
    # the lacy frieze: a row of little iron arches under the fascia
    k = max(4, int((w - 0.4) / 0.42))
    aw = (w - 0.4) / k
    for i in range(k):
        x0 = 0.2 + i * aw
        prof = [(x0, Z - 0.26), (x0 + 0.04, Z - 0.26)]
        prof += [(x0 + aw / 2 + math.cos(t) * (aw / 2 - 0.04), Z - 0.48 + math.sin(t) * 0.18) for t in (math.pi - math.pi * j / 6 for j in range(7))]
        prof += [(x0 + aw - 0.04, Z - 0.26), (x0 + aw, Z - 0.26), (x0 + aw, Z - 0.6), (x0, Z - 0.6)]
        fr = extrude_profile('ver_lace', [(x, z) for x, z in prof[:2]] + prof[2:], 0.03, M['iron'])
        fr.location = (0, -D - 0.01, 0)
        p.append(fr)
    for i in range(int(w / 0.7)):   # bulbs along the inside of the fascia
        p.append(ico('ver_bulb', 0.05, (0.35 + i * 0.7, -D + 0.18, Z - 0.3), M['bulb'], subdiv=0))
    if v.get('text'):
        t = fit_text('ver_neon', v['text'], w - 0.6, 0.95, (w / 2, -D + 0.02, Z + 0.62), M[v['neon']], font=FONT_SIGN, extrude=0.06)
        p.append(t)
        p.append(box('ver_neon_rail', (min(w - 0.8, text_width(t) * t.scale.x) + 0.2, 0.04, 0.04), (w / 2, -D + 0.02, Z + 0.1), M['iron'], smooth=False))
    return p


def row_extras(w, H, spec):
    """Details from the user's photos of the cafe row: veranda, red pilasters, green Grolsj neon, red flags, globes."""
    p = []
    if spec.get('veranda'):
        p += veranda(w, spec)
    if spec.get('pilasters'):
        n = max(2, int(w / 2.4))
        for k in range(n + 1):
            x = 0.2 + (w - 0.4) * k / n
            p.append(box('pilaster', (0.38, 0.22, GF - 0.3), (x, -0.16, (GF - 0.3) / 2), M['door_red'], smooth=False))
    for (u, zf) in spec.get('grolsj', []):   # the green beer neon: "Grolsj", Enschede's own (parody) brew
        x = w * u
        z = GF + FH * zf
        t = fit_text('grolsj', 'Grolsj', 3.2, 1.05, (x, -0.16, z), M['neon_green'], font=FONT_NEON, extrude=0.05)
        t.rotation_euler = (math.pi / 2, math.radians(-8), 0)
        p.append(t)
    if spec.get('flag'):   # a red flag on a pole above the first floor (photo 6)
        base = V((w * 0.5, -0.1, GF + FH * 1.55))
        tip = base + V((0, -1.3, 1.9))
        p.append(tube('flagpole', base, tip, 0.03, M['white'], seg=6))
        p.append(sphere('flagknob', 0.05, tip, M['gold'], seg=8, rings=4))
        fl = box('flag_red', (0.02, 1.15, 0.8), tip + V((0, 0.0, -0.5)) + V((0, -0.55, 0)), M['flag_red_om'], smooth=False)
        p.append(fl)
    if spec.get('globes'):
        for x in (0.6, w - 0.6):
            p.append(tube('globe_arm', (x, -0.05, 3.0), (x, -0.4, 3.0), 0.025, M['iron'], seg=6))
            p.append(sphere('globe', 0.2, (x, -0.45, 2.85), M['globe'], seg=12, rings=8))
    return p


def neon_sign(w, H, spec):
    """The neon of a cafe: a script word on the facade between the first and second floor, or a blade sign."""
    p = []
    col = spec['neon']
    word = spec.get('neon_text') or spec.get('sign') or ''
    if not word:
        return p
    if spec.get('blade'):
        x = 0.55 if spec.get('door_left') else w - 0.55
        z = GF + 1.6
        p.append(box('blade_arm', (0.06, 0.9, 0.06), (x, -0.45, z + 1.2), M['iron'], smooth=False))
        p.append(box('blade', (0.1, 0.8, 2.4), (x, -0.55, z), M['brick_dark'], smooth=False))
        for s in (-1, 1):
            t = fit_text('neon_blade', word[:10], 2.1, 0.32, (x + s * 0.07, -0.55, z), M[col], font=FONT_NEON, extrude=0.02)
            t.rotation_euler = (math.pi / 2, -math.pi / 2 * s, math.pi / 2 * s)
            p.append(t)
    else:
        z = GF + 0.55
        t = fit_text('neon', word, min(w - 1.2, 5.5), 0.62, (w / 2, -0.12, z), M[col], font=FONT_NEON, extrude=0.03)
        p.append(t)
        # the tube's mounting rail
        p.append(box('neon_rail', (min(w - 1.2, text_width(t) * t.scale.x) + 0.2, 0.03, 0.03), (w / 2, -0.06, z - 0.42), M['iron'], smooth=False))
    return p


def upper_floors(w, floors, spec, H):
    p = []
    frame = spec['frame']
    ncols = max(1, int(round(w / 2.0)))
    ww = min(1.15, w / ncols * 0.55)
    lit = spec.get('lit', 0.45)
    for i in range(floors):
        wh = 1.95 if i < floors - 1 else 1.6
        zc = GF + i * FH + FH * 0.5
        for j in range(ncols):
            xc = w * (j + 0.5) / ncols
            if spec.get('arched'):   # tall windows with a round brick arch over them (photo 7)
                aw, ah = min(1.5, w / ncols * 0.62), 2.3
                p += lit_window(xc, zc, aw, ah, frame, rng.random() < lit)
                ro, ri = aw / 2 + 0.28, aw / 2 + 0.06   # a segmental brick arch band over the window
                outer = [(-ro * math.cos(t), 0.45 * math.sin(t) * ro / ri) for t in (math.pi * k / 12 for k in range(13))]
                inner = [(ri * math.cos(t), 0.45 * math.sin(t)) for t in (math.pi * k / 12 for k in range(13))]
                band = extrude_profile('arch_head', [(-x, z) for x, z in outer][::-1] + inner, 0.12, M['stone_dark'])
                band.location = (xc, -0.06, zc + ah / 2 + 0.08)
                p.append(band)
            else:
                p += lit_window(xc, zc, ww, wh, frame, rng.random() < lit, spec.get('shutters'))
        if spec.get('bands', True):
            p.append(box('floorband', (w, 0.09, 0.12), (w / 2, -0.045, GF + i * FH), M['stone'], smooth=False))
    if spec.get('balcony') and floors >= 2:
        z = GF + FH
        bw = min(3.2, w * 0.4)
        p.append(box('balcony', (bw, 0.9, 0.14), (w / 2, -0.45, z), M['stone'], smooth=False))
        for k in range(9):
            x = w / 2 - bw / 2 + bw * k / 8
            p.append(tube('baluster', (x, -0.85, z + 0.07), (x, -0.85, z + 1.0), 0.02, M['iron'], seg=5))
        p.append(box('rail', (bw, 0.06, 0.05), (w / 2, -0.85, z + 1.0), M['iron'], smooth=False))
    return p


def crown(w, d, H, spec):
    """What tops the facade: a cornice with a pitched roof behind, or one of the old Dutch gables."""
    p = []
    style = spec['top']
    wall = spec['wall']
    roof = spec.get('roof', 'roof_dark')
    if style in ('stepped', 'neck', 'bell', 'spout'):
        rh = {'stepped': 0.8, 'spout': 0.75, 'neck': 0.95, 'bell': 0.9}[style] * min(w, 8.0)
        gw = min(w, 8.0)
        x0 = (w - gw) / 2
        pts, info = sq.gable_profile(style, gw, rh)
        g = extrude_profile('gable', [(x0 + x, H + z) for x, z in pts], 0.3, M[wall])
        g.location = (0, 0.15, 0)
        p.append(g)
        for part in sq.pitched_roof(gw, 0.3, d, H, min(rh * 0.92, gw * 0.75), roof, wall):
            part.location.x += x0
            p.append(part)
        if x0 > 0.1:
            for xa, xb in ((0, x0), (w - x0, w)):
                p.append(box('shoulder', (xb - xa, 0.4, 0.3), ((xa + xb) / 2, -0.05, H + 0.15), M['stone'], smooth=False))
        if style == 'stepped':
            sx, sz, n = info
            for i in range(n):
                for x in (i * sx + sx / 2, gw - i * sx - sx / 2):
                    p.append(box('stepcap', (sx + 0.08, 0.38, 0.08), (x0 + x, 0.15, H + (i + 1) * sz + 0.04), M['stone'], smooth=False))
        if rh > 2.4:
            p += lit_window(w / 2, H + rh * 0.34, min(0.9, gw * 0.17), 1.3, spec['frame'], rng.random() < 0.5)
        return p, rh
    if style == 'modern':
        p.append(box('coping', (w + 0.1, 0.5, 0.3), (w / 2, 0.1, H + 0.15), M['stone_dark'], smooth=False))
        return p, 0.0
    # 19th-century cornice ('lijstgevel'), maybe with a dormer
    p.append(box('cornice', (w + 0.2, 0.55, 0.45), (w / 2, -0.12, H - 0.1), M['stone'], smooth=False))
    p.append(box('cornice2', (w + 0.3, 0.7, 0.12), (w / 2, -0.15, H + 0.18), M['stone'], smooth=False))
    for i in range(int(w / 0.42)):
        p.append(box('console', (0.12, 0.2, 0.22), (0.25 + i * 0.42, -0.42, H - 0.42), M['stone'], smooth=False))
    rr = min(w * 0.42, 5.5)
    p += sq.pitched_roof(w, 0.6, max(d, 2.0), H + 0.24, rr, roof, wall)
    if spec.get('dormer') and w > 4.0:
        dw = min(2.4, w * 0.4)
        z = H + 0.3
        p.append(box('dormer', (dw, 1.6, 1.9), (w / 2, 1.3, z + 0.95), M[wall], smooth=False))
        p.append(box('dormer_roof', (dw + 0.3, 1.9, 0.12), (w / 2, 1.3, z + 1.95), M[roof], smooth=False))
        p += lit_window(w / 2, z + 0.95, dw * 0.55, 1.2, spec['frame'], rng.random() < 0.6)
        for part in p[-11:]:
            part.location.y += 0.5
    return p, rr


def build_facade(name, w, d, spec):
    floors = spec['floors']
    H = GF + floors * FH
    p = [box('plinth', (w, 0.08, 0.5), (w / 2, -0.04, 0.25), M['stone_dark'], smooth=False)]
    if spec['gf'] in ('cafe', 'shop', 'bikes'):
        p += cafe_front(w, spec)
    elif spec['gf'] == 'house':
        dxc = w - 0.9 if w > 3.5 else w / 2
        dmat = rng.choice(sq.DOORS)
        p += sq.door(dxc, 1.0, 2.4, dmat, spec['frame'])
        if w > 3.5:
            free = w - 1.9
            n = max(1, int(round(free / 1.9)))
            for j in range(n):
                p += lit_window(0.3 + free * (j + 0.5) / n, 2.0, min(1.1, free / n * 0.6), 2.0, spec['frame'], rng.random() < 0.5)
    p.append(box('band', (w, 0.13, 0.18), (w / 2, -0.065, GF), M['stone'], smooth=False))
    p += upper_floors(w, floors, spec, H)
    cp, rh = crown(w, d, H, spec)
    p += cp
    if spec.get('neon'):
        p += neon_sign(w, H, spec)
    p += row_extras(w, H, spec)
    p += sq.facade_details(w, d, H, spec['wall'], rh)
    o = join(p, name)
    return o, H


def side_facade(name, w, H, spec):
    """A flank or second street side: windows only, matching the main facade."""
    p = []
    floors = max(1, int((H - GF) / FH + 0.01))
    ncols = max(1, int(round(w / 2.4)))
    ww = min(1.05, w / ncols * 0.5)
    for i in range(floors):
        zc = GF + i * FH + FH * 0.5
        for j in range(ncols):
            p += lit_window(w * (j + 0.5) / ncols, zc, ww, 1.8, spec['frame'], rng.random() < spec.get('lit', 0.4) * 0.8)
    if spec['gf'] in ('cafe', 'bar') and w > 3.0:
        p.append(sq.card('etalage', w - 1.0, GF - 1.6, (w / 2, -0.13, 0.6 + (GF - 1.6) / 2), M['shop_lit'], interiors.shop_uv('EETCAFE')))
    else:
        for j in range(ncols):
            p += lit_window(w * (j + 0.5) / ncols, 2.0, ww, 2.0, spec['frame'], rng.random() < 0.4)
    p.append(box('cornice', (w, 0.45, 0.35), (w / 2, -0.1, H - 0.1), M['stone'], smooth=False))
    p.append(box('plinth', (w, 0.08, 0.5), (w / 2, -0.04, 0.25), M['stone_dark'], smooth=False))
    return join(p, name)


def place_on_edge(o, a, n):
    o.location = (a.x, a.y, 0)
    o.rotation_euler = (0, 0, math.atan2(n.y, n.x) + math.pi / 2)


def extrude_poly(name, pts, H, wall, top='gravel'):
    bm = bmesh.new()
    bot = [bm.verts.new((p.x, p.y, 0.0)) for p in pts]
    topv = [bm.verts.new((p.x, p.y, H)) for p in pts]
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        f = bm.faces.new((bot[i], bot[j], topv[j], topv[i]))
        f.material_index = 0
    f = bm.faces.new(topv)
    f.material_index = 1
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(M[wall])
    me.materials.append(M[top])
    return lib.link(bpy.data.objects.new(name, me))


# hand-made specs for the buildings that matter (by OSM id); the rest are seeded from the id
SPECS = {
    # the north row, left of you: the bar facades of the night photo
    3712: dict(floors=3, top='stepped', wall='plaster_pink', neon='neon_pink', wash='wash_pink', balcony=True),
    4011: dict(floors=3, top='cornice', wall='brick_dark', neon='neon_green', board='sign_green', dormer=True, blade=True),
    5385: dict(floors=3, top='neck', wall='plaster_white', neon='neon_purple', wash='wash_purple'),
    4071: dict(floors=3, top='cornice', wall='brick_red', neon='neon_blue', wash='wash_blue', dormer=True),
    3240: dict(floors=3, top='cornice', wall='plaster_cream', neon='neon_yellow', wash='wash_warm', balcony=True),
    4134: dict(floors=3, top='stepped', wall='brick_brown', neon='neon_green', wash='wash_green'),
    4246: dict(floors=3, top='cornice', wall='plaster_white', neon='neon_pink', wash='wash_pink', awning=('parasol_black', 'parasol_black')),
    4031: dict(floors=3, top='bell', wall='brick_red', neon='neon_red', awning=('fab_red', 'fab_red')),
    # the row on your right, after the user's photos 6 and 7: dark red-brown brick, verandas over the terraces with the
    # cafe's name in neon on top, green Grolsj neon, red flags on poles, globe lamps. Near to far: Danel Optiek,
    # Bluff, Cafe De Kater, (Fabels = La Stoeris), Bistro Loev, NOVI.
    3417: dict(floors=2, top='cornice', wall='brick_katerrood', frame='frame_cream', pui='door_red', split=False, roof='roof_dark',
               sign='GRAND CAFE', board='brick_dark', letters='gold', veranda={'text': 'GRAND CAFE', 'neon': 'neon_white'},
               grolsj=[(0.3, 0.55)], flag=True, globes=True, gf='cafe', kind='cafe', lit=0.75),
    4083: dict(floors=2, top='cornice', wall='brick_dark', frame='frame_cream', pui='door_red', split=False, roof='roof_dark', dormer=True,
               sign='BLUFF', board='brick_dark', letters='white', neon='neon_red', neon_text='BLUFF', blade=True,
               veranda={'text': '', 'neon': 'neon_red'}, globes=True, gf='cafe', kind='bar', lit=0.7),
    3193: dict(floors=2, top='cornice', wall='brick_katerrood', frame='frame_cream', pui='door_red', split=False, roof='roof_dark',
               sign=None, arched=True, pilasters=True, veranda={'text': 'CAFE DE KATER', 'neon': 'neon_red'},
               grolsj=[(0.72, 0.62)], flag=True, globes=True, gf='cafe', kind='cafe', lit=0.9, bands=False),
    3073: dict(floors=2, top='cornice', wall='brick_katerrood', frame='frame_cream', pui='door_red', split=False, roof='roof_dark',
               sign='BISTRO LOEF', board='brick_dark', letters='white', veranda={'text': '', 'neon': 'neon_orange'},
               grolsj=[(0.5, 0.55)], flag=True, globes=True, gf='cafe', kind='cafe', lit=0.7, dormer=True),
    3693: dict(floors=2, top='cornice', wall='brick_brown', frame='frame_white', pui='door_black', split=False,
               sign='NOVA', board='sign_black', letters='white', neon='neon_white', neon_text='Grand Cafe', awning=('fab_red', 'fab_red'),
               grolsj=[(0.25, 0.55)], flag=True, gf='cafe', kind='cafe', lit=0.7),
    3593: dict(floors=3, top='cornice', wall='plaster_white', neon='neon_white', awning=('parasol_black', 'parasol_black')),
}
STOERIS_ID = 4089   # 'Fabels': here it's the La Stoeris megastore


def spec_for(bd):
    r = random.Random(bd['id'])
    osm = bd['osm']
    name = None
    kind = 'house'
    # the nearest named POI inside the footprint names the ground floor
    for q in DATA['pois']:
        if _inside(G(q['xy']), bd['pts']) and q['name'] in NAMES:
            name, kind = NAMES[q['name']]
            break
    levels = int(osm['levels']) if str(osm.get('levels', '')).isdigit() else None
    s = dict(floors=min(4, max(2, (levels - 1) if levels else r.choice([2, 3, 3, 3, 4]))),
             top=r.choice(['cornice', 'cornice', 'cornice', 'cornice', 'neck', 'bell', 'stepped', 'modern' if r.random() < 0.3 else 'cornice']),
             wall=r.choice(WALLS_OM), frame=r.choice(['frame_white'] * 5 + ['frame_cream', 'frame_green']),
             pui=r.choice(['door_black', 'frame_green', 'door_red', 'brick_dark', 'door_blue']),
             gf='house', kind=kind, sign=name, lit=r.uniform(0.3, 0.6), dormer=r.random() < 0.3,
             shutters=r.choice([None, None, None, None, 'shutter_green']), balcony=r.random() < 0.15,
             roof=r.choice(['roof_dark', 'roof_red', 'roof_red', 'leien']))
    if kind != 'house' or r.random() < 0.55:
        s['gf'] = 'cafe' if kind in ('cafe', 'bar', 'irish', 'snack', 'culture', 'house') else 'shop'
        if kind == 'house':
            s['kind'] = r.choice(['cafe', 'bar', 'shop', 'snack'])
            s['sign'] = r.choice(['EETCAFE', 'GRAND CAFE', 'KROEG', 'BIERHUIS', "'T PANDJE", 'SNACKBAR', 'LUNCHROOM', 'TAPPERIJ',
                                  'DE TUKKER', 'BOEKHANDEL', 'KAPSALON', 'HET VERBOD', 'DE FIETSBEL', 'BIER & BITTER'])
        if s['kind'] in ('cafe', 'bar', 'irish') and r.random() < 0.7:
            s['neon'] = r.choice(NEON_COLS)
        if r.random() < 0.45:
            s['awning'] = r.choice([('fab_red', 'fab_red'), ('fab_red', 'fab_cream'), ('fab_green', 'fab_cream'), ('parasol_black', 'parasol_black')])
    s.update(SPECS.get(bd['id'] % 10000, {}))
    if s.get('neon') and not s.get('wash') and r.random() < 0.5:
        s['wash'] = WASH_FOR[s['neon']]
    if s['top'] == 'modern':
        s['bands'] = False
    return s


def _inside(p, poly):
    c = False
    for i in range(len(poly)):
        a, b = poly[i], poly[i - 1]
        if (a.y > p.y) != (b.y > p.y) and p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y + 1e-12) + a.x:
            c = not c
    return c


SQUARE_MID = V((2.0, 18.0))


def main_front(bd):
    """The facade that faces the square: long, and looking at the middle of the Oude Markt."""
    def score(e):
        a, b, n = e
        to = SQUARE_MID - (a + b) / 2
        return (b - a).length * (0.25 + max(0.0, n.dot(to.normalized())))
    return max(bd['fronts'], key=score)


def depth_of(pts, a, n):
    return max(6.0, min(15.0, max((a - v).dot(n) for v in pts)))


HOUSE_NAMES = ['EETCAFE', 'GRAND CAFE', 'KROEG', 'BIERHUIS', "'T PANDJE", 'LUNCHROOM', 'TAPPERIJ', 'DE TUKKER', 'BOEKHANDEL',
               'KAPSALON', 'HET VERBOD', 'DE FIETSBEL', 'BIER & BITTER', 'DE LANTAARN', 'HET HOEKJE', 'CAFE CENTRAAL',
               'DE KLOK', 'PROOST', 'DE TWEE LINDEN', 'BRILLEN', 'SCHOENEN', 'DE GOUDEN LEEUW', "'T KOEKOEKSNEST"]


def split_front(bd, w, spec):
    """[(x0, spec, width)]: the main front cut into houses 5.5-9 m wide. The first keeps the building's own spec
    (its name, its neon); the others get their own wall, gable, height and ground floor."""
    if w < 10.5 or spec.get('split') is False:
        return [(0.0, spec, w)]
    r = random.Random(bd['id'] * 7 + 1)
    widths = []
    while sum(widths) < w - 9.0:
        widths.append(r.uniform(5.5, 8.5))
    rest = w - sum(widths)
    if rest < 5.0 and widths:
        widths[-1] += rest
    else:
        widths.append(rest)
    order = list(range(len(widths)))
    lead = r.randrange(len(widths))   # which house carries the building's own name
    out, x = [], 0.0
    for k in order:
        sw = widths[k]
        if k == lead:
            sp = dict(spec)
        else:
            sp = dict(spec)
            sp.update(floors=max(2, min(4, spec['floors'] + r.choice([-1, 0, 0, 1]))),
                      top=r.choice(['cornice', 'cornice', 'neck', 'bell', 'stepped', 'spout', 'cornice', 'modern']),
                      wall=r.choice(WALLS_OM), frame=r.choice(['frame_white'] * 4 + ['frame_cream', 'frame_green']),
                      pui=r.choice(['door_black', 'frame_green', 'door_red', 'brick_dark', 'door_blue']),
                      roof=r.choice(['roof_dark', 'roof_red', 'roof_red', 'leien']), dormer=r.random() < 0.35,
                      balcony=r.random() < 0.12, lit=r.uniform(0.3, 0.65), wash=None, neon=None, blade=False, awning=None,
                      door_left=r.random() < 0.4)
            if spec['gf'] != 'house' or r.random() < 0.5:
                sp['gf'] = 'cafe'
                sp['kind'] = r.choice(['cafe', 'cafe', 'bar', 'shop', 'snack'])
                sp['sign'] = r.choice(HOUSE_NAMES)
                if sp['kind'] in ('cafe', 'bar') and r.random() < 0.6:
                    sp['neon'] = r.choice(NEON_COLS)
                    if r.random() < 0.45:
                        sp['wash'] = WASH_FOR[sp['neon']]
                if r.random() < 0.5:
                    sp['awning'] = r.choice([('fab_red', 'fab_red'), ('fab_red', 'fab_cream'), ('parasol_black', 'parasol_black')])
            else:
                sp['gf'] = 'house'
                sp['sign'] = None
            sp['bands'] = sp['top'] != 'modern'
        out.append((x, sp, sw))
        x += sw
    return out


def city(blds, groups):
    """Every OSM building: the footprint as a solid block and, where you can see it, a facade."""
    masses = {}
    out = []
    for bd in blds:
        if bd['church'] or bd['id'] % 10000 == STOERIS_ID:
            continue
        spec = spec_for(bd)
        fronts = bd['fronts']
        Hb = GF + spec['floors'] * FH
        if not fronts:
            # out of sight: a plain block for the skyline, merged per material
            Hb = GF + spec['floors'] * FH * 0.95
            masses.setdefault(spec['wall'], []).append(extrude_poly(f'Mass_{bd["id"]}', bd['pts'], Hb, spec['wall']))
            continue
        main = main_front(bd)
        bd['spec'] = spec
        # a long front is a row of narrow houses, each its own facade (the Dutch inner-city rhythm): split it up
        a, b, n = main
        w = (b - a).length
        segs = split_front(bd, w, spec)
        Hs = [GF + sg[1]['floors'] * FH for sg in segs]
        Hb = min(Hs)
        bd['H'] = max(Hs)
        parts = [extrude_poly(f'Body_{bd["id"]}', bd['pts'], Hb, spec['wall'])]
        d = (b - a) / w
        for k, (x0, sp, sw) in enumerate(segs):
            o, Hk = build_facade(f'Facade_{bd["id"]}_{k}', sw, depth_of(bd['pts'], a, n), sp)
            place_on_edge(o, a + d * x0, n)
            parts.append(o)
            if sp.get('wash'):
                wash = grid_quad(f'Wash_{bd["id"]}_{k}', sw - 0.2, Hk + 1.5, sw / 2, -0.32, 0.3, M[sp['wash']],
                                 lambda u, v: (0.75 - 0.55 * v) * min(1.0, 4 * u, 4 * (1 - u)))
                place_on_edge(wash, a + d * x0, n)
                out.append(wash)
        for j, e in enumerate(fronts):
            if e is main:
                continue
            a2, b2, n2 = e
            w2 = (b2 - a2).length
            near = (((a2 + b2) / 2) - SQUARE_MID).length < 60
            if near and w2 >= 9.0:   # a second street front near the square: a row of houses as well
                d2 = (b2 - a2) / w2
                side_spec = dict(spec, sign=None, neon=None, wash=None, awning=None, blade=False)
                for k, (x0, sp, sw) in enumerate(split_front({'id': bd['id'] * 31 + j}, w2, side_spec)):
                    sp = dict(sp, floors=min(sp['floors'], spec['floors']))
                    o, _ = build_facade(f'Facade_{bd["id"]}_s{j}_{k}', sw, depth_of(bd['pts'], a2 + d2 * x0, n2), sp)
                    place_on_edge(o, a2 + d2 * x0, n2)
                    parts.append(o)
            else:
                o = side_facade(f'Side_{bd["id"]}', w2, Hb, spec)
                place_on_edge(o, a2, n2)
                parts.append(o)
        o = join(parts, f'Bld_{bd["id"]}')
        lib.box_uv(o, 2.0)
        out.append(o)
    for wall, objs in masses.items():
        m = join(objs, f'Masses_{wall}')
        lib.box_uv(m, 2.0)
        out.append(m)
    for o in out:
        lib.set_parent(o, groups['Buildings'])
    return out


# ================================================================ the Noorderhagen

def _offset_line(line, off):
    """The polyline moved sideways by off metres (+ = left of the direction of travel: north here)."""
    pts = [V(p) for p in line]
    out = []
    for i, p in enumerate(pts):
        a = pts[max(0, i - 1)]
        b = pts[min(len(pts) - 1, i + 1)]
        d = (b - a).normalized()
        out.append(p + V((-d.y, d.x)) * off)
    return out


def _ribbon(name, line, o0, o1, z, mat):
    """A flat strip between two offsets of a polyline."""
    A, B = _offset_line(line, o0), _offset_line(line, o1)
    bm = bmesh.new()
    va = [bm.verts.new((p.x, p.y, z)) for p in A]
    vb = [bm.verts.new((p.x, p.y, z)) for p in B]
    for i in range(len(A) - 1):
        f = bm.faces.new((va[i], va[i + 1], vb[i + 1], vb[i]))
        f.normal_update()
        if f.normal.z < 0:
            f.normal_flip()
    o = lib.obj_from_bm(bm, name, mat, smooth=False)
    lib.box_uv(o, 2.0)
    return o


def boulevard():
    """The ring boulevard round the old town: red bike lanes either side of the asphalt, white lines, a kerb, a row
    of lamps on the park side. North of it the town's own klinkers (the sidewalk), south of it the park."""
    L = NOORDERHAGEN
    out = [_ribbon('Ground_Bikelane_N', L, 1.5, -0.7, 0.035, M['bikelane']),
           _ribbon('Ground_Asphalt', L, -0.7, -7.7, 0.035, M['asphalt']),
           _ribbon('Ground_Bikelane_S', L, -7.7, -9.9, 0.035, M['bikelane']),
           _ribbon('Ground_Sidewalk_S', L, -9.9, -12.5, 0.035, M['tegels'])]
    marks = []
    for off in (-0.75, -7.65):   # the white edge lines
        marks.append(_ribbon('stripe_edge', L, off - 0.06, off + 0.06, 0.04, M['road_white']))
    # dashed centre line
    pts = [V(p) for p in _offset_line(L, -4.2)]
    acc = 0.0
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        seg = (b - a).length
        d = (b - a) / seg
        t = (3.0 - acc % 6.0) % 6.0
        while t < seg:
            c = a + d * (t + 1.5)
            marks.append(box('stripe_dash', (3.0, 0.12, 0.01), (c.x, c.y, 0.042), M['road_white'], rot=(0, 0, math.atan2(d.y, d.x)), smooth=False))
            t += 6.0
        acc += seg
    for off in (-10.0, 1.6):   # kerbs
        k = _ribbon('Ground_Kerb', L, off - 0.15, off + 0.15, 0.11, M['curb'])
        marks.append(k)
    out.append(join(marks, 'Ground_RoadMarks'))
    return out


# ================================================================ the La Stoeris megastore

def stoeris_store(bd, groups, markers):
    """The orange temple of the fatbike: a shop window full of bikes, LS flags, a roller shutter the boss bursts
    out of. Marker 'Stoeris_Door' sits in the doorway facing the square (+Y of its local frame = outwards)."""
    a, b, n = main_front(bd)
    w = (b - a).length
    floors = 3
    H = GF + floors * FH
    spec = dict(floors=floors, top='modern', wall='plaster_grey', frame='frame_white', gf='bikes', kind='bikes', lit=0.7,
                pui='ls_dark', sign=None, bands=False)
    p = [box('plinth', (w, 0.08, 0.5), (w / 2, -0.04, 0.25), M['stone_dark'], smooth=False)]
    # the big orange band with the name, like the real thing
    p.append(box('ls_band', (w + 0.2, 0.35, 1.5), (w / 2, -0.18, GF - 0.25), M['ls_orange'], smooth=False))
    p.append(fit_text('ls_name', 'La Stoeris', w * 0.8, 1.1, (w / 2, -0.38, GF - 0.25), M['white'], font=FONT_SIGN, extrude=0.04))
    # orange columns between the windows, the windows full of fatbikes (bike shop interior), the door in the middle
    door_w = 3.2
    dx = w / 2
    for x in (0.2, dx - door_w / 2 - 0.2, dx + door_w / 2 + 0.2, w - 0.2):
        p.append(box('ls_col', (0.42, 0.42, GF - 1.0), (x, -0.21, (GF - 1.0) / 2), M['ls_orange'], smooth=False))
    uv = interiors.shop_uv('FIETSEN')
    for x0, x1 in ((0.45, dx - door_w / 2 - 0.45), (dx + door_w / 2 + 0.45, w - 0.45)):
        p.append(sq.card('ls_window', x1 - x0, GF - 1.6, ((x0 + x1) / 2, -0.1, 0.35 + (GF - 1.6) / 2), M['shop_lit'], uv))
    # the doorway: a dark hall behind a roller shutter (the shutter is its own object: the game rolls it up)
    p.append(box('ls_hall', (door_w, 0.1, GF - 1.0), (dx, 0.6, (GF - 1.0) / 2), M['ls_orange_glow'], smooth=False))
    p.append(box('ls_shutter_box', (door_w + 0.3, 0.45, 0.45), (dx, -0.3, GF - 1.0 + 0.22), M['shutter_metal'], smooth=False))
    p += upper_floors(w, floors, spec, H)
    p.append(box('coping', (w + 0.1, 0.5, 0.3), (w / 2, 0.1, H + 0.15), M['stone_dark'], smooth=False))
    # the giant LS shield in neon on the upper floors
    sz = min(w * 0.42, 3.2)
    zc = GF + FH * 1.45
    shield = extrude_profile('ls_shield', [(-sz / 2, sz * 0.55), (sz / 2, sz * 0.55), (sz / 2, -sz * 0.1), (0, -sz * 0.6), (-sz / 2, -sz * 0.1)], 0.18, M['ls_orange_glow'])
    shield.location = (w / 2, -0.3, zc)
    p.append(shield)
    inner = extrude_profile('ls_shield_in', [(-sz * 0.42, sz * 0.47), (sz * 0.42, sz * 0.47), (sz * 0.42, -sz * 0.07), (0, -sz * 0.5), (-sz * 0.42, -sz * 0.07)], 0.2, M['ls_dark'])
    inner.location = (w / 2, -0.32, zc)
    p.append(inner)
    p.append(fit_text('ls_shield_txt', 'LS', sz * 0.7, sz * 0.55, (w / 2, -0.45, zc - sz * 0.02), M['neon_orange'], font=FONT_SIGN, extrude=0.05))
    # a giant price tag on the roof edge
    tag = [box('tag', (3.2, 0.12, 1.5), (w / 2, -0.2, H + 1.4), M['ls_orange_glow'], smooth=False),
           fit_text('tag_txt', 'NU €1.999,-', 2.9, 0.5, (w / 2, -0.28, H + 1.4), M['white'], extrude=0.02),
           tube('tag_leg', (w / 2 - 1.2, -0.1, H + 0.2), (w / 2 - 1.2, -0.1, H + 0.7), 0.06, M['iron'], seg=6),
           tube('tag_leg', (w / 2 + 1.2, -0.1, H + 0.2), (w / 2 + 1.2, -0.1, H + 0.7), 0.06, M['iron'], seg=6)]
    p += tag
    o = join(p, 'Bld_Stoeris')
    place_on_edge(o, a, n)
    body = extrude_poly('Body_Stoeris', bd['pts'], H, 'plaster_grey')
    body2 = join([body], 'Bld_StoerisBody')
    lib.box_uv(o, 2.0)
    lib.box_uv(body2, 2.0)
    for x in (o, body2):
        lib.set_parent(x, groups['Buildings'])
    # the roller shutter itself
    sh = [box('slat', (door_w, 0.06, 0.16), (0, 0, -0.1 - i * 0.17), M['shutter_metal'], smooth=False) for i in range(int((GF - 1.0) / 0.17))]
    sh.append(fit_text('shutter_txt', 'GESLOTEN', door_w * 0.8, 0.45, (0, -0.05, -(GF - 1.0) / 2), M['ls_orange']))
    shutter = join(sh, 'Stoeris_Shutter')
    frame_m = Matrix.Translation((a.x, a.y, 0)) @ Matrix.Rotation(math.atan2(n.y, n.x) + math.pi / 2, 4, 'Z')
    shutter.matrix_world = frame_m @ Matrix.Translation((dx, -0.16, GF - 1.0))
    lib.set_parent(shutter, groups['Props'])
    door = lib.empty('Stoeris_Door', (0, 0, 0), parent=groups['Markers'])
    door.matrix_world = frame_m @ Matrix.Translation((dx, -0.5, 0)) @ Matrix.Rotation(math.pi, 4, 'Z')
    markers['stoeris_door'] = (frame_m @ V((dx, -0.5, 0)), n)
    # LS flags on angled poles, orange light pooling in front
    flags = []
    for x in (0.9, w - 0.9):
        base = frame_m @ V((x, -0.1, GF + 0.6))
        flags.append(ls_flag(base, n))
    pool = ground_pool('Pool_Stoeris', (frame_m @ V((dx, -2.8, 0))).xy, 5.5, M['pool_orange'], 0.7, sx=1.0, sy=1.0)
    wash = grid_quad('Wash_Stoeris', w, H + 1.0, w / 2, -0.5, 0.2, M['wash_warm'], lambda u, v: (0.85 - 0.6 * v) * min(1.0, 4 * u, 4 * (1 - u)))
    wash.matrix_world = frame_m
    flags.append(wash)
    for f in flags + [pool]:
        lib.set_parent(f, groups['Props'])
    return o


def ls_flag(base, out):
    d = V((out.x, out.y, 0)).normalized()
    tip = base + d * 1.6 + V((0, 0, 1.6))
    p = [tube('flagpole', base, tip, 0.03, M['white'], seg=6)]
    # a tall banner hanging from the pole tip: orange with the LS shield
    side = V((-d.y, d.x, 0))
    c = tip - V((0, 0, 1.25)) - d * 0.1
    fl = box('banner', (0.02, 0.9, 2.3), c, M['ls_orange'], smooth=False)
    fl.rotation_euler = (0, 0, math.atan2(d.y, d.x))
    p.append(fl)
    ls = text('ls_logo', 'LS', 0.5, c + V((0, 0, 0.35)) + d * 0.02, M['white'], font=FONT_SIGN, rot=(math.pi / 2, 0, math.atan2(d.y, d.x) + math.pi / 2))
    p.append(ls)
    ls2 = text('ls_logo2', 'LS', 0.5, c + V((0, 0, 0.35)) - d * 0.02, M['white'], font=FONT_SIGN, rot=(math.pi / 2, 0, math.atan2(d.y, d.x) - math.pi / 2))
    p.append(ls2)
    _ = side
    return join(p, 'Flag_LS')


# ================================================================ the Grote Kerk

def church_frame(bd):
    P = bd['pts']
    c = sum(P, V((0, 0))) / len(P)
    sxx = sum((p.x - c.x) ** 2 for p in P)
    syy = sum((p.y - c.y) ** 2 for p in P)
    sxy = sum((p.x - c.x) * (p.y - c.y) for p in P)
    a = 0.5 * math.atan2(2 * sxy, sxx - syy)
    return c, a


def lombard_band(length, z, face_y, mat, arch=0.55, depth=0.12):
    """A row of little round arches under a cornice: the Romanesque frieze round the tower stages."""
    p = []
    n = max(2, int(length / arch))
    aw = length / n
    for i in range(n):
        x0 = -length / 2 + i * aw
        lg = 0.11   # the little corbel legs between the arches
        pts = [(x0, z - 0.5), (x0 + lg, z - 0.5)]
        for k in range(9):
            t = math.pi - math.pi * k / 8
            pts.append((x0 + aw / 2 + math.cos(t) * (aw / 2 - lg), z - 0.3 + math.sin(t) * (aw / 2 - lg) * 0.8))
        pts += [(x0 + aw - lg, z - 0.5), (x0 + aw, z - 0.5), (x0 + aw, z + 0.02), (x0, z + 0.02)]
        o = extrude_profile('lombard', [(x, zz) for x, zz in pts], depth, mat)
        o.location = (0, face_y, 0)
        p.append(o)
    p.append(box('lombard_cornice', (length + 0.3, depth + 0.16, 0.22), (0, face_y - 0.04, z + 0.12), mat, smooth=False))
    return p


def round_arch(w, h, steps=10):
    r = w / 2
    pts = [(-r, 0), (r, 0)]
    for k in range(steps + 1):
        t = math.pi * k / steps
        pts.append((r * math.cos(t), h - r + r * math.sin(t)))
    return pts[:2] + pts[2:]


def pointed_arch(w, h, steps=8):
    """Equilateral gothic arch, w wide, apex at h: closed XZ outline from the bottom left."""
    a_top = math.acos(0.5)
    right = [(-w / 2 + w * math.cos(t), h - w * math.sin(a_top) + w * math.sin(t))
             for t in (a_top * k / steps for k in range(steps + 1))]   # right springing -> apex
    left = [(-x, z) for x, z in right]                                  # left springing -> apex
    return [(-w / 2, 0)] + left + list(reversed(right))[1:] + [(w / 2, 0)]


def face_parts(build_fn, half, faces=('+u', '-u', '+v', '-v')):
    """Build something on the local face y = -half (facing -y), then rotate it onto each of the tower's faces."""
    p = []
    rots = {'-v': 0.0, '+u': math.pi / 2, '+v': math.pi, '-u': -math.pi / 2}
    for f in faces:
        parts = build_fn(f)
        for o in parts:   # matrix_basis: matrix_world is stale until the depsgraph updates
            o.matrix_basis = Matrix.Rotation(rots[f], 4, 'Z') @ o.matrix_basis
        p += parts
    return p


def grote_kerk(bd, groups, markers):
    c, ang = church_frame(bd)
    S, T, TS = M['zandsteen_grijs'], M['zandsteen_trim'], M['leien']
    p = []
    # ---- nave: one big slate roof over the hall, a lower chapel on the near (-v) side, a polygonal choir east
    u0, u1, v0, v1, Hw = -15.5, 19.6, -7.2, 11.6, 11.5
    vm, half_v = (v0 + v1) / 2, (v1 - v0) / 2
    p.append(box('nave', (u1 - u0, v1 - v0, Hw), ((u0 + u1) / 2, vm, Hw / 2), S, smooth=False))
    rise = half_v * math.tan(math.radians(47))
    mass = extrude_profile('nave_gable', [(v0, Hw), (v1, Hw), (vm, Hw + rise)], u1 - u0 + 0.2, S)
    mass.rotation_euler = (0, 0, math.pi / 2)
    mass.location = ((u0 + u1) / 2, 0, 0)
    p.append(mass)
    aroof = math.atan2(rise, half_v)
    sl = math.hypot(half_v, rise)
    for s in (-1, 1):
        n = V((0, s * math.sin(aroof), math.cos(aroof)))
        cc = V(((u0 + u1) / 2, vm + s * half_v / 2, Hw + rise / 2)) + n * 0.1 + V((0, s * math.cos(aroof), -math.sin(aroof))) * 0.3
        p.append(box('nave_roof', (u1 - u0 + 0.6, sl + 0.6, 0.16), cc, TS, rot=(-s * aroof, 0, 0), smooth=False))
    p.append(cyl('nave_ridge', 0.14, u1 - u0 + 0.6, ((u0 + u1) / 2, vm, Hw + rise + 0.1), M['slate_trim'], rot=(0, math.pi / 2, 0), seg=8))
    # the polygonal choir at the east end (-u), under a slate cone
    ar = half_v * 0.85
    p.append(cyl('choir', ar, Hw - 0.8, (u0, vm, (Hw - 0.8) / 2), S, seg=8, smooth=False))
    p.append(cyl('choir_roof', ar + 0.4, rise * 0.75, (u0, vm, Hw - 0.8 + rise * 0.375), TS, seg=8, r2=0.1, smooth=False))
    for k in range(3):
        a_ = math.pi * (0.75 + 0.25 * k)
        g = extrude_profile('choir_win', pointed_arch(1.5, 5.4), 0.1, M['glass'])
        g.location = (u0 + math.cos(a_) * (ar - 0.02), vm + math.sin(a_) * (ar - 0.02), 3.0)
        g.rotation_euler = (0, 0, a_ + math.pi / 2)
        p.append(g)
    # the chapel on the near side
    p.append(box('chapel', (11.8, 5.6, 8.0), (-9.6, -10.0, 4.0), S, smooth=False))
    cr = extrude_profile('chapel_roof', [(-12.9, 8.0), (-7.1, 8.0), (-7.1, 10.8)], 12.2, TS)
    cr.rotation_euler = (0, 0, math.pi / 2)
    cr.location = (-9.6, 0, 0)
    p.append(cr)
    # tall pointed windows with buttresses along both long walls
    win = pointed_arch(1.9, 6.6)

    def nave_window(u, side_v, z0=3.2, h=6.6, w=1.9):
        q = []
        g = extrude_profile('cwin', pointed_arch(w, h), 0.1, M['glass'])
        g.rotation_euler = (0, 0, 0 if side_v < 0 else math.pi)
        g.location = (u, side_v + (-0.04 if side_v < 0 else 0.04), z0)
        q.append(g)
        fr = extrude_profile('cwin_frame', pointed_arch(w + 0.4, h + 0.25), 0.12, T)
        fr.rotation_euler = g.rotation_euler
        fr.location = (u, side_v + (0.02 if side_v < 0 else -0.02), z0 - 0.1)
        q.append(fr)
        sgn = -1 if side_v < 0 else 1
        q.append(box('mullion', (0.1, 0.1, h - 0.9), (u, side_v + sgn * 0.1, z0 + (h - 0.9) / 2), T, smooth=False))
        q.append(box('transom', (w, 0.1, 0.1), (u, side_v + sgn * 0.1, z0 + h * 0.55), T, smooth=False))
        q.append(box('cwin_sill', (w + 0.5, 0.4, 0.14), (u, side_v + sgn * 0.2, z0 - 0.07), T, smooth=False))
        return q

    _ = win
    for u in (-12.0, -4.6, 0.3, 5.0, 9.6, 14.3):
        p += nave_window(u, v1)
        if u > -3.5:
            p += nave_window(u, v0)
    for u in (-12.0, -6.0):
        p += nave_window(u, -12.8, z0=2.6, h=4.6, w=1.6)
    for u in (-8.7, -2.2, 2.6, 7.3, 12.0, 17.0):
        for side in (v0, v1):
            if side == v0 and u < -3.5:
                continue
            sgn = -1 if side < 0 else 1
            p.append(box('buttress', (0.9, 1.4, 8.6), (u, side + sgn * 0.7, 4.3), S, smooth=False))
            p.append(box('buttress2', (0.9, 0.9, 2.2), (u, side + sgn * 0.45, 9.6), S, smooth=False))
            p.append(box('buttress_cap', (1.0, 1.5, 0.18), (u, side + sgn * 0.7, 8.7), T, rot=(sgn * math.radians(-25), 0, 0), smooth=False))
    p.append(box('eaves', (u1 - u0, 0.5, 0.35), ((u0 + u1) / 2, v0 - 0.1, Hw), T, smooth=False))
    p.append(box('eaves', (u1 - u0, 0.5, 0.35), ((u0 + u1) / 2, v1 + 0.1, Hw), T, smooth=False))
    p.append(box('nave_plinth', (u1 - u0 + 0.3, v1 - v0 + 0.3, 0.7), ((u0 + u1) / 2, vm, 0.35), M['zandsteen_dark'], smooth=False))
    # a side door on the near wall
    door = extrude_profile('side_door', pointed_arch(1.8, 3.4), 0.12, M['door_black'])
    door.location = (16.0, v0 - 0.05, 0.0)
    p.append(door)
    p.append(_moved(extrude_profile('side_door_frame', pointed_arch(2.5, 3.8), 0.14, T), (16.0, v0 + 0.0, -0.05)))

    # ---- the tower (after the RCE photos): Romanesque, golden Bentheimer sandstone in rough courses, five stages
    # each closed by a round-arched frieze, corner lisenes; the west portal with its blind niches, single slit windows,
    # a pair of arched windows, the belfry with one big arched opening per face. On top the "ingesnoerde naaldspits":
    # a steep square hip carrying four clock dormers, pinched into a slender octagonal needle.
    TT = M['zandsteen_geel']
    tu, tv, tw = 22.7, -0.6, 8.4
    hw = tw / 2
    stages = [(0.0, 6.6), (6.6, 11.4), (11.4, 15.8), (15.8, 20.8), (20.8, 27.2)]
    zt = stages[-1][1]
    p.append(box('tower', (tw, tw, zt), (tu, tv, zt / 2), TT, smooth=False))
    p.append(box('tower_plinth', (tw + 0.4, tw + 0.4, 0.9), (tu, tv, 0.45), M['zandsteen_dark'], smooth=False))

    def win(q, w, h, x, z, y, depth=0.5, louvres=0):
        """A deep round-arched opening: dark void, a stone reveal around it."""
        fr = extrude_profile('reveal', round_arch(w + 0.36, h + 0.18), 0.16, TT)
        fr.location = (x, y - 0.06, z - 0.12)
        q.append(fr)
        o_ = extrude_profile('opening', round_arch(w, h), 0.14, M['iron'])
        o_.location = (x, y - 0.1, z)
        q.append(o_)
        for L in range(louvres):
            q.append(box('louvre', (w - 0.1, 0.07, 0.09), (x, y - 0.2, z + 0.35 + L * (h - w / 2 - 0.4) / max(1, louvres - 1)), M['wood'],
                         rot=(math.radians(-30), 0, 0), smooth=False))

    def tower_face(f):
        q = []
        y = -hw
        for i, (z0, z1) in enumerate(stages):
            q += lombard_band(tw - 1.3, z1 - 0.25, y - 0.12, TT, arch=0.75, depth=0.3)
        for x in (-hw + 0.3, hw - 0.3):   # corner lisenes, full height
            q.append(box('lisene', (0.6, 0.2, zt - 0.6), (x, y - 0.1, zt / 2), TT, smooth=False))
        west = f == '+u'
        # stage 1: the west portal (three recessed orders) between two blind round-arched niches
        if west:
            for k, extra in enumerate((1.4, 0.9, 0.45, 0.0)):
                o_ = extrude_profile('portal', round_arch(2.0 + extra, 3.7 + extra * 0.5), 0.14, TT if k < 3 else M['door_black'])
                o_.location = (0, y - 0.05 - k * 0.05, 0.0)
                q.append(o_)
            for x in (-2.75, 2.75):
                n_ = extrude_profile('niche', round_arch(1.15, 3.0), 0.12, M['zandsteen_dark'])
                n_.location = (x, y - 0.03, 0.6)
                q.append(n_)
            q.append(box('portal_steps', (4.2, 1.2, 0.25), (0, y - 0.6, 0.12), TT, smooth=False))
        elif f != '-u':
            win(q, 0.45, 1.5, 0, 3.6, y)
        # stage 2 and 3: a single slit window
        win(q, 0.5, 1.6, 0.0 if west else -1.2, 8.4, y)
        win(q, 0.6, 1.9, 0.0, 13.0, y)
        # stage 4: a pair of arched windows
        for x in (-1.35, 1.35):
            win(q, 0.85, 2.5, x, 17.2, y)
        # stage 5, the belfry: one big arched opening, louvred, split by a colonnette
        win(q, 2.1, 4.0, 0.0, 22.0, y, louvres=5)
        q.append(box('colonnette', (0.2, 0.22, 2.7), (0, y - 0.22, 23.35), TT, smooth=False))
        # corbel table under the eaves
        for k in range(13):
            q.append(box('corbel', (0.22, 0.32, 0.26), (-hw + 0.45 + k * (tw - 0.9) / 12, y - 0.12, zt - 0.05), TT, smooth=False))
        # the clock dormer on the spire's hip
        dz = zt + 0.6
        q.append(box('dormer', (2.3, 1.4, 2.6), (0, y + 0.7, dz + 1.3), TS, smooth=False))
        g = extrude_profile('dormer_gable', [(-1.25, dz + 2.6), (1.25, dz + 2.6), (0, dz + 4.0)], 1.5, TS)
        g.location = (0, y + 0.7, 0)
        q.append(g)
        q.append(box('dormer_face', (2.0, 0.08, 2.4), (0, y - 0.02, dz + 1.25), M['slate_trim'], smooth=False))
        q.append(cyl('clock', 0.82, 0.08, (0, y - 0.08, dz + 1.4), M['clock_lit'], rot=(math.pi / 2, 0, 0), seg=32))
        q.append(torus('clock_ring', 0.82, 0.07, (0, y - 0.12, dz + 1.4), M['gold'], rot=(math.pi / 2, 0, 0), segU=32, segV=6))
        for h_ in range(12):
            a_ = h_ * math.pi / 6
            q.append(box('tick', (0.06, 0.04, 0.16), (math.sin(a_) * 0.66, y - 0.14, dz + 1.4 + math.cos(a_) * 0.66), M['iron'], rot=(0, a_, 0), smooth=False))
        q.append(box('hand_h', (0.08, 0.04, 0.45), (0.15, y - 0.17, dz + 1.4 + 0.14), M['gold'], rot=(0, math.radians(-50), 0), smooth=False))
        q.append(box('hand_m', (0.06, 0.04, 0.66), (-0.04, y - 0.19, dz + 1.4 + 0.3), M['gold'], rot=(0, math.radians(8), 0), smooth=False))
        q.append(sphere('dormer_knob', 0.12, (0, y - 0.05, dz + 4.05), M['gold'], seg=10, rings=6))
        return q

    tparts = face_parts(tower_face, hw)
    for o in tparts:
        o.matrix_basis = Matrix.Translation((tu, tv, 0)) @ o.matrix_basis
    p += tparts
    # the spire: eaves, the steep square hip, then pinched into the octagonal needle
    p.append(box('spire_eaves', (tw + 0.7, tw + 0.7, 0.3), (tu, tv, zt + 0.25), M['slate_trim'], smooth=False))
    HIP_H, NEEDLE_H, NR = 5.2, 16.5, 1.9
    hip = cyl('spire_hip', (hw + 0.3) * math.sqrt(2), HIP_H, (tu, tv, zt + 0.4 + HIP_H / 2), TS, seg=4, r2=NR * 1.08, smooth=False)
    hip.rotation_euler = (0, 0, math.pi / 4)
    p.append(hip)
    nb = zt + 0.4 + HIP_H
    p.append(cyl('needle_ring', NR + 0.15, 0.35, (tu, tv, nb), M['slate_trim'], seg=8, smooth=False))
    nd = cyl('needle', NR, NEEDLE_H, (tu, tv, nb + NEEDLE_H / 2), TS, seg=8, r2=0.05, smooth=False)
    nd.rotation_euler = (0, 0, math.pi / 8)
    p.append(nd)
    for row, (hz, r_) in enumerate(((3.0, 1.55), (8.0, 1.0))):   # two rows of little lucarnes on the needle
        for k in range(4):
            a_ = k * math.pi / 2 + (math.pi / 4 if row else 0)
            d = V((math.cos(a_), math.sin(a_), 0))
            cpos = V((tu, tv, nb + hz)) + d * r_
            lu = box('lucarne', (0.5, 0.42, 0.75), cpos, TS, smooth=False)
            lu.rotation_euler = (0, 0, a_)
            p.append(lu)
            p.append(_moved(box('lucarne_hole', (0.06, 0.26, 0.42), (0, 0, 0), M['iron'], smooth=False), cpos + d * 0.26, rz=a_))
    top = nb + NEEDLE_H
    p.append(sphere('orb', 0.3, (tu, tv, top + 0.05), M['gold'], seg=16, rings=8))
    p.append(tube('rod', (tu, tv, top), (tu, tv, top + 2.4), 0.05, M['gold'], seg=6))
    p.append(box('cross', (0.08, 1.1, 0.08), (tu, tv, top + 1.5), M['gold'], smooth=False))
    cock = extrude_profile('cock', [(-0.55, 0), (0.45, 0), (0.6, 0.38), (0.28, 0.33), (0.12, 0.72), (-0.22, 0.45), (-0.6, 0.66)], 0.05, M['gold'])
    cock.location = (tu, tv, top + 2.4)
    p.append(cock)

    o = join(p, 'GroteKerk')
    o.matrix_world = Matrix.Translation((c.x, c.y, 0)) @ Matrix.Rotation(ang, 4, 'Z')
    lib.box_uv(o, 2.0)
    lib.set_parent(o, groups['Buildings'])
    tower_world = Matrix.Translation((c.x, c.y, 0)) @ Matrix.Rotation(ang, 4, 'Z') @ V((tu, tv, 0))
    markers['tower'] = tower_world
    markers['church_c'] = c
    markers['church_ang'] = ang
    return o


def _moved(o, loc, rz=0.0):
    o.location = loc
    o.rotation_euler = (o.rotation_euler.x, o.rotation_euler.y, rz)
    return o


def sint_jacobus(bd, groups):
    """The Sint Jacobus de Meerdere: a dark brick block (1930s) with big round windows, a round-arched arcade at
    the foot and two squat square towers with round openings."""
    c, ang = church_frame(bd)
    p = [extrude_poly('Jacobus_body', bd['pts'], 15.0, 'brick_brown', top='leien')]
    P = bd['pts']
    for i in range(len(P)):
        a, b = P[i], P[(i + 1) % len(P)]
        L = (b - a).length
        if L < 8:
            continue
        d = (b - a) / L
        n = V((d.y, -d.x))
        rz = math.atan2(n.y, n.x) + math.pi / 2
        k = max(1, int(L / 9))
        for j in range(k):
            m = a + d * (L * (j + 0.5) / k) + n * 0.12
            p.append(_moved(cyl('rose', 2.2, 0.2, (0, 0, 0), M['win_lit'], rot=(math.pi / 2, 0, 0), seg=24), (m.x, m.y, 9.0), rz=rz))
            p.append(_moved(torus('rose_ring', 2.25, 0.18, (0, 0, 0), M['stone_dark'], rot=(math.pi / 2, 0, 0), segU=24, segV=4), (m.x, m.y, 9.0), rz=rz))
        for j in range(int(L / 2.6)):
            m = a + d * (1.3 + j * 2.6) + n * 0.1
            p.append(_moved(extrude_profile('arcade', round_arch(1.8, 2.8), 0.2, M['door_black']), (m.x, m.y, 0.0), rz=rz))
    for k, off in enumerate((-6.0, 6.0)):
        tc = c + V((math.cos(ang), math.sin(ang))) * off
        p.append(box('jtower', (6.0, 6.0, 4.5), (tc.x, tc.y, 17.2), M['brick_brown'], rot=(0, 0, ang), smooth=False))
        for q in range(4):
            a_ = ang + q * math.pi / 2
            dd = V((math.cos(a_), math.sin(a_)))
            for j in (-1, 1):
                pp = tc + dd * 3.02 + V((-dd.y, dd.x)) * j * 1.3
                p.append(_moved(cyl('jt_hole', 0.55, 0.1, (0, 0, 0), M['iron'], rot=(math.pi / 2, 0, 0), seg=14), (pp.x, pp.y, 18.0), rz=a_ + math.pi / 2))
        p.append(box('jtower_cap', (6.3, 6.3, 0.3), (tc.x, tc.y, 19.6), M['stone_dark'], rot=(0, 0, ang), smooth=False))
    o = join(p, 'SintJacobus')
    lib.box_uv(o, 2.0)
    lib.set_parent(o, groups['Buildings'])
    return o


def copper_lantern(bd, groups):
    """The little green copper lantern above the far end of the Oude Markt (photo 3)."""
    c = sum(bd['pts'], V((0, 0))) / len(bd['pts'])
    H = bd.get('H', 14.0)
    p = [box('lt_base', (3.0, 3.0, 1.2), (c.x, c.y, H + 0.6), M['plaster_white'], smooth=False),
         cyl('lt_drum', 1.1, 2.2, (c.x, c.y, H + 2.3), M['copper'], seg=8),
         cyl('lt_dome', 1.3, 1.4, (c.x, c.y, H + 4.1), M['copper'], seg=8, r2=0.35),
         cyl('lt_top', 0.35, 1.0, (c.x, c.y, H + 5.3), M['copper'], seg=8, r2=0.05),
         sphere('lt_knob', 0.18, (c.x, c.y, H + 5.85), M['gold'], seg=10, rings=6)]
    for k in range(8):
        a_ = k * math.pi / 4
        p.append(box('lt_win', (0.08, 0.5, 1.2), (c.x + math.cos(a_) * 1.08, c.y + math.sin(a_) * 1.08, H + 2.3), M['iron'], rot=(0, 0, a_), smooth=False))
    o = join(p, 'CopperLantern')
    lib.box_uv(o, 2.0)
    lib.set_parent(o, groups['Buildings'])
    return o


# ================================================================ the Brandmonument

def _figure(p, base, facing, mat, lean=0.0, scale=1.0, arm_up=False):
    """A seated bronze figure (cartoon-simple): hips at `base`, looking along `facing` (2D angle)."""
    ca, sa = math.cos(facing), math.sin(facing)
    L = lambda x, y, z: V((base.x + (x * ca - y * sa) * scale, base.y + (x * sa + y * ca) * scale, base.z + z * scale))
    p.append(capsule('fig_torso', L(0, 0, 0.15), L(0.08 + lean, 0, 0.72), 0.2, 0.17, mat, seg=12, rings=8))
    p.append(sphere('fig_head', 0.15, L(0.12 + lean * 1.3, 0, 0.98), mat, seg=12, rings=8))
    for side in (-1, 1):
        p.append(capsule('fig_thigh', L(0.0, side * 0.12, 0.12), L(0.42, side * 0.14, 0.1), 0.1, 0.09, mat, seg=8, rings=6))
        p.append(capsule('fig_shin', L(0.42, side * 0.14, 0.1), L(0.5, side * 0.15, -0.38), 0.08, 0.07, mat, seg=8, rings=6))
        hand = L(0.42, side * 0.1, 0.18) if not (arm_up and side > 0) else L(0.25 + lean, 0.28, 1.05)
        p.append(capsule('fig_arm', L(0.06 + lean * 0.8, side * 0.2, 0.62), hand, 0.06, 0.05, mat, seg=8, rings=6))
    # the drapery over the knees
    p.append(sphere('fig_cloth', 0.26, L(0.3, 0, 0.12), mat, scale=(1.3, 1.25, 0.45), seg=10, rings=6))


def brandmonument(c):
    """The Brandmonument (Ludwig Nick, 1912, after the 1862 fire), after Nick's drawing: steps, a tall square
    shaft with an inscription panel, a wider block carrying the bronze reliefs (flames, men fighting the fire,
    women fleeing), a cornice, and a seated bronze group on top. About 6.5 m."""
    st, dark, br = M['monument_stone'], M['zandsteen_dark'], M['bronze_patina']
    p = [box('step1', (3.3, 3.3, 0.24), (0, 0, 0.12), st, smooth=False),
         box('step2', (2.7, 2.7, 0.24), (0, 0, 0.36), st, smooth=False),
         box('plinth', (2.1, 2.1, 0.55), (0, 0, 0.75), st, smooth=False),
         box('plinth_mould', (2.2, 2.2, 0.12), (0, 0, 1.06), st, smooth=False),
         box('shaft', (1.6, 1.6, 2.5), (0, 0, 2.37), st, smooth=False),
         box('block', (2.05, 2.05, 1.15), (0, 0, 4.2), st, smooth=False),
         box('block_base', (2.15, 2.15, 0.12), (0, 0, 3.62), st, smooth=False),
         box('cornice', (2.4, 2.4, 0.18), (0, 0, 4.86), st, smooth=False),
         box('cornice2', (2.25, 2.25, 0.12), (0, 0, 5.01), st, smooth=False),
         box('dado', (1.75, 1.2, 0.3), (0, 0, 5.22), st, smooth=False)]
    for k in range(4):
        a_ = k * math.pi / 2
        d = V((math.cos(a_), math.sin(a_), 0))
        side = V((-d.y, d.x, 0))
        rot = (0, 0, a_ + math.pi / 2)
        # corner pilasters of the shaft, the recessed inscription panel
        for sgn in (-1, 1):
            p.append(_moved(box('pilaster', (0.22, 0.08, 2.3), (0, 0, 0), st, smooth=False), d * 0.82 + side * sgn * 0.62 + V((0, 0, 2.35)), rz=a_ + math.pi / 2))
        p.append(_moved(box('panel', (0.95, 0.06, 1.7), (0, 0, 0), dark, smooth=False), d * 0.79 + V((0, 0, 2.35)), rz=a_ + math.pi / 2))
        p.append(text('inscr', '1862', 0.22, d * 0.83 + V((0, 0, 2.75)), M['gold'], rot=(math.pi / 2, 0, a_ + math.pi / 2), extrude=0.01))
        p.append(text('inscr2', '1912', 0.16, d * 0.83 + V((0, 0, 2.0)), M['gold'], rot=(math.pi / 2, 0, a_ + math.pi / 2), extrude=0.01))
        # the bronze relief: a dark green panel with lumpy figures and flames
        p.append(_moved(box('relief', (1.7, 0.08, 0.82), (0, 0, 0), br, smooth=False), d * 1.03 + V((0, 0, 4.2)), rz=a_ + math.pi / 2))
        for j in range(5):
            x = (j - 2) * 0.32
            h = 0.32 + 0.1 * ((j * 7) % 3)
            fig = sphere('relief_fig', 0.1, d * 1.07 + side * x + V((0, 0, 3.98 + h / 2)), br, scale=(1, 0.9, h / 0.2), seg=8, rings=5)
            fig.scale = (0.35 if abs(d.x) > 0.5 else 0.9, 0.35 if abs(d.y) > 0.5 else 0.9, h / 0.2)
            p.append(fig)
            hd = sphere('relief_head', 0.07, d * 1.07 + side * x + V((0, 0, 4.05 + h)), br, seg=8, rings=5)
            hd.scale = (0.5 if abs(d.x) > 0.5 else 1, 0.5 if abs(d.y) > 0.5 else 1, 1)
            p.append(hd)
        for j in range(3):
            p.append(cyl('relief_flame', 0.1, 0.35, d * 1.08 + side * ((j - 1) * 0.55) + V((0, 0, 4.48)), br, r2=0.01, seg=6))
    # the seated group on top: two figures side by side, one raising an arm
    _figure(p, V((-0.05, -0.28, 5.45)), 0.0, br, lean=0.05, scale=1.15)
    _figure(p, V((-0.05, 0.3, 5.45)), 0.0, br, lean=0.12, scale=1.1, arm_up=True)
    o = join(p, 'Brandmonument')
    o.location = (c.x, c.y, 0)
    lib.box_uv(o, 2.0)
    return o


# ================================================================ props

def prop_lamp_om():
    """The square's lamp posts (photo 4): a slim black mast with a cylindrical lantern straight on top."""
    p = [tube('pole', (0, 0, 0), (0, 0, 4.6), 0.075, M['iron'], r2=0.055, seg=10),
         cyl('foot', 0.16, 0.6, (0, 0, 0.3), M['iron'], seg=10),
         cyl('collar', 0.1, 0.15, (0, 0, 4.6), M['iron'], seg=10),
         cyl('head', 0.2, 0.75, (0, 0, 5.05), M['iron'], seg=14),
         cyl('glow', 0.205, 0.45, (0, 0, 5.0), M['lamp_glow'], seg=14),
         cyl('cap', 0.24, 0.12, (0, 0, 5.46), M['iron'], seg=14, r2=0.16)]
    return join(p, 'LampOM')


# ================================================================ the guests on the terraces

GUEST_COUNT = [0]
GUEST_POSES = [('Ride', 0), ('Ride', 0), ('Phone', 10), ('ShakeFist', 20), ('Shock', 12), ('Ride', 0)]
GUEST_TOPS = ['#1a1a20', '#e9e9ec', '#c8302a', '#2b5a8c', '#2d6a45', '#f4cf3a', '#f08a24', '#ff6fb5', '#7a5cff', '#5d6066', '#6b1d2a', '#35c2c2']
GUEST_SKIN = ['#f6d7c3', '#efc3a4', '#e6b18f', '#d9a07a', '#c98d62', '#a06640', '#8a5536', '#5a3526']
GUEST_HAIR = ['#1d1714', '#3b2a20', '#5a3d2b', '#a5774c', '#d8b276', '#9c3b22', '#d8d8d8', '#e8e8e8']
GUEST_BOTTOM = ['#2b4a7a', '#1a1a20', '#3b5f94', '#5d6066', '#c9b48a', '#2a2a2e']


def make_guests(n=18, tris=2600):
    """Seated, posed, decimated copies of the fatbikers (assets/models/riders.glb): static terrace guests.
    Each template is one mesh in shared recoloured materials, placed many times as linked duplicates."""
    import crowdkit as ck
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, 'assets', 'models', 'riders.glb'))
    imported = [o for o in bpy.data.objects if o not in before]
    roots = {o.name.split('.')[0]: o for o in imported if o.name.startswith('Rider_V')}
    grng = random.Random(77)
    mat_cache = {}

    def flat_color(m):
        """The kit material's own colour: the constant going into its AO multiply (or the BSDF's)."""
        for nd in (m.node_tree.nodes if m.node_tree else []):
            if nd.type == 'MIX' and getattr(nd, 'data_type', '') == 'RGBA':
                for i in (6, 7):
                    if not nd.inputs[i].links:
                        return tuple(nd.inputs[i].default_value)
        b = next((nd for nd in m.node_tree.nodes if nd.type == 'BSDF_PRINCIPLED'), None) if m.node_tree else None
        return tuple(b.inputs['Base Color'].default_value) if b else (0.6, 0.6, 0.6, 1.0)

    def recolor(m, col):
        """A plain material (the exporter must see the colour; the baked AO rides in COLOR_0 and the game multiplies it)."""
        base = m.name.split('.')[0]
        key = (base, col)
        if key not in mat_cache:
            c = bpy.data.materials.new(f'Guest_{base}_{col[1:] if col else "k"}')
            b = lib._principled(c)
            rgba = (*lib.hex_rgb(col), 1) if col else flat_color(m)
            b.inputs['Base Color'].default_value = rgba
            c.diffuse_color = rgba
            src = next((nd for nd in m.node_tree.nodes if nd.type == 'BSDF_PRINCIPLED'), None) if m.node_tree else None
            for inp in ('Roughness', 'Metallic', 'Emission Strength'):
                if src and inp in src.inputs and inp in b.inputs:
                    b.inputs[inp].default_value = src.inputs[inp].default_value
            if src and 'Emission Color' in src.inputs:
                b.inputs['Emission Color'].default_value = src.inputs['Emission Color'].default_value
            mat_cache[key] = c
        return mat_cache[key]

    scene = bpy.context.scene
    out = []
    ids = sorted(roots)
    for k in range(n):
        vid = ids[k % len(ids)]
        root = roots[vid]
        rig = next((o for o in root.children_recursive if o.type == 'ARMATURE'), None)
        pose, frame, *legs = GUEST_POSES[grng.randrange(len(GUEST_POSES))]   # optional third: another pose for the legs

        def strike(name, at):
            act = bpy.data.actions.get(f'{vid.removeprefix("Rider_")}_{name}')
            if rig and act:
                if rig.animation_data is None:
                    rig.animation_data_create()
                for tr in rig.animation_data.nla_tracks:   # the importer's NLA strips would win from the action
                    tr.mute = True
                rig.animation_data.action = act
                if getattr(act, 'slots', None):
                    rig.animation_data.action_slot = act.slots[0]
            scene.frame_set(at)
            bpy.context.view_layer.update()
            return bpy.context.evaluated_depsgraph_get()

        cols = {'Skin': grng.choice(GUEST_SKIN), 'Hair': grng.choice(GUEST_HAIR), 'Top': grng.choice(GUEST_TOPS),
                'Bottom': grng.choice(GUEST_BOTTOM), 'Cap': grng.choice(GUEST_TOPS), 'Shoe': '#f7f7f5'}
        cols.update({'SkinShade': cols['Skin'], 'Brow': cols['Hair'], 'TopTrim': '#f4f4f4', 'BottomTrim': '#f4f4f4'})
        shades = grng.random() < 0.3
        parts = []
        meshes = [o for o in root.children_recursive if o.type == 'MESH']
        meshes.sort(key=lambda o: 'Leg' in o.name)   # the legs last, they may need another pose
        dg = strike(pose, frame)
        for o in meshes:
            if legs and 'Leg' in o.name:
                dg = strike(legs[0], 1)
            nm = o.name.split('.')[0]
            if 'Knife' in nm or ('Phone' in nm and pose != 'Phone') or ('Sunglasses' in nm and not shades):
                continue
            me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), depsgraph=dg)
            me.transform(o.matrix_world)
            srcm = [sl.material for sl in o.material_slots]   # the evaluated copy comes without its materials
            while len(me.materials) < len(srcm):
                me.materials.append(None)
            for i, m in enumerate(srcm):
                me.materials[i] = m
            for i, m in enumerate(me.materials):
                if m is None:
                    continue
                key = m.name.split('.')[0].split('_')[0]
                me.materials[i] = recolor(m, cols.get(key))
            parts.append(lib.link(bpy.data.objects.new('gpart', me)))
        g = join(parts, f'Guest_{k:02d}')

        tri = sum(len(pl.vertices) - 2 for pl in g.data.polygons)
        if tri > tris:
            dm = g.modifiers.new('dec', 'DECIMATE')
            dm.ratio = tris / tri
            mats = list(g.data.materials)
            lib.bake(g)   # (the baked copy loses its materials: put them back)
            while len(g.data.materials) < len(mats):
                g.data.materials.append(None)
            for i, m in enumerate(mats):
                g.data.materials[i] = m
        out.append(g)
    for o in imported:
        bpy.data.objects.remove(o, do_unlink=True)
    return out


def prop_beer():
    """A pint of Grolsj with a head of foam, and a coaster."""
    p = [cyl('glass', 0.04, 0.16, (0, 0, 0.84), M['beer'], seg=10, r2=0.045),
         cyl('foam', 0.046, 0.03, (0, 0, 0.935), M['foam'], seg=10),
         cyl('coaster', 0.055, 0.005, (0, 0, 0.772), M['white'], seg=10)]
    return join(p, 'Beer')


def prop_tree_lights():
    """Strings of little white lights draped through a tree's crown (the night photo), for the tree prop at scale 1."""
    r = random.Random(5)
    p = []
    for k in range(70):
        a = r.uniform(0, math.tau)
        el = r.uniform(-0.35, 0.9)
        rr = r.uniform(0.85, 1.0)
        q = V((math.cos(a) * math.cos(el) * 2.3 * rr, math.sin(a) * math.cos(el) * 2.3 * rr, 5.9 + math.sin(el) * 1.5 * rr))
        p.append(ico('fairy', 0.05, q, M['bulb'], subdiv=0))
    for k in range(34):   # wound round the trunk (photo 7)
        t = k / 33
        p.append(ico('fairy', 0.045, (math.cos(t * 22) * 0.3, math.sin(t * 22) * 0.3, 0.6 + t * 2.4), M['bulb'], subdiv=0))
    for b in range(4):    # and out along the main branches
        a = b * math.pi / 2 + 0.5
        for k in range(10):
            t = k / 9
            q = V((0, 0, 2.9)).lerp(V((math.cos(a) * 1.5, math.sin(a) * 1.5, 5.0)), t)
            p.append(ico('fairy', 0.045, q + V((math.cos(t * 12) * 0.12, math.sin(t * 12) * 0.12, 0)), M['bulb'], subdiv=0))
    return join(p, 'TreeLights')


def prop_heater():
    p = [cyl('h_base', 0.28, 0.12, (0, 0, 0.06), M['iron'], seg=12),
         tube('h_pole', (0, 0, 0.1), (0, 0, 1.9), 0.07, M['iron'], seg=8),
         cyl('h_glow', 0.12, 0.35, (0, 0, 2.05), M['heater_glow'], seg=10),
         cyl('h_hood', 0.45, 0.2, (0, 0, 2.35), M['iron'], r2=0.08, seg=16)]
    return join(p, 'Heater')


def prop_chair_om(mat):
    p = [box('seat', (0.42, 0.42, 0.05), (0, 0, 0.46), M[mat], smooth=False),
         box('back', (0.05, 0.42, 0.38), (-0.2, 0, 0.7), M[mat], smooth=False)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.append(tube('leg', (sx * 0.17, sy * 0.17, 0.44), (sx * 0.19, sy * 0.19, 0), 0.015, M['iron'], seg=4, caps=False))
    return join(p, 'Chair_' + mat)


def prop_table_om():
    p = [box('top', (0.75, 0.75, 0.04), (0, 0, 0.75), M['table_wood'], smooth=False),
         tube('leg', (0, 0, 0), (0, 0, 0.73), 0.035, M['iron'], seg=6, caps=False),
         cyl('foot', 0.28, 0.03, (0, 0, 0.015), M['iron'], seg=8)]
    return join(p, 'TableOM')


def prop_parasol_sq(mat, size=3.0):
    """A big square cafe parasol with a little string of bulbs under the rim."""
    h = 2.6
    p = [tube('pole', (0, 0, 0), (0, 0, h + 0.3), 0.04, M['wood_light'], seg=8),
         cyl('base', 0.35, 0.1, (0, 0, 0.05), M['iron'], seg=12)]
    cnp = cyl('canopy', size * 0.71, 0.55, (0, 0, h + 0.05), M[mat], seg=4, r2=0.05, smooth=False)
    cnp.rotation_euler = (0, 0, math.pi / 4)
    p.append(cnp)
    for s in range(4):
        a_ = s * math.pi / 2
        d = V((math.cos(a_), math.sin(a_), 0))
        side = V((-d.y, d.x, 0))
        p.append(box('flap', (0.02, size, 0.22), (d * size / 2 + V((0, 0, h - 0.33)))[:], M[mat], rot=(0, 0, a_), smooth=False))
        for k in range(3):
            q = d * (size / 2 - 0.08) + side * ((k + 0.5) / 3 - 0.5) * size + V((0, 0, h - 0.5))
            p.append(ico('bulb', 0.05, q, M['bulb'], subdiv=0))
    return join(p, 'Parasol_' + mat)


def prop_barrel_planter():
    p = [cyl('barrel', 0.36, 0.8, (0, 0, 0.4), M['barrel'], seg=14),
         torus('hoop', 0.37, 0.02, (0, 0, 0.18), M['iron'], segU=20, segV=4),
         torus('hoop', 0.37, 0.02, (0, 0, 0.62), M['iron'], segU=20, segV=4)]
    for _ in range(10):
        p.append(ico('plant', rng.uniform(0.14, 0.22), (rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2), 0.85 + rng.uniform(0, 0.25)), M[rng.choice(['leaf', 'leaf_dark'])], subdiv=1))
    return join(p, 'BarrelPlanter')


def prop_ban_sign():
    """'Verboden voor fatbikes': a round red-rimmed sign with a fat-tyred bike, and an extra board below."""
    p = [tube('pole', (0, 0, 0), (0, 0, 2.9), 0.04, M['pole_grey'], seg=8),
         cyl('disc', 0.36, 0.03, (0, -0.06, 2.55), M['sign_disc'], rot=(math.pi / 2, 0, 0), seg=28),
         torus('ring', 0.32, 0.055, (0, -0.08, 2.55), M['sign_red_ring'], rot=(math.pi / 2, 0, 0), segU=28, segV=6)]
    # the fatbike glyph: two fat wheels, a frame, a rider-less seat
    for x in (-0.13, 0.13):
        p.append(torus('wheel', 0.075, 0.03, (x, -0.1, 2.5), M['sign_black_glyph'], rot=(math.pi / 2, 0, 0), segU=16, segV=4))
    p.append(box('frame', (0.26, 0.015, 0.03), (0, -0.1, 2.57), M['sign_black_glyph'], smooth=False))
    p.append(box('frame2', (0.02, 0.015, 0.12), (-0.02, -0.1, 2.6), M['sign_black_glyph'], rot=(0, 0.4, 0), smooth=False))
    p.append(box('bar', (0.02, 0.015, 0.12), (0.12, -0.1, 2.61), M['sign_black_glyph'], smooth=False))
    p.append(box('seat', (0.08, 0.015, 0.02), (-0.06, -0.1, 2.66), M['sign_black_glyph'], smooth=False))
    p.append(box('board', (0.72, 0.03, 0.34), (0, -0.06, 2.0), M['sign_disc'], smooth=False))
    p.append(text('board_t1', 'FATBIKES', 0.13, (0, -0.085, 2.07), M['sign_black_glyph'], extrude=0.004))
    p.append(text('board_t2', 'VERBODEN!', 0.11, (0, -0.085, 1.93), M['sign_red_ring'], extrude=0.004))
    return join(p, 'BanSign')


def prop_rack_om():
    p = []
    for i in range(5):
        x = i * 0.8
        p.append(torus('hoop', 0.38, 0.025, (x, 0, 0.42), M['iron'], rot=(math.pi / 2, 0, 0), segU=12, segV=4, arc=(0, math.pi)))
    p.append(box('rail', (3.6, 0.05, 0.05), (1.6, 0, 0.05), M['iron'], smooth=False))
    return join(p, 'RackOM')


def string_lights(a, b, sag=0.7, n=None, name='StringLights'):
    a, b = V(a), V(b)
    L = (b - a).length
    n = n or max(6, int(L / 0.9))
    pts = [a.lerp(b, i / 24) - V((0, 0, sag * 4 * (i / 24) * (1 - i / 24))) for i in range(25)]
    p = [tube('cable', pts[i], pts[i + 1], 0.008, M['iron'], seg=4) for i in range(24)]
    for k in range(n):
        t = (k + 0.5) / n
        c = a.lerp(b, t) - V((0, 0, sag * 4 * t * (1 - t)))
        p.append(sphere('bulb', 0.06, c - V((0, 0, 0.08)), M['bulb'], seg=6, rings=4))
    return join(p, name)


def orange_bunting(a, b, sag=1.2, name='Feest_Bunting'):
    """Kingsday / liberation-day bunting: orange, red, white and blue pennants (hidden until the party)."""
    a, b = V(a), V(b)
    n = int((b - a).length / 0.5)
    pts = [a.lerp(b, i / n) - V((0, 0, sag * 4 * (i / n) * (1 - i / n))) for i in range(n + 1)]
    p = [tube('string', pts[i], pts[i + 1], 0.01, M['iron'], seg=4) for i in range(n)]
    d = (b - a).normalized()
    ang = math.atan2(d.y, d.x)
    cols = ['fab_orange', 'flag_red', 'flag_white', 'flag_blue', 'fab_orange']
    for i in range(n):
        tri = extrude_profile('pennant', [(-0.19, 0), (0.19, 0), (0, -0.44)], 0.01, M[cols[i % len(cols)]])
        tri.location = (pts[i] + pts[i + 1]) / 2
        tri.rotation_euler = (0, 0, ang)
        p.append(tri)
    return join(p, name)


def dutch_flag(base, out_dir, name='Feest_Flag'):
    base, d = V(base), V((out_dir[0], out_dir[1], 0)).normalized()
    tip = base + d * 2.2 + V((0, 0, 1.5))
    p = [tube('flagpole', base, tip, 0.03, M['wood_light'], seg=6), sphere('flagknob', 0.05, tip, M['gold'], seg=8, rings=4)]
    pole_dir = (tip - base).normalized()
    ang = math.atan2(d.y, d.x)
    for i, m in enumerate(('flag_red', 'flag_white', 'flag_blue')):
        c = base + pole_dir * 1.7 - V((0, 0, 0.2 + i * 0.36))
        p.append(box('flag', (1.5, 0.015, 0.36), c, M[m], rot=(0, 0, ang), smooth=False))
    c = base + pole_dir * 2.4 - V((0, 0, 1.35))
    p.append(box('wimpel', (2.2, 0.015, 0.14), c - d * 0.3, M['fab_orange'], rot=(0, 0, ang), smooth=False))
    return join(p, name)


# ================================================================ scene assembly

def build():
    lib.reset_scene()
    make_materials()
    sq.BUILDINGS.clear()
    sq.SIDEWALKS.clear()
    root = lib.empty('Square')
    groups = {k: lib.empty(k, parent=root) for k in ('Ground', 'Buildings', 'Props', 'Markers', 'Feest')}
    markers = {}

    blds = load_buildings()
    facade_edges(blds)
    print(f'[oudemarkt] {len(blds)} buildings, {sum(len(b["fronts"]) for b in blds)} visible facades')

    # --- ground: the whole old centre paved in dark klinkers, with a grey gutter line along the facades
    g = box('Ground_Klinkers', (240, 257, 0.2), (0, 16.5, -0.1), M['klinkers_om'], smooth=False)   # y -112 .. 145
    lib.box_uv(g, 2.0)
    lib.set_parent(g, groups['Ground'])
    cap = box('Cap_ParkS', (240, 60, 0.2), (0, -142, -0.1), M['grass_om'], smooth=False)
    lib.box_uv(cap, 2.0)
    lib.set_parent(cap, groups['Ground'])
    for o in boulevard():
        lib.set_parent(o, groups['Ground'])

    # --- buildings
    kerk = next(b for b in blds if b['id'] == 1557522979)
    grote_kerk(kerk, groups, markers)
    jac = next((b for b in blds if b['id'] == 272582999), None)
    if jac:
        sint_jacobus(jac, groups)
    store = next(b for b in blds if b['id'] % 10000 == STOERIS_ID)
    stoeris_store(store, groups, markers)
    city(blds, groups)
    # the green copper lantern closing the view down the Oude Markt (photo 3): on the building facing up the street
    vista = min((b for b in blds if b.get('spec') and not b['church']), key=lambda b: (sum(b['pts'], V((0, 0))) / len(b['pts']) - V((-4.0, 98.0))).length)
    copper_lantern(vista, groups)

    # --- props
    props = []
    P = lambda src, loc, rz=0.0, s=1.0: props.append(instance(src, src.name + '_i', loc, rz, s))
    tree, lamp, heater, table = sq.prop_tree(), prop_lamp_om(), prop_heater(), prop_table_om()
    tree_lights = prop_tree_lights()
    guests = make_guests(18, 2800)
    beer = prop_beer()
    seat = V((0.0, -11.55))

    def seat_guest(q, rz, table_pt):
        """Maybe a guest on the chair at q (facing rz), and then a beer in front of them. Busier near you."""
        dist = (q - seat).length
        chance = 0.85 if dist < 25 else (0.65 if dist < 45 else 0.0)
        if rng.random() > chance or dist < 2.8 or GUEST_COUNT[0] >= 150:
            return
        GUEST_COUNT[0] += 1
        P(rng.choice(guests), (q.x, q.y, -0.37), rz)
        b = q.lerp(table_pt, 0.62) + V((rng.uniform(-0.12, 0.12), rng.uniform(-0.12, 0.12)))
        P(beer, (b.x, b.y, 0), rng.uniform(0, 6.28))
    chairs = {m: prop_chair_om(m) for m in ('chair_orange', 'chair_black')}
    parasols = {m: prop_parasol_sq(m) for m in ('parasol_cream', 'parasol_red', 'parasol_black')}
    barrel, ban, rack = prop_barrel_planter(), prop_ban_sign(), prop_rack_om()
    bikes = [sq.prop_omafiets(f) for f in ('bike_black', 'bike_green', 'bike_blue', 'bike_red')]
    bin_ = sq.prop_bin()
    templates = guests + [beer, tree, tree_lights, lamp, heater, table, barrel, ban, rack, bin_] + list(chairs.values()) + list(parasols.values()) + bikes

    mon = brandmonument(G((-41.6, 19.6)))
    lib.set_parent(mon, groups['Props'])
    markers['monument'] = mon.location.xy.copy()

    def clear_of_buildings(pt, r=1.5):
        return not any(_inside(pt + V((dx, dy)), b['pts']) for b in blds for dx, dy in ((r, 0), (-r, 0), (0, r), (0, -r), (0, 0)))

    # the big lime trees, where OSM has them; not on the campaign's walk in, nor in the way of its ambush or the party
    keep_clear = [(V(NOORDERHAGEN[i]) + V((0, -4)), V(NOORDERHAGEN[i + 1]) + V((0, -4))) for i in range(len(NOORDERHAGEN) - 1)]
    keep_clear = [((a.x, a.y), (b.x, b.y)) for a, b in keep_clear] + [(BOLWERK[i], BOLWERK[i + 1]) for i in range(len(BOLWERK) - 1)]
    keep_clear += [((-17.8, -104), (-13.5, -80)), ((-13.5, -80), (-6.5, -54)), ((-6.5, -54), (-1.0, -34)), ((-6.5, -54), (-3.0, -36)),
                  ((-1.0, -34), (0.0, -11.55)), ((0.0, -11.55), (8.0, 1.5)), ((8.0, 1.5), (9.5, 8.0)), ((9.5, 8.0), (4.0, 17.5)),
                  ((4.0, 17.5), (-3.0, 13.0))]

    def near_walk(q, r=6.5):
        for a, b in keep_clear:
            a, b = V(a), V(b)
            ab = b - a
            u = max(0.0, min(1.0, (q - a).dot(ab) / max(ab.length_squared, 1e-6)))
            if (a + ab * u - q).length < r:
                return True
        return False

    for t in DATA['trees']:
        q = G(t)
        if -100 < q.x < 100 and -100 < q.y < 120 and clear_of_buildings(q, 1.0) and not near_walk(q):
            rz_, sc_ = rng.uniform(0, 6.28), rng.uniform(1.9, 2.3)   # the old limes are 15-18 m tall
            P(tree, (q.x, q.y, 0), rz_, sc_)
            if (q - V((2.0, 12.0))).length < 45:
                P(tree_lights, (q.x, q.y, 0), rz_, sc_)

    # terraces in front of the cafes: rows of tables with chairs, square parasols, heaters, a barrel or two
    occupied = []
    door_p, door_n = markers['stoeris_door']
    door_side = V((-door_n.y, door_n.x))
    for k in range(0, 9):   # the way out of La Stoeris' shop stays clear: he and his staff ride out there
        for sd in (-1.4, 0.0, 1.4):
            occupied.append(door_p.xy + door_n * k * 1.2 + door_side * sd)

    def free(pt, r):
        return all((pt - o).length > r for o in occupied) and clear_of_buildings(pt, 0.8) and (pt - V((0, -11.55))).length > 1.2

    def terrace_for(bd, depth=7.0):
        a, b, n = main_front(bd)
        w = (b - a).length
        if w < 4.0:
            return
        spec = bd.get('spec', {})
        mat = 'parasol_red' if spec.get('awning', ('',))[0] == 'fab_red' else rng.choice(['parasol_cream', 'parasol_cream', 'parasol_black'])
        chair = rng.choice(['chair_orange', 'chair_orange', 'chair_black'])
        d = (b - a).normalized()
        rows = int(depth / 2.0)
        for r_ in range(rows):
            for k in range(max(1, int((w - 1.0) / 1.9))):
                pt = a + d * (0.9 + k * 1.9 + (r_ % 2) * 0.5) + n * (2.6 + r_ * 1.9)
                if (pt - a).dot(d) > w - 0.6 or not free(pt, 1.2):
                    continue
                occupied.append(pt)
                rz = math.atan2(d.y, d.x)
                P(table, (pt.x, pt.y, 0), rz)
                for s in (-1, 1):
                    q = pt + d * (s * 0.6)
                    P(chairs[chair], (q.x, q.y, 0), rz + (math.pi if s > 0 else 0))
                    seat_guest(q, rz + (math.pi if s > 0 else 0), pt)
                if (k + r_) % 2 == 0 and not spec.get('veranda'):   # veranda cafes keep their parasols folded (photo 6)
                    P(parasols[mat], (pt.x, pt.y, 0), rz)
        for k in range(0, max(1, int(w / 6))):
            pt = a + d * (2.5 + k * 6) + n * (2.2 + rows * 1.9 + 0.3)
            if free(pt, 1.0):
                P(heater, (pt.x, pt.y, 0))
                occupied.append(pt)
        pt = a + d * 0.5 + n * 2.0
        if free(pt, 0.8):
            P(barrel, (pt.x, pt.y, 0))
        # warm light spilling out of the cafe onto its terrace
        pool = ground_pool(f'Pool_{bd["id"]}', (a + d * w / 2 + n * 3.0), max(3.0, w * 0.45), M['pool_warm'], 0.45, sx=1.0, sy=0.7)
        pool.rotation_euler = (0, 0, 0)
        props.append(pool)

    for bd in blds:
        if bd.get('spec') and bd['spec']['gf'] == 'cafe' and bd['spec']['kind'] in ('cafe', 'bar', 'irish') and bd['fronts']:
            mid = (bd['fronts'][0][0] + bd['fronts'][0][1]) / 2
            if (mid - V((0, 10))).length < 75:
                terrace_for(bd)

    # your own table on the terrace in front of the bars behind you, with the waiter's parasol
    small = sq.prop_table(0.23, 'PlayerTableMesh')
    templates.append(small)
    props.append(instance(small, 'Player_Table', (-0.38, -11.0, 0)))
    props.append(instance(chairs['chair_orange'], 'Player_Chair', (0, -11.55, 0), math.pi / 2))
    props.append(instance(parasols['parasol_cream'], 'Player_Parasol', (-2.6, -13.4, 0), 0.0, 0.8))
    for x, y in ((-2.6, -11.2), (2.4, -11.3), (-2.4, -13.6), (2.6, -13.9)):   # (the gap behind you: the way in from the Bolwerkstraat)
        P(table, (x, y, 0), 0.2)
        P(chairs['chair_orange'], (x - 0.6, y, 0), 0.0)
        P(chairs['chair_orange'], (x + 0.6, y, 0), math.pi)
        seat_guest(V((x - 0.6, y)), 0.0, V((x, y)))
        seat_guest(V((x + 0.6, y)), math.pi, V((x, y)))
    P(heater, (1.6, -12.6, 0))
    P(heater, (-3.8, -12.9, 0))
    P(barrel, (-4.6, -11.0, 0))
    P(barrel, (4.3, -11.2, 0))
    props.append(string_lights((-6.0, -16.0, 3.6), (6.0, -16.5, 3.6), 0.5, name='StringLights_Seat'))
    props.append(ground_pool('Pool_Seat', (0, -12.5), 6.0, M['pool_warm'], 0.35))

    # lamp posts round the square and their pools of light
    for x, y in ((-12, 2), (14, -4), (22, 18), (-8, 22), (10, 34), (-30, 8), (-48, 10), (18, 52), (4, 70), (-2, -22), (-6, -40)):
        q = V((x, y))
        if clear_of_buildings(q, 0.5):
            P(lamp, (x, y, 0), rng.uniform(0, 6.28))
            props.append(ground_pool(f'Pool_Lamp_{x}_{y}', (x, y), 4.5, M['pool_warm'], 0.4))
    # bikes, lots of them, round the church and along the street (in racks and leaning anywhere)
    # the bikes parked all along the church (photo 2): rows against the walls, a little untidy
    kc, ka = markers['church_c'], markers['church_ang']
    ku, kv = V((math.cos(ka), math.sin(ka))), V((-math.sin(ka), math.cos(ka)))
    for (ua, ub, vv, sgn) in ((-2.0, 16.5, -10.4, -1), (-4.0, 16.0, 14.4, 1), (17.5, 27.5, -6.2, -1)):
        u = ua
        while u < ub:
            if rng.random() < 0.8:
                q = kc + ku * u + kv * vv
                if not _inside(q, kerk['pts']):
                    P(rng.choice(bikes), (q.x, q.y, 0), ka + math.pi / 2 * sgn + rng.uniform(-0.25, 0.25))
            u += rng.uniform(0.55, 0.9)
    for (x, y, rz) in ((-12, 34, -0.5), (-8, 42, -0.5), (-30, 22, -0.5), (26, 4, 1.4), (-4, 54, 1.6)):
        P(rack, (x, y, 0), rz)
        dd = V((math.cos(rz), math.sin(rz)))
        for i in range(5):
            if rng.random() < 0.85:
                q = V((x, y)) + dd * (i * 0.8)
                P(rng.choice(bikes), (q.x, q.y, 0), rz + math.pi / 2 + rng.uniform(-0.1, 0.1))
    # the 'fatbikes verboden' signs at every way in (they're the first thing the riders ignore)
    for x, y, rz in ((10, 46, math.pi), (24, -6, -math.pi / 2 - 0.3), (-26, 14, math.pi / 2 + 0.4), (-4, -28, 0.15), (3, 4, math.pi * 0.95)):
        P(ban, (x, y, 0), rz)
    for x, y in ((6, 12), (-14, 10), (16, 30)):
        P(bin_, (x, y, 0))

    # string lights over the cafe rows
    props.append(string_lights((24, 6, 5.2), (24, 26, 5.2), 0.8, name='StringLights_W'))
    props.append(string_lights((-22, -6, 5.0), (-40, 2, 5.0), 0.8, name='StringLights_N'))

    for o in props:
        lib.set_parent(o, groups['Props'])

    # --- the party (hidden until La Stoeris is beaten): flags on the facades, bunting across the square
    feest = []
    for bd in blds:
        if bd.get('spec') and bd['fronts']:
            a, b, n = main_front(bd)
            mid = (a + b) / 2
            if (mid - V((0, 15))).length < 70 and rng.random() < 0.75:
                base = mid + n * 0.1
                feest.append(dutch_flag((base.x, base.y, GF + 1.2), (n.x, n.y)))
    tower = markers['tower']
    for (ax, ay, bx, by) in ((-20, -8, 22, 2), (-16, 2, 24, 14), (-12, 12, 26, 26), (-6, 22, 24, 40), (tower.x + 3, tower.y - 4, 6, 8)):
        feest.append(orange_bunting((ax, ay, 6.5), (bx, by, 6.5), 1.4))
    for o in feest:
        lib.set_parent(o, groups['Feest'])

    for t in templates:
        t.location = (0, 0, -100)

    # --- markers
    mk = {'PlayerEye': (EYE.x, EYE.y, EYE.z), 'Square_Center': (markers['monument'].x, markers['monument'].y, 0),
          'Church_Tower': (tower.x, tower.y, 0)}
    for name, loc in mk.items():
        lib.empty(name, loc, parent=groups['Markers'])
    return root, templates, blds, markers


SHOTS = {
    'player_view': (EYE, EYE + V((0, 10, 0.4)), 18),
    'overview': (V((40, -50, 70)), V((-5, 25, 0)), 22),
    'look_left': (EYE, EYE + V((-10, 6, 0.6)), 18),
    'look_right': (EYE, EYE + V((10, 5, 0.4)), 18),
    'tower': (V((-2, 4, 1.7)), V((-16, 26, 18)), 24),
    'photo3': (V((3.0, -18.0, 1.8)), V((-4.0, 30.0, 8.0)), 16),
    'north_row': (V((-4, 12, 1.7)), V((-40, -12, 6)), 22),
    'store': (V((6, 10, 1.7)), V((32, 28, 4)), 22),
}


def dusk_stage(scene, size=(1600, 900)):
    lib.preview_stage(scene, size=size)
    bpy.data.objects['PreviewGround'].hide_render = True
    bpy.data.objects['Fill'].hide_render = True
    world = scene.world
    bg = next(n for n in world.node_tree.nodes if n.type == 'BACKGROUND')
    bg.inputs['Color'].default_value = (*lib.hex_rgb('#5a5f9a'), 1)
    bg.inputs['Strength'].default_value = 0.55
    sun = bpy.data.objects['Sun']
    sun.data.color = lib.hex_rgb('#ff9a62')
    sun.data.energy = 3.0
    # low in the west (the player's right/behind): game +X, a little -Y
    d = V((0.85, -0.45, 0.16)).normalized()
    sun.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()


def hide_for_preview(root):
    """Blender can't draw the additive fake lights (washes, pools) or should show the party yet."""
    for o in root.children_recursive:
        if o.name.startswith(('Wash_', 'Pool_', 'Feest')) or (o.parent and o.parent.name == 'Feest'):
            o.hide_render = True


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    root, templates, blds, markers = build()
    if '--no-ao' not in argv:
        import bake_ao
        bake_ao.SKIP = bake_ao.SKIP + ('Wash_', 'Pool_', 'StringLights', 'Stoeris_Shutter', 'Feest')
        # fake light and the party decorations must not shade anything either (pools 2.5 cm over the klinkers
        # baked as dark discs): out of the render while Cycles bakes
        ghosts = [o for o in root.children_recursive if o.name.startswith(('Wash_', 'Pool_', 'Feest')) or
                  (o.parent and o.parent.name == 'Feest')]
        for o in ghosts:
            o.hide_render = True
        bake_ao.bake(root, 'oudemarkt', os.path.join(ROOT, 'assets', 'textures'), (-110.0, -130.0, 220.0, 260.0), templates,
                     bld_chunks=3)
        for o in ghosts:
            o.hide_render = False
    scene = bpy.context.scene
    objs = [root] + list(root.children_recursive)
    meshes = [o for o in objs if o.type == 'MESH']
    print(f'[oudemarkt] objects: {len(objs)}, triangles: {lib.tri_count(meshes)}')
    out = os.path.join(ROOT, 'assets', 'models', 'oudemarkt.glb')
    if '--no-export' not in argv:
        lib.export_glb(out, objs)
        # GitHub refuses files over 100 MB: refer to assets/textures instead of embedding the same images
        sys.path.insert(0, os.path.join(ROOT, 'scripts'))
        import glb_shared_textures
        glb_shared_textures.rewrite(out, os.path.join(ROOT, 'assets', 'textures'))
        print(f'[oudemarkt] exported {out} ({os.path.getsize(out) / 1e6:.1f} MB)')
    for t in templates:
        t.hide_render = True
    if '--no-render' in argv:
        return
    dusk_stage(scene)
    hide_for_preview(root)
    rdir = os.path.join(ROOT, 'renders', 'oudemarkt')
    os.makedirs(rdir, exist_ok=True)
    want = next((a.split('=', 1)[1].split(',') for a in argv if a.startswith('--shots=')), list(SHOTS))
    for name in want:
        loc, tgt, lens = SHOTS[name]
        lib.render(scene, lib.camera('Cam_' + name, tuple(loc), tuple(tgt), lens), os.path.join(rdir, name + '.png'))
    if '--save' in argv:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, 'blender', 'oudemarkt.blend'))


if __name__ == '__main__':
    main()
