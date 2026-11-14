"""Pilot: a caricature fatbiker built on MPFB 2 (MakeHuman for Blender, CC0 assets) instead of the
hand-modelled crowdkit riders. Smooth, properly jointed body and real hands from MakeHuman, pushed
toward the game's cartoon look with shape targets: big round head, fat cheeks, big nose, small body,
and an angry face from the expression units (brows down, squinting, snarling mouth).

Reuses the NOIR project's bike + IK posing (../fatbike-sniper-noir/blender/build_rider.py).

Run:  Blender -b -P blender/rider_mh_pilot.py   -> renders/mh_pilot/*.png
"""
import math
import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..'))
NOIR = os.path.abspath(os.path.join(ROOT, '..', 'fatbike-sniper-noir'))
sys.path.insert(0, os.path.join(NOIR, 'blender'))
import build_rider as nr  # noqa: E402
from bl_ext.user_default.mpfb.services import HumanService, TargetService  # noqa: E402

import bl_ext.user_default.mpfb as _mpfb  # noqa: E402
TGT = os.path.join(os.path.dirname(_mpfb.__file__), 'data', 'targets')
V = Vector

# caricature: target path (under data/targets) -> weight
CARICATURE = {
    'head/head-scale-vert-incr': 1.0, 'head/head-scale-horiz-incr': 1.0, 'head/head-scale-depth-incr': 0.8,
    'head/head-fat-incr': 1.0, 'head/head-round': 0.6, 'head/head-trans-up': 0.3,
    'nose/nose-scale-vert-incr': 0.8, 'nose/nose-scale-horiz-incr': 0.9, 'nose/nose-scale-depth-incr': 0.6,
    'chin/chin-prominent-incr': 0.6, 'chin/chin-width-incr': 0.7,
    'cheek/l-cheek-volume-incr': 0.8, 'cheek/r-cheek-volume-incr': 0.8,
    'ears/l-ear-scale-incr': 0.6, 'ears/r-ear-scale-incr': 0.6,
    'neck/neck-scale-horiz-incr': 0.8, 'neck/neck-scale-depth-incr': 0.6,
    'stomach/stomach-pregnant-incr': 0.35,
    'eyebrows/eyebrows-angle-down': 1.0, 'eyebrows/eyebrows-trans-down': 0.6,
}
# cartoon proportions on the skeleton (applied as the new rest pose): big head, chunky hands
BONE_SCALE = {'head': 1.45, 'hand_l': 1.2, 'hand_r': 1.2}
ANGRY = {
    'eyebrows-left-down': 1.0, 'eyebrows-right-down': 1.0,
    'eye-left-slit': 0.45, 'eye-right-slit': 0.45,
    'mouth-open': 0.15, 'mouth-upward-retraction': 1.0, 'mouth-retraction': 0.8, 'mouth-depression': 0.4,
    'nose-left-elevation': 0.6, 'nose-right-elevation': 0.6,
}

PILOT = {'macro': {'gender': 1.0, 'age': 0.45, 'muscle': 0.35, 'weight': 0.8, 'height': 0.35},
         'race': (0.1, 0.1, 0.8), 'skin': 'toon01', 'hair': 'afro01',
         'clothes': ['male_casualsuit04', 'shoes05']}


def _load(body, rel, w):
    path = os.path.join(TGT, rel + '.target.gz')
    if not os.path.exists(path):
        print('[pilot] missing target', rel)
        return
    TargetService.load_target(body, path, weight=w)


def make_human(v, caricature=True):
    macro = TargetService.get_default_macro_info_dict()
    macro.update(v['macro'])
    macro['proportions'] = 0.0
    a, b, c = v['race']
    macro['race'] = {'african': a, 'asian': b, 'caucasian': c}
    body = HumanService.create_human(macro_detail_dict=macro)
    body.name = 'Rider_Body'
    if caricature:
        for rel, w in CARICATURE.items():
            _load(body, rel, w)
        for unit, w in ANGRY.items():
            _load(body, 'expression/units/caucasian/' + unit, w)
    rig = HumanService.add_builtin_rig(body, 'game_engine', import_weights=True)
    rig.name = 'Rider_Rig'
    HumanService.set_character_skin(nr.asset('skins', v['skin'], 'mhmat'), body, skin_type='MAKESKIN')
    for folder, name, kind in (('eyes', 'high-poly', 'Eyes'), ('eyebrows', 'eyebrow001', 'Eyebrows'),
                               ('hair', v['hair'], 'Hair')):
        HumanService.add_mhclo_asset(nr.asset(folder, name, 'mhclo'), body, asset_type=kind, subdiv_levels=0)
    for c in v['clothes']:
        HumanService.add_mhclo_asset(nr.asset('clothes', c, 'mhclo'), body, asset_type='Clothes', subdiv_levels=0)
    for o in [body] + list(rig.children):
        for m in list(o.modifiers):
            if m.type == 'SUBSURF':
                o.modifiers.remove(m)
    if caricature:
        cartoon_bones(body, rig)
        cartoon_skin(body)
    return body, rig


