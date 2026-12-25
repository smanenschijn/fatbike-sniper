class_name World
extends Node3D

signal loaded   # a map or the adventure world is in place (the market looks for its stalls)
## The square you play on (see Config.MAPS): model, sky, sun, collision for shots, markers and the ice cream on the table.

var eye = Vector3(0, 1.2, 11.55)
var seat = Vector3(0, 1.2, 11.55)   # PlayerEye of the loaded map (eye moves while walking in the adventure)
var env: Environment
var ijsje: Node3D
var parasols: Array = []
var sun: DirectionalLight3D
var _dusk_tween: Tween
var home_seat := Vector3.ZERO   # the first player's seat; `seat` is yours
var ijsje_at := Vector3(-0.38, -0.445, -0.55)   # on your table, from your eye (co-op: another table)
var _ijs_init := {}
var ijsje_fall := {}
var _ijs_bits: Array = []
var _ducks: Array = []   # [{node, home, phase, r}]: paddle in slow circles on the gracht, bobbing
var _pigeons: Array = []   # [{node, yaw, phase, rate}]: peck at the klinkers now and then
var _water_mat: ShaderMaterial
var _t := 0.0


var square: Node3D
var models := {}   # adventure world: frame id -> model (all three squares/streets loaded side by side)


func _ready() -> void:
	_build_environment()
	ijsje = load("res://assets/models/ijsje.glb").instantiate()
	add_child(ijsje)
	ijsje.position = Config.B(-0.38, -11.0, 0.755)
	for mi in ijsje.find_children("*", "MeshInstance3D", true, false):
		var mesh := (mi as MeshInstance3D).mesh
		for si in (mesh.get_surface_count() if mesh else 0):
			var im := mesh.surface_get_material(si) as BaseMaterial3D
			if im and im.resource_name in ["Vanilla", "Strawberry", "WhippedCream", "Cherry", "UmbrellaTeal", "UmbrellaPink"]:
				Look.let_through(im, 0.55)
	_ijs_init.basis = ijsje.basis
	_ijs_init.parts = []
	for n in ["IJsje_Scoops", "IJsje_Topping"]:
		var p = ijsje.find_child(n, true, false) as Node3D
		if p:
			_ijs_init.parts.append({"node": p, "parent": p.get_parent(), "xf": p.transform})
	load_map()


## (Re)load the square from Config.MAP: model, collision, the parasols at your table and the sun.
func load_map() -> void:
	_unload()
	square = _instance(Config.MAP.model, Vector3.ZERO)
	restyle(square)
	apply_ao(square)
	add_leaves(square)
	_merge_static(square)
	_sit_at(square)
	aim_sun(Config.MAP.sun)
	set_mood(Config.MAP.get("mood", "day"))
	haze.place([Config.MAP.center])
	if not ijsje_fall.is_empty():
		reset_ijsje()
	loaded.emit()


func pigeons() -> Array:
	return _pigeons


func is_adventure() -> bool:
	return not models.is_empty()


## The roller coaster of the square you sit at (Wollahbi), or null.
func coaster() -> Coaster:
	return square.get_meta("coaster") if square and square.has_meta("coaster") else null


## Bullet time slows the coasters down too.
func set_time_scale(ts: float) -> void:
	for m in ([square] if models.is_empty() else models.values()):
		if m and m.has_meta("coaster"):
			(m.get_meta("coaster") as Coaster).time_scale = ts


