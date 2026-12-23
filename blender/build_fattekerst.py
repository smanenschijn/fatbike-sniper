"""Build FATTE KERST, the flying end boss of DE ELFBIKETOCHT (assets/models/fattekerst.glb): a Santa in a tracksuit
with a gold chain and shades, on a chopped sleigh with neon and boosters, pulled by four reindeer-fatbikes.

+X = forward, metres. Separate parts, each with its own origin (godot/scripts/fattekerst.gd puts them together):
  Deer       what turns a fatbike from riders.glb into a reindeer: neck, head, antlers, collar with bells, blanket, tail
  Deer_Nose  the red lamp of a nose (emissive)        Sleigh   hull, runners, neon, lanterns, exhausts
  Santa / Santa_Head / Santa_ArmR / Santa_ArmL        Sack     bulging with presents
  Gift_0..2  what he throws

Run:  Blender -b -P blender/build_fattekerst.py [-- --no-render]
"""
import math
import os
import random
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(__file__))
import crowdkit as ck  # noqa: E402
import lib  # noqa: E402
from lib import box, capsule, cyl, ico, join, lathe, material, sphere, torus, tube, subsurf, extrude_profile, text_mesh  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
V = Vector
M = {}
rng = random.Random(24)


def mats():
    M.update({
        'fur': material('DeerFur', '#8a5a34', rough=0.9, sheen=0.3),
        'fur_l': material('DeerFurLight', '#d9b88c', rough=0.9, sheen=0.3),
        'antler': material('Antler', '#d8c39a', rough=0.6),
        'dark': material('DeerDark', '#2a1c14', rough=0.5),
        'eye': material('EyeWhite', '#f7f5ee', rough=0.25, coat=1.0),
        'pupil': material('EyePupil', '#0c0a0a', rough=0.1, coat=1.0),
        'nose': material('NoseGlow', '#ff3020', rough=0.25, emission='#ff1a0c', strength=6.0),
        'red': material('SantaRed', '#c8141f', rough=0.75, sheen=0.3),
        'red_d': material('SantaRedDark', '#8c0d17', rough=0.8),
        'white': material('SantaFur', '#f6f3ec', rough=0.95, sheen=0.3),
        'beard': material('SantaBeard', '#fbfaf6', rough=0.9),
        'skin': material('SantaSkin', '#eab08c', rough=0.55),
        'cheek': material('SantaCheek', '#dc7a66', rough=0.55),
        'stripe': material('TrackStripe', '#f8f8f8', rough=0.6),
        'boot': material('SantaBoot', '#17161a', rough=0.35, coat=0.6),
        'gold': material('SleighGold', '#f2b632', rough=0.18, metal=1.0),
        'chrome': material('SleighChrome', '#dde3ea', rough=0.1, metal=1.0),
        'lack': material('SleighLacquer', '#b50f1e', rough=0.16, coat=1.0),
        'lack_g': material('SleighGreen', '#0f5a38', rough=0.2, coat=1.0),
        'black': material('SleighBlack', '#141317', rough=0.4),
        'leather': material('SleighLeather', '#6b3a1e', rough=0.6, coat=0.3),
        'glass': material('SantaShades', '#0a0a10', rough=0.06, coat=1.0),
        'neon': material('NeonIceBlue', '#8fe8ff', rough=0.3, emission='#22c8ff', strength=5.0),
        'lamp': material('BulbWarmFK', '#ffe0a0', rough=0.3, emission='#ffc060', strength=6.0),
        'burn': material('ExhaustGlow', '#ff9a40', rough=0.4, emission='#ff5a10', strength=5.0),
        'sack': material('SackCloth', '#7d5a36', rough=0.95),
        'g1': material('GiftRed', '#d5202c', rough=0.35, coat=0.5), 'g2': material('GiftGreen', '#148a4c', rough=0.35, coat=0.5),
        'g3': material('GiftBlue', '#2465d8', rough=0.35, coat=0.5), 'g4': material('GiftPurple', '#8a3bd0', rough=0.35, coat=0.5),
        'rib_g': material('RibbonGold', '#ffcf3a', rough=0.3, metal=0.4), 'rib_w': material('RibbonWhite', '#ffffff', rough=0.4),
    })


