"""Bake ambient occlusion for a square into two greyscale atlases on a second UV map ('Lightmap').

The game lights the squares in real time (sun + sky), but the Mobile/Compatibility renderers have no
screen-space AO, so corners, sills, arcades and the foot of every facade looked flat. This bakes Cycles
AO once in Blender:

  - <name>_ao_ground.png: everything lying on the ground (klinkers, slabs, pavers, stripes), mapped
    top-down over the ground box, so contact shadows of facades, stalls and benches land on the floor.
  - <name>_ao_bld.png: every other static mesh with its own data (buildings, arcades, roofs), on a
    smart-projected, density-averaged, packed lightmap UV.

Each baked object gets a custom property 'ao' = atlas name; it ends up as node metadata (glTF extras)
and godot/scripts/world.gd puts the atlas on the material's AO slot on UV2.

Usage (from another builder, after build()):  bake_ao.bake(root, 'dunant', tex_dir, ground_box)
"""
import os
import time

import bpy
import bmesh

GROUND_PREFIX = ('Ground_', 'Square_', 'Gallery_', 'Road_', 'Fountain_', 'stripe')
# moving or hidden things: never baked (they would carry a shadow that no longer matches)
SKIP = ('Parasol', 'Duck', 'Pigeon', 'Bunting', 'LampLine', 'Flag', 'Water', 'Jet', 'Preview')


def _static_meshes(root, templates):
    tset = set()
    for t in templates:
        tset.add(t)
        tset.update(t.children_recursive)
    users = {}
    objs = [o for o in [root] + list(root.children_recursive) if o.type == 'MESH']
    for o in objs:
        users[o.data.name] = users.get(o.data.name, 0) + 1
    out = []
    for o in objs:
        if o in tset or users[o.data.name] > 1 or any(s in o.name for s in SKIP):
            continue
        if not o.data.polygons:
            continue
        out.append(o)
    return out


def _add_lightmap_layer(o):
    me = o.data
    if not me.uv_layers:
        me.uv_layers.new(name='UVMap')
    if 'Lightmap' not in me.uv_layers:
        me.uv_layers.new(name='Lightmap')
    for i, l in enumerate(me.uv_layers):
        l.active_render = (i == 0)
    me.uv_layers.active = me.uv_layers['Lightmap']


def _ground_uv(o, box):
    """Top-down projection of world XY over box = (x0, y0, w, h)."""
    x0, y0, w, h = box
    me = o.data
    lay = me.uv_layers['Lightmap']
    mw = o.matrix_world
    for poly in me.polygons:
        for li in poly.loop_indices:
            p = mw @ me.vertices[me.loops[li].vertex_index].co
            lay.data[li].uv = ((p.x - x0) / w, (p.y - y0) / h)


def _unwrap_together(objs, margin):
    bpy.ops.object.mode_set(mode='OBJECT') if bpy.context.object and bpy.context.object.mode != 'OBJECT' else None
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.0, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.uv.select_all(action='SELECT')
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(rotate=True, margin=margin, margin_method='FRACTION')   # SCALED margins left 2% of the atlas used
    bpy.ops.object.mode_set(mode='OBJECT')


def _joined_copy(objs):
    """One mesh with everything in it. Cycles sets the whole scene up again for every object it bakes: hundreds of
    objects took over half an hour, a single one takes a minute."""
    bpy.ops.object.select_all(action='DESELECT')
    dg = bpy.context.evaluated_depsgraph_get()
    copies = []
    for o in objs:
        c = bpy.data.objects.new('__bake', bpy.data.meshes.new_from_object(o.evaluated_get(dg)))
        c.matrix_world = o.matrix_world.copy()
        bpy.context.scene.collection.objects.link(c)
        copies.append(c)
    for c in copies:
        c.select_set(True)
    bpy.context.view_layer.objects.active = copies[0]
    bpy.ops.object.join()
    j = bpy.context.view_layer.objects.active
    j.data.uv_layers.active = j.data.uv_layers['Lightmap']
    return j


def _bake(objs, img, distance, samples, join=False):
    hidden = []
    if join:
        orig = objs
        objs = [_joined_copy(orig)]
        for o in orig:
            hidden.append((o, o.hide_render))
            o.hide_render = True
    _bake_objs(objs, img, distance, samples)
    if join:
        me = objs[0].data
        bpy.data.objects.remove(objs[0])
        bpy.data.meshes.remove(me)
        for o, h in hidden:
            o.hide_render = h