## The adventure world: 't Pleintje, the streets, the Donutplein and Wollahbi side by side (Config.ADVENTURE.frames),
## with the houses that close off the squares' streets taken away so the walk runs straight through.
func load_adventure() -> void:
	_unload()
	models.pleintje = _instance(Config.MAPS.pleintje.model, Config.AP("pleintje", [0, 0]))
	models.route = _instance("res://assets/models/route.glb", Config.AP("route", [0, 0]))
	models.donut = _instance(Config.MAPS.donut.model, Config.AP("donut", [0, 0]))
	models.wollahbi = _instance(Config.MAPS.wollahbi.model, Config.AP("wollahbi", [0, 0]))
	models.oudemarkt = _instance(Config.MAPS.oudemarkt.model, Config.AP("oudemarkt", [0, 0]))
	# 't Pleintje's north street is closed by a row at y = 56; the Donutplein's east road by "Cap_E"
	for n in models.pleintje.find_children("StreetN_*", "Node3D", true, false):
		var gp := (n as Node3D).global_position
		if absf(gp.z + 56.0) < 0.5 and gp.x > -5.5 and gp.x < 5.5:
			n.queue_free()
	# ... and the market road north to Wollahbi by "Cap_N"
	for nm in ["Cap_E", "Cap_N"]:
		var cap = models.donut.find_child(nm, true, false)
		if cap:
			cap.queue_free()
	# ... and Wollahbi's park opens to the north, to Enschede: the hedges go, and the trees on the way
	for nm in ["Hedge_Park_N*", "Hedge_Prom_W*"]:   # (Blender may number them: Hedge_Park_N_001)
		for h in models.wollahbi.find_children(nm, "", true, false):
			h.queue_free()
	for c in models.oudemarkt.find_children("Cap_ParkS*", "", true, false):   # Wollahbi's park lies there instead
		c.queue_free()
	var path := (Config.ADVENTURE.leg3.walk[0][1] as Array).map(func(q): return Config.AP("wollahbi", q))
	for tr in models.wollahbi.find_children("Tree*", "Node3D", true, false):
		var tp := (tr as Node3D).global_position
		for i in path.size() - 1:
			var a: Vector3 = path[i]
			var b: Vector3 = path[i + 1]
			var ab := b - a
			var u := clampf((tp - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			if Vector2(tp.x, tp.z).distance_to(Vector2((a + ab * u).x, (a + ab * u).z)) < 3.2:
				tr.queue_free()
				break
	for m in models.values():
		restyle(m)
		apply_ao(m)
		add_leaves(m)
		_merge_static(m)
	square = models.pleintje
	_sit_at(square)
	aim_sun(Config.MAPS.pleintje.sun)
	set_mood("day")
	haze.place(["pleintje", "donut", "wollahbi", "oudemarkt"].map(func(id): return (models[id] as Node3D).global_position))
	if not ijsje_fall.is_empty():
		reset_ijsje()
	loaded.emit()


## Adventure: make this square the one you sit at (seat, parasols).
func activate(id: String) -> void:
	square = models[id]
	_sit_at(square)


func show_model(id: String, on: bool) -> void:
	if models.has(id):
		(models[id] as Node3D).visible = on


func _unload() -> void:
	for m in models.values():
		remove_child(m)
		m.queue_free()
	if square and not models.values().has(square):
		remove_child(square)
		square.queue_free()
	models.clear()
	square = null
	_ducks.clear()
	_pigeons.clear()


func _instance(path: String, at: Vector3) -> Node3D:
	var m: Node3D = load(path).instantiate()
	m.position = at
	add_child(m)
	var chair = m.find_child("Player_Chair", true, false)
	if chair:
		chair.free()
	_dress(m)
	# static collision for shots (trimesh per mesh); fake light and the party decorations are left out
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var mesh = mi as MeshInstance3D
		if _is_fake_light(mesh):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if _in_party(mesh, m) or String(mesh.name).begins_with("Guest_") or String(mesh.name).begins_with("Fan_"):   # bullets fly past the terrace guests
			continue
		mesh.create_trimesh_collision()
	var party = m.find_child("Feest", true, false)
	if party:
		(party as Node3D).visible = false
	var c := Coaster.from_model(m)
	if c:
		m.set_meta("coaster", c)
	return m


const MERGE_CELL := 32.0


## Fewer draw calls (the web build is limited by them): glue the model's static meshes together per material,
## per MERGE_CELL x MERGE_CELL metres so far-away blocks still get culled. The original MeshInstance3D nodes stay,
## without a mesh, so their collision bodies and names (markers) keep working. Parasols keep their own meshes (they fold).
## Web only for now: the merged blocks lose Godot's automatic LODs, a fair trade in WebGL but untested on the phone apps.
func _merge_static(m: Node3D) -> void:
	if not Config.is_web():
		return
	var inv := m.global_transform.affine_inverse()
	var groups := {}
	for node in m.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or mi.skin != null or _keep_separate(mi, m):
			continue
		if range(mi.mesh.get_surface_count()).any(func(si): return mi.mesh.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES):
			continue
		var xf := inv * mi.global_transform
		var cell := Vector2i(floori(xf.origin.x / MERGE_CELL), floori(xf.origin.z / MERGE_CELL))
		for si in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(si)
			var fmt: int = mi.mesh.surface_get_format(si) & (Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2)
			var key := "%d|%d|%d|%d" % [mat.get_instance_id() if mat else 0, cell.x, cell.y, fmt]
			if not groups.has(key):
				groups[key] = {"mat": mat, "parts": []}
			groups[key].parts.append([mi.mesh, si, xf])
		mi.mesh = null
	for g in groups.values():
		var st := SurfaceTool.new()
		for part in g.parts:
			st.append_from(part[0], part[1], part[2])
		var merged := MeshInstance3D.new()
		merged.mesh = st.commit()
		merged.material_override = g.mat
		merged.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		m.add_child(merged)


## Polished-cartoon materials: the square's flat or hand-made textures swap to a real PBR set (Poly Haven,
## CC0) recoloured to the same cartoon palette (pbr_toon.gdshader). name -> [set, metres per texture,
## normal strength, contrast]. The Blender UVs are box-projected at 2 m per unit (lib.box_uv).
const PBR := {
	"Klinkers": ["red_brick_pavers", 1.8, 0.9, 0.65],
	"SlabsGrey": ["concrete_pavers_02", 2.4, 0.9, 0.65],
	"Stoeptegels": ["square_concrete_pavers", 2.0, 0.9, 0.65],
	"PaversSalmon": ["herringbone_pavement_03", 2.0, 1.0, 0.75],
	"BrickRed": ["red_bricks_04", 2.0, 0.9, 0.65],
	"BrickBrown": ["medieval_red_brick", 2.0, 0.9, 0.65, Color("8a5c48")],
	"BrickYellow": ["red_bricks_04", 2.0, 0.9, 0.65],
	"BrickOrange": ["large_red_bricks", 2.4, 0.9, 0.65],
	"GreyBrick": ["brick_wall_02", 2.0, 0.9, 0.65],
	"StoneWhite": ["white_plaster_rough_01", 2.0, 0.6, 0.5],
	"StoneDark": ["grey_plaster_02", 2.0, 0.7, 0.6],
	"Curb": ["grey_plaster_02", 1.5, 0.7, 0.6],
	"PlasterCream": ["white_plaster_rough_01", 2.5, 0.6, 0.5],
	"PlasterWhite": ["white_plaster_rough_01", 2.5, 0.6, 0.5],
	"PlasterSand": ["white_plaster_rough_01", 2.5, 0.6, 0.5],
	"PlasterBlue": ["white_plaster_rough_01", 2.5, 0.6, 0.5],
	"Stucco": ["damaged_plaster", 2.5, 0.6, 0.5],
	"StuccoGrey": ["grey_plaster_02", 2.5, 0.6, 0.5],
	"BeigeGrey": ["white_plaster_rough_01", 2.5, 0.6, 0.5],
	"ArcadeCeiling": ["concrete_tile_facade", 2.5, 0.8, 0.5],
	"RoofGravel": ["tarred_gravel", 2.0, 1.0, 0.7],
	"MetalRoof": ["corrugated_iron_02", 2.0, 1.0, 0.6],
	"DeckWood": ["wood_planks_grey", 1.6, 0.9, 0.55],
	# the streets and the gracht
	"QuayBrick": ["red_bricks_04", 2.0, 0.9, 0.65],
	"StoneWarm": ["grey_plaster_02", 2.0, 0.7, 0.6],
	"BridgeWhite": ["white_plaster_rough_01", 2.0, 0.6, 0.5],
	"DoorBlue": ["distressed_painted_planks", 1.6, 0.8, 0.5],
	"DoorGreen": ["distressed_painted_planks", 1.6, 0.8, 0.5],
	"DoorRed": ["distressed_painted_planks", 1.6, 0.8, 0.5],
	"DoorBlack": ["distressed_painted_planks", 1.6, 0.8, 0.5],
	"DoorOchre": ["distressed_painted_planks", 1.6, 0.8, 0.5],
	"ShutterRed": ["painted_metal_shutter", 1.5, 0.8, 0.5],
	"ShutterGreen": ["painted_metal_shutter", 1.5, 0.8, 0.5],
	# Wollahbi's art-deco plaster
	"WollahbiYellow": ["white_plaster_rough_01", 2.5, 0.7, 0.5],
	"WollahbiYellowLight": ["white_plaster_rough_01", 2.5, 0.7, 0.5],
	"WollahbiRed": ["white_plaster_rough_01", 2.5, 0.7, 0.5],
	"WollahbiDarkRed": ["white_plaster_rough_01", 2.5, 0.7, 0.5],
	"WollahbiOlive": ["white_plaster_rough_01", 2.5, 0.7, 0.5],
	"WollahbiSlate": ["concrete_tile_facade", 2.5, 0.8, 0.5],
	# the Oude Markt
	"KlinkersOudeMarkt": ["herringbone_pavement_03", 2.4, 1.0, 0.8, Color("8f9b7c")],   # the Oude Markt's grey pavers in herringbone (Commons: "Grote Markt Enschede 2019 2.jpg"); greenish here, because the purple dusk light turns true grey lilac
	"PlasterPink": ["white_plaster_rough_01", 2.5, 0.6, 0.5],
	"PlasterGreyOM": ["white_plaster_rough_01", 2.5, 0.6, 0.5],
	"PlasterOchre": ["white_plaster_rough_01", 2.5, 0.6, 0.5],
	"BrickDarkPaint": ["brick_wall_02", 2.0, 0.9, 0.6],
}
const PBR_DIR := "res://assets/textures/pbr/"
var _pbr_avg := {}
var _pbr_mats := {}


## The winter square's own surfaces: "Snow" and "IceSurface" (see Winter).
var _winter_mats := {}


func _winter_material(nm: String) -> ShaderMaterial:
	if not _winter_mats.has(nm):
		var sm := ShaderMaterial.new()
		sm.resource_name = nm
		sm.shader = load("res://scripts/%s.gdshader" % ("ice" if nm == "IceSurface" else "snow"))
		sm.set_shader_parameter("detail_tex", load("res://assets/textures/ice_detail.png"))
		_winter_mats[nm] = sm
	return _winter_mats[nm]


func restyle(m: Node3D) -> void:
	if _pbr_avg.is_empty():
		_pbr_avg = JSON.parse_string(FileAccess.get_file_as_string(PBR_DIR + "avg.json"))
	for node in m.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(si) as BaseMaterial3D
			if mat and (mat.resource_name == "Snow" or mat.resource_name == "IceSurface"):
				mi.set_surface_override_material(si, _winter_material(mat.resource_name))
				continue
			if mat == null or not PBR.has(mat.resource_name):
				continue
			if not (mi.mesh.surface_get_format(si) & Mesh.ARRAY_FORMAT_TEX_UV) or not (mi.mesh.surface_get_format(si) & Mesh.ARRAY_FORMAT_TANGENT):
				continue   # small props without texture coordinates stay plain
			if not _pbr_mats.has(mat.resource_name):
				_pbr_mats[mat.resource_name] = _pbr_material(mat)
			if mat.resource_name == "QuayBrick":   # the winter canal is frozen: nothing dances there
				_pbr_mats.QuayBrick.set_shader_parameter("caustic", 1.4 if m.find_child("Gracht_Water", true, false) else 0.0)
			mi.set_surface_override_material(si, _pbr_mats[mat.resource_name])


func _pbr_material(src: BaseMaterial3D) -> ShaderMaterial:
	var def: Array = PBR[src.resource_name]
	var sid: String = def[0]
	# the colour the cartoon surface averaged to (texture average x tint, or the flat colour), linear
	var c := src.albedo_color.srgb_to_linear()
	var target := Vector3(c.r, c.g, c.b)
	if src.albedo_texture:
		var a = _pbr_avg.orig.get(src.albedo_texture.resource_path.get_file())
		if a == null:
			var img := src.albedo_texture.get_image()
			if img.is_compressed():
				img.decompress()
			img.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
			var px := img.get_pixel(0, 0).srgb_to_linear()
			a = [px.r, px.g, px.b]
		target *= Vector3(a[0], a[1], a[2])
	if def.size() > 4:   # an explicit colour: what the real paving looks like
		var tc: Color = (def[4] as Color).srgb_to_linear()
		target = Vector3(tc.r, tc.g, tc.b)
	var avg: Array = _pbr_avg.pbr[sid]
	var m := ShaderMaterial.new()
	m.resource_name = src.resource_name
	m.shader = preload("res://scripts/pbr_toon.gdshader")
	m.set_shader_parameter("albedo_tex", load(PBR_DIR + sid + "/albedo.jpg"))
	m.set_shader_parameter("normal_tex", load(PBR_DIR + sid + "/normal.jpg"))
	m.set_shader_parameter("arm_tex", load(PBR_DIR + sid + "/arm.jpg"))
	m.set_shader_parameter("tex_avg", Vector3(avg[0], avg[1], avg[2]))
	m.set_shader_parameter("target", target)
	m.set_shader_parameter("uv_scale", Vector2.ONE * 2.0 / float(def[1]))
	m.set_shader_parameter("normal_strength", def[2])
	m.set_shader_parameter("contrast", def[3])
	m.set_shader_parameter("metal", src.metallic)
	m.set_shader_parameter("ao_light_affect", AO_LIGHT_AFFECT)
	m.set_shader_parameter("grit_tex", Look.grit())
	m.set_shader_parameter("weathering", 0.8)
	if src.resource_name == "QuayBrick":
		m.set_shader_parameter("cells_tex", Look.cells())
	return m


## Real leaves on the trees: the crowns are smooth blobs (material "TreeLeaves"), so stick a coat of leaf clusters on
## them, one MultiMesh per crown mesh, shared by every tree that uses it. The blob stays as the dark inside.
## Not in phone browsers; elsewhere on the web Mirror hides them when the computer can't keep up.
const LEAVES := "tree_leaves"
var _leaf_sets := {}      # mesh -> MultiMesh
var _leaf_mats := {}
const LEAF_DENSITY := 15.0   # clusters per square metre of crown
const LEAF_MAX := 1500


func add_leaves(m: Node3D) -> void:
	if Config.is_web() and (Config.is_touch() or not Mirror.leaves_ok()):
		return
	for node in m.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(si) as BaseMaterial3D
			if mat == null or not mat.resource_name.begins_with("TreeLeaves"):
				continue
			var key := "%d|%d" % [mi.mesh.get_instance_id(), si]
			if not _leaf_sets.has(key):
				_leaf_sets[key] = _leaf_multimesh(mi.mesh.surface_get_arrays(si), mi.global_basis.get_scale().x)
			if _leaf_sets[key] == null:
				continue
			if not _leaf_mats.has(mat.resource_name):
				var lm := ShaderMaterial.new()
				lm.shader = load("res://scripts/leaves.gdshader")
				lm.set_shader_parameter("leaf_tex", load("res://assets/textures/leaf_cluster.png"))
				lm.set_shader_parameter("colour", mat.albedo_color if mat.albedo_color.get_luminance() < 0.9 else Color(0.33, 0.5, 0.2))
				_leaf_mats[mat.resource_name] = lm
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = _leaf_sets[key]
			mmi.material_override = _leaf_mats[mat.resource_name]
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # the blob throws the shadow
			mmi.visibility_range_end = 62.0
			mmi.add_to_group(LEAVES)
			mi.add_child(mmi)


func _leaf_multimesh(arr: Array, scale: float) -> MultiMesh:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nr: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] else PackedInt32Array(range(v.size()))
	var cum := PackedFloat32Array()
	var area := 0.0
	for i in range(0, idx.size(), 3):
		area += (v[idx[i + 1]] - v[idx[i]]).cross(v[idx[i + 2]] - v[idx[i]]).length() * 0.5
		cum.append(area)
	if area <= 0.0:
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = v.size()
	var n := mini(LEAF_MAX, int(area * scale * scale * LEAF_DENSITY))
	var q := QuadMesh.new()
	q.size = Vector2(0.52, 0.52) / maxf(scale, 0.01)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = n
	for i in n:
		var t := cum.bsearch(rng.randf() * area) * 3
		t = mini(t, idx.size() - 3)
		var a := rng.randf()
		var b := rng.randf()
		if a + b > 1.0:
			a = 1.0 - a
			b = 1.0 - b
		var p: Vector3 = v[idx[t]] + (v[idx[t + 1]] - v[idx[t]]) * a + (v[idx[t + 2]] - v[idx[t]]) * b
		var nn: Vector3 = nr[idx[t]].lerp(nr[idx[t + 1]], a).normalized()
		var side := nn.cross(Vector3.UP if absf(nn.y) < 0.95 else Vector3.RIGHT).normalized()
		var bs := Basis(side, nn.cross(side), nn) * Basis(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), 0).normalized(), rng.randf_range(0.15, 0.85)) * Basis(Vector3.BACK, rng.randf() * TAU)
		mm.set_instance_transform(i, Transform3D(bs.scaled_local(Vector3.ONE * rng.randf_range(0.75, 1.3)), p + nn * rng.randf_range(-0.02, 0.12) / scale))
		mm.set_instance_custom_data(i, Color(clampf(0.5 + nn.y * 0.35 + rng.randf_range(-0.2, 0.2), 0, 1), rng.randf(), 0, 0))
	return mm