def blob(name, parts, voxel, mat, smooth=5, target=None):
    o = join(parts, name)
    o.data.materials.clear()
    o.data.materials.append(mat)
    ck.remesh(o, voxel, smooth, target)
    return o


def sw(name, pts, r, mat, seg=12, samples=18):
    return ck.sweep(name, pts, r, mat, seg=seg, samples=samples)


# ================================================================ the reindeer

def antler(s):
    pts = [(0.60, s * 0.09, 1.70), (0.52, s * 0.20, 1.92), (0.44, s * 0.36, 2.06), (0.50, s * 0.46, 2.28), (0.60, s * 0.42, 2.46)]
    p = [sw('beam', pts, [0.034, 0.032, 0.028, 0.022, 0.008], M['antler'])]
    for a, b, c in (((0.54, s * 0.17, 1.86), (0.70, s * 0.20, 1.98), (0.80, s * 0.18, 2.12)),
                    ((0.45, s * 0.33, 2.03), (0.32, s * 0.42, 2.14), (0.28, s * 0.44, 2.30)),
                    ((0.48, s * 0.43, 2.20), (0.62, s * 0.54, 2.28), (0.70, s * 0.56, 2.40)),
                    ((0.50, s * 0.25, 1.95), (0.62, s * 0.33, 2.08), (0.66, s * 0.33, 2.20))):
        p.append(sw('tine', (a, b, c), [0.024, 0.018, 0.006], M['antler'], seg=10, samples=10))
    return p


def deer():
    p = []
    neck = [capsule('n1', (0.12, 0, 0.92), (0.40, 0, 1.22), 0.19, 0.15), capsule('n2', (0.40, 0, 1.22), (0.58, 0, 1.55), 0.15, 0.13),
            sphere('skull', 0.17, (0.62, 0, 1.60), scale=(1.1, 0.92, 0.95)), capsule('muzzle', (0.70, 0, 1.55), (0.93, 0, 1.44), 0.12, 0.095),
            sphere('brow', 0.1, (0.68, 0, 1.70), scale=(1.1, 1.5, 0.7))]
    p.append(blob('neck', neck, 0.018, M['fur'], 6, 5000))
    snout = [capsule('sn', (0.84, 0, 1.455), (0.965, 0, 1.40), 0.105, 0.1), sphere('chin', 0.075, (0.9, 0, 1.36))]
    p.append(blob('snout', snout, 0.016, M['fur_l'], 5, 1500))
    p.append(sw('mouth', [(0.96, -0.09, 1.40), (1.05, 0, 1.36), (0.96, 0.09, 1.40)], 0.008, M['dark'], seg=6))
    chest = []   # shaggy chest: tapering tufts
    for i in range(30):
        t = rng.uniform(0.35, 1.0)
        c = V((0.30, 0, 0.98)).lerp(V((0.60, 0, 1.40)), t)
        a = rng.uniform(-1.3, 1.3)
        o = c + V((math.cos(a) * 0.12, math.sin(a) * 0.15, 0))
        chest.append(sw('tuft', [o, o + V((0.05 * math.cos(a), 0.05 * math.sin(a), -0.08)), o + V((0.045 * math.cos(a), 0.03 * math.sin(a), -0.2))],
                        [0.045, 0.036, 0.004], M['fur_l'], seg=7, samples=7))
    p += chest
    for s in (-1, 1):
        p += antler(s)
        ear = sw('ear', [(0.55, s * 0.13, 1.68), (0.49, s * 0.25, 1.72), (0.45, s * 0.36, 1.68)], [0.04, 0.062, 0.008], M['fur'], seg=12, samples=12)
        p += [ear, sphere('eye', 0.056, (0.745, s * 0.105, 1.655), M['eye'], seg=20, rings=12),
              sphere('pup', 0.034, (0.782, s * 0.122, 1.655), M['pupil'], seg=16, rings=10),
              sphere('glint', 0.009, (0.812, s * 0.122, 1.674), M['eye'], seg=8, rings=6),
              capsule('lid', (0.76, s * 0.05, 1.725), (0.75, s * 0.165, 1.70), 0.018, 0.014, M['dark'])]
    # collar: red leather, gold bells
    d = (V((0.58, 0, 1.55)) - V((0.40, 0, 1.22))).normalized()
    q = V((0, 0, 1)).rotation_difference(d).to_euler()
    p.append(torus('collar', 0.155, 0.028, (0.43, 0, 1.27), M['red'], rot=q))
    for i in range(9):
        a = i * math.tau / 9
        e = V((math.cos(a), math.sin(a), 0)); e.rotate(q)
        p.append(sphere('bell', 0.033, V((0.43, 0, 1.27)) + e * 0.19, M['gold'], seg=12, rings=8))
    # blanket over the banana seat, gold trim, and a stub tail
    bl = box('blanket', (0.42, 0.5, 0.03), (-0.2, 0, 0.88), M['red'], bevel=0.01)
    me = bl.modifiers.new('s', 'SUBSURF'); me.levels = me.render_levels = 3; me.subdivision_type = 'SIMPLE'
    lib.bake(bl)
    for v in bl.data.vertices:
        y = abs(v.co.y)
        if y > 0.12:
            v.co.z -= (y - 0.12) * 1.6; v.co.y = math.copysign(0.12 + (y - 0.12) * 0.45, v.co.y)
    p.append(bl)
    for s in (-1, 1):
        p.append(tube('trim', (-0.42, s * 0.18, 0.675), (0.02, s * 0.18, 0.675), 0.016, M['gold'], seg=8))
    p.append(blob('tail', [sphere('t', 0.085, (-0.52, 0, 0.98), scale=(0.8, 0.8, 1.2)), sphere('t2', 0.05, (-0.54, 0, 1.09))], 0.016, M['fur_l'], 4, 600))
    return join(p, 'Deer')


