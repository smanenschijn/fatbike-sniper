class_name BulletCam
extends Node3D
## The bullet camera: after a long-range sniper headshot, or one shot through several riders, the world freezes, you
## fly along with the bullet to the target, and the hit itself plays in slow motion while the camera swings round it.
## Any click or key skips it. Game holds the round still meanwhile (Game.step_bullet_cam), Main hands over the camera.

const COOLDOWN := 11.0
const MIN_DIST := 13.0

var active := false
var stage := ""          # fly | hit
var xf := Transform3D()  # where the camera is
var fov := 50.0

var _t := 0.0
var _len := 1.0
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _dir := Vector3.FORWARD
var _side := 1.0
var _apply: Callable
var _cd := 0.0
var _model: Node3D
var _spin: Node3D
var _rings: Array = []
var _ring_t := 0.0
var _ring_mesh: TorusMesh
var _ring_mat: StandardMaterial3D
var world: World


func setup(w: World, fx: Effects) -> void:
	world = w
	_model = Node3D.new()
	add_child(_model)
	_spin = Node3D.new()
	_model.add_child(_spin)
	var copper := StandardMaterial3D.new()
	copper.albedo_color = Color("d9803f")
	copper.metallic = 1.0
	copper.roughness = 0.2
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color("ffd070")
	brass.metallic = 1.0
	brass.roughness = 0.16
	for m in [copper, brass]:   # a glow of its own: it has to shine at night too
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 0.22
	# profile along +X: boat tail, body with a cannelure, ogive (metres: a bullet the size of a thumb, for the show)
	_lathe([[-0.075, 0.0], [-0.075, 0.021], [-0.055, 0.0275], [-0.012, 0.0275], [-0.010, 0.0255], [-0.004, 0.0255], [-0.002, 0.0275], [0.012, 0.0275]], brass)
	_lathe([[0.012, 0.0275], [0.034, 0.0262], [0.056, 0.0225], [0.076, 0.0165], [0.092, 0.0088], [0.099, 0.0035], [0.1, 0.0]], copper)
	for i in 6:   # rifling marks, so you can see it spin
		var g := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.045, 0.0016, 0.004)
		g.mesh = bm
		g.material_override = copper
		var a := TAU * i / 6.0
		g.transform = Transform3D(Basis(Vector3.RIGHT, a) * Basis(Vector3.UP, 0.22), Vector3(-0.034, cos(a) * 0.0275, sin(a) * 0.0275))
		_spin.add_child(g)
	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 0.92
	_ring_mesh.outer_radius = 1.0
	_ring_mesh.rings = 40
	_ring_mesh.ring_segments = 6
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.albedo_color = Color(0.85, 0.94, 1.0, 0.16)
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	fx.warm(_model.duplicate())
	var w0 := MeshInstance3D.new()
	w0.mesh = _ring_mesh
	w0.material_override = _ring_mat
	fx.warm(w0)
	_model.visible = false


func _lathe(prof: Array, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 28
	for i in prof.size() - 1:
		for j in n:
			var q := []
			for k in [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]]:
				var a: float = TAU * k[1] / n
				q.append(Vector3(prof[k[0]][0], cos(a) * prof[k[0]][1], sin(a) * prof[k[0]][1]))
			for v in [q[0], q[1], q[2], q[0], q[2], q[3]]:
				st.set_smooth_group(0)
				st.add_vertex(v)
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	(mat as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	_spin.add_child(mi)


func cool(dt: float) -> void:
	_cd -= dt


func ready_for(dist: float) -> bool:
	return not active and _cd <= 0.0 and dist >= MIN_DIST


## Fly from the muzzle to `to`; `apply` does the damage when the bullet gets there.
func start(from: Vector3, to: Vector3, apply: Callable) -> void:
	active = true
	stage = "fly"
	_t = 0.0
	_cd = COOLDOWN
	_from = from
	_to = to
	_dir = (to - from).normalized()
	_len = clampf(from.distance_to(to) / 38.0, 0.7, 1.15)
	_side = [-1.0, 1.0].pick_random()
	_apply = apply
	_model.visible = true
	Engine.time_scale = 0.03
	Sfx.bullet_in()
	Sfx.set_slow(true)
	step(0.0)


func step(real: float) -> void:
	_t += real
	var right := _dir.cross(Vector3.UP).normalized() * _side
	if stage == "fly":
		var k := clampf(_t / _len, 0.0, 1.0)
		var e := k * k * (3.0 - 2.0 * k) * 0.55 + k * 0.45
		var p := _from.lerp(_to, e)
		_model.global_transform = Transform3D(Basis(Quaternion(Vector3.RIGHT, _dir)), p)
		_spin.rotation.x = _t * 38.0
		# from right behind it, swinging out to its side
		var a := lerpf(0.35, 1.9, k)
		var off := -_dir * cos(a) * 0.62 + right * sin(a) * 0.5 + Vector3(0, 0.11 + 0.05 * k, 0)
		var look := p + _dir * lerpf(1.6, 0.25, k)
		xf = Transform3D(Basis(), p + off).looking_at(look, Vector3.UP)
		fov = lerpf(62.0, 44.0, k)
		_ring_t -= real
		if _ring_t <= 0.0:
			_ring_t = 0.055
			var r := MeshInstance3D.new()
			r.mesh = _ring_mesh
			r.material_override = _ring_mat
			r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(r)
			r.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, _dir)).scaled_local(Vector3.ONE * 0.03), p - _dir * 0.06)
			_rings.append({"n": r, "t": 0.0})
		if k >= 1.0:
			_hit()
	elif stage == "hit":
		var k := clampf(_t / 1.15, 0.0, 1.0)
		Engine.time_scale = lerpf(0.10, 0.42, k * k)
		var a := lerpf(0.55, 1.75, 1.0 - pow(1.0 - k, 2.0))
		var off := (-_dir * cos(a) + right * sin(a)) * lerpf(2.7, 4.0, k) + Vector3(0, 0.25 + 0.5 * k, 0)
		var hit := world.raycast(_to, off.normalized(), off.length() + 0.3)
		if not hit.is_empty():
			off = off.normalized() * maxf(0.8, float(hit.distance) - 0.3)
		var cp := _to + off
		cp.y = maxf(cp.y, 0.35)
		xf = Transform3D(Basis(), cp).looking_at(_to + Vector3(0, 0.25 + k * 0.7, 0), Vector3.UP)
		fov = 50.0
		if k >= 1.0:
			finish()
	for i in range(_rings.size() - 1, -1, -1):
		var r: Dictionary = _rings[i]
		r.t += real
		var n: Node3D = r.n
		n.scale = Vector3(1, 0.35, 1) * (0.03 + r.t * 0.34)
		if r.t > 0.4:
			n.queue_free()
			_rings.remove_at(i)


func _hit() -> void:
	stage = "hit"
	_t = 0.0
	_model.visible = false
	Engine.time_scale = 0.1
	var f := _apply
	_apply = Callable()
	if f.is_valid():
		f.call()


## Over, or skipped: the hit always counts.
func finish() -> void:
	if not active:
		return
	if stage == "fly":
		_hit()
	active = false
	stage = ""
	Engine.time_scale = 1.0
	Sfx.bullet_out()
	Sfx.set_slow(false)
	_clean()


## A new round or back to the menu: gone, without the hit.
func cancel() -> void:
	if active:
		_apply = Callable()
		active = false
		stage = ""
		Engine.time_scale = 1.0
		Sfx.set_slow(false)
	_cd = 0.0
	_clean()


func _clean() -> void:
	_model.visible = false
	for r in _rings:
		r.n.queue_free()
	_rings.clear()