## Baked ambient occlusion (blender/bake_ao.py): meshes tagged with an 'ao' extra get that greyscale atlas
## in their material's AO slot, read from UV2. AO darkens the sky light in corners, under sills and at the
## foot of every facade; ao_light_affect lets it shade the sunlit side a little too.
const AO_LIGHT_AFFECT := 0.35
var _ao_mats := {}
# lettering, glass and lit interiors keep their own look (tiny glyph islands bake too coarse)
var AO_SKIP := RegEx.create_from_string("^(Sign|GoldLeaf|Glass|LampGlass|ShopInterior|WindowInterior|Flag|Frame)")


func apply_ao(m: Node3D) -> void:
	for node in m.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var atlas := _ao_atlas(mi)
		if atlas == "" or mi.mesh == null:
			continue
		var path := "res://assets/textures/%s.png" % atlas
		if not ResourceLoader.exists(path):
			continue
		for si in mi.mesh.get_surface_count():
			if not (mi.mesh.surface_get_format(si) & Mesh.ARRAY_FORMAT_TEX_UV2):
				continue
			var mat := mi.get_active_material(si)
			if mat == null or AO_SKIP.search(mat.resource_name) or not (mat is BaseMaterial3D or mat is ShaderMaterial):
				continue
			var key := "%d|%s" % [mat.get_instance_id(), atlas]
			if not _ao_mats.has(key):
				var dup := mat.duplicate()
				dup.resource_name = mat.resource_name
				if dup is ShaderMaterial:   # pbr_toon.gdshader
					dup.set_shader_parameter("ao_tex", load(path))
					dup.set_shader_parameter("ao_amount", 1.0)
				else:
					dup.ao_enabled = true
					dup.ao_texture = load(path)
					dup.ao_on_uv2 = true
					dup.ao_light_affect = AO_LIGHT_AFFECT
					dup.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				_ao_mats[key] = dup
			mi.set_surface_override_material(si, _ao_mats[key])