# ================================================================ the sleigh

def sleigh():
    p = []
    # hull: cross-section swept from the scroll of the prow to the high back
    side = [(-1.12, 0.62), (-1.22, 1.05), (-1.34, 1.52), (-1.22, 1.62), (-1.02, 1.42), (-0.72, 1.12), (-0.25, 0.96), (0.35, 0.92), (0.72, 1.0),
            (0.98, 1.22), (1.16, 1.36), (1.32, 1.28), (1.34, 1.10), (1.22, 0.86), (0.9, 0.60), (0.4, 0.48), (-0.7, 0.48)]
    for s in (-1, 1):
        o = extrude_profile('hull', side, 0.09, M['lack'], True)
        o.location.y = s * 0.60
        b = o.modifiers.new('b', 'BEVEL'); b.width = 0.03; b.segments = 3; b.limit_method = 'ANGLE'
        lib.bake(o)
        p.append(o)
        y = s * 0.655
        rim = [(x, y, z) for x, z in side[1:13]]
        p.append(sw('rim', rim, 0.034, M['gold'], seg=10, samples=70))
        p.append(sw('scroll', [(-0.9, y, 0.72), (-0.5, y, 0.86), (0.0, y, 0.74), (0.45, y, 0.68), (0.8, y, 0.82), (0.98, y, 1.0), (0.88, y, 1.08), (0.8, y, 1.0)],
                    0.018, M['gold'], seg=8, samples=60))
        # the neon tube under the hull, and a side pipe that spits fire
        p.append(sw('neon', [(-0.95, y, 0.43), (0.35, y, 0.43), (0.9, y, 0.55)], 0.028, M['neon'], seg=8, samples=26))
        p.append(sw('pipe', [(0.25, y + s * 0.05, 0.56), (-0.4, y + s * 0.09, 0.56), (-1.0, y + s * 0.1, 0.60), (-1.55, y + s * 0.1, 0.72)],
                    [0.05, 0.055, 0.06, 0.085], M['chrome'], seg=16, samples=30))
        p.append(cyl('flame', 0.07, 0.03, (-1.53, y + s * 0.1, 0.716), M['burn'], rot=(0, math.pi / 2 - 0.2, 0)))
        # runner: a fat ski that curls up in front
        run = [(-1.35, s * 0.52, 0.10), (-0.6, s * 0.52, 0.07), (0.6, s * 0.52, 0.07), (1.25, s * 0.52, 0.12), (1.68, s * 0.52, 0.36), (1.74, s * 0.52, 0.66), (1.55, s * 0.52, 0.78), (1.43, s * 0.52, 0.66)]
        p.append(sw('runner', run, [0.045, 0.05, 0.05, 0.05, 0.045, 0.04, 0.036, 0.03], M['gold'], seg=12, samples=60))
        for x0, x1 in ((-0.95, -0.75), (-0.15, -0.15), (0.75, 0.62)):
            p.append(tube('strut', (x0, s * 0.52, 0.08), (x1, s * 0.56, 0.52), 0.03, M['chrome'], seg=10))
        for x, z in ((1.18, 1.44), (-1.28, 1.7)):   # lanterns
            p += [cyl('lb', 0.05, 0.03, (x, s * 0.6, z), M['gold']), sphere('lg', 0.065, (x, s * 0.6, z + 0.075), M['lamp'], seg=16, rings=10), sphere('lt', 0.03, (x, s * 0.6, z + 0.15), M['gold'], seg=10, rings=6)]
        p.append(text_mesh('plate', 'FATTE KERST', 0.17, (0.0, y + s * 0.012, 0.60), rot=(math.pi / 2, 0, 0 if s < 0 else math.pi), mat=M['gold'], extrude=0.012))
    p.append(box('floor', (2.0, 1.2, 0.08), (0.0, 0, 0.52), M['black'], bevel=0.02))
    fr = box('front', (0.08, 1.2, 0.62), (0.93, 0, 0.88), M['lack_g'], rot=(0, 0.42, 0), bevel=0.03)
    bk = box('back', (0.1, 1.2, 1.0), (-1.15, 0, 1.06), M['lack_g'], rot=(0, -0.16, 0), bevel=0.03)
    p += [fr, bk]
    for i in range(4):   # tufted bench
        p.append(subsurf(box('cush', (0.6, 0.28, 0.2), (-0.62, -0.42 + i * 0.28, 0.82), M['leather'], bevel=0.05), 1))
        p.append(subsurf(box('cushb', (0.18, 0.28, 0.62), (-0.98, -0.42 + i * 0.28, 1.14), M['leather'], rot=(0, -0.16, 0), bevel=0.05), 1))
    p.append(box('bench', (0.62, 1.1, 0.25), (-0.62, 0, 0.66), M['black'], bevel=0.02))
    # turbine in the back: this thing does well over 25 km/h
    p += [cyl('turb', 0.24, 0.5, (-1.5, 0, 0.86), M['chrome'], rot=(0, math.pi / 2, 0), r2=0.3), cyl('turbg', 0.22, 0.02, (-1.765, 0, 0.86), M['burn'], rot=(0, math.pi / 2, 0))]
    p.append(torus('turbr', 0.27, 0.035, (-1.75, 0, 0.86), M['gold'], rot=(0, math.pi / 2, 0)))
    # spoiler
    p.append(box('spoil', (0.34, 1.7, 0.04), (-1.5, 0, 1.92), M['lack'], rot=(0, -0.2, 0), bevel=0.015))
    for s in (-1, 1):
        p.append(tube('sps', (-1.28, s * 0.5, 1.5), (-1.48, s * 0.5, 1.9), 0.025, M['chrome'], seg=8))
        p.append(box('spe', (0.36, 0.03, 0.2), (-1.5, s * 0.85, 1.94), M['gold'], rot=(0, -0.2, 0), bevel=0.01))
    # bulbs round the rim, and the draw pole
    for s in (-1, 1):
        for x, z in ((-0.9, 1.30), (-0.62, 1.10), (-0.3, 1.02), (0.0, 0.99), (0.3, 0.98), (0.6, 1.02), (0.85, 1.16)):
            p.append(ico('blb', 0.035, (x, s * 0.60, z), M['lamp'], subdiv=1))
    p.append(tube('yoke', (1.5, -0.55, 0.70), (1.5, 0.55, 0.70), 0.04, M['chrome'], seg=10))
    p.append(tube('yokep', (0.95, 0, 0.6), (1.5, 0, 0.70), 0.04, M['chrome'], seg=10))
    return join(p, 'Sleigh')


