class_name Winter
extends Node3D
## DE ELFBIKETOCHT: everything that lives on the frozen canal. The mirror in the ice, falling snow, chimney smoke, the
## mill, the crowd on the quay, snowmen to shoot, and the ice itself: rockets blow holes ("wakken") in it that swallow
## fatbikers, and whoever falls slides on and bowls the others over ("kegelen", see step_bowling).

const ACTOR_LAYER := 1 << 1      # riders and the boss: they get a fill light of their own, or they'd be silhouettes
const HOLE_LIFE := 9.0
const HOLE_R := 1.9
const MAX_HOLES := 3
const WATER_Y := -0.05
const BOWL_SPEED := 3.2
const SNOWMAN_LINES := ["AU, MIJN WORTEL!", "IK WAS NET KLAAR!", "SMELTEN KAN IK ZELF WEL!", "FRISSE START!"]
const CROWD_LINES := ["IT GIET OAN!", "HEJA HEJA!", "BLIJF VAN HET IJS!", "KOEK-EN-ZOPIE!", "DAT IS GEEN SCHAATS!", "HET IJS HOUDT HET NIET!"]

var world: World
var riders: Riders
var effects: Effects
var camera: Camera3D
var mirror: Mirror
var active := false
var holes: Array = []             # [{p: Vector3, t, r}]
var time_scale := 1.0

var _t := 0.0
var _ice: MeshInstance3D
var _ice_mat: ShaderMaterial
var _snow_mat: ShaderMaterial
var _flakes: MultiMeshInstance3D
var _sails: Node3D
var _fans: Array = []
var _smoke: Array = []
var _snowmen: Array = []
var _lights: Array = []
var _floes: Array = []
var _floe_mesh: ArrayMesh
var _floe_mat: StandardMaterial3D
var _line_t := 5.0


func setup(w: World, r: Riders, fx: Effects, cam: Camera3D, mir: Mirror) -> void:
	mirror = mir
	world = w
	riders = r
	effects = fx
	camera = cam
	world.loaded.connect(scan)
	scan()


## A map was loaded: find the ice and everything that moves on it (or switch off on the other squares).
func scan() -> void:
	clear()
	for l in _lights:
		l.queue_free()
	_lights.clear()
	_fans.clear()
	_smoke.clear()
	_snowmen.clear()
	_ice = null
	_sails = null
	var sq := world.square
	var ice := sq.find_child("Ice_Surface", true, false) if sq and not world.is_adventure() else null
	active = ice != null
	effects.ice = active
	if _flakes:
		_flakes.visible = active
	if not active:
		return
	_ice = ice as MeshInstance3D
	_ice.layers = Mirror.GROUND_LAYER
	_ice.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ice_mat = _ice.get_active_material(0) as ShaderMaterial
	_sails = sq.find_child("Mill_Sails", true, false)
	for mi in sq.find_children("*", "MeshInstance3D", true, false):   # the ice sculpture: clear blue ice, lit from inside
		var ms := (mi as MeshInstance3D).mesh
		for si in (ms.get_surface_count() if ms else 0):
			var im := ms.surface_get_material(si) as BaseMaterial3D
			if im and im.resource_name == "IceSculpture":
				im.albedo_color = Color(0.4, 0.56, 0.66, 0.5)
				im.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
				im.roughness = 0.08
				im.emission_energy_multiplier = 0.06
				im.rim_enabled = true
				im.rim = 0.45
	Mirror.skip_small(sq, _ice)
	for n in sq.find_children("Fan_*", "Node3D", true, false):
		_fans.append({"n": n, "y": (n as Node3D).position.y, "phase": randf() * TAU, "rate": randf_range(5.0, 8.0), "mood": randf()})
	for n in sq.find_children("Smoke_*", "Node3D", true, false):
		_smoke.append({"p": (n as Node3D).global_position, "t": randf()})
	for n in sq.find_children("Snowman_*", "MeshInstance3D", true, false):
		_snowmen.append({"n": n, "alive": true})
	var fill := DirectionalLight3D.new()   # as if the cafe behind you lights them
	fill.light_color = Color(1.0, 0.86, 0.72)
	fill.light_energy = 1.15
	fill.light_cull_mask = ACTOR_LAYER
	fill.shadow_enabled = false
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(fill)
	fill.look_at_from_position(Vector3(5, 8, 14), Vector3.ZERO)
	_lights.append(fill)
	mirror.use([_ice_mat])
	if not Config.is_web():
		for l in [[Vector3(17, 5.5, -15.5), Color(1.0, 0.72, 0.4), 5.0, 17.0], [Vector3(-15.5, 2.6, -12.0), Color(1.0, 0.62, 0.3), 4.0, 11.0],
				[Vector3(0, 4.2, -27.0), Color(1.0, 0.75, 0.45), 3.0, 14.0], [Vector3(0.6, 3.6, 10.6), Color(1.0, 0.7, 0.42), 1.3, 6.0]]:
			var o := OmniLight3D.new()
			o.light_color = l[1]
			o.light_energy = l[2]
			o.omni_range = l[3]
			o.omni_attenuation = 1.3
			add_child(o)
			o.position = l[0]
			_lights.append(o)
	if _flakes == null:
		_build_snowfall()
	_flakes.visible = true
	_push_holes()


