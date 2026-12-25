class_name Street
extends Node3D
## What makes the squares live, from the "street" entry in Config.MAPS: wet paving that mirrors the facades, the public
## on the terraces and along the houses, falling leaves, pigeons that take off, and one thing to play with per square:
##   't Pleintje  - shoot the church clock: the bell tolls and every fatbiker is dazed for a moment
##   Donutplein   - hit the cheese stall: whole cheeses roll across the square and bowl fatbikers over
##   Wollahbi     - bunches of balloons to pop; a whole bunch fills your bullet time
##   Oude Markt   - beer kegs: shoot one and it takes off like a rocket, straight through the fatbikers
## The winter square has its own class (Winter).

const BELL_COOLDOWN := 10.0
const DAZE := 3.2
const KEG_BACK := 12.0
const ROLL_LIFE := 5.0
const BALLOONS := 7
const BALLOON_COLS := [Color("ff3b5c"), Color("ffd23f"), Color("35c2ff"), Color("7cd957"), Color("ff8a1f"), Color("c77dff"), Color("ffffff")]
const DAZED := ["HUH?!", "MIJN OREN!", "IS HET ZONDAG?!", "AMEN...", "HOE LAAT IS HET?!"]
const GUEST_LINES := ["ZO, DIE LIGT!", "BRAVO!", "NOG EENTJE!", "EINDELIJK!", "MOOI SCHOT!", "OBER, NOG TWEE!", "DAT LEERT ZE!"]

var world: World
var riders: Riders
var effects: Effects
var camera: Camera3D
var market: Market
var mirror: Mirror
var time_scale := 1.0

var _t := 0.0
var _cheer := 0.0
var _crowd_mats: Array = []       # [standing, seated]
var _people := {}                 # "Sit" | "Stand" | "Cheer" -> [Mesh]
var _nodes: Array = []            # everything placed for this world
var _wet: Array = []              # [{centre, model}]: where the mirror is worth its price
var _dry: Array = []              # what the paving mirrors in; the canal takes the mirror over when you are near it
var _canal: MeshInstance3D
var _at_canal := false
var _quays: Array = []            # the one you stand on would hang in front of the mirror camera
var _bells: Array = []            # [{pts: PackedVector3Array, cd}]
var _guests: Array = []           # Node3D anchors for speech bubbles
var _kegs: Array = []             # [{n, at, gone}]
var _bunches: Array = []          # [{mm, at, up: [bool], n}]
var _rolls: Array = []            # [{n, v, r, spin, chain, life, kind, seen}]
var _leaves: MultiMeshInstance3D
var _leaf_mat: ShaderMaterial
var _pigeon_t := -1.0
var _say := 0.0
var _keg_tpl: Node3D
var _cheese: Array = []


func setup(w: World, r: Riders, fx: Effects, cam: Camera3D, mk: Market, mir: Mirror) -> void:
	world = w
	riders = r
	effects = fx
	camera = cam
	market = mk
	mirror = mir
	for hop in [1.0, 0.0]:
		var m := ShaderMaterial.new()
		m.shader = load("res://scripts/crowd.gdshader")
		m.set_shader_parameter("hop", hop)
		_crowd_mats.append(m)
	_keg_tpl = _build_keg()
	effects.warm(_keg_tpl.duplicate())
	for c in [["f2c14a", 0.34, 0.2], ["c8302a", 0.3, 0.18], ["e8a33a", 0.4, 0.22]]:
		var cy := CylinderMesh.new()
		cy.top_radius = c[1]
		cy.bottom_radius = c[1]
		cy.height = c[2]
		cy.radial_segments = 20
		var cm := StandardMaterial3D.new()
		cm.albedo_color = Color(c[0])
		cm.roughness = 0.35
		_cheese.append([cy, cm, c[1]])
	market.burst_goods.connect(_on_goods)
	world.loaded.connect(scan)
	scan()


# ------------------------------------------------------------ setting the scene

