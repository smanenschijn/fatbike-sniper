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
	_merge_static(square)
	_sit_at(square)
	aim_sun(Config.MAP.sun)
	if not ijsje_fall.is_empty():
		reset_ijsje()
	loaded.emit()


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
	for m in models.values():
		restyle(m)
		apply_ao(m)
		_merge_static(m)
	square = models.pleintje
	_sit_at(square)
	aim_sun(Config.MAPS.pleintje.sun)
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
	# static collision for shots (trimesh per mesh)
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var mesh = mi as MeshInstance3D
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mesh.create_trimesh_collision()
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
	if not OS.has_feature("web"):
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
	"BrickBrown": ["medieval_red_brick", 2.0, 0.9, 0.65],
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
}
const PBR_DIR := "res://assets/textures/pbr/"
var _pbr_avg := {}
var _pbr_mats := {}


func restyle(m: Node3D) -> void:
	if _pbr_avg.is_empty():
		_pbr_avg = JSON.parse_string(FileAccess.get_file_as_string(PBR_DIR + "avg.json"))
	for node in m.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(si) as BaseMaterial3D
			if mat == null or not PBR.has(mat.resource_name):
				continue
			if not _pbr_mats.has(mat.resource_name):
				_pbr_mats[mat.resource_name] = _pbr_material(mat)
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
	return m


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


func _keep_separate(n: Node, root: Node) -> bool:
	if n is GeometryInstance3D and (n as GeometryInstance3D).material_override:   # the gracht's water shader
		return true
	while n and n != root:
		if n.is_queued_for_deletion() or not (n as Node3D).visible or "Parasol" in n.name or n is Coaster or n.name.begins_with("Duck_") or n.name.begins_with("Pigeon_"):
			return true
		n = n.get_parent()
	return false


## Level dressing that glTF can't carry: baked AO (trees) in the vertex colours, the gracht's water shader, the ducks.
func _dress(m: Node3D) -> void:
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var mesh := (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			if mesh.surface_get_format(si) & Mesh.ARRAY_FORMAT_COLOR:
				var mat := mesh.surface_get_material(si) as BaseMaterial3D
				if mat:
					mat.vertex_color_use_as_albedo = true
	var water := m.find_child("Gracht_Water", true, false) as MeshInstance3D
	if water:
		water.material_override = _water()
	for d in m.find_children("Duck_*", "Node3D", true, false):
		var n := d as Node3D
		_ducks.append({"node": n, "home": n.position, "phase": randf() * TAU, "r": randf_range(0.6, 1.4)})
	for pg in m.find_children("Pigeon_*", "Node3D", true, false):
		_pigeons.append({"node": pg, "yaw": (pg as Node3D).rotation.y, "phase": randf() * TAU, "rate": randf_range(2.5, 4.5)})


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
	parasols.clear()
	for pn in m.find_children("*Parasol*", "Node3D", true, false):
		if (pn as Node3D).global_position.distance_to(Vector3(eye.x, 0, eye.z)) < 6.0:
			parasols.append(pn)


## Late-afternoon light: a low warm sun (SUN_ELEVATION degrees above the horizon, from each map's own
## direction), warm haze, and the painted sky in sky.gdshader feeding ambient light and reflections.
const SUN_ELEVATION := 24.0
const SUN_COLOR := Color("ffcf9a")
const SUN_ENERGY := 2.6
const AMBIENT := 0.7
const FOG := Color("e8dccb")


## Point the sun at the square from the map's direction, but low in the sky like at five in the afternoon.
func aim_sun(dir: Vector3) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var e := deg_to_rad(SUN_ELEVATION)
	var d := flat * cos(e) + Vector3.UP * sin(e)
	sun.look_at_from_position(d * 80.0, Vector3.ZERO, Vector3.UP)


func _build_environment() -> void:
	var env = Environment.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://scripts/sky.gdshader")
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
	add_child(sun)


## Nearest world hit along a ray: {"position", "normal"} or {}.
func raycast(origin: Vector3, dir: Vector3, far: float) -> Dictionary:
	var q = PhysicsRayQueryParameters3D.create(origin, origin + dir * far)
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	return {"position": hit.position, "normal": hit.normal, "distance": origin.distance_to(hit.position), "collider": hit.collider}


## The waiter folds the terrace parasols so you can look up at the boss (and opens them again later).
func fold_parasol(folded: bool) -> void:
	var target = Vector3(0.1, 1.0, 0.1) if folded else Vector3.ONE
	for p in parasols:
		if (p as Node3D).scale.is_equal_approx(target):
			continue
		create_tween().tween_property(p, "scale", target, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN if folded else Tween.EASE_OUT)


## Evening falls for the fireworks show (and lifts again for the next round).
func set_dusk(on: bool, secs := 1.5) -> void:
	if _dusk_tween:
		_dusk_tween.kill()
	_dusk_tween = create_tween().set_parallel()
	_dusk_tween.tween_property(env, "background_energy_multiplier", 0.18 if on else 1.0, secs)
	_dusk_tween.tween_property(env, "ambient_light_energy", 0.3 if on else AMBIENT, secs)
	_dusk_tween.tween_property(sun, "light_energy", 0.35 if on else SUN_ENERGY, secs)
	_dusk_tween.tween_property(env, "fog_light_color", Color("1c2238") if on else FOG, secs)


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
		ijsje.position = seat + Vector3(-0.38, -0.445, -0.55)   # on your table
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
		if not is_instance_valid(pn):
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