# ================================================================ Santa: tracksuit, belly, chain, shades. Hips at the origin

def stripe(pts, off):
    return [sw('str', [V(q) + V(off) * k for q in pts], 0.0125, M['stripe'], seg=6, samples=22) for k in (-1, 0, 1)]


def santa():
    p = []
    torso = [sphere('hip', 0.36, (-0.02, 0, 0.12), scale=(1.0, 1.12, 0.8)), sphere('belly', 0.43, (0.13, 0, 0.38), scale=(1.0, 1.08, 0.98)),
             sphere('chest', 0.35, (0.02, 0, 0.72), scale=(0.95, 1.22, 0.9)), capsule('sh', (0.0, -0.3, 0.86), (0.0, 0.3, 0.86), 0.17, 0.17)]
    p.append(blob('torso', torso, 0.025, M['red'], 8, 6000))
    for s in (-1, 1):   # legs: seated wide, feet up on the dash
        leg = [capsule('th', (0.05, s * 0.2, 0.08), (0.58, s * 0.33, 0.16), 0.2, 0.165), capsule('sn', (0.58, s * 0.33, 0.16), (0.86, s * 0.33, -0.12), 0.16, 0.12)]
        p.append(blob('leg', leg, 0.022, M['red'], 6, 2200))
        p.append(torus('cuff', 0.115, 0.05, (0.84, s * 0.33, -0.09), M['white'], rot=(0, 2.36, 0)))
        boot = [capsule('b1', (0.86, s * 0.33, -0.12), (0.95, s * 0.33, -0.23), 0.11, 0.11), capsule('b2', (0.94, s * 0.33, -0.23), (1.14, s * 0.34, -0.13), 0.105, 0.095)]
        p.append(blob('boot', boot, 0.018, M['boot'], 4, 1500))
        p.append(box('sole', (0.38, 0.2, 0.05), (1.08, s * 0.335, -0.255), M['stripe'], rot=(0, -0.45, 0), bevel=0.02))
        p += stripe([(0.10, s * 0.385, 0.14), (0.34, s * 0.45, 0.17), (0.58, s * 0.497, 0.17)], (0, -s * 0.012, 0.045))
    # zip, fur collar, fur hem, belt with a buckle the size of a plate
    p.append(sw('zip', [(0.42, 0, 0.02), (0.562, 0, 0.36), (0.49, 0, 0.66), (0.345, 0, 0.88)], 0.014, M['gold'], seg=6))
    col = torus('col', 0.2, 0.085, (0.02, 0, 0.98), M['white'], rot=(0, 0.18, 0))
    p.append(col)
    belt = sphere('belt', 0.452, (0.115, 0, 0.36), M['boot'], scale=(1.0, 1.08, 0.98), seg=48, rings=32)
    for v in list(belt.data.vertices):
        if abs(v.co.z * 1.0) > 0.06:
            v.co.z = math.copysign(0.06, v.co.z)
    belt.location.z = 0.24; belt.scale = (1.0, 1.08, 1.0)
    p.append(belt)
    p += [box('buck', (0.04, 0.26, 0.2), (0.565, 0, 0.24), M['gold'], bevel=0.02), box('buckh', (0.03, 0.15, 0.1), (0.58, 0, 0.24), M['boot'], bevel=0.01)]
    # the chain: fat links, a medallion with a wheel
    for i in range(23):
        a = -1.9 + 3.8 * i / 22
        q = (0.10 + 0.37 * math.cos(a * 0.62), 0.31 * math.sin(a), 0.98 - 0.36 * math.cos(a * 0.8) ** 2)
        p.append(torus('ln', 0.032, 0.012, q, M['gold'], rot=(0.4 * math.sin(a) + (i % 2) * 1.35, 0.9, a * 0.8), segU=12, segV=6))
    p += [cyl('med', 0.105, 0.03, (0.555, 0, 0.55), M['gold'], rot=(0, math.pi / 2 + 0.16, 0), seg=28), torus('medr', 0.1, 0.017, (0.568, 0, 0.55), M['chrome'], rot=(0, math.pi / 2 + 0.16, 0), segU=28, segV=8)]
    p.append(text_mesh('mf', 'F', 0.15, (0.576, 0, 0.55), rot=(math.pi / 2, 0, math.pi / 2), mat=M['boot'], extrude=0.008))
    return join(p, 'Santa')