func scan() -> void:
	clear()
	for n in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
	_wet.clear()
	_canal = null
	_quays.clear()
	_at_canal = false
	_bells.clear()
	_guests.clear()
	_kegs.clear()
	_bunches.clear()
	var maps: Dictionary = world.models if world.is_adventure() else {Config.map_id: world.square}
	var mats: Array = []
	var autumn := false
	for id in maps:
		var m: Node3D = maps[id]
		var def: Dictionary = Config.MAPS.get(id, {}).get("street", {})
		if m and _canal == null:
			_canal = m.find_child("Gracht_Water", true, false) as MeshInstance3D
			if _canal:
				_canal.layers = Mirror.GROUND_LAYER
				Mirror.skip_small(m, _canal)
				for q in m.find_children("Quay*", "MeshInstance3D", true, false):
					_quays.append(q)
				# the mirror camera is under the street, and below the bottom of the canal
				for g in m.find_children("Ground*", "MeshInstance3D", true, false) + m.find_children("Gracht_Bed*", "MeshInstance3D", true, false):
					(g as MeshInstance3D).layers = Mirror.GROUND_LAYER
		if m == null or def.is_empty():
			continue
		if def.has("wet"):
			mats.append_array(_wet_ground(m, def))
			_wet.append({"c": m.global_position, "m": m})
		if def.get("leaves", false):
			autumn = true
		if def.get("bell", false):
			_find_clocks(m)
		_seat_guests(m, def)
		for p in def.get("kegs", []):
			var k: Node3D = _keg_tpl.duplicate()
			m.add_child(k)
			k.position = p
			_nodes.append(k)
			_kegs.append({"n": k, "at": k.position, "gone": 0.0})
		for p in def.get("balloons", []):
			_bunch(m, p)
	_dry = mats
	if not mats.is_empty():
		mirror.use(mats)
	elif not (Config.map_id == "winter" and not world.is_adventure()):
		mirror.use([])
	if autumn and _leaves == null:
		_build_leaves()
	if _leaves:
		_leaves.visible = autumn


func _wet_ground(m: Node3D, def: Dictionary) -> Array:
	var out: Array = []
	Mirror.skip_small(m)
	for n in m.find_children("Ground_*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for si in (mi.mesh.get_surface_count() if mi.mesh else 0):
			var mat := mi.get_active_material(si) as ShaderMaterial
			if mat == null or not def.wet.ground.has(mat.resource_name):
				continue
			var wm := mat.duplicate() as ShaderMaterial
			wm.resource_name = mat.resource_name
			wm.shader = load("res://scripts/pbr_wet.gdshader")
			wm.set_shader_parameter("puddle_tex", load("res://assets/textures/ice_detail.png"))
			wm.set_shader_parameter("wet", def.wet.film)
			wm.set_shader_parameter("puddles", def.wet.puddles)
			wm.set_shader_parameter("tint", def.wet.get("tint", Color.WHITE))
			mi.set_surface_override_material(si, wm)
			mi.layers = Mirror.GROUND_LAYER
			out.append(wm)
	return out


func _find_clocks(m: Node3D) -> void:
	for n in m.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for si in (mi.mesh.get_surface_count() if mi.mesh else 0):
			var mat := mi.mesh.surface_get_material(si)
			if mat and mat.resource_name.begins_with("Clock"):
				var pts := PackedVector3Array()
				for v in mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
					pts.append(mi.global_transform * v)
				_bells.append({"pts": pts, "cd": 0.0})


func _load_people() -> void:
	var c: Node = load("res://assets/models/crowd.glb").instantiate()
	for mi in c.find_children("*", "MeshInstance3D", true, false):
		var kind := String(mi.name).get_slice("_", 0)
		if not _people.has(kind):
			_people[kind] = []
		_people[kind].append((mi as MeshInstance3D).mesh)
	c.free()


## Guests on two thirds of the bistro chairs (never at your own table), and people standing at `stand` spots
## ([position, yaw degrees, "Stand" | "Cheer"]).
func _seat_guests(m: Node3D, def: Dictionary) -> void:
	if _people.is_empty():
		_load_people()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var put := {}      # Mesh -> [Transform3D]
	var seated := {}
	if def.get("terrace", false):
		var web := Config.is_web()
		for ch in m.find_children("BistroChair_*", "Node3D", true, false):
			var n := ch as Node3D
			if n.get_parent() and String(n.get_parent().name).begins_with("BistroChair"):
				continue
			var xf := m.global_transform.affine_inverse() * n.global_transform
			if xf.origin.distance_to(Vector3(0, 0, 11)) < 4.6 or rng.randf() > (0.4 if web else 0.66):
				continue
			var mesh: Mesh = _people.Sit[rng.randi() % _people.Sit.size()]
			var g := Transform3D(xf.basis.orthonormalized(), xf.origin + Vector3(0, -0.37, 0))
			put.get_or_add(mesh, []).append(g)
			seated[mesh] = true
	for s in def.get("stand", []):
		var kind: String = s[2] if s.size() > 2 else "Stand"
		var mesh: Mesh = _people[kind][rng.randi() % _people[kind].size()]
		var b := Basis(Vector3.UP, deg_to_rad(s[1] + rng.randf_range(-15, 15))) * rng.randf_range(0.95, 1.08)
		put.get_or_add(mesh, []).append(Transform3D(b, (s[0] as Vector3) + Vector3(0, -0.19, 0)))
	for mesh in put:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true   # without it the vertex colours come out black in WebGL
		mm.mesh = mesh
		mm.instance_count = put[mesh].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, put[mesh][i])
			mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), 0, 0))
			mm.set_instance_color(i, Color.WHITE)
			if _guests.size() < 40:
				var a := Node3D.new()   # speech bubbles hang on a node
				m.add_child(a)
				a.position = (put[mesh][i] as Transform3D).origin
				_nodes.append(a)
				_guests.append(a)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _crowd_mats[1 if seated.has(mesh) else 0]
		mmi.layers = Mirror.SMALL_LAYER
		m.add_child(mmi)
		_nodes.append(mmi)


