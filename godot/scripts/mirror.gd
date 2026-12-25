class_name Mirror
extends Node
## A planar mirror in the ground (y = 0, or the canal's water, lower): a second camera under the floor, at reduced size, whose picture the ice
## (ice.gdshader) and the wet paving (pbr_wet.gdshader) look up. One for the whole game: World.square decides who uses it.
## In the browser it steps down by itself when the computer can't keep up (_watch); without a mirror the shaders fall
## back on the sky's reflection. Phone browsers never get it.

const GROUND_LAYER := 1 << 19     # the mirror itself, left out of its own image
const SMALL_LAYER := 1 << 3       # chairs, bikes, people on the terrace: you'd never spot them, so the mirror skips them
const SMALL := 3.6

var world: World
var camera: Camera3D
var mats: Array = []              # the ShaderMaterials that show it
var on := false
var plane_y := 0.0

var _vp: SubViewport
var _cam: Camera3D
var _env: Environment
var _tick := 0
## Web: 0 = every frame, 1 = smaller and every third frame, 2 = off, and the haze too, 3 = the leaves on the trees off as well.
## Static: what this computer can do stays known when the square changes.
static var _level := 0
const MIN_FPS := 30.0
const WATCH := 3.0
var _watch_t := -6.0        # < 0: settling, don't measure yet
var _watch_n := 0


func setup(w: World, cam: Camera3D) -> void:
	world = w
	camera = cam


## Start mirroring in these materials ([] = stop), which all lie at height y.
func use(p_mats: Array, y := 0.0) -> void:
	plane_y = y
	for m in mats:
		if is_instance_valid(m):
			m.set_shader_parameter("mirror", 0.0)
	mats = [] if Config.is_web() and Config.is_touch() else p_mats
	_set_on(not mats.is_empty() and _level < 2)
	_watch_t = -6.0
	_watch_n = 0


func pause(off: bool) -> void:
	if not mats.is_empty() and off == on and _level < 2:
		_set_on(not off)


func _set_on(v: bool) -> void:
	on = v
	if v and _vp == null:
		_build()
	if _vp:
		_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if v else SubViewport.UPDATE_DISABLED
	for m in mats:
		m.set_shader_parameter("mirror", 1.0 if v else 0.0)
		if v:
			m.set_shader_parameter("refl_tex", _vp.get_texture())


static func skip_small(root: Node, but: Node = null) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi != but and mi.mesh and (mi.global_transform * mi.mesh.get_aabb()).size.length() < SMALL:
			mi.layers = SMALL_LAYER
			if mi.visibility_range_end == 0.0:
				mi.visibility_range_end = 70.0


func _build() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(640, 360)
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	_vp.mesh_lod_threshold = 5.0
	_vp.positional_shadow_atlas_size = 0
	add_child(_vp)
	_cam = Camera3D.new()
	_cam.cull_mask = 0xFFFFF & ~(GROUND_LAYER | SMALL_LAYER)
	_cam.rotation_order = EULER_ORDER_YXZ
	_cam.near = 1.2
	_cam.far = 260.0
	_vp.add_child(_cam)
	_env = world.env.duplicate()
	_env.glow_enabled = false
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_env.adjustment_enabled = false
	_cam.environment = _env


## The browser: too slow for WATCH seconds on end? One step down, then look again.
func _watch(dt: float) -> void:
	if dt > 0.25:   # loading, or the tab was in the background
		_watch_t = -1.0
		_watch_n = 0
		return
	_watch_t += dt
	if _watch_t < 0.0:
		return
	_watch_n += 1
	if _watch_t < WATCH:
		return
	var fps := _watch_n / _watch_t
	_watch_t = -1.5
	_watch_n = 0
	if fps >= MIN_FPS:
		return
	_level = 2 if mats.is_empty() and _level < 2 else _level + 1
	print("[web] %d fps: effects down to level %d" % [fps, _level])
	if _level >= 2:
		_set_on(false)
		get_tree().set_group(World.HAZE, "visible", false)
	if _level == 3:
		get_tree().set_group(World.LEAVES, "visible", false)


static func haze_ok() -> bool:
	return _level < 2


static func leaves_ok() -> bool:
	return _level < 3


## Put the mirror camera where your eye would be under the ground. The shader looks the image up with this camera's own
## matrix, so it stays in place when the mirror runs at half the frame rate.
func _process(dt: float) -> void:
	if Config.is_web() and not Config.is_touch() and _level < 3:
		_watch(dt)
	if not on:
		return
	var win := get_viewport().get_visible_rect().size
	var px := get_window().size
	var touch := Config.is_touch()
	var k := 0.36 if touch or _level == 1 else 0.5
	var want := Vector2i(maxi(64, int(px.x * k)), maxi(64, int(px.y * k)))
	if (want - _vp.size).length() > 8:
		_vp.size = want
	_tick += 1
	if touch and _tick % 2 == 0 or _level == 1 and _tick % 3 != 0:
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var gp := camera.global_position
	var r := camera.global_rotation
	_cam.global_position = Vector3(gp.x, 2.0 * plane_y - gp.y, gp.z)
	_cam.rotation = Vector3(-r.x, r.y, -r.z)
	_cam.fov = minf(camera.fov * 1.08, 120.0)
	_env.background_energy_multiplier = world.env.background_energy_multiplier
	_env.ambient_light_energy = world.env.ambient_light_energy
	_env.ambient_light_color = world.env.ambient_light_color
	_env.ambient_light_sky_contribution = world.env.ambient_light_sky_contribution
	_env.fog_light_color = world.env.fog_light_color
	_env.fog_density = world.env.fog_density
	var proj := Projection.create_perspective(_cam.fov, win.x / maxf(1.0, win.y), _cam.near, _cam.far)
	var m := proj * Projection(_cam.global_transform.affine_inverse())
	for mat in mats:
		mat.set_shader_parameter("refl_vp", m)