def santa_head():
    """Origin at the neck."""
    p = []
    sk = [sphere('s', 0.21, (0.03, 0, 0.2), scale=(1, 0.95, 1.08)), sphere('j', 0.17, (0.07, 0, 0.09), scale=(1, 1.1, 0.8))]
    p.append(blob('skull', sk, 0.014, M['skin'], 6, 3500))
    p.append(sphere('nose', 0.058, (0.262, 0, 0.185), M['cheek'], scale=(1.1, 1.05, 0.95), seg=20, rings=14))
    for s in (-1, 1):
        p.append(sphere('chk', 0.062, (0.195, s * 0.115, 0.15), M['cheek'], scale=(0.8, 1, 0.85), seg=16, rings=10))
        p.append(sphere('ear', 0.05, (0.02, s * 0.205, 0.18), M['skin'], scale=(0.8, 0.5, 1.2), seg=12, rings=8))
        # shades
        g = subsurf(box('sh', (0.03, 0.15, 0.09), (0.232, s * 0.09, 0.262), M['glass'], rot=(0, 0.12, s * 0.28), bevel=0.02), 1)
        p += [g, tube('tmp', (0.215, s * 0.16, 0.275), (0.02, s * 0.215, 0.245), 0.009, M['gold'], seg=6)]
        p.append(sw('brow', [(0.245, s * 0.035, 0.335), (0.24, s * 0.1, 0.362), (0.19, s * 0.17, 0.338)], [0.022, 0.03, 0.008], M['beard'], seg=8, samples=10))
        # moustache
        p.append(sw('mst', [(0.268, s * 0.01, 0.135), (0.275, s * 0.075, 0.115), (0.235, s * 0.15, 0.10), (0.2, s * 0.205, 0.145)], [0.034, 0.044, 0.03, 0.005], M['beard'], seg=10, samples=16))
    p.append(tube('brg', (0.248, -0.03, 0.275), (0.248, 0.03, 0.275), 0.01, M['gold'], seg=6))
    p.append(sw('lip', [(0.248, -0.04, 0.083), (0.262, 0, 0.072), (0.248, 0.04, 0.083)], 0.014, M['cheek'], seg=8))
    p.append(sphere('gt', 0.013, (0.262, 0.012, 0.088), M['gold'], seg=8, rings=6))
    # beard: rows of locks hanging from ear to ear, longest in the middle
    for row, (z, L, n, r) in enumerate(((0.115, 0.17, 17, 0.040), (0.055, 0.25, 15, 0.046), (0.0, 0.34, 13, 0.052), (-0.03, 0.42, 9, 0.052))):
        for i in range(n):
            a = -1.62 + 3.24 * (i + 0.5 * (row % 2)) / (n - 1 + 0.5 * (row % 2))
            k = math.cos(a * 0.55)
            R = 0.205 - 0.018 * row
            b = V((0.045 + math.cos(a) * R * 0.98, math.sin(a) * R, z + 0.05 * (1 - k)))
            out = V((math.cos(a), math.sin(a), 0))
            ln = L * (0.45 + 0.55 * k ** 2) * rng.uniform(0.85, 1.12)
            tw = rng.uniform(-0.04, 0.04)
            side = V((-out.y, out.x, 0))
            p.append(sw('lk', [b, b + out * 0.05 + V((0, 0, -ln * 0.35)), b + out * 0.03 + side * tw + V((0, 0, -ln * 0.7)), b + out * 0.055 + side * tw * 0.3 + V((0, 0, -ln))],
                        [r * 0.8, r, r * 0.75, 0.004], M['beard'], seg=8, samples=11))
    # hat: a fat fur band, the cone tipping over to the left, pompom, a bell
    band = [sphere('bb', rng.uniform(0.05, 0.062), (0.02 + math.cos(a) * 0.212, math.sin(a) * 0.208, 0.355 + rng.uniform(-0.008, 0.008) - 0.02 * math.cos(a)), seg=10, rings=7)
            for a in [i * math.tau / 26 for i in range(26)]]
    p.append(blob('band', band, 0.014, M['white'], 2, 2500))
    p.append(sw('cone', [(0.015, 0, 0.35), (-0.01, 0.01, 0.50), (-0.07, 0.07, 0.63), (-0.17, 0.2, 0.68), (-0.27, 0.32, 0.60), (-0.31, 0.38, 0.47)],
                [0.212, 0.185, 0.135, 0.095, 0.06, 0.035], M['red'], seg=24, samples=30))
    p.append(blob('pom', [sphere('pp', 0.05, V((-0.315, 0.385, 0.42)) + V((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1))).normalized() * 0.05, seg=10, rings=7) for _ in range(16)], 0.014, M['white'], 2, 1200))
    return join(p, 'Santa_Head')