def cartoon_skin(body):
    """Smooth, warm toy-like skin instead of a photographic texture (the crowd's palette, with a bit of SSS)."""
    m = bpy.data.materials.new('Skin')
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (0.86, 0.55, 0.40, 1)
    b.inputs['Roughness'].default_value = 0.55
    b.inputs['Subsurface Weight'].default_value = 0.25
    b.inputs['Subsurface Radius'].default_value = (1.0, 0.35, 0.2)
    b.inputs['Subsurface Scale'].default_value = 0.03
    body.data.materials.clear()
    body.data.materials.append(m)


def cartoon_bones(body, rig):
    """Scale head and hands on the skeleton and make that the rest pose, so everything skinned to them
    (hair, eyes, brows, clothes) grows along and the game sees a normal rig."""
    TargetService.bake_targets(body)
    for name, k in BONE_SCALE.items():
        rig.pose.bones[name].scale = (k, k, k)
    bpy.context.view_layer.update()
    meshes = [o for o in rig.children if o.type == 'MESH']
    for o in meshes:
        if o.data.shape_keys:
            bpy.context.view_layer.objects.active = o
            o.shape_key_add(name='__mix', from_mix=True)
            for kb in list(o.data.shape_keys.key_blocks):
                o.shape_key_remove(kb) if kb.name != '__mix' else None
            o.shape_key_remove(o.data.shape_keys.key_blocks['__mix'])
        arm = next((m for m in o.modifiers if m.type == 'ARMATURE'), None)
        if arm is None:
            continue
        bpy.ops.object.select_all(action='DESELECT')
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier=arm.name)
    bpy.ops.object.select_all(action='DESELECT')
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode='POSE')
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode='OBJECT')
    for o in meshes:
        m = o.modifiers.new('Armature', 'ARMATURE')
        m.object = rig
        bpy.ops.object.select_all(action='DESELECT')
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_move_to_index(modifier=m.name, index=0)


def render(name, loc, tgt, lens, size=(900, 1000)):
    sc = bpy.context.scene
    cam = bpy.data.objects.new('cam_' + name, bpy.data.cameras.new('cam_' + name))
    cam.data.lens = lens
    cam.location = loc
    cam.rotation_euler = (V(tgt) - V(loc)).to_track_quat('-Z', 'Y').to_euler()
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.render.filepath = os.path.join(ROOT, 'renders', 'mh_pilot', name + '.png')
    bpy.ops.render.render(write_still=True)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(NOIR, 'assets', 'models', 'fatbike.glb'))
    body, rig = make_human(PILOT)
    nr.pose_on_bike(rig)
    sc = bpy.context.scene
    sc.frame_set(1)
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 64
    sc.cycles.use_denoising = True
    try:
        p = bpy.context.preferences.addons['cycles'].preferences
        p.compute_device_type = 'METAL'
        p.get_devices()
        for d in p.devices:
            d.use = True
        sc.cycles.device = 'GPU'
    except Exception:
        pass
    sc.view_settings.view_transform = 'AgX'
    w = bpy.data.worlds.new('w')
    w.use_nodes = True
    w.node_tree.nodes['Background'].inputs['Color'].default_value = (0.55, 0.65, 0.8, 1)
    w.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.8
    sc.world = w
    sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    sun.data.energy = 4.0
    sun.data.color = (1.0, 0.86, 0.7)
    sun.data.angle = math.radians(3)
    sun.rotation_euler = (math.radians(55), 0, math.radians(-40))
    sc.collection.objects.link(sun)
    bpy.ops.mesh.primitive_plane_add(size=30)
    floor = bpy.context.object
    fm = bpy.data.materials.new('floor')
    fm.diffuse_color = (0.55, 0.3, 0.25, 1)
    floor.data.materials.append(fm)
    render('01_hero', (2.6, -2.4, 1.6), (0.0, 0.0, 1.0), 45)
    head = rig.matrix_world @ rig.pose.bones['head'].head
    render('02_face', head + V((0.75, -0.35, 0.1)), head + V((0, 0, 0.1)), 70, (900, 900))
    hand = rig.matrix_world @ rig.pose.bones['hand_r'].head
    render('03_hand', hand + V((0.25, -0.45, 0.25)), hand, 60, (900, 700))


if __name__ == '__main__':
    main()