func _ao_atlas(n: Node) -> String:
	# glTF extras land on the node (and Godot sometimes puts the mesh under an extra parent)
	for k in 2:
		if n == null:
			break
		if n.has_meta("extras"):
			var ex = n.get_meta("extras")
			if ex is Dictionary and ex.has("ao"):
				return str(ex.ao)
		n = n.get_parent()
	return ""


func _has_clock(mi: MeshInstance3D) -> bool:
	return range(mi.mesh.get_surface_count() if mi.mesh else 0).any(func(si):
		var mat := mi.mesh.surface_get_material(si)
		return mat and mat.resource_name.begins_with("Clock"))


func _keep_separate(n: Node, root: Node) -> bool:
	if n is GeometryInstance3D and (n as GeometryInstance3D).material_override:   # the gracht's water shader
		return true
	if n.name.begins_with("Ground_") or n.name.begins_with("Quay") or n.name.begins_with("Gracht_Bed") or n is MeshInstance3D and _has_clock(n):   # Street looks these up: puddles, the quays, the church bell
		return true
	while n and n != root:
		if n.is_queued_for_deletion() or not (n as Node3D).visible or "Parasol" in n.name or n is Coaster or n.name.begins_with("Duck_") or n.name.begins_with("Pigeon_") \
				or n.name.begins_with("Snowman_") or n.name.begins_with("Fan_") or n.name == "Mill_Sails" or n.name == "Ice_Surface":
			return true
		n = n.get_parent()
	return false