def santa_arm(s, name):
    """Origin at the shoulder. Right (s=-1): raised, ready to throw. Left: stretched forward, holding the reins."""
    e, h = ((0.12, s * 0.26, -0.18), (0.32, s * 0.24, 0.14)) if s < 0 else ((0.17, s * 0.2, -0.27), (0.5, s * 0.08, -0.2))
    p = [blob('sl', [capsule('u', (0, 0, 0), e, 0.155, 0.125), capsule('f', e, h, 0.125, 0.095)], 0.018, M['red'], 5, 2200)]
    d = (V(h) - V(e)).normalized()
    q = V((0, 0, 1)).rotation_difference(d).to_euler()
    p.append(torus('cf', 0.085, 0.045, V(h) - d * 0.01, M['white'], rot=q))
    g = V(h) + d * 0.12
    hand = [sphere('pm', 0.085, g, scale=(1, 0.9, 1))]
    side = d.cross(V((0, 1, 0))).normalized()
    for i in range(3):
        o = g + d * 0.05 + V((0, (i - 1) * 0.055, 0))
        hand.append(capsule('fg', o, o + d * 0.055 + side * -0.05, 0.036, 0.032))
    hand.append(capsule('tb', g + side * -0.05, g + side * -0.12 + d * 0.05, 0.036, 0.03))
    p.append(blob('gl', hand, 0.013, M['boot'], 3, 1200))
    out = V((0, s, 0))
    p += stripe([V((0, 0, 0)) + out * 0.152, V(e) * 0.55 + out * 0.137, V(e) + out * 0.122], (0.04, 0, 0))
    p += [torus('wt', 0.09, 0.018, V(h) - d * 0.075, M['gold'], rot=q), cyl('wf', 0.05, 0.025, V(h) - d * 0.075 + out * 0.105, M['gold'], rot=(math.pi / 2, 0, 0))]
    return join(p, name)


