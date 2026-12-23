"""La Stoeris: the end boss of the campaign, king of the fatbike shops, on his candy-red rocket fatbike.

He is one of the glow-up fatbikers (blender/rider_v2.py + rig_v2.py: skeleton, pedalling, fist shaking, throwing),
built big-bellied with a beard and an angry face, in the shop's orange polo. The game scales him and his bike up
(stoeris.gd). His bike is the shared fatbike geometry in fancy colours with extras:

- Stoeris_PodL / Stoeris_PodR  rocket pods either side of the rear wheel (shootable), muzzles Stoeris_Muzzle<L|R>_<0..3>
- Stoeris_Accu                 the oversized battery on the rack (shootable, glows)
- Stoeris_Turbo                a rocket booster under the seat (lights up when he gets furious)
- Stoeris_Ram                  chrome bull bar with the LS shield
- Stoeris_Flag                 the whip flag with the shop's banner

Exports assets/models/stoeris.glb: 'StoerisRider' (rigged, actions 'LS_<anim>') and 'StoerisBike'.
Run:  Blender -b -P blender/build_stoeris.py [-- --no-render]
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(__file__))
import lib  # noqa: E402
import build_fatbiker as fb  # noqa: E402
import build_riders as br  # noqa: E402
import crowdkit as ck  # noqa: E402
import rider_v2 as r2  # noqa: E402
from lib import box, cyl, join, material, sphere, torus, tube  # noqa: E402

ROOT = fb.ROOT
V = Vector

VARIANT = dict(id='LS', sex='m', age='adult', hair='short', facial='beard', top='polo', bottom='jeans', build='belly')
r2.PRINTS['LS'] = ('LA STOERIS', 'LA STOERIS', 'HET IS NIET DE FIETS!')
COLORS = {'Skin': '#eab48f', 'SkinShade': '#c98d6a', 'Hair': '#3b2a20', 'Brow': '#2a1d16', 'Top': '#ff6410', 'Top_Rib': '#ff6410',
          'TopTrim': '#ffffff', 'Bottom': '#2b4a7a', 'Bottom_Rib': '#2b4a7a', 'BottomTrim': '#2b4a7a', 'Shoe': '#1b1b1d', 'Cap': '#ff6410'}


def bike_mats(M):
    M.update({
        'candy': material('CandyRed', '#c3101f', rough=0.18, metal=0.55, coat=1.0),
        'candy_dark': material('CandyRedDark', '#6e0812', rough=0.25, metal=0.5, coat=1.0),
        'gunmetal': material('Gunmetal', '#3a3d42', rough=0.35, metal=0.8),
        'rocket_body': material('RocketWhite', '#f1efe8', rough=0.4),
        'rocket_tip': material('RocketTip', '#e0262b', rough=0.35),
        'ls_orange': material('StoerisOrange', '#ff6410', rough=0.45, coat=0.4),
        'accu_glow': material('AccuGlow', '#ff8a2a', rough=0.3, emission='#ff6a10', strength=3.0),
        'underglow': material('Underglow', '#ff7a20', rough=0.3, emission='#ff5a10', strength=4.0),
        'nozzle': material('Nozzle', '#2a2a2c', rough=0.5, metal=0.7),
        'white': material('LSWhite', '#ffffff', rough=0.4),
        'tag': material('PriceTag', '#fff7d0', rough=0.6),
    })


def recolor_bike(M):
    """The shared bike materials in La Stoeris colours: candy red frame, gold accents, chrome rims."""
    ck.set_color(M['frame'], (*lib.hex_rgb('#c3101f'), 1))
    for k, v in (('Metallic', 0.55), ('Roughness', 0.18), ('Coat Weight', 1.0)):
        b = ck._bsdf(M['frame'])
        if k in b.inputs:
            b.inputs[k].default_value = v
    ck.set_color(M['accent'], (*lib.hex_rgb('#ffc44d'), 1))
    ck.set_color(M['rim'], (*lib.hex_rgb('#d0d3d8'), 1))
    ck.set_color(M['seat'], (*lib.hex_rgb('#1d1a18'), 1))


def pod(M, side):
    """A four-tube rocket launcher beside his hip, on an arm from the rack: tubes angled forward and up a little,
    the red rocket noses peeking out of the muzzles."""
    s = 1 if side == 'L' else -1
    c = V((-0.3, s * 0.4, 1.02))
    tilt = math.radians(12)
    fwd = V((math.cos(tilt), 0, math.sin(tilt)))
    up = V((-math.sin(tilt), 0, math.cos(tilt)))
    side_v = V((0, 1, 0))
    p = []
    muzzles = []
    for i, (dy, dz) in enumerate(((-0.06, 0.06), (0.06, 0.06), (-0.06, -0.06), (0.06, -0.06))):
        o = c + side_v * dy + up * dz
        a, b = o - fwd * 0.34, o + fwd * 0.34
        p.append(tube('pod_tube', a, b, 0.055, M['gunmetal'], seg=14))
        p.append(torus('pod_lip', 0.055, 0.012, b, M['candy'], rot=(0, math.pi / 2 - tilt, 0), segU=16, segV=4))
        p.append(sphere('rocket_tip', 0.045, b - fwd * 0.01, M['rocket_tip'], scale=(1.5, 1, 1), seg=12, rings=6))
        muzzles.append(b + fwd * 0.05)
    for k in (-0.2, 0.2):   # bands holding the bundle
        p.append(box('pod_band', (0.05, 0.27, 0.27), c + fwd * k, M['candy_dark'], rot=(0, -tilt, 0)))
        p.append(box('pod_band_gold', (0.052, 0.272, 0.03), c + fwd * k + up * 0.12, M['accent'], rot=(0, -tilt, 0)))
    p.append(box('pod_sight', (0.08, 0.02, 0.07), c + fwd * 0.1 + up * 0.17 + side_v * s * 0.05, M['gunmetal'], rot=(0, -tilt, 0)))
    # the arm down to the rack
    p.append(tube('pod_arm', c - fwd * 0.05 - up * 0.12, V((-0.6, s * 0.12, 0.74)), 0.025, M['chrome'], seg=8))
    p.append(tube('pod_arm2', c + fwd * 0.12 - up * 0.12, V((-0.35, s * 0.1, 0.76)), 0.02, M['chrome'], seg=8))
    o = join(p, f'Stoeris_Pod{side}')
    lib.box_uv(o, 0.5)
    return o, muzzles


def accu(M):
    c = V((-0.72, 0, 0.82))
    p = [box('accu', (0.32, 0.26, 0.2), c, M['ls_orange'], bevel=0.025, segs=2),
         box('accu_glow', (0.33, 0.265, 0.04), c + V((0, 0, 0.04)), M['accu_glow']),
         box('accu_rack', (0.4, 0.3, 0.02), c - V((0, 0, 0.11)), M['chrome'])]
    for s in (-1, 1):   # the lightning bolt either side
        bolt = lib.extrude_profile('bolt', [(-0.03, 0.07), (0.035, 0.07), (0.005, 0.01), (0.04, 0.01), (-0.035, -0.08), (-0.005, -0.015), (-0.04, -0.015)],
                                   0.01, M['white'])
        bolt.location = c + V((0, s * 0.134, 0))
        p.append(bolt)
    for s in (-1, 1):
        p.append(tube('rack_leg', c + V((0.1, s * 0.13, -0.11)), V((-0.6, s * 0.09, 0.4)), 0.012, M['chrome'], seg=8))
    o = join(p, 'Stoeris_Accu')
    return o


def turbo(M):
    a, b = V((-0.25, 0, 0.6)), V((-0.92, 0, 0.6))
    p = [tube('turbo', a, b, 0.075, M['candy_dark'], seg=16),
         sphere('turbo_nose', 0.075, a, M['candy_dark'], scale=(1.6, 1, 1), seg=16, rings=8),
         tube('nozzle', b, b + V((-0.12, 0, 0)), 0.075, M['nozzle'], r2=0.1, seg=16, caps=False),
         torus('turbo_band', 0.078, 0.01, a + V((-0.2, 0, 0)), M['accent'], rot=(0, math.pi / 2, 0), segU=20, segV=4),
         torus('turbo_band', 0.078, 0.01, a + V((-0.45, 0, 0)), M['accent'], rot=(0, math.pi / 2, 0), segU=20, segV=4)]
    for s in (-1, 1):
        p.append(box('fin', (0.16, 0.012, 0.1), b + V((0.05, s * 0.09, 0.0)), M['candy'], rot=(0, 0, 0)))
    o = join(p, 'Stoeris_Turbo')
    return o


def ram(M):
    p = []
    for s in (-1, 1):
        p.append(tube('ram_post', V((0.78, s * 0.2, 0.18)), V((0.82, s * 0.2, 0.72)), 0.022, M['chrome'], seg=10))
        p.append(tube('ram_brace', V((0.82, s * 0.2, 0.6)), V((0.56, s * 0.1, 0.74)), 0.016, M['chrome'], seg=8))
        for k in range(3):   # spikes
            z = 0.28 + k * 0.17
            p.append(cyl('spike', 0.02, 0.09, V((0.86, s * 0.2, z)), M['chrome'], rot=(0, math.pi / 2, 0), r2=0.002, seg=8))
    for z in (0.3, 0.68):
        p.append(tube('ram_bar', V((0.8, -0.2, z)), V((0.8, 0.2, z)), 0.02, M['chrome'], seg=10))
    shield = lib.extrude_profile('shield', [(-0.1, 0.12), (0.1, 0.12), (0.1, -0.02), (0.0, -0.13), (-0.1, -0.02)], 0.02, M['ls_orange'])
    shield.rotation_euler = (0, 0, math.pi / 2)
    shield.location = (0.82, 0, 0.5)
    p.append(shield)
    t = lib.text_mesh('ls', 'LS', 0.09, (0.835, 0, 0.51), rot=(math.pi / 2, 0, math.pi / 2), mat=M['white'], extrude=0.006)
    p.append(t)
    return join(p, 'Stoeris_Ram')


def flag(M):
    base = V((-0.82, -0.1, 0.8))
    tip = base + V((-0.12, 0, 1.25))
    p = [tube('whip', base, tip, 0.008, M['chrome'], seg=6),
         sphere('whip_led', 0.022, tip, M['underglow'], seg=8, rings=4)]
    fl = box('banner', (0.34, 0.01, 0.24), tip + V((-0.18, 0, -0.16)), M['ls_orange'])
    p.append(fl)
    for s in (-1, 1):
        p.append(lib.text_mesh('ls', 'LS', 0.12, tip + V((-0.18, s * 0.008, -0.16)), rot=(math.pi / 2, 0, 0 if s < 0 else math.pi),
                               mat=M['white'], extrude=0.002))
    return join(p, 'Stoeris_Flag')


def extras(M):
    """Underglow strips, gold battery lettering, a price tag on the bars."""
    p = []
    for s in (-1, 1):
        p.append(box('underglow', (0.5, 0.012, 0.018), V((0.22, s * 0.035, 0.5)), M['underglow'], rot=(0, math.radians(-50), 0)))
    p.append(tube('tag_string', V((0.33, 0.33, 1.08)), V((0.36, 0.36, 0.98)), 0.003, M['white'], seg=4))
    p.append(box('tag', (0.07, 0.004, 0.1), V((0.36, 0.36, 0.93)), M['tag']))
    p.append(lib.text_mesh('tag_txt', '€1.999', 0.018, V((0.36, 0.357, 0.94)), mat=M['rocket_tip'], extrude=0.001))
    o = join(p, 'Stoeris_Extras')
    return o


def build():
    lib.reset_scene()
    M = br.mats()
    bike_mats(M)
    bike = lib.empty('StoerisBike')
    frame, bar = fb.build_frame(M), fb.build_handlebar(M)
    wf = fb.build_wheel('Bike_WheelFront', M)
    wf.location = fb.FRONT_AXLE
    wr = fb.build_wheel('Bike_WheelRear', M, rear=True)
    wr.location = fb.REAR_AXLE
    crank = fb.build_crank(M)
    parts = [frame, bar, wf, wr, crank]
    pods = {}
    for side in ('L', 'R'):
        o, muzzles = pod(M, side)
        parts.append(o)
        pods[side] = (o, muzzles)
    parts += [accu(M), turbo(M), ram(M), flag(M), extras(M)]
    for o in parts:
        lib.set_parent(o, bike)
    for side, (o, muzzles) in pods.items():
        for i, mz in enumerate(muzzles):
            lib.empty(f'Stoeris_Muzzle{side}_{i}', tuple(mz), parent=o)
    rider = br.build_rider(M, VARIANT)
    rider.name = 'StoerisRider'
    # kit pass (like build_riders.finish): AO in the vertex colours, fabric UVs, then the rig's skin binding
    for m in bpy.data.materials:
        if m.node_tree and any(n.type == 'BSDF_PRINCIPLED' for n in m.node_tree.nodes):
            ck.use_ao(m)
    bike_parts = [o for o in bike.children_recursive if o.type == 'MESH']
    ck.bake_ao(bike_parts, bike_parts)
    rp = [o for o in rider.children_recursive if o.type == 'MESH']
    ck.fabric_uv(rp)
    ck.bake_ao(rp, rp + bike_parts)
    rig = next((o for o in rider.children if o.type == 'ARMATURE'), None)
    if rig:
        import rig_v2
        rig_v2.bind(rig)
    for m in bpy.data.materials:
        if m.name in COLORS:
            ck.set_color(m, (*lib.hex_rgb(COLORS[m.name]), 1))
    recolor_bike(M)
    return M, bike, rider


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    M, bike, rider = build()
    objs = [bike, rider] + list(bike.children_recursive) + list(rider.children_recursive)
    meshes = [o for o in objs if o.type == 'MESH']
    print(f'[stoeris] triangles: {lib.tri_count(meshes)}')
    out = os.path.join(ROOT, 'assets', 'models', 'stoeris.glb')
    lib.export_glb(out, objs)
    print(f'[stoeris] exported {out} ({os.path.getsize(out) / 1e6:.1f} MB)')
    if '--no-render' in argv:
        return
    scene = bpy.context.scene
    lib.preview_stage(scene, size=(1400, 1050))
    sg = next((o for o in rider.children if o.name.startswith('Rider_Sunglasses')), None)
    if sg:
        sg.hide_render = True
    kn = next((o for o in rider.children_recursive if o.name.startswith('Rider_Knife')), None)
    if kn:
        kn.hide_render = True
    rdir = os.path.join(ROOT, 'renders', 'stoeris')
    os.makedirs(rdir, exist_ok=True)
    rig = next((o for o in rider.children if o.type == 'ARMATURE'), None)
    if rig and 'LS_Pedal' in bpy.data.actions:
        rig.animation_data.action = bpy.data.actions['LS_Pedal']
        a = bpy.data.actions['LS_Pedal']
        if a.slots:
            rig.animation_data.action_slot = a.slots[0]
        scene.frame_set(8)
    for name, loc, tgt, lens in (('01_hero', (2.7, -2.3, 1.5), (0.0, 0, 0.95), 45), ('02_side', (0.0, -3.6, 1.0), (0.0, 0, 0.8), 45),
                                 ('03_face', (1.15, -0.45, 1.62), (0.1, 0, 1.52), 70), ('04_rear', (-2.6, 1.6, 1.5), (-0.2, 0, 0.9), 45)):
        lib.render(scene, lib.camera('Cam_' + name, loc, tgt, lens), os.path.join(rdir, name + '.png'))


if __name__ == '__main__':
    main()