def _bake_objs(objs, img, distance, samples):
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    try:
        prefs = bpy.context.preferences.addons['cycles'].preferences
        prefs.compute_device_type = 'METAL'
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        scene.cycles.device = 'GPU'
    except Exception as e:   # CPU works too, just slower
        print('[ao] GPU unavailable:', e)
    if scene.world is None:
        scene.world = bpy.data.worlds.new('World')
    scene.world.light_settings.distance = distance
    added = []
    for o in objs:
        for slot in o.material_slots:
            m = slot.material
            if m is None or not m.use_nodes:
                continue
            nt = m.node_tree
            n = nt.nodes.get('__ao_target')
            if n is None:
                n = nt.nodes.new('ShaderNodeTexImage')
                n.name = '__ao_target'
                added.append((nt, n))
            n.image = img
            nt.nodes.active = n
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    t = time.time()
    bpy.ops.object.bake(type='AO', margin=6, use_clear=True)
    print(f'[ao] baked {img.name} ({len(objs)} objects) in {time.time() - t:.0f}s')
    for nt, n in added:
        nt.nodes.remove(n)


def _save(img, path):
    img.filepath_raw = path
    img.file_format = 'PNG'
    s = bpy.context.scene.render.image_settings
    s.color_mode = 'BW'
    s.color_depth = '8'
    img.save_render(path)


def bake(root, name, tex_dir, ground_box, templates=(), size=4096, ground_size=2048, samples=96, distance=3.0,
         ground_prefix=(), bld_chunks=1, join=False):
    """ground_prefix: extra name prefixes of flat ground meshes (grass, paths) for the top-down atlas.
    bld_chunks: split the buildings into this many atlases (south to north, equal surface area each), so a big
    level keeps enough pixels per metre: at ~50 000 m2 per 4096 atlas the sills and awnings stay sharp."""
    statics = _static_meshes(root, templates)
    # flat things only: 't Pleintje's houses are called Square_00.. and turned pitch black on the top-down atlas
    ground = [o for o in statics if o.name.startswith(GROUND_PREFIX + tuple(ground_prefix)) and o.dimensions.z < 1.6]
    blds = [o for o in statics if o not in ground]
    for o in statics:
        _add_lightmap_layer(o)
    for o in ground:
        _ground_uv(o, ground_box)
        o['ao'] = f'{name}_ao_ground'
    area = {o: sum(p.area for p in o.data.polygons) * o.matrix_world.to_scale().x ** 2 for o in blds}
    order = sorted(blds, key=lambda o: o.matrix_world.translation.y)
    chunks, acc, per = [[]], 0.0, sum(area.values()) / bld_chunks
    for o in order:
        if acc >= per * len(chunks) and len(chunks) < bld_chunks:
            chunks.append([])
        chunks[-1].append(o)
        acc += area[o]
    jobs = []
    for i, ch in enumerate(chunks):
        atlas = f'{name}_ao_bld' + (str(i) if bld_chunks > 1 else '')
        _unwrap_together(ch, margin=0.0008)
        for o in ch:
            o['ao'] = atlas
        jobs.append((ch, atlas, (size, size)))
    print(f'[ao] {len(ground)} ground + {len(blds)} building meshes in {len(chunks)} atlas(es)')
    os.makedirs(tex_dir, exist_ok=True)
    # the ground atlas follows the ground box's aspect, its longest side ground_size px
    gw, gh = ground_box[2], ground_box[3]
    gpx = (ground_size, round(ground_size * gh / gw)) if gw >= gh else (round(ground_size * gw / gh), ground_size)
    for objs, atlas, px in [(ground, f'{name}_ao_ground', gpx)] + jobs:
        img = bpy.data.images.new(atlas, px[0], px[1], alpha=False, float_buffer=False)
        img.colorspace_settings.name = 'Non-Color'
        _bake(objs, img, distance, samples, join)
        _save(img, os.path.join(tex_dir, atlas + '.png'))
    for o in statics:   # export: the colour UV stays first, the lightmap UV is TEXCOORD_1 (UV2 in Godot)
        o.data.uv_layers.active = o.data.uv_layers[0]