func _build_leaves() -> void:
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = 90 if Config.is_touch() or Config.is_web() else 160
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D())
		mm.set_instance_custom_data(i, Color(randf(), randf(), randf(), randf()))
	_leaves = MultiMeshInstance3D.new()
	_leaves.multimesh = mm
	_leaf_mat = ShaderMaterial.new()
	_leaf_mat.shader = load("res://scripts/leaffall.gdshader")
	_leaves.material_override = _leaf_mat
	_leaves.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leaves.custom_aabb = AABB(Vector3(-900, -100, -900), Vector3(1800, 200, 1800))
	_leaves.layers = Mirror.SMALL_LAYER
	add_child(_leaves)


# ------------------------------------------------------------ kegs, cheeses, balloons

func _build_keg() -> Node3D:
	var root := Node3D.new()
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("c3c9d2")
	steel.metallic = 0.85
	steel.roughness = 0.28
	var band := StandardMaterial3D.new()
	band.albedo_color = Color("1f7a3a")
	band.roughness = 0.5
	for p in [[0.27, 0.27, 0.62, 0.0, steel], [0.285, 0.285, 0.2, 0.0, band], [0.29, 0.29, 0.045, 0.17, steel], [0.29, 0.29, 0.045, -0.17, steel],
			[0.25, 0.27, 0.08, 0.33, steel], [0.27, 0.25, 0.08, -0.33, steel], [0.05, 0.05, 0.06, 0.39, band]]:
		var c := CylinderMesh.new()
		c.top_radius = p[0]
		c.bottom_radius = p[1]
		c.height = p[2]
		c.radial_segments = 20
		c.rings = 1
		var mi := MeshInstance3D.new()
		mi.mesh = c
		mi.material_override = p[4]
		mi.position.y = 0.38 + p[3]
		root.add_child(mi)
	return root


var _balloon_mesh: ArrayMesh
var _balloon_mat: StandardMaterial3D
var _line_mat: StandardMaterial3D