# ================================================================ sack and presents

def gift(i, size, m, rib):
    w, d, h = size
    p = [box('g', size, (0, 0, 0), M[m], bevel=0.02), box('r1', (w + 0.015, 0.075, h + 0.015), (0, 0, 0), M[rib], bevel=0.004), box('r2', (0.075, d + 0.015, h + 0.015), (0, 0, 0), M[rib], bevel=0.004)]
    for a in range(6):
        t = a * math.tau / 6
        c, s = math.cos(t), math.sin(t)
        p.append(sw('bow', [(0, 0, h / 2 + 0.01), (c * 0.1, s * 0.1, h / 2 + 0.12), (c * 0.17, s * 0.17, h / 2 + 0.05), (c * 0.02, s * 0.02, h / 2 + 0.01)], [0.02, 0.034, 0.034, 0.015], M[rib], seg=8, samples=12))
    return join(p, f'Gift_{i}')


def sack():
    """Origin at its foot, stands behind Santa."""
    prof = [(0.0, 0.0), (0.36, 0.0), (0.5, 0.16), (0.55, 0.42), (0.5, 0.74), (0.36, 1.0), (0.27, 1.1), (0.31, 1.2), (0.36, 1.26), (0.33, 1.25), (0.22, 1.08)]
    o = lathe('sackb', prof, M['sack'], seg=40)
    lib.bake(o)
    for v in o.data.vertices:
        a = math.atan2(v.co.y, v.co.x)
        k = 1 + 0.05 * math.sin(a * 9 + v.co.z * 2) * min(1, v.co.z * 1.4) + 0.07 * math.sin(a * 3 + 1) * math.sin(v.co.z * 4)
        v.co.x *= k; v.co.y *= k
    p = [o, torus('rope', 0.28, 0.035, (0, 0, 1.1), M['gold'])]
    p.append(box('patch', (0.03, 0.24, 0.24), (-0.55, 0.05, 0.45), M['red'], rot=(0.15, 0.05, 0.05), bevel=0.01))
    for i, (loc, rot, sz, m, rb) in enumerate((((0.1, 0.1, 1.32), (0.3, 0.2, 0.4), (0.3, 0.3, 0.3), 'g1', 'rib_g'), ((-0.12, -0.12, 1.34), (-0.3, 0.35, 1.1), (0.26, 0.34, 0.24), 'g2', 'rib_w'),
                                               ((0.02, 0.02, 1.56), (0.2, -0.2, 0.2), (0.24, 0.24, 0.22), 'g4', 'rib_g'))):
        g = gift(9 + i, sz, m, rb)
        g.location, g.rotation_euler = loc, rot
        p.append(g)
    # a fatbike wheel sticking out, of course
    p.append(torus('fw', 0.24, 0.075, (0.0, -0.26, 1.38), M['boot'], rot=(math.pi / 2 - 0.25, 0.3, 0), segU=32, segV=12))
    p.append(torus('fwr', 0.17, 0.016, (0.0, -0.26, 1.38), M['gold'], rot=(math.pi / 2 - 0.25, 0.3, 0), segU=28, segV=8))
    return join(p, 'Sack')


