class_name Haze
extends MultiMeshInstance3D
## Sun shafts and banks of mist round the squares (haze.gdshader), all in one draw call. A shaft only stands where the
## sun really comes past a roof or a tree: lit itself, with shade right next to it.

const PER_MAP := 14
const MISTS := 9
const REACH := 26.0

var world: World
var _mat: ShaderMaterial
var _todo: Array = []     # centres of the squares that still need their shafts
var _wait := 0
var _t := 0.0
var shafts := 0.0
var mists := 0.0
var light := 1.0          # goes down when evening falls (World.set_dusk)


func _init() -> void:
	name = "Haze"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers = Mirror.SMALL_LAYER
	custom_aabb = AABB(Vector3(-900, -100, -900), Vector3(1800, 200, 1800))
	add_to_group(World.HAZE)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://scripts/haze.gdshader")
	_mat.set_shader_parameter("grit_tex", Look.grit())
	material_override = _mat


func mood(d: Dictionary) -> void:
	shafts = d.shafts
	mists = d.mist
	_mat.set_shader_parameter("mist_amount", mists)


## New squares: find the places once the physics server knows their walls.
func place(centres: Array) -> void:
	multimesh = null
	visible = Mirror.haze_ok()
	_todo = centres
	_wait = 3


func _physics_process(_dt: float) -> void:
	if _todo.is_empty():
		return
	_wait -= 1
	if _wait > 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var few := Config.is_touch() or Config.is_web()
	var want := PER_MAP / 2 if few else PER_MAP
	var found: Array = []
	var to_sun: Vector3 = world.sun.global_basis.z
	for c in _todo:
		var got := 0
		for i in 160:
			if got >= want:
				break
			var at: Vector3 = c + Vector3(rng.randf_range(-REACH, REACH), 0.0, rng.randf_range(-REACH, REACH))
			if at.distance_to(world.home_seat) < 7.0 or not _lit(at, to_sun):
				continue
			var a := rng.randf() * TAU
			var by := Vector3(cos(a), 0, sin(a)) * 2.6
			if _lit(at + by, to_sun) and _lit(at - by, to_sun):
				continue
			found.append([at, Color(0.0, rng.randf(), rng.randf_range(1.4, 3.4), rng.randf_range(14.0, 24.0))])
			got += 1
		for i in (MISTS / 2 if few else MISTS):
			var a := (i + rng.randf()) / float(MISTS) * TAU
			found.append([c + Vector3(cos(a), 0, sin(a)) * rng.randf_range(16.0, 24.0) + Vector3(0, -0.1, 0),
				Color(1.0, rng.randf(), rng.randf_range(16.0, 26.0), rng.randf_range(2.2, 4.0))])
	_todo = []
	var q := QuadMesh.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = found.size()
	for i in found.size():
		mm.set_instance_transform(i, Transform3D(Basis(), found[i][0]))
		mm.set_instance_custom_data(i, found[i][1])
	multimesh = mm


func _lit(at: Vector3, to_sun: Vector3) -> bool:
	return world.raycast(at + Vector3(0, 0.4, 0), to_sun, 90.0).is_empty()


func _process(dt: float) -> void:
	_t += dt
	_mat.set_shader_parameter("t", _t)
	_mat.set_shader_parameter("shafts", shafts * light)
	_mat.set_shader_parameter("mist", world.env.fog_light_color)