func _bunch(m: Node3D, at: Vector3) -> void:
	if _balloon_mesh == null:
		var s := SphereMesh.new()
		s.radius = 0.3
		s.height = 0.74
		s.radial_segments = 14
		s.rings = 8
		_balloon_mesh = ArrayMesh.new()
		_balloon_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s.get_mesh_arrays())
		_balloon_mat = StandardMaterial3D.new()
		_balloon_mat.vertex_color_use_as_albedo = true
		_balloon_mat.vertex_color_is_srgb = true
		_balloon_mat.roughness = 0.12
		_balloon_mat.rim_enabled = true
		_balloon_mat.rim = 0.5
		_line_mat = StandardMaterial3D.new()
		_line_mat.albedo_color = Color("f4f0e6")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _balloon_mesh
	mm.instance_count = BALLOONS
	var root := Node3D.new()
	m.add_child(root)
	root.position = at
	var pts: Array = []
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in BALLOONS:
		var a := TAU * i / (BALLOONS - 1.0)
		var p := Vector3(0, 3.25, 0) if i == BALLOONS - 1 else Vector3(cos(a) * 0.52, 2.65 + 0.25 * (i % 2), sin(a) * 0.52)
		pts.append(p)
		mm.set_instance_transform(i, Transform3D(Basis(), p))
		mm.set_instance_color(i, BALLOON_COLS[i])
		im.surface_add_vertex(Vector3(0, 0.5, 0))
		im.surface_add_vertex(p - Vector3(0, 0.36, 0))
	im.surface_end()
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _balloon_mat
	root.add_child(mmi)
	var li := MeshInstance3D.new()
	li.mesh = im
	li.material_override = _line_mat
	li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(li)
	var foot := MeshInstance3D.new()   # the weight they're tied to: a little star-less gift box
	var bx := BoxMesh.new()
	bx.size = Vector3(0.36, 0.5, 0.36)
	foot.mesh = bx
	foot.material_override = _line_mat
	foot.position.y = 0.25
	root.add_child(foot)
	_nodes.append(root)
	_bunches.append({"mm": mm, "root": root, "li": li, "pts": pts, "up": range(BALLOONS).map(func(_i): return true), "back": 0.0})


func net_pop(bi: int, i: int) -> void:
	if bi >= 0 and bi < _bunches.size() and i >= 0 and i < BALLOONS and _bunches[bi].up[i]:
		_pop(_bunches[bi], i)


func _pop(b: Dictionary, i: int) -> Dictionary:
	Net.tap(self, "net_pop", [_bunches.find(b), i])
	Net.quiet += 1
	b.up[i] = false
	var at: Vector3 = (b.root as Node3D).to_global(b.pts[i])
	(b.mm as MultiMesh).set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * 0.001), b.pts[i]))
	effects.splat(at, BALLOON_COLS[i], false)
	Sfx.play("katapult", 0.0, 1.9)
	if b.up.any(func(u): return u):
		Net.quiet -= 1
		return {"at": at, "pts": Config.SCORE.balloon, "label": "PLOP!"}
	b.back = 15.0
	(b.li as Node3D).visible = false
	for k in 3:
		effects.firework((b.root as Node3D).global_position + Vector3(0, 2, 0), 8.0 + k * 2.0, "ball", BALLOON_COLS[k])
	Net.quiet -= 1
	return {"at": at, "pts": Config.SCORE.bunch, "label": "HELE TROS!", "meter": true}


func _on_goods(kind: String, table: Vector3, _push: Vector3) -> void:
	if kind != "kaas":
		return
	var out := Config.FOUNTAIN - table   # onto the square, wherever the shot came from
	out = Vector3(out.x, 0, out.z).normalized()
	for i in 3:
		var from := table + out * 1.5 + out.cross(Vector3.UP) * (i - 1) * 0.8
		var v := _aim(from, out, i) * randf_range(8.0, 10.0) + Vector3(0, 2.5, 0)
		Net.event(["c", "street", "net_cheese", [i, from, v]])
		net_cheese(i, from, v)


func net_cheese(i: int, from: Vector3, v: Vector3) -> void:
	var c: Array = _cheese[clampi(i, 0, 2)]
	var pivot := Node3D.new()
	add_child(pivot)
	var mi := MeshInstance3D.new()
	mi.mesh = c[0]
	mi.material_override = c[1]
	pivot.add_child(mi)
	pivot.global_position = from
	_roll(pivot, v, c[2], "kaas")


## Towards a fatbiker in front of it, if there is one (it's no fun when they all roll past), with some lead.
func _aim(from: Vector3, push: Vector3, nth := 0) -> Vector3:
	var flat := Vector3(push.x, 0, push.z).normalized()
	var best: Array = []
	for r in riders.list:
		var p: Vector3 = (r.root as Node3D).global_position + Vector3(cos(r.yaw), 0, -sin(r.yaw)) * float(r.speed) * 0.8
		var to := Vector3(p.x - from.x, 0, p.z - from.z)
		if to.length() < 18.0 and to.length() > 1.0 and (flat == Vector3.ZERO or to.normalized().dot(flat) > 0.2):
			best.append([to.length(), to.normalized()])
	best.sort_custom(func(a, b): return a[0] < b[0])
	if nth < best.size():
		return best[nth][1]
	var d := flat if flat != Vector3.ZERO else Vector3(randf() - 0.5, 0, randf() - 0.5).normalized()
	return d.rotated(Vector3.UP, randf_range(-0.5, 0.5))


