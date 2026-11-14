"""Pixar-style rider heads on MakeHuman topology (MPFB 2, CC0).

The v2 heads were spheres melted together by a voxel remesh, which still read as separate blobs with a
mouth disc and lips stuck on. This starts from the MakeHuman base mesh instead: one continuous surface
with real eyelids, a mouth cavity, nostrils and ears. It is pushed into a caricature with shape targets
(big cranium, round cheeks, fat nose, angry brows), its realistic detail is smoothed away (Laplacian),
and it gets big cartoon eyes. MakeHuman's teeth and tongue helpers become the teeth and tongue.

build_head(M, v) returns 'Rider_Head' in the same frame and pivot as rider_v2.build_head, so hair, caps,
glasses and the rig keep working.
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector

import lib
from build_fatbiker import HC, HEAD_R, HEAD_SCALE, HS, hv
import crowdkit as ck
from bl_ext.user_default.mpfb.services import HumanService, TargetService
import bl_ext.user_default.mpfb as _mpfb
import os

V = Vector
TGT = os.path.join(os.path.dirname(_mpfb.__file__), 'data', 'targets')

# shared caricature: target (under data/targets) -> weight
BASE = {
    'head/head-scale-vert-incr': 0.6, 'head/head-scale-horiz-incr': 0.8, 'head/head-round': 0.8,
    'head/head-fat-incr': 0.6, 'forehead/forehead-scale-vert-incr': 0.6,
    'nose/nose-scale-vert-incr': 0.5, 'nose/nose-scale-horiz-incr': 0.9, 'nose/nose-scale-depth-incr': 0.5,
    'nose/nose-point-width-incr': 1.0, 'nose/nose-flaring-incr': 0.6,
    'cheek/l-cheek-volume-incr': 1.0, 'cheek/r-cheek-volume-incr': 1.0,
    'eyes/l-eye-scale-incr': 1.0, 'eyes/r-eye-scale-incr': 1.0,
    'eyes/l-eye-move-out': 0.3, 'eyes/r-eye-move-out': 0.3,
    'mouth/mouth-scale-horiz-incr': 0.5, 'mouth/mouth-lowerlip-volume-incr': 0.6, 'mouth/mouth-upperlip-volume-incr': 0.4,
    'ears/l-ear-scale-incr': 0.5, 'ears/r-ear-scale-incr': 0.5,
}
ANGRY = {
    'eyebrows-left-down': 1.0, 'eyebrows-right-down': 1.0, 'eye-left-slit': 0.3, 'eye-right-slit': 0.3,
    'mouth-open': 0.35, 'mouth-upward-retraction': 0.9, 'mouth-retraction': 0.7,
    'nose-left-elevation': 0.5, 'nose-right-elevation': 0.5,
}
EYE_R = 0.032          # cartoon eyeball radius (metres, before the head is fitted)


def _load(body, rel, w):
    p = os.path.join(TGT, rel + '.target.gz')
    if os.path.exists(p):
        TargetService.load_target(body, p, weight=w)
    else:
        print('[head_mh] missing target', rel)


def _human(v):
    female, age = v['sex'] == 'f', v['age']
    macro = TargetService.get_default_macro_info_dict()
    macro.update({'gender': 0.0 if female else 1.0, 'age': {'teen': 0.3, 'adult': 0.5, 'senior': 0.9}[age],
                  'muscle': 0.5, 'weight': 0.85 if v.get('build') in ('big', 'belly') else 0.65, 'proportions': 0.2})
    body = HumanService.create_human(macro_detail_dict=macro)
    for rel, w in BASE.items():
        _load(body, rel, w * (0.6 if female else 1.0))
    for unit, w in ANGRY.items():
        _load(body, 'expression/units/caucasian/' + unit, w * (0.6 if female else 1.0))
    if v.get('build') == 'big':
        _load(body, 'chin/chin-width-incr', 1.0)
        _load(body, 'neck/neck-scale-horiz-incr', 1.0)
    TargetService.bake_targets(body)
    return body


def _group_verts(o, name):
    g = o.vertex_groups.get(name)
    if g is None:
        return []
    return [v for v in o.data.vertices if any(x.group == g.index and x.weight > 0.5 for x in v.groups)]


def _split(o, names, new_name):
    """Copy the verts of these helper groups into their own object."""
    idx = set()
    for n in names:
        idx |= {v.index for v in _group_verts(o, n)}
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.index not in idx], context='VERTS')
    me = bpy.data.meshes.new(new_name)
    bm.to_mesh(me)
    bm.free()
    n = bpy.data.objects.new(new_name, me)
    n.matrix_world = o.matrix_world
    bpy.context.scene.collection.objects.link(n)
    return n


def build_head(M, v):
    female = v['sex'] == 'f'
    body = _human(v)
    mw = body.matrix_world
    eyes = []
    for n in ('helper-l-eye', 'helper-r-eye'):
        pts = [mw @ q.co for q in _group_verts(body, n)]
        c = sum(pts, V()) / len(pts)
        r = max((p - c).length for p in pts)
        eyes.append((c, r))
    lips = [mw @ q.co for q in _group_verts(body, 'lips')]
    mouth_c = sum(lips, V()) / len(lips)
    teeth = _split(body, ['helper-upper-teeth', 'helper-lower-teeth'], 'teeth_tmp')
    tongue = _split(body, ['helper-tongue'], 'tongue_tmp')

    # keep the head and neck: drop helpers and everything below the neck
    chin_z = min(p.z for p in lips) - 0.06
    cut_z = chin_z - 0.05
    helpers = {g.index for g in body.vertex_groups if g.name.startswith(('helper', 'Helper', 'Joint'))}
    lip_g = body.vertex_groups['lips'].index
    bm = bmesh.new()
    bm.from_mesh(body.data)
    lay = bm.verts.layers.deform.verify()
    kill = [q for q in bm.verts if (mw @ q.co).z < cut_z or any(k in helpers and w > 0.5 for k, w in q[lay].items())]
    lipset = [q for q in bm.verts if q[lay].get(lip_g, 0.0) > 0.5]
    bmesh.ops.delete(bm, geom=kill, context='VERTS')
    for f in bm.faces:
        f.material_index = 1 if all(vv[lay].get(lip_g, 0.0) > 0.5 for vv in f.verts) else 0
    # Pixar: soften the anatomy (pores of detail, sharp creases) while keeping the volumes
    for _ in range(6):
        bmesh.ops.smooth_laplacian_vert(bm, verts=[q for q in bm.verts if not q.is_boundary], lambda_factor=0.35,
                                        lambda_border=0.0, use_x=True, use_y=True, use_z=True, preserve_volume=True)
    bm.to_mesh(body.data)
    bm.free()
    body.modifiers.clear()
    body.data.materials.clear()
    body.data.materials.append(M['skin'])
    body.data.materials.append(M['lips'] if female else M['skin_dark'])
    for poly in body.data.polygons:
        poly.use_smooth = True

    # MakeHuman faces -Y with Z up; riders face +X. Fit the cranium into the old head volume.
    co = [mw @ q.co for q in body.data.vertices]
    top = max(c.z for c in co)
    # skull width at eye height (ears excluded) sets the scale: it fills the old head sphere
    ez = sum(c.z for c, _ in eyes) / 2
    ear_g = body.vertex_groups['ears'].index
    band = [mw @ q.co for q in body.data.vertices if abs((mw @ q.co).z - ez) < 0.02
            and not any(g.group == ear_g and g.weight > 0.3 for g in q.groups)]
    width = max(c.x for c in band) - min(c.x for c in band)
    k = (2 * HEAD_R * HEAD_SCALE.y * 0.95) / width
    rot = Matrix.Rotation(math.radians(90), 4, 'Z')        # -Y (face) -> +X
    head_top_old = HC.z + HEAD_R * HEAD_SCALE.z
    cx = (max(c.x for c in band) + min(c.x for c in band)) / 2
    cy_back = max(c.y for c in band)
    ref = V((cx, cy_back, top))
    # back of the skull to the back of the old head sphere, crown to its crown
    target = V((HC.x - HEAD_R * HEAD_SCALE.x, HC.y, head_top_old))
    xf = Matrix.Translation(target) @ rot @ Matrix.Scale(k, 4) @ Matrix.Translation(-ref)
    for o in (body, teeth, tongue):
        o.data.transform(xf @ o.matrix_world)
        o.matrix_world = Matrix.Identity(4)
    eyes = [(xf @ c, r * k) for c, r in eyes]
    mouth_c = xf @ mouth_c
    teeth.data.materials.clear()
    teeth.data.materials.append(M['teeth'])
    tongue.data.materials.clear()
    tongue.data.materials.append(M['tongue'])
    p = [body, teeth, tongue]
    # dark mouth cavity behind the lips
    p.append(lib.sphere('mouth', 0.035 * k / 0.9, mouth_c - V((0.03, 0, 0)), M['mouth'], scale=(0.6, 1.4, 0.7), seg=16, rings=8))

    # big cartoon eyes in the sockets: white ball, a large iris, pupil and a glint
    for c, r in eyes:
        s = 1 if c.y > 0 else -1
        er = r * 1.08
        p.append(lib.sphere('eye', er, c, M['eye'], seg=24, rings=12))
        fwd = V((1, 0, 0))
        p.append(lib.sphere('iris', er * 0.62, c + fwd * er * 0.82, M['iris'], scale=(0.35, 1, 1), seg=20, rings=10))
        p.append(lib.sphere('pupil', er * 0.34, c + fwd * er * 0.95, M['pupil'], scale=(0.3, 1, 1), seg=16, rings=8))
        p.append(lib.sphere('glint', er * 0.12, c + fwd * er * 1.0 + V((0, -s * er * 0.2, er * 0.25)), M['eye'], seg=8, rings=4))
        # chunky angry brow above each eye, thick at the nose
        bp = [c + V((er * 1.05, -s * er * 0.55, er * 1.05)), c + V((er * 0.95, s * er * 0.3, er * 1.35)),
              c + V((er * 0.55, s * er * 1.25, er * 1.3))]
        th = 0.55 if female else 1.0
        p.append(ck.sweep('brow', bp, lambda t, a, th=th: 0.011 * HS * th * (1 - 0.4 * t), M['brow'], seg=10, samples=10))
    return lib.join(p, 'Rider_Head', pivot=(0.02, 0, 1.38))
