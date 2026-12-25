extends Node3D
## Screenshots of a square with parked riders from free cameras, to judge light and materials without playing.
## Run: Godot --path godot res://tests/look_view.tscn -- --map=donut --out=/tmp/look \
##        --views="x,y,z,tx,ty,tz;..." --riders="x,y,degrees;..."     (Blender metres; add --web / --touch for those settings)
## --map=route is the adventure's streets with the canal.


func _ready() -> void:
	var o := {"out": "/tmp/look", "map": "donut", "views": "0,-11.55,1.2,0,10,2", "riders": "", "frames": "14"}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		if kv.size() == 2:
			o[kv[0]] = kv[1]
	var route: bool = o.map == "route"
	Config.use_map("pleintje" if route else o.map)
	var w := World.new()
	add_child(w)
	if route:
		w._unload()
		w.square = w._instance("res://assets/models/route.glb", Vector3.ZERO)
		w.restyle(w.square)
		w.apply_ao(w.square)
		w.add_leaves(w.square)
		w._merge_static(w.square)
	var cam := Camera3D.new()
	cam.fov = 60.0
	add_child(cam)
	cam.current = true
	var layer := Control.new()
	add_child(layer)
	var fx := Effects.new()
	add_child(fx)
	fx.setup(cam, layer, ThemeDB.fallback_font, ThemeDB.fallback_font)
	var rd := Riders.new()
	add_child(rd)
	rd.setup(fx, w.eye)
	var mk := Market.new()
	add_child(mk)
	mk.setup(w, rd, fx)
	var mir := Mirror.new()
	add_child(mir)
	mir.setup(w, cam)
	var st := Street.new()
	add_child(st)
	st.setup(w, rd, fx, cam, mk, mir)
	seed(7)
	for s in (o.riders as String).split(";", false):
		var p := s.split_floats(",")
		var r: Node3D = rd._build("normal").root
		add_child(r)
		r.position = Config.B(p[0], p[1])
		r.rotation.y = deg_to_rad(p[2])
	var views := (o.views as String).split(";", false)
	for i in views.size():
		var v := views[i].split_floats(",")
		cam.look_at_from_position(Config.B(v[0], v[1], v[2]), Config.B(v[3], v[4], v[5]))
		for f in int(o.frames):
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s_%d.png" % [o.out, i])
	get_tree().quit()