func _roll(n: Node3D, v: Vector3, r: float, kind: String) -> void:
	_rolls.append({"n": n, "v": v, "r": r, "chain": 0, "life": ROLL_LIFE, "kind": kind, "a": 0.0})


func _launch_keg(k: Dictionary, dir: Vector3) -> Dictionary:
	var at := (k.n as Node3D).global_position + Vector3(0, 0.38, 0)
	Net.both(self, "net_keg", [_kegs.find(k), _aim(at, dir) * 13.0 + Vector3(0, 2.0, 0)])
	return {"at": at + Vector3(0, 1, 0), "pts": Config.SCORE.keg, "label": "FUST!"}


func net_keg(i: int, v: Vector3) -> void:
	if i < 0 or i >= _kegs.size():
		return
	var k: Dictionary = _kegs[i]
	k.gone = KEG_BACK
	var n: Node3D = k.n
	n.visible = false
	var pivot := Node3D.new()
	add_child(pivot)
	var body: Node3D = _keg_tpl.duplicate()
	pivot.add_child(body)
	body.position = Vector3(0, -0.38, 0)
	pivot.global_position = n.global_position + Vector3(0, 0.38, 0)
	_roll(pivot, v, 0.29, "fust")
	Sfx.clank()
	Sfx.play("plons", -4.0, 1.5)
	effects.puff(pivot.global_position, Color("fff6dc"), 10, 0.9)


# ------------------------------------------------------------ being shot at

## The nearest thing of ours along a ray: {t, item}, or {}.
func raycast(o: Vector3, dir: Vector3, far: float) -> Dictionary:
	var best := {}
	for k in _kegs:
		if k.gone <= 0.0:
			best = _near(best, o, dir, far, (k.n as Node3D).global_position + Vector3(0, 0.38, 0), 0.42, {"keg": k})
	for b in _bunches:
		for i in BALLOONS:
			if b.up[i]:
				best = _near(best, o, dir, far, (b.root as Node3D).to_global(b.pts[i]), 0.36, {"bunch": b, "i": i})
	return best


func _near(best: Dictionary, o: Vector3, dir: Vector3, far: float, c: Vector3, r: float, item: Dictionary) -> Dictionary:
	var to := c - o
	var t := to.dot(dir)
	if t < 0.0 or t > far or to.length_squared() - t * t > r * r or (not best.is_empty() and best.t <= t):
		return best
	return {"t": t, "item": item}


func hit(item: Dictionary, dir: Vector3) -> Dictionary:
	if Net.is_guest():
		Net.claim(["toy", _kegs.find(item.keg), dir] if item.has("keg") else ["pop", _bunches.find(item.bunch), item.i])
		return {"claimed": true}
	return _launch_keg(item.keg, dir) if item.has("keg") else _pop(item.bunch, item.i)


## A shot hit the world here: the church clock?
func shot(at: Vector3) -> Dictionary:
	for b in _bells:
		if b.cd > 0.0:
			continue
		for p in b.pts:
			if p.distance_squared_to(at) < 0.8:
				if Net.is_guest():
					Net.claim(["bell", at])
					return {"claimed": true}
				return _toll(b, at)
	return {}


func net_toll(i: int, at: Vector3) -> void:
	if i >= 0 and i < _bells.size():
		_toll(_bells[i], at)


func _toll(b: Dictionary, at: Vector3) -> Dictionary:
	Net.tap(self, "net_toll", [_bells.find(b), at])
	Net.quiet += 1
	b.cd = BELL_COOLDOWN
	Sfx.play("churchbell", 2.0)
	effects.add_shake(0.35)
	scare_pigeons()
	for r in riders.list:
		if r.alive:
			r.freeze = maxf(r.get("freeze", 0.0), DAZE)
			if not r.anims.is_empty():
				RiderAnim.react(r.anims[0], "Shock")
			if randf() < 0.5:
				effects.bubble(r.root, Vector3(0, 2.5, 0), DAZED.pick_random(), false, 1.8)
	Net.quiet -= 1
	return {"at": at, "pts": Config.SCORE.bell, "label": "BIM BAM!", "big": "BIM! BAM!"}