static func light_actor(n: Node) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).layers |= ACTOR_LAYER


# ------------------------------------------------------------ snowfall

func _build_snowfall() -> void:
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = 900 if Config.is_touch() or Config.is_web() else 1800
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D())
		mm.set_instance_custom_data(i, Color(randf(), randf(), randf(), randf()))
	_flakes = MultiMeshInstance3D.new()
	_flakes.multimesh = mm
	_snow_mat = ShaderMaterial.new()
	_snow_mat.shader = load("res://scripts/snowfall.gdshader")
	_flakes.material_override = _snow_mat
	_flakes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flakes.custom_aabb = AABB(Vector3(-500, -100, -500), Vector3(1000, 200, 1000))
	_flakes.layers = 1 << 18
	add_child(_flakes)


# ------------------------------------------------------------ holes in the ice

## Something heavy or explosive hit the ice here. Returns the riders that stood on it.
func crack(at: Vector3, radius := HOLE_R) -> void:
	if not active or absf(at.y) > 1.6 or not on_ice(at):
		return
	Net.tap(self, "crack", [at, radius])
	for h in holes:
		if h.p.distance_to(at) < h.r + radius * 0.5:   # already broken here: it stays open longer
			h.t = 0.0
			return
	if holes.size() >= MAX_HOLES:
		holes.pop_front()
	holes.append({"p": Vector3(at.x, 0, at.z), "t": 0.0, "r": radius})
	Net.quiet += 1
	Sfx.play("ice_crack")
	effects.splash(Vector3(at.x, 0, at.z))
	effects.puff(Vector3(at.x, 0.2, at.z), Color("e8f4ff"), 12, 1.1)
	Net.quiet -= 1
	for i in 9:   # slabs of ice fly up and slide away
		var n := MeshInstance3D.new()
		n.mesh = _floe()
		n.material_override = _floe_mat
		n.scale = Vector3.ONE * randf_range(0.35, 1.0)
		add_child(n)
		var a := randf() * TAU
		var out := Vector3(cos(a), 0, sin(a))
		n.global_position = at + out * radius * 0.8 + Vector3(0, 0.2, 0)
		effects.add_debris(n, n.global_position, out * randf_range(2.5, 6.0) + Vector3(0, randf_range(3.5, 7.5), 0),
			Vector3(randf_range(-7, 7), randf_range(-5, 5), randf_range(-7, 7)), {"radius": 0.07, "life": randf_range(3.0, 4.5), "bounce": 0.35})
	for i in 5:   # and a few stay behind, bobbing
		var n := MeshInstance3D.new()
		n.mesh = _floe()
		n.material_override = _floe_mat
		n.scale = Vector3.ONE * randf_range(0.5, 0.95)
		n.rotation.y = randf() * TAU
		add_child(n)
		var a := randf() * TAU
		n.global_position = holes[-1].p + Vector3(cos(a), 0, sin(a)) * radius * randf_range(0.2, 0.72)
		_floes.append({"n": n, "hole": holes[-1], "ph": randf() * TAU})
	_push_holes()


func on_ice(p: Vector3) -> bool:
	var y := -p.z
	return (absf(p.x) < 25.0 and y > -8.6 and y < 23.4) or (absf(p.x) < 7.4 and y > 0.0) or (y > -2.6 and y < 8.6)


func hole_at(p: Vector3):
	for h in holes:
		if h.t > 0.12 and Vector2(p.x - h.p.x, p.z - h.p.z).length() < h.r * 0.85:
			return h
	return null


func _push_holes() -> void:
	var water := []
	for i in MAX_HOLES:
		var v := Vector4(0, 0, 0.001, 0)
		if i < holes.size():
			var h: Dictionary = holes[i]
			# it opens in a flash and freezes over at the end
			var k := minf(1.0, h.t / 0.12 + 0.3) * clampf((HOLE_LIFE - h.t) / 1.6, 0.0, 1.0)
			v = Vector4(h.p.x, h.p.z, maxf(0.001, h.r * k), 1.0)
			var s: float = h.r * k * 0.88
			water.append([Rect2(h.p.x - s, h.p.z - s, s * 2, s * 2), WATER_Y])
		if _ice_mat:
			_hole_vals[i] = v
	if _ice_mat:
		_ice_mat.set_shader_parameter("holes", _hole_vals)
	if active:
		effects.water = water