## Level dressing that glTF can't carry: baked AO (trees) in the vertex colours, the gracht's water shader, the ducks,
## and at dusk the fake light (additive washes and pools) and the warm glow of lit rooms.
func _dress(m: Node3D) -> void:
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var mesh := (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			var mat := mesh.surface_get_material(si) as BaseMaterial3D
			if mat and mesh.surface_get_format(si) & Mesh.ARRAY_FORMAT_COLOR:
				mat.vertex_color_use_as_albedo = true
			if mat == null:
				continue
			var nm := mat.resource_name
			if nm.begins_with("NeonWash") or nm.begins_with("LightPool"):
				_fake_light(mat)
			elif nm.begins_with("Neon"):   # tubes: bright enough to bloom, not so bright they burn out to white
				mat.emission_energy_multiplier = 3.2
			elif nm == "WindowInteriorLit" or nm == "ShopInteriorLit":
				mat.emission_enabled = true
				mat.emission = Color(1.0, 0.76, 0.5)
				mat.emission_energy_multiplier = 1.25 if nm == "WindowInteriorLit" else 1.7
			if nm.begins_with("Fabric") or nm.begins_with("Flag") or nm.begins_with("Parasol"):   # sunlit cloth glows
				Look.let_through(mat, 0.5)
			elif nm.begins_with("Leaves") or nm.begins_with("Flower") or nm == "LilyPad":
				Look.let_through(mat, 0.4)
			elif nm == "PoolWater" or nm == "Water" and mesh.surface_get_format(si) & Mesh.ARRAY_FORMAT_TEX_UV:
				(mi as MeshInstance3D).set_surface_override_material(si, _pool(mat))
	var water := m.find_child("Gracht_Water", true, false) as MeshInstance3D
	if water:
		water.material_override = _water()
	for d in m.find_children("Duck_*", "Node3D", true, false):
		var n := d as Node3D
		_ducks.append({"node": n, "home": n.position, "phase": randf() * TAU, "r": randf_range(0.6, 1.4)})
	for pg in m.find_children("Pigeon_*", "Node3D", true, false):
		_pigeons.append({"node": pg, "yaw": (pg as Node3D).rotation.y, "phase": randf() * TAU, "rate": randf_range(2.5, 4.5)})


## Fake light: an unshaded colour added on top of whatever is behind it, its strength in the vertex alpha
## (blender/build_oudemarkt.py: washes up the facades from the neon, pools under lamps and in front of the cafes).
func _fake_light(mat: BaseMaterial3D) -> void:
	if mat.has_meta("fake_light"):
		return
	mat.set_meta("fake_light", true)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = false
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var c := mat.albedo_color
	mat.albedo_color = Color(c.r, c.g, c.b, 1.0) * (1.1 if mat.resource_name.begins_with("LightPool") else 1.6)


func _is_fake_light(mi: MeshInstance3D) -> bool:
	var n := String(mi.name)
	if n.begins_with("Wash_") or n.begins_with("Pool_"):
		return true
	var mat := mi.mesh.surface_get_material(0) if mi.mesh and mi.mesh.get_surface_count() > 0 else null
	return mat != null and mat.has_meta("fake_light")


func _in_party(n: Node, root: Node) -> bool:
	while n and n != root:
		if String(n.name) == "Feest":
			return true
		n = n.get_parent()
	return false


## The liberation party on the Oude Markt: flags out, bunting across the square.
func show_party(on: bool) -> void:
	for m in ([square] if models.is_empty() else models.values()):
		if m == null:
			continue
		var party = m.find_child("Feest", true, false)
		if party:
			(party as Node3D).visible = on


## The fountains' water: ripples, and caustics on the bottom.
var _pools := {}


func _pool(src: BaseMaterial3D) -> ShaderMaterial:
	if not _pools.has(src.resource_name):
		var m := ShaderMaterial.new()
		m.resource_name = src.resource_name
		m.shader = load("res://scripts/pool.gdshader")
		m.set_shader_parameter("colour", src.albedo_color)
		m.set_shader_parameter("grit_tex", Look.grit())
		m.set_shader_parameter("cells_tex", Look.cells())
		_pools[src.resource_name] = m
	return _pools[src.resource_name]


func _water() -> ShaderMaterial:
	if _water_mat:
		return _water_mat
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = load("res://scripts/water.gdshader")
	for k in [["ripples_a", 0.035, 7], ["ripples_b", 0.06, 13]]:
		var tex := NoiseTexture2D.new()
		tex.width = 256
		tex.height = 256
		tex.seamless = true
		tex.as_normal_map = true
		tex.bump_strength = 6.0
		var nz := FastNoiseLite.new()
		nz.frequency = k[1]
		nz.seed = k[2]
		tex.noise = nz
		_water_mat.set_shader_parameter(k[0], tex)
	var scum := NoiseTexture2D.new()
	scum.width = 128
	scum.height = 128
	scum.seamless = true
	var sn := FastNoiseLite.new()
	sn.frequency = 0.08
	scum.noise = sn
	_water_mat.set_shader_parameter("scum", scum)
	return _water_mat


func _sit_at(m: Node3D) -> void:
	var eye_node = m.find_child("PlayerEye", true, false)
	if eye_node:
		eye = (eye_node as Node3D).global_position
	seat = eye
	home_seat = eye
	parasols.clear()
	for pn in m.find_children("*Parasol*", "Node3D", true, false):
		if (pn as Node3D).global_position.distance_to(Vector3(eye.x, 0, eye.z)) < 6.0:
			parasols.append(pn)


## Co-op: take place number `slot` (1 = the seat you have when you play alone).
func take_seat(slot: int) -> void:
	var s: Array = Config.seat(slot)
	seat = home_seat + s[0]
	ijsje_at = s[1]
	eye = seat


## Late-afternoon light: a low warm sun (SUN_ELEVATION degrees above the horizon, from each map's own
## direction), warm haze, and the painted sky in sky.gdshader feeding ambient light and reflections.
const SUN_ELEVATION := 24.0
const SUN_COLOR := Color("ffcf9a")
const SUN_ENERGY := 2.6
const AMBIENT := 0.7
const FOG := Color("e8dccb")
## The light of a square: "day" (late afternoon, every square so far) or "dusk" (the Oude Markt: the sun just
## above the roofs, a violet sky with a pink horizon, the neon on). Sky colours feed sky.gdshader.
const MOODS := {
	# 't Pleintje just after a shower: a low golden sun, a clean blue sky and big clouds moving off
	"shower": {"elev": 21.0, "shafts": 1.0, "mist": 0.25, "rim": 0.9, "sun_color": Color(1.0, 0.79, 0.52), "sun_energy": 2.7, "ambient": 0.95, "amb_color": Color("86a8e0"),
		"amb_sky": 0.55, "fog": Color(0.86, 0.78, 0.66), "fog_density": 0.0022, "glow": 0.5, "glow_threshold": 1.1, "glow_bloom": 0.04, "exposure": 1.05,
		"sky": {"zenith": Color(0.12, 0.36, 0.74), "horizon": Color(0.98, 0.84, 0.66), "sun_glow": Color(1.0, 0.6, 0.28),
			"cloud_lit": Color(1.0, 0.9, 0.76), "cloud_shade": Color(0.4, 0.46, 0.64), "ground": Color(0.42, 0.36, 0.30), "cloud_cover": 0.62, "stars": 0.0, "aurora": 0.0}},
	# Wollahbi: a clear holiday sky, less glare on all that yellow
	"park": {"elev": 27.0, "shafts": 0.6, "mist": 0.0, "rim": 0.7, "sun_color": Color(1.0, 0.86, 0.66), "sun_energy": 1.9, "ambient": 0.72, "amb_color": Color("86a8e0"),
		"amb_sky": 0.5, "fog": Color(0.72, 0.8, 0.9), "fog_density": 0.0012, "glow": 0.3, "glow_threshold": 1.25, "glow_bloom": 0.02, "exposure": 0.95,
		"sky": {"zenith": Color(0.08, 0.36, 0.82), "horizon": Color(0.7, 0.84, 0.94), "sun_glow": Color(1.0, 0.72, 0.42),
			"cloud_lit": Color(1.0, 0.96, 0.9), "cloud_shade": Color(0.6, 0.68, 0.84), "ground": Color(0.42, 0.36, 0.30), "cloud_cover": 0.42, "stars": 0.0, "aurora": 0.0}},
	"day": {"elev": SUN_ELEVATION, "shafts": 0.9, "mist": 0.1, "rim": 0.8, "sun_color": SUN_COLOR, "sun_energy": SUN_ENERGY, "ambient": AMBIENT, "amb_color": Color("86a8e0"),
		"amb_sky": 0.55, "fog": FOG, "fog_density": 0.0016, "glow": 0.35, "glow_threshold": 1.2, "glow_bloom": 0.04, "exposure": 1.0,
		"sky": {"zenith": Color(0.16, 0.44, 0.86), "horizon": Color(0.93, 0.88, 0.78), "sun_glow": Color(1.0, 0.66, 0.36),
			"cloud_lit": Color(1.0, 0.93, 0.82), "cloud_shade": Color(0.55, 0.58, 0.74), "ground": Color(0.42, 0.36, 0.30), "cloud_cover": 0.55, "stars": 0.0, "aurora": 0.0}},
	"dusk": {"elev": 10.0, "shafts": 0.45, "mist": 0.55, "rim": 1.5, "sun_color": Color(1.0, 0.64, 0.42), "sun_energy": 2.6, "ambient": 1.0, "amb_color": Color(0.55, 0.58, 0.9),
		"amb_sky": 0.4, "fog": Color(0.38, 0.36, 0.52), "fog_density": 0.0015, "glow": 0.8, "glow_threshold": 1.05, "glow_bloom": 0.05, "exposure": 1.2,
		"sky": {"zenith": Color(0.07, 0.11, 0.34), "horizon": Color(0.97, 0.64, 0.46), "sun_glow": Color(1.0, 0.5, 0.24),
			"cloud_lit": Color(1.0, 0.7, 0.54), "cloud_shade": Color(0.32, 0.3, 0.5), "ground": Color(0.14, 0.12, 0.15), "cloud_cover": 0.45, "stars": 0.0, "aurora": 0.0}},
	# DE ELFBIKETOCHT: blue hour in the frost, the last pink of the sun behind the mill, stars and a bit of northern light
	"winter": {"elev": 7.0, "shafts": 0.0, "mist": 0.9, "rim": 1.8, "sun_color": Color(1.0, 0.62, 0.45), "sun_energy": 1.5, "ambient": 0.62, "amb_color": Color(0.4, 0.52, 0.86),
		"amb_sky": 0.35, "fog": Color(0.2, 0.26, 0.42), "fog_density": 0.004, "glow": 0.8, "glow_threshold": 1.0, "glow_bloom": 0.04, "exposure": 1.0,
		"sky": {"zenith": Color(0.03, 0.06, 0.2), "horizon": Color(0.3, 0.36, 0.58), "sun_glow": Color(0.62, 0.4, 0.36),
			"cloud_lit": Color(0.44, 0.4, 0.56), "cloud_shade": Color(0.1, 0.15, 0.32), "ground": Color(0.2, 0.25, 0.36), "cloud_cover": 0.3, "stars": 1.0, "aurora": 1.0}},
}
const HAZE := "haze"
var haze: Haze
var mood := "day"
var _mood: Dictionary = MOODS.day
var _sky_mat: ShaderMaterial
var _sun_dir := Vector3(-0.8, 0.5, -0.33)
var _mood_tween: Tween


## Point the sun at the square from the map's direction, but low in the sky like at five in the afternoon.
func aim_sun(dir: Vector3) -> void:
	_sun_dir = dir
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var e := deg_to_rad(float(_mood.elev))
	var d := flat * cos(e) + Vector3.UP * sin(e)
	sun.look_at_from_position(d * 80.0, Vector3.ZERO, Vector3.UP)


func _build_environment() -> void:
	var env = Environment.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://scripts/sky.gdshader")
	_sky_mat = sky_mat
	var sky = Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = AMBIENT
	# cool blue fill in the shade against the warm sun: the classic golden-hour contrast
	env.ambient_light_sky_contribution = 0.55
	env.ambient_light_color = Color("86a8e0")
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_hdr_threshold = 1.2
	env.glow_bloom = 0.04
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.1
	# warm afternoon haze: distant facades soften into the horizon colour of the sky
	env.fog_enabled = true
	env.fog_light_color = FOG
	env.fog_density = 0.0016
	env.fog_sun_scatter = 0.25
	env.fog_sky_affect = 0.0
	self.env = env
	var we = WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.light_color = SUN_COLOR
	sun.light_energy = SUN_ENERGY
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 70.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_pancake_size = 90.0   # with the sun this low, roofs far away still shade the paving near you
	sun.shadow_blur = 1.7   # a low sun through haze: no hard edges
	add_child(sun)
	haze = Haze.new()
	haze.world = self
	add_child(haze)


## Nearest world hit along a ray: {"position", "normal"} or {}.
func raycast(origin: Vector3, dir: Vector3, far: float) -> Dictionary:
	var q = PhysicsRayQueryParameters3D.create(origin, origin + dir * far)
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	return {"position": hit.position, "normal": hit.normal, "distance": origin.distance_to(hit.position), "collider": hit.collider}


## The waiter folds the terrace parasols so you can look up at the boss (and opens them again later).
func fold_parasol(folded: bool) -> void:
	Net.tap(self, "fold_parasol", [folded])
	var target = Vector3(0.1, 1.0, 0.1) if folded else Vector3.ONE
	for p in parasols:
		if (p as Node3D).scale.is_equal_approx(target):
			continue
		create_tween().tween_property(p, "scale", target, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN if folded else Tween.EASE_OUT)


## Evening falls for the fireworks show (and lifts again for the next round).
func set_dusk(on: bool, secs := 1.5, depth := 1.0) -> void:
	Net.tap(self, "set_dusk", [on, secs, depth])
	if _dusk_tween:
		_dusk_tween.kill()
	_dusk_tween = create_tween().set_parallel()
	_dusk_tween.tween_property(env, "background_energy_multiplier", lerpf(1.0, 0.18, depth) if on else 1.0, secs)
	_dusk_tween.tween_property(env, "ambient_light_energy", lerpf(float(_mood.ambient), 0.3, depth) if on else float(_mood.ambient), secs)
	_dusk_tween.tween_property(sun, "light_energy", lerpf(float(_mood.sun_energy), 0.35, depth) if on else float(_mood.sun_energy), secs)
	_dusk_tween.tween_method(func(_k): _push_light(), 0.0, 1.0, secs)
	_dusk_tween.tween_property(env, "fog_light_color", Color("1c2238") if on else (_mood.fog as Color), secs)


## A mood from MOODS. The Compatibility renderer (web) adds the sun on top after encoding, so the same light burns out
## there: less of everything, and a less blue fill.
func _mood_def(id: String) -> Dictionary:
	var d: Dictionary = MOODS[id]
	if RenderingServer.get_current_rendering_method() != "gl_compatibility" or id in ["dusk", "winter"]:
		return d
	d = d.duplicate()
	d.sun_energy *= 0.55
	d.ambient *= 0.85
	d.amb_color = (d.amb_color as Color).lerp(Color("c8b8a8"), 0.35)
	return d


## Change the light to a mood from MOODS over `secs` seconds (0: at once). The sky's radiance map is rebuilt for
## every change, so the sky colours move in a few steps rather than every frame.
func set_mood(id: String, secs := 0.0) -> void:
	if not MOODS.has(id):
		id = "day"
	var from := _current_mood()
	var to := _mood_def(id)
	mood = id
	_mood = to
	if _mood_tween:
		_mood_tween.kill()
	if secs <= 0.0:
		_apply_mood(from, to, 1.0)
		return
	_mood_tween = create_tween()
	var steps := maxi(2, int(secs * 2.0))
	_mood_tween.tween_method(func(k: float): _apply_mood(from, to, floorf(k * steps) / steps), 0.0, 1.0, secs)


func _current_mood() -> Dictionary:
	var sky := {}
	for k in MOODS.day.sky:
		sky[k] = _sky_mat.get_shader_parameter(k) if _sky_mat.get_shader_parameter(k) != null else MOODS.day.sky[k]
	return {"elev": rad_to_deg(asin(clampf(sun.basis.z.y, -1.0, 1.0))),
		"sun_color": sun.light_color, "sun_energy": sun.light_energy, "ambient": env.ambient_light_energy,
		"amb_color": env.ambient_light_color, "amb_sky": env.ambient_light_sky_contribution, "fog": env.fog_light_color,
		"fog_density": env.fog_density, "glow": env.glow_intensity, "glow_threshold": env.glow_hdr_threshold,
		"glow_bloom": env.glow_bloom, "exposure": env.tonemap_exposure, "sky": sky,
		"shafts": haze.shafts, "mist": haze.mists, "rim": _rim}


var _rim := 0.0


## What the surface shaders want to know about the light (look.gdshaderinc). Follows set_dusk too, every frame.
func _push_light() -> void:
	var c := sun.light_color.srgb_to_linear()
	var on := clampf(sun.light_energy / maxf(0.01, float(_mood.sun_energy)), 0.0, 1.0)
	RenderingServer.global_shader_parameter_set("sun_tint", Vector4(c.r, c.g, c.b, 1.0))
	var z := sun.global_basis.z
	RenderingServer.global_shader_parameter_set("sun_ray", Vector4(z.x, z.y, z.z, on))
	var edge := Color(1, 1, 1).lerp(c, 0.65) * _rim * (0.35 + 0.65 * on)
	RenderingServer.global_shader_parameter_set("rim_light", Vector4(edge.r, edge.g, edge.b, 1.0))
	haze.light = on


func _apply_mood(a: Dictionary, b: Dictionary, k: float) -> void:
	var lf := func(key): return lerp(a[key], b[key], k)
	sun.light_color = lf.call("sun_color")
	sun.light_energy = lf.call("sun_energy")
	env.ambient_light_energy = lf.call("ambient")
	env.ambient_light_color = lf.call("amb_color")
	env.ambient_light_sky_contribution = lf.call("amb_sky")
	env.fog_light_color = lf.call("fog")
	env.fog_density = lf.call("fog_density")
	env.glow_intensity = lf.call("glow")
	env.glow_hdr_threshold = lf.call("glow_threshold")
	env.glow_bloom = lf.call("glow_bloom")
	env.tonemap_exposure = lf.call("exposure")
	_rim = lf.call("rim")
	for key in b.sky:
		_sky_mat.set_shader_parameter(key, lerp(a.sky[key], b.sky[key], k))
	var keep := _mood
	_mood = {"elev": lf.call("elev")}
	aim_sun(_sun_dir)
	_mood = keep
	_push_light()
	haze.mood({"shafts": lf.call("shafts"), "mist": lf.call("mist")})


## Adventure mode: carry the ice cream in your left hand while walking (holder = the camera), or put it back
## on your table (holder = null).
func hold_ijsje(holder: Node3D) -> void:
	if holder:
		if ijsje.get_parent() != holder:
			ijsje.reparent(holder, false)
		ijsje.position = Vector3(-0.33, -0.36, -0.62)
	else:
		if ijsje.get_parent() != self:
			ijsje.reparent(self, false)
		ijsje.position = seat + ijsje_at
	ijsje.basis = _ijs_init.basis.scaled(Vector3.ONE * (0.7 if holder else 1.0))


func knock_over_ijsje(from_dir: Vector3) -> void:
	if not ijsje_fall.is_empty():
		return
	var axis = Vector3(from_dir.z, 0, -from_dir.x).normalized()
	if axis.length() < 0.1:
		axis = Vector3.RIGHT
	ijsje_fall = {"t": 0.0, "axis": axis, "basis": ijsje.basis}
	_ijs_bits.clear()
	for p in _ijs_init.parts:
		var n: Node3D = p.node
		n.reparent(self, true)
		_ijs_bits.append({"node": n, "vel": Vector3(from_dir.x * 1.2 + randf_range(-0.5, 0.5), randf_range(2, 3), from_dir.z * 1.2 + randf_range(-0.5, 0.5)),
			"spin": Vector3(randf() * 8, randf() * 8, randf() * 8)})


func reset_ijsje() -> void:
	Net.tap(self, "reset_ijsje", [])
	ijsje.basis = _ijs_init.basis
	for p in _ijs_init.parts:
		var n: Node3D = p.node
		if n.get_parent() != p.parent:
			n.reparent(p.parent, false)
		n.transform = p.xf
	ijsje_fall = {}
	_ijs_bits.clear()


func _process(dt: float) -> void:
	_t += dt
	for d in _ducks:
		var n: Node3D = d.node
		if not is_instance_valid(n):
			continue
		var a: float = d.phase + _t * 0.12
		n.position = d.home + Vector3(cos(a) * d.r, sin(_t * 2.1 + d.phase) * 0.025, sin(a) * d.r)
		n.rotation.y = -a - PI   # facing along the circle
	for pg in _pigeons:
		var pn: Node3D = pg.node
		if not is_instance_valid(pn) or pg.get("air", false):   # flying (Street)
			continue
		var peck := pow(maxf(0.0, sin(_t * pg.rate + pg.phase)), 12.0)
		pn.rotation = Vector3(0, pg.yaw + sin(_t * 0.3 + pg.phase) * 0.6, -peck * 0.7)
	if ijsje_fall.is_empty():
		return
	var f = ijsje_fall
	f.t = minf(1.0, f.t + dt * 3.0)
	ijsje.basis = Basis(f.axis, PI / 2.0 * _ease_out_bounce(f.t)) * f.basis
	for b in _ijs_bits:
		var n: Node3D = b.node
		if n.position.y <= 0.02 and b.vel.y <= 0:
			continue
		b.vel.y -= 9.8 * dt
		n.position += b.vel * dt
		n.rotation += b.spin * dt
		if n.position.y < 0.02:
			n.position.y = 0.02
			b.vel = Vector3.ZERO


static func _ease_out_bounce(x: float) -> float:
	var n1 = 7.5625
	var d1 = 2.75
	if x < 1.0 / d1:
		return n1 * x * x
	if x < 2.0 / d1:
		x -= 1.5 / d1
		return n1 * x * x + 0.75
	if x < 2.5 / d1:
		x -= 2.25 / d1
		return n1 * x * x + 0.9375
	x -= 2.625 / d1
	return n1 * x * x + 0.984375
