## Close-up of the rider faces under the game's own light and materials (no gameplay).
## Usage: Godot --path godot res://tools/faces.tscn -- --out=/tmp/faces.png [--ids=V01,V04,V07] [--side] [--dump]
extends Node3D

var _frames := 0
var _out := "/tmp/faces.png"


func _ready() -> void:
	var ids := ["V01", "V04", "V07", "V05", "V09", "V03"]
	var side := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--ids="):
			ids = Array(a.substr(6).split(","))
		elif a == "--side":
			side = true
	get_window().size = Vector2i(1800, 900)
	var scene := self
	var world := World.new()
	scene.add_child(world)
	var riders := Riders.new()
	scene.add_child(riders)
	riders.setup(null, Vector3.ZERO)
	var gap := 0.62
	var x0 := 12.0
	for i in ids.size():
		riders.force_variant = ids[i]
		var r: Dictionary = riders._build("solo")
		scene.add_child(r.root)
		if OS.get_cmdline_user_args().has("--dump"):
			for mi in r.root.find_children("Rider_Head*", "MeshInstance3D", true, false):
				for si in mi.mesh.get_surface_count():
					var sm = mi.get_surface_override_material(si)
					var bm = mi.mesh.surface_get_material(si)
					print("[faces] ", ids[i], " ", bm.resource_name, " ", (sm if sm else bm).albedo_color.to_html(false), " vc=", (sm if sm else bm).vertex_color_use_as_albedo, " ", sm != null)
		# riders ride along -X in model space; turn them to face the camera (+Z), a little to the side
		r.root.position = Vector3(x0 + (i - (ids.size() - 1) / 2.0) * gap, 0, -8.0)
		r.root.rotation.y = -PI / 2 + (0.0 if side else 0.45)
	var cam := Camera3D.new()
	scene.add_child(cam)
	cam.fov = 26
	cam.position = Vector3(x0, 1.62, -8.0 + 0.4 + ids.size() * 0.55)
	cam.look_at(Vector3(x0, 1.5, -8.0))
	cam.current = true


func _process(_dt: float) -> void:
	_frames += 1
	if _frames == 40:
		get_viewport().get_texture().get_image().save_png(_out)
		print("[faces] saved ", _out)
		get_tree().quit()