var _hole_vals := PackedVector4Array([Vector4(0, 0, 0.001, 0), Vector4(0, 0, 0.001, 0), Vector4(0, 0, 0.001, 0)])


func _floe() -> ArrayMesh:
	if _floe_mesh:
		return _floe_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := []
	for i in 7:
		var a := TAU * i / 7.0
		pts.append(Vector3(cos(a), 0, sin(a) * 0.75) * [0.5, 0.38, 0.52, 0.42, 0.55, 0.36, 0.47][i])
	var up := Vector3(0, 0.05, 0)
	for i in 7:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % 7]
		for tri in [[up, a + up, b + up], [-up, b - up, a - up], [a + up, a - up, b - up], [a + up, b - up, b + up]]:
			for v in tri:
				st.add_vertex(v)
	st.generate_normals()
	_floe_mesh = st.commit()
	_floe_mat = StandardMaterial3D.new()
	_floe_mat.albedo_color = Color(0.66, 0.84, 0.92)
	_floe_mat.roughness = 0.2
	_floe_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_floe_mat.rim_enabled = true
	_floe_mat.rim = 0.6
	return _floe_mesh


# ------------------------------------------------------------ snowmen

## A shot hit this collider: true (and where) when it was a snowman.
func shot(collider, dir: Vector3) -> Dictionary:
	if not active or collider == null:
		return {}
	for s in _snowmen:
		if s.alive and (s.n as Node).is_ancestor_of(collider):
			if Net.is_guest():
				Net.claim(["snow", _snowmen.find(s), dir])
				return {"claimed": true}
			return burst(s, dir)
	return {}


## Co-op: a snowman fell apart on the host's screen.
func net_snow(i: int, dir: Vector3) -> void:
	if i >= 0 and i < _snowmen.size() and _snowmen[i].alive:
		burst(_snowmen[i], dir)


func burst(s: Dictionary, dir: Vector3) -> Dictionary:
	Net.tap(self, "net_snow", [_snowmen.find(s), dir])
	Net.quiet += 1
	s.alive = false
	var n: MeshInstance3D = s.n
	var at := n.global_position + Vector3(0, 1.0, 0)
	n.visible = false
	for c in n.find_children("*", "CollisionShape3D", true, false):
		(c as CollisionShape3D).set_deferred("disabled", true)
	for i in 3:
		effects.puff(n.global_position + Vector3(0, 0.4 + i * 0.6, 0), Color("f4f9ff"), 7, 0.8)
	for i in 10:   # clods of snow
		var m := MeshInstance3D.new()
		m.mesh = _clod()
		m.material_override = _floe_mat_white()
		m.scale = Vector3.ONE * randf_range(0.5, 1.5)
		add_child(m)
		m.global_position = n.global_position + Vector3(randf_range(-0.3, 0.3), randf_range(0.3, 1.7), randf_range(-0.3, 0.3))
		effects.add_debris(m, m.global_position, dir * randf_range(1, 5) + Vector3(randf_range(-3, 3), randf_range(2, 6.5), randf_range(-3, 3)),
			Vector3(randf() * 9, 0, randf() * 9), {"radius": 0.1, "life": randf_range(1.6, 3.0), "bounce": 0.15})
	Sfx.splat(at.distance_to(world.eye))
	Net.quiet -= 1
	return {"at": at, "line": SNOWMAN_LINES.pick_random()}


var _clod_mesh: SphereMesh
var _white: StandardMaterial3D


func _clod() -> SphereMesh:
	if _clod_mesh == null:
		_clod_mesh = SphereMesh.new()
		_clod_mesh.radius = 0.12
		_clod_mesh.height = 0.2
		_clod_mesh.radial_segments = 8
		_clod_mesh.rings = 4
	return _clod_mesh


func _floe_mat_white() -> StandardMaterial3D:
	if _white == null:
		_white = StandardMaterial3D.new()
		_white.albedo_color = Color(0.9, 0.94, 1.0)
		_white.roughness = 0.9
	return _white


func snowmen_near(at: Vector3, r: float) -> Array:
	return _snowmen.filter(func(s): return s.alive and (s.n as Node3D).global_position.distance_to(at) < r)


# ------------------------------------------------------------ the rules of the ice