## An explosion: kegs take off, balloons pop. Returns the scores.
func blast(at: Vector3, r: float) -> Array:
	var out: Array = []
	scare_pigeons()
	for k in _kegs:
		var p: Vector3 = (k.n as Node3D).global_position
		if k.gone <= 0.0 and p.distance_to(at) < r:
			out.append(_launch_keg(k, p - at))
	for b in _bunches:
		for i in BALLOONS:
			if b.up[i] and (b.root as Node3D).to_global(b.pts[i]).distance_to(at) < r:
				out.append(_pop(b, i))
	return out


## You knocked someone off: the public loves it.
func cheer(n := 1) -> void:
	Net.tap(self, "cheer", [n])
	Net.quiet += 1
	_cheer = minf(1.6, _cheer + 0.7 + 0.3 * n)
	if _say <= 0.0 and not _guests.is_empty() and randf() < 0.35:
		_say = 5.0
		var near := _guests.filter(func(g): return is_instance_valid(g) and g.is_visible_in_tree() and g.global_position.distance_to(world.eye) < 26.0)
		if not near.is_empty():
			effects.bubble(near.pick_random(), Vector3(0, 2.25, 0), GUEST_LINES.pick_random(), false, 1.8)
	Net.quiet -= 1


func scare_pigeons() -> void:
	Net.tap(self, "scare_pigeons")
	if _pigeon_t < 0.0:
		_pigeon_t = 0.0


# ------------------------------------------------------------ every frame

## Rolling kegs and cheeses. Returns the riders they took: [{rider, kind: "kegel", chain, point}], for Game to score.
func step(dt: float) -> Array:
	Net.quiet += 1   # rolling kegs clank on every screen by themselves (a guest's don't knock anybody over)
	var out := _step(dt)
	Net.quiet -= 1
	return out


func _step(dt: float) -> Array:
	var out: Array = []
	for i in range(_rolls.size() - 1, -1, -1):
		var d: Dictionary = _rolls[i]
		var n: Node3D = d.n
		d.life -= dt
		var p := n.global_position
		d.v.y -= Config.GRAVITY * 1.4 * dt
		var flat := Vector3(d.v.x, 0, d.v.z)
		var sp := flat.length()
		if sp > 0.5:
			var wh := world.raycast(p + Vector3(0, 0.1, 0), flat / sp, d.r + sp * dt + 0.05)
			if not wh.is_empty() and absf(wh.normal.y) < 0.5:   # bounce off walls, tables, the fountain
				var nn := Vector3(wh.normal.x, 0, wh.normal.z).normalized()
				flat = flat.bounce(nn) * 0.7
				d.v = Vector3(flat.x, d.v.y, flat.z)
				Sfx.clank() if d.kind == "fust" else Sfx.play("knock_off", -8.0, 1.3)
		p += d.v * dt
		if p.y < d.r:
			p.y = d.r
			d.v.y = absf(d.v.y) * 0.4 if d.v.y < -1.5 else 0.0
			var keep := exp(-(0.12 if d.kind == "fust" else 0.35) * dt)
			d.v.x *= keep
			d.v.z *= keep
		n.global_position = p
		if sp > 0.05:   # on its side, turning about its own axis
			d.a += sp / d.r * dt
			var axis := Vector3.UP.cross(flat.normalized())
			n.global_basis = Basis(axis, d.a) * Basis(Quaternion(Vector3.UP, axis))
		if d.kind == "fust" and d.life > 1.6 and randf() < dt * 60.0:   # beer goes everywhere
			effects._spawn("puff", Color(1.0, 0.96, 0.84, 0.85), randf_range(0.16, 0.34), p, Vector3(randf_range(-1.6, 1.6), randf_range(1.5, 4.0), randf_range(-1.6, 1.6)) - flat * 0.2, 0.6, 2.0, 6.0)
		if sp > 2.5 and p.y < 1.2 and not Net.is_guest():
			for r in riders.in_radius(Vector3(p.x, 0, p.z), d.r + 0.6):
				d.chain += 1
				riders.knock_off(r, flat.normalized(), minf(10.0, sp + 2.0), false)
				out.append({"rider": r, "kind": "kegel", "chain": d.chain, "by": d.kind, "point": (r.root as Node3D).global_position + Vector3(0, 1.2, 0)})
		if d.life < 0.5:
			n.scale = Vector3.ONE * maxf(0.01, d.life * 2.0)
		if d.life <= 0.0:
			n.queue_free()
			_rolls.remove_at(i)
	for k in _kegs:
		if k.gone > 0.0:
			k.gone -= dt
			if k.gone <= 0.0:   # a fresh one from the cellar
				(k.n as Node3D).visible = true
				effects.puff((k.n as Node3D).global_position + Vector3(0, 0.3, 0), Color("ffffff"), 4, 0.5)
	for b in _bells:
		b.cd -= dt
	for b in _bunches:
		if b.back > 0.0:
			b.back -= dt
			if b.back <= 0.0:
				_refill(b)
	return out


