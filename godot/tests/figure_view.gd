extends Node3D
## Close-ups of every rider (whole and head) of every weapon in your hands, or of La Stoeris.
## Run: Godot --path godot res://tests/figure_view.tscn -- --out=/tmp/fig_ --what=riders|heads|weapons|stoeris [--only=V01,V04] [--turn=-50]

var _out := "/tmp/fig_"


func _ready() -> void:
	var what := "riders"
	var turn := -50.0   # 0: from the side, -90: from the front, 90: from behind
	var ids: Array = range(1, 13).map(func(i): return "V%02d" % i)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--what="):
			what = a.substr(7)
		elif a.begins_with("--turn="):
			turn = float(a.substr(7))
		elif a.begins_with("--only="):
			ids = Array(a.substr(7).split(","))
	Config.use_map("donut")
	var w := World.new()
	add_child(w)
	w.square.visible = false
	w.haze.visible = false
	w.ijsje.visible = false
	w.env.background_mode = Environment.BG_COLOR   # an even grey studio
	w.env.background_color = Color("6f7680")
	w.sun.light_energy *= 0.7
	w.env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	w.env.ambient_light_color = Color("aab4cc")
	if "--noshadow" in OS.get_cmdline_user_args():
		w.sun.shadow_enabled = false
	var g := MeshInstance3D.new()
	g.mesh = PlaneMesh.new()
	(g.mesh as PlaneMesh).size = Vector2(80, 80)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color("5c5a58")
	g.material_override = gm
	add_child(g)
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	if what == "weapons":
		cam.look_at_from_position(Vector3(0, 1.6, 0), Vector3(3, 1.4, -8))
		var wp := Weapons.new()
		add_child(wp)
		wp.setup(cam)
		for i in wp.list.size():
			for k in wp.list.size():
				wp.list[k].holder.visible = k == i
			cam.fov = 60.0
			await _snap("w%d" % (i + 1))
	elif what == "stoeris":
		var rd := Riders.new()
		add_child(rd)
		rd.setup(null, w.eye)
		var ls := LaStoeris.new()
		add_child(ls)
		ls.setup(null, rd, null, w.eye)
		ls.set_process(false)
		ls.root.visible = true
		for v in [["front", turn, 1.0], ["side", 0.0, 1.0], ["back", 70.0, 1.0], ["face", turn, 0.42]]:
			ls.root.rotation.y = deg_to_rad(v[1])
			cam.fov = 28.0
			var at: Vector3 = ls.root.to_global(Vector3(-0.2, 1.55, 0) if v[2] == 1.0 else Vector3(0, 2.35, 0))
			cam.look_at_from_position(at + Vector3(0, 0.5, 9.5) * v[2], at)
			await _snap("ls_" + v[0])
	else:
		var rd := Riders.new()
		add_child(rd)
		rd.setup(null, w.eye)
		seed(3)
		for id in ids:
			rd.force_variant = id
			var n: Node3D = rd._build("normal").root
			add_child(n)
			n.rotation.y = deg_to_rad(turn)
			if what == "heads":
				cam.fov = 26.0
				cam.look_at_from_position(n.to_global(Vector3(-0.5, 1.5, 0)) + Vector3(0, 0.15, 2.3), n.to_global(Vector3(-0.5, 1.45, 0)))
			else:
				cam.fov = 28.0
				cam.look_at_from_position(Vector3(0, 1.4, 5.2), Vector3(0, 0.95, 0))
			await _snap(id)
			n.queue_free()
	get_tree().quit()


func _snap(n: String) -> void:
	for i in 5:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(_out + n + ".png")