## Riders that ride into a hole, and fallen bikes and bodies that slide into others. Returns
## [{rider, kind: "wak" | "kegel", chain, point}] for Game to score, plus {snowman} entries.
func step_rules() -> Array:
	var out := []
	if not active:
		return out
	for r in riders.list.duplicate():
		if not r.alive or (r.root as Node3D).position.y > 0.3:
			continue
		var h = hole_at((r.root as Node3D).position)
		if h != null:
			var p: Vector3 = (r.root as Node3D).position
			riders.plunge = true
			riders.knock_off(r, Vector3(cos(r.yaw), 0, -sin(r.yaw)), 1.0, false)
			riders.plunge = false
			effects.splash(p)
			effects.splash(p + Vector3(0.4, 0, 0.3))
			Sfx.play("plons")
			out.append({"rider": r, "kind": "wak", "chain": 1, "point": p + Vector3(0, 1.4, 0)})
	for d in effects.debris_list().duplicate():
		if not d.has("bowl") or d.get("sinking", false):
			continue
		var g: Node3D = d.g
		var v := Vector3(d.vel.x, 0, d.vel.z)
		if v.length() < BOWL_SPEED or g.position.y > 1.1:
			continue
		for r in riders.in_radius(Vector3(g.position.x, 0, g.position.z), 0.75):
			var chain: int = d.bowl + 1
			riders.bowl_chain = chain
			riders.knock_off(r, v.normalized(), minf(11.0, v.length() + 3.0), false)
			riders.bowl_chain = 0
			d.vel *= 0.8
			out.append({"rider": r, "kind": "kegel", "chain": chain, "point": (r.root as Node3D).global_position + Vector3(0, 1.2, 0)})
		for s in snowmen_near(Vector3(g.position.x, 0, g.position.z), 1.0):
			var b := burst(s, v.normalized())
			b.kind = "snowman"
			out.append(b)
	return out


func clear() -> void:
	holes.clear()
	for f in _floes:
		if is_instance_valid(f.n):
			f.n.queue_free()
	_floes.clear()
	for s in _snowmen:
		if not s.alive and is_instance_valid(s.n):
			s.alive = true
			(s.n as Node3D).visible = true
			for c in (s.n as Node).find_children("*", "CollisionShape3D", true, false):
				(c as CollisionShape3D).set_deferred("disabled", false)
	_push_holes()


func _process(real: float) -> void:
	if not active or not is_instance_valid(_ice):
		return
	var dt := minf(real, 0.05) * time_scale
	_t += dt
	_ice_mat.set_shader_parameter("t", _t)
	_snow_mat.set_shader_parameter("t", _t)
	_snow_mat.set_shader_parameter("eye", camera.global_position)
	if _sails:
		_sails.rotate_object_local(Vector3(0, 0, 1), dt * 0.35)
	for i in _fans.size():
		var f: Dictionary = _fans[i]
		var n: Node3D = f.n
		var k: float = 0.5 + 0.5 * sin(_t * 0.4 + f.mood * TAU)   # everybody gets excited now and then
		n.position.y = f.y + absf(sin(_t * f.rate + f.phase)) * 0.2 * k * k
	for s in _smoke:
		s.t -= dt
		if s.t <= 0.0:
			s.t = randf_range(0.35, 0.6)
			effects._spawn("puff", Color(0.36, 0.4, 0.52, 0.28), randf_range(0.5, 0.8), s.p, Vector3(0.45, 1.1, 0.1), 5.0, 4.5, 0.0, 0.995)
	if not holes.is_empty():
		for i in range(holes.size() - 1, -1, -1):
			holes[i].t += dt
			if holes[i].t > HOLE_LIFE:
				holes.remove_at(i)
		_push_holes()
	for i in range(_floes.size() - 1, -1, -1):
		var f: Dictionary = _floes[i]
		var n: Node3D = f.n
		if not holes.has(f.hole) or f.hole.t > HOLE_LIFE - 1.2:
			n.scale *= 1.0 - dt * 3.0
			if n.scale.x < 0.08 or not holes.has(f.hole):
				n.queue_free()
				_floes.remove_at(i)
			continue
		n.position.y = -0.02 + sin(_t * 2.2 + f.ph) * 0.025
		n.rotation.x = sin(_t * 1.7 + f.ph) * 0.08
	_line_t -= dt
	if _line_t < 0.0 and not _fans.is_empty():
		_line_t = randf_range(6.0, 11.0)
		Net.quiet += 1   # everybody hears their own spectators
		effects.bubble(_fans.pick_random().n, Vector3(0, 2.3, 0), CROWD_LINES.pick_random(), false, 2.2)
		Net.quiet -= 1
