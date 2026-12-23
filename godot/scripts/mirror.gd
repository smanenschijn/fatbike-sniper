class_name Mirror
extends Node
## A planar mirror in the ground (y = 0): a second camera under the floor, at reduced size, whose picture the ice
## (ice.gdshader) and the wet paving (pbr_wet.gdshader) look up. One for the whole game: World.square decides who uses it.
## Not on the web, where every extra draw call hurts: the shaders fall back on the sky's reflection.

const GROUND_LAYER := 1 << 19     # the mirror itself, left out of its own image
const SMALL_LAYER := 1 << 3       # chairs, bikes, people on the terrace: you'd never spot them, so the mirror skips them
const SMALL := 3.6

var world: World
var camera: Camera3D
var mats: Array = []              # the ShaderMaterials that show it
var on := false

var _vp: SubViewport
var _cam: Camera3D
var _env: Environment
var _tick := 0


func setup(w: World, cam: Camera3D) -> void:
	world = w
	camera = cam


## Start mirroring in these materials ([] = stop).
func use(p_mats: Array) -> void:
	for m in mats:
		if is_instance_valid(m):
			m.set_shader_parameter("mirror", 0.0)
	mats = [] if OS.has_feature("web") else p_mats
	_set_on(not mats.is_empty())


func pause(off: bool) -> void:
	if not mats.is_empty() and off == on:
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


## Put the mirror camera where your eye would be under the ground. The shader looks the image up with this camera's own
## matrix, so it stays in place when the mirror runs at half the frame rate.
func _process(_dt: float) -> void:
	if not on:
		return
	var win := get_viewport().get_visible_rect().size
	var px := get_window().size
	var touch := Config.is_touch()
	var k := 0.36 if touch else 0.5
	var want := Vector2i(maxi(64, int(px.x * k)), maxi(64, int(px.y * k)))
	if (want - _vp.size).length() > 8:
		_vp.size = want
	_tick += 1
	if touch and _tick % 2 == 0:
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var gp := camera.global_position
	var r := camera.global_rotation
	_cam.global_position = Vector3(gp.x, -gp.y, gp.z)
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