func _refill(b: Dictionary) -> void:
	b.back = 0.0
	(b.li as Node3D).visible = true
	for i in BALLOONS:
		b.up[i] = true
		(b.mm as MultiMesh).set_instance_transform(i, Transform3D(Basis(), b.pts[i]))


func clear() -> void:
	for d in _rolls:
		if is_instance_valid(d.n):
			d.n.queue_free()
	_rolls.clear()
	for k in _kegs:
		k.gone = 0.0
		if is_instance_valid(k.n):
			(k.n as Node3D).visible = true
	for b in _bells:
		b.cd = 0.0
	for b in _bunches:
		if is_instance_valid(b.root):
			_refill(b)


func _process(real: float) -> void:
	var dt := minf(real, 0.05) * time_scale
	_t += dt
	_cheer = maxf(0.0, _cheer - dt * 0.7)
	_say -= dt
	for m in _crowd_mats:
		m.set_shader_parameter("t", _t)
		m.set_shader_parameter("cheer", minf(1.0, _cheer))
	if _leaves and _leaves.visible:
		_leaf_mat.set_shader_parameter("t", _t)
		_leaf_mat.set_shader_parameter("eye", camera.global_position)
	for b in _bunches:
		(b.root as Node3D).rotation.z = sin(_t * 1.1 + (b.root as Node3D).position.x) * 0.05
		(b.root as Node3D).rotation.x = sin(_t * 0.8 + (b.root as Node3D).position.z) * 0.05
	if _canal and is_instance_valid(_canal):
		var cp := _canal.global_position
		var close := _canal.is_visible_in_tree() and absf(camera.global_position.z - cp.z) < 26.0 and absf(camera.global_position.x - cp.x) < 70.0
		if close != _at_canal:
			_at_canal = close
			if close:
				mirror.use([_canal.material_override], cp.y)
			else:
				mirror.use(_dry)
	if _at_canal:
		mirror.pause(false)
		var mine := signf(camera.global_position.z - _canal.global_position.z)
		for q in _quays:
			(q as MeshInstance3D).layers = Mirror.GROUND_LAYER if signf(_middle(q) - _canal.global_position.z) == mine else 1
	elif not _wet.is_empty():
		var near := _wet.any(func(w): return is_instance_valid(w.m) and w.m.is_visible_in_tree() and camera.global_position.distance_to(w.c) < 48.0)
		mirror.pause(not near)
	_fly(dt)


static func _middle(mi: MeshInstance3D) -> float:
	return (mi.global_transform * mi.get_aabb().get_center()).z


## The pigeons take off, circle over the square and come back down.
func _fly(dt: float) -> void:
	if _pigeon_t < 0.0:
		return
	_pigeon_t += dt
	var k := clampf(_pigeon_t / 11.0, 0.0, 1.0)
	for pg in world.pigeons():
		var n: Node3D = pg.node
		if not is_instance_valid(n):
			continue
		if not pg.has("home"):
			pg.home = n.position
		var up := smoothstep(0.0, 0.18, k) * (1.0 - smoothstep(0.8, 1.0, k))
		var a: float = pg.phase + _pigeon_t * (0.75 + 0.1 * sin(pg.phase))
		var ring := Vector3(cos(a) * (8.0 + pg.rate), 7.5 + sin(pg.phase * 3.0) * 1.5 + sin(_pigeon_t * 9.0 + pg.phase) * 0.12, sin(a) * (8.0 + pg.rate))
		pg.air = up > 0.001
		n.position = (pg.home as Vector3).lerp(ring, up)
		n.rotation = Vector3(sin(_pigeon_t * 26.0 + pg.phase) * 0.7 * up, -a - PI / 2.0, 0.15 * up)
	if k >= 1.0:
		_pigeon_t = -1.0
