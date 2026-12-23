"""The public on the squares (assets/models/crowd.glb): seated guests for the terrace chairs (Sit_*) and people
standing around (Stand_*, Cheer_* with a fist in the air), made from the fatbikers like the Oude Markt's guests.

Each person is ONE mesh with ONE material: all colours (material x baked AO) go into the vertex colours. So the game
(godot/scripts/street.gd) draws every copy of a person in a single call and animates them in the vertex shader.

Run:  Blender -b -P blender/build_crowd.py
"""
import os
import sys

import bmesh
import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import lib  # noqa: E402
import build_oudemarkt as om  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SETS = [('Sit', [('Ride', 0), ('Phone', 10), ('Shock', 12)], 8), ('Stand', [('Stand', 0), ('Stand', 12), ('Shout', 8, 'Stand')], 8),
        ('Cheer', [('ShakeFist', 20, 'Stand'), ('Shock', 12, 'Stand')], 5)]


def one_material(o, mat):
    me = o.data
    base = []
    for m in me.materials:
        b = next((n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None) if m and m.node_tree else None
        base.append(tuple(b.inputs['Base Color'].default_value)[:3] if b else (0.6, 0.6, 0.6))
    base = np.array(base, np.float32)
    nl = len(me.loops)
    pm = np.empty(len(me.polygons), np.int32)
    me.polygons.foreach_get('material_index', pm)
    tot = np.empty(len(me.polygons), np.int32)
    me.polygons.foreach_get('loop_total', tot)
    col = np.ones((nl, 4), np.float32)
    col[:, :3] = np.repeat(base[pm], tot, axis=0)
    src = me.color_attributes.active_color if len(me.color_attributes) else None
    if src is not None:
        a = np.empty(len(src.data) * 4, np.float32)
        src.data.foreach_get('color', a)
        a = a.reshape(-1, 4)
        if src.domain == 'POINT':
            vi = np.empty(nl, np.int32)
            me.loops.foreach_get('vertex_index', vi)
            a = a[vi]
        col[:, :3] *= a[:, :3]
    while len(me.color_attributes):
        me.color_attributes.remove(me.color_attributes[0])
    at = me.color_attributes.new('Col', 'FLOAT_COLOR', 'CORNER')
    at.data.foreach_set('color', col.ravel())
    me.color_attributes.active_color = at
    while len(me.uv_layers):
        me.uv_layers.remove(me.uv_layers[0])
    me.polygons.foreach_set('material_index', np.zeros(len(me.polygons), np.int32))
    me.materials.clear()
    me.materials.append(mat)


def thin(o, tris):
    """Weld the seams between the materials first, or the decimator tears the faces open along them."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0006)
    bm.to_mesh(o.data)
    bm.free()
    n = lib.tri_count([o])
    if n > tris:
        o.modifiers.new('dec', 'DECIMATE').ratio = tris / n
        dg = bpy.context.evaluated_depsgraph_get()
        me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
        me.name = o.name
        o.modifiers.clear()
        o.data = me


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = bpy.data.materials.new('Crowd')
    b = lib._principled(mat)
    n = mat.node_tree.nodes.new('ShaderNodeVertexColor')
    n.layer_name = 'Col'
    mat.node_tree.links.new(n.outputs['Color'], b.inputs['Base Color'])
    b.inputs['Roughness'].default_value = 0.75
    out = []
    for name, poses, count in SETS:
        om.GUEST_POSES = poses
        for a in list(bpy.data.actions):   # the import brings a fresh set, under the same names
            bpy.data.actions.remove(a)
        for k, g in enumerate(om.make_guests(count, 10 ** 9)):
            g.name = g.data.name = f'{name}_{k:02d}'
            one_material(g, mat)
            thin(g, 2600)
            out.append(g)
    path = os.path.join(ROOT, 'assets', 'models', 'crowd.glb')
    lib.export_glb(path, out)
    for g in out:
        zs = [v.co.z for v in g.data.vertices]
        print(f'[crowd] {g.name} tris {lib.tri_count([g])} z {min(zs):.2f}..{max(zs):.2f}')
    print(f'[crowd] {path} {os.path.getsize(path) / 1e6:.1f} MB')


def preview():
    """A line-up, to check the poses."""
    for i, o in enumerate(sorted((o for o in bpy.data.objects if o.type == 'MESH'), key=lambda o: o.name)):
        o.location = ((i % 11) * 1.1, (i // 11) * 2.2, 0)
        o.rotation_euler = (0, 0, -1.2)
    s = bpy.context.scene
    lib.preview_stage(s, size=(1280, 560))
    lib.render(s, lib.camera('Cam', (5.5, -9, 3.2), (5.5, 1, 0.8), 28), os.path.join(ROOT, 'renders', 'crowd.png'))


main()
preview()