def build():
    lib.reset_scene()
    mats()
    root = lib.empty('FatteKerst')
    objs = {'Deer': deer(), 'Sleigh': sleigh(), 'Santa': santa(), 'Santa_Head': santa_head(), 'Santa_ArmR': santa_arm(-1, 'Santa_ArmR'), 'Santa_ArmL': santa_arm(1, 'Santa_ArmL'), 'Sack': sack(),
            'Gift_0': gift(0, (0.42, 0.42, 0.42), 'g1', 'rib_g'), 'Gift_1': gift(1, (0.5, 0.34, 0.32), 'g2', 'rib_w'), 'Gift_2': gift(2, (0.36, 0.36, 0.5), 'g3', 'rib_g')}
    nose = join([sphere('n', 0.075, (1.045, 0, 1.45), M['nose'], seg=20, rings=14)], 'Deer_Nose')
    objs['Deer_Nose'] = nose
    for m in bpy.data.materials:
        if m.node_tree and any(n.type == 'BSDF_PRINCIPLED' for n in m.node_tree.nodes):
            ck.use_ao(m)
    # each part gets its AO on its own; Santa's parts are baked while assembled
    for k, loc in SEAT.items():
        objs[k].location = loc
    bpy.context.view_layer.update()
    crew = [objs[k] for k in ('Sleigh', 'Santa', 'Santa_Head', 'Santa_ArmR', 'Santa_ArmL', 'Sack')]
    ck.bake_ao(crew, crew, rays=28, dist=0.3)
    for k in ('Deer', 'Gift_0', 'Gift_1', 'Gift_2'):
        ck.bake_ao([objs[k]], [objs[k]], rays=28, dist=0.25)
    ck.solid_vc([nose])
    for o in objs.values():
        lib.set_parent(o, root)
    return root, objs


SEAT = {'Santa': (-0.5, 0, 0.95), 'Santa_Head': (-0.46, 0, 1.98), 'Santa_ArmR': (-0.48, -0.36, 1.82), 'Santa_ArmL': (-0.48, 0.36, 1.82), 'Sack': (-1.75, 0, 1.0)}


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    root, objs = build()
    al = [root] + list(root.children_recursive)
    print('[fattekerst] tris', {k: lib.tri_count([o]) for k, o in objs.items()})
    # exported with every part at its place in the sleigh; the presents and the deer at the origin
    out = os.path.join(ROOT, 'assets', 'models', 'fattekerst.glb')
    lib.export_glb(out, al)
    print(f'[fattekerst] {os.path.getsize(out) / 1e6:.1f} MB')
    if '--no-render' in argv:
        return
    sc = bpy.context.scene
    lib.preview_stage(sc, size=(1200, 800))
    objs['Deer'].location.x = objs['Deer_Nose'].location.x = 2.6
    for i in range(3):
        objs[f'Gift_{i}'].location = (1.2 + i * 0.7, -1.6, 0.25)
    rd = os.path.join(ROOT, 'renders', 'fattekerst'); os.makedirs(rd, exist_ok=True)
    for n, loc, tgt, lens in (('01_hero', (5.2, -5.0, 2.6), (0.6, 0, 1.2), 42), ('02_face', (1.6, -0.9, 2.3), (-0.4, 0, 2.05), 60), ('03_deer', (4.9, -1.9, 1.9), (3.1, 0, 1.45), 50), ('04_back', (-5, 3.4, 2.4), (-0.6, 0, 1.2), 42)):
        lib.render(sc, lib.camera('C' + n, loc, tgt, lens), os.path.join(rd, n + '.png'))


if __name__ == '__main__':
    main()
