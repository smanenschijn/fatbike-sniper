"""First-person hands from MPFB 2 (MakeHuman for Blender, CC0): anatomically shaped palm, knuckles and
jointed fingers instead of the old torus "sausage" fingers.

One MakeHuman body is made per Blender run and hidden. For every grip we curl its fingers to the grip
radius, cut out the posed hand (hand + finger bones, a little of the wrist), and move it so its palm
wraps the requested cylinder. The caller (build_weapons.grip_hand) adds forearm, sleeve and watch.

Grip frame (same as the old grip_hand): the grip is a cylinder at `c` along `axis`; `px` points from the
grip centre to the palm; the fingers wrap over the side `wrap` (unit, perpendicular to both).
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector

from bl_ext.user_default.mpfb.services import HumanService, TargetService

V = Vector
HAND_SCALE = 1.15          # a touch chunkier than life, like the rest of the cartoon
INFLATE = 0.0022           # metres pushed out along the normals (fuller fingers)
CURL_PAD = 0.012           # extra curl radius so the fingertips rest on the grip instead of inside it
FINGERS = ('index', 'middle', 'ring', 'pinky')
_cache = {}


def _human():
    if 'rig' in _cache:
        return _cache['body'], _cache['rig']
    macro = TargetService.get_default_macro_info_dict()
    macro.update({'gender': 1.0, 'age': 0.45, 'muscle': 0.55, 'weight': 0.55, 'height': 0.5, 'proportions': 0.5})
    body = HumanService.create_human(macro_detail_dict=macro)
    body.name = 'MH_HandSource'
    rig = HumanService.add_builtin_rig(body, 'game_engine', import_weights=True)
    rig.name = 'MH_HandRig'
    TargetService.bake_targets(body)
    for o in (body, rig):
        o.hide_render = True
        o.hide_viewport = False   # hidden objects are not re-evaluated by the depsgraph
    _cache.update(body=body, rig=rig)
    return body, rig


def _trimmed(side):
    """A copy of the body with only the hand of `side` left, still deformed by the rig."""
    key = 'trim_' + side
    if key in _cache:
        return _cache[key]
    body, rig = _human()
    o = body.copy()
    o.data = body.data.copy()
    o.name = 'MH_Hand_' + side
    bpy.context.scene.collection.objects.link(o)
    for m in list(o.modifiers):
        if m.type != 'ARMATURE':
            o.modifiers.remove(m)
    names = {g.index: g.name for g in o.vertex_groups}
    hand_groups = {i for i, n in names.items()
                   if n.endswith('_' + side) and (n.startswith(('hand', 'thumb')) or n.split('_')[0] in FINGERS)}
    skip = {i for i, n in names.items() if 'helper' in n.lower() or 'joint' in n.lower()}
    wrist = body.matrix_world @ rig.data.bones['hand_' + side].head_local
    me = o.data
    keep = set()
    for v in me.vertices:
        gs = {g.group: g.weight for g in v.groups}
        if any(i in skip for i in gs):
            continue
        w = sum(wt for i, wt in gs.items() if i in hand_groups)
        d = (o.matrix_world @ v.co - wrist).length
        if w > 0.5 or (w > 0.05 and d < 0.035):
            keep.add(v.index)
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.index not in keep], context='VERTS')
    bm.to_mesh(me)
    bm.free()
    o.hide_render = True
    o.hide_viewport = False
    _cache[key] = o
    return o


def _pose(rig, side, grip_r):
    for pb in rig.pose.bones:
        pb.rotation_mode = 'XYZ'
        pb.rotation_euler = (0, 0, 0)
        pb.location = (0, 0, 0)
    # total finger curl that wraps a cylinder of this radius (finger ~9 cm long)
    theta = max(1.5, min(3.6, 0.085 / (grip_r + 0.011)))
    for i, f in enumerate(FINGERS):
        spread = (i - 1.5) * 0.02
        for k, share in ((1, 0.40), (2, 0.36), (3, 0.24)):
            pb = rig.pose.bones[f'{f}_0{k}_{side}']
            pb.rotation_euler = (theta * share, 0, spread if k == 1 else 0)
    for k in (1, 2, 3):
        for c in list(rig.pose.bones[f'thumb_0{k}_{side}'].constraints):
            rig.pose.bones[f'thumb_0{k}_{side}'].constraints.remove(c)
    bpy.context.view_layer.update()


def _thumb(rig, side, centre, P, A, W, grip_r, along=False):
    """IK the thumb tip onto the grip, wrapping the opposite way to the fingers (over the top)."""
    if along:   # pump / forend grip: the thumb lies flat along the side of the pump
        tip = centre + (P * math.cos(0.95) - W * math.sin(0.95)) * (grip_r + 0.004) + A * 0.06
    else:
        tip = centre + (P * math.cos(1.25) - W * math.sin(1.25)) * (grip_r + 0.006) - A * 0.022
    e = _cache.get('thumb_target')
    if e is None:
        e = bpy.data.objects.new('MH_ThumbTarget', None)
        bpy.context.scene.collection.objects.link(e)
        _cache['thumb_target'] = e
    e.location = tip
    c = rig.pose.bones['thumb_03_' + side].constraints.new('IK')
    c.target = e
    c.chain_count = 3
    c.use_tail = True
    bpy.context.view_layer.update()


def _frame(rig, side, grip_r):
    """Template grip frame from the posed bones: centre, P (grip -> palm), A (index -> pinky), W (wrap)."""
    mw = rig.matrix_world
    pb = rig.pose.bones
    head = lambda n: mw @ pb[n + '_' + side].head
    tail = lambda n: mw @ pb[n + '_' + side].tail
    wrist = head('hand')
    kn = [head(f + '_01') for f in FINGERS]
    kmid = sum(kn, V()) / 4
    D = (kmid - wrist).normalized()
    A = (kn[3] - kn[0]).normalized()
    A = (A - D * A.dot(D)).normalized()
    tips = sum((tail(f + '_03') for f in FINGERS), V()) / 4
    v = tips - kmid
    n = (v - D * v.dot(D) - A * v.dot(A)).normalized()          # palm side
    centre = kmid + n * (grip_r + 0.013) - D * 0.012
    return centre, -n, A, D, wrist


def grip(c, axis, px, wrap, grip_r, skin, nail_mat, sphere, scale=1.0, thumb_along=False):
    """Posed MakeHuman hand around the grip. Returns (objects, wrist position, palm direction)."""
    c, axis, px, wrap = V(c), V(axis).normalized(), V(px).normalized(), V(wrap).normalized()
    grip_r = grip_r + CURL_PAD   # wrap a slightly fatter cylinder: the inflated, scaled fingers sank into the grip
    _, rig = _human()
    target = Matrix((px, axis, wrap)).transposed()
    best = None
    for side in ('l', 'r'):
        _pose(rig, side, grip_r)
        centre, P, A, W, wrist = _frame(rig, side, grip_r)
        tmpl = Matrix((P, A, W)).transposed()
        if (tmpl.determinant() > 0) == (target.determinant() > 0):
            best = (side, centre, tmpl, wrist, P, A, W)
            break
    side, centre, tmpl, wrist, P, A, W = best
    _thumb(rig, side, centre, P, A, W, grip_r, thumb_along)
    rot = (target @ tmpl.inverted()).to_4x4()
    hs = HAND_SCALE * scale
    if thumb_along:   # forend grip: press the palm onto the pump (the loose curl left a gap there)
        c = c - px * 0.02
    xf = Matrix.Translation(c) @ rot @ Matrix.Scale(hs, 4) @ Matrix.Translation(-centre)

    src = _trimmed(side)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(src.evaluated_get(dg))
    me.transform(src.matrix_world)
    me.transform(xf)
    # a little chunkier than life, and no thin pointy fingertips: push the skin out along the normals
    for v in me.vertices:
        v.co += v.normal * INFLATE * scale
    me.materials.clear()
    me.materials.append(skin)
    for poly in me.polygons:
        poly.use_smooth = True
    hand = bpy.data.objects.new('mh_hand_' + side, me)
    bpy.context.scene.collection.objects.link(hand)
    out = [hand]
    # nails: small flat caps on the back of each fingertip (not the thumb: its nail floated off as a grey ring)
    mw = rig.matrix_world
    for f in FINGERS:
        b = rig.pose.bones[f'{f}_03_{side}']
        h, t = mw @ b.head, mw @ b.tail
        d = (t - h).normalized()
        side_ax = A
        back = d.cross(side_ax).normalized()
        if back.dot(t - centre) < 0:   # the back of the finger faces away from the grip
            back = -back
        p = xf @ (t - d * 0.009 + back * 0.0055)
        n = sphere('nail', 0.0068 * hs, mat=nail_mat, scale=(1.0, 1.25, 0.3), seg=12, rings=6)
        R = (xf.to_3x3().normalized() @ Matrix((d.cross(back).normalized(), d, back)).transposed())
        n.rotation_mode = 'QUATERNION'
        n.rotation_quaternion = R.to_quaternion()
        n.location = p
        out.append(n)
    return out, xf @ wrist, px
