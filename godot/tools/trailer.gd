extends Node3D
## The film trailer's director: runs the real game (scenes/main.tscn), but with film cameras, scripted fatbikers and
## slow motion. One run records one shot; scripts/promo/make_trailer.py cuts them together.
##   Godot --path godot --write-movie <dir>/f.png --fixed-fps 30 res://tools/trailer.tscn -- --shot=<name> --map=<square>
##   ... -- --shot=<name> --map=<square> --stills=<dir> --snap=0.2,0.8      (a few frames, to set up a shot)
## Shot time `t` runs in screen seconds and starts at 0 after `pre` seconds of run-up (cut off afterwards: the log
## says "[trailer] first=<frame>").
## Positions are Blender [x, y, height], like everywhere in Config: y points away from your seat.

const FPS := 30.0

var main: Node3D
var game: Game
var riders: Riders
var cam: Camera3D
var world: World
var shot := ""
var frame := 0
var t := 0.0
var pre := 1.5
var dur := 2.0
var stills := ""
var at := []
var started := false
var fps_view := false     # the player's own eyes and gun instead of a film camera
var scope := false
var actors: Array = []
var events: Array = []    # [t, Callable]
var view: Callable        # t -> [from, look at, fov, roll]
var slow: Callable        # t -> speed of the world
var aim: Callable         # t -> point the player aims at
var extra := {}


static func P(x: float, y: float, h := 0.0) -> Vector3:
	return Config.B(x, y, h)


func _ready() -> void:
	process_priority = 100   # after Main: the last word about the camera
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--stills="):
			stills = a.substr(9)
		elif a.begins_with("--snap="):
			at = Array(a.substr(7).split(",")).map(func(s): return float(s))
	seed(hash(shot))
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)


func _begin() -> void:
	started = true
	main.settings.boss = false
	main.start_game()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game = main.game
	riders = main.riders
	world = main.world
	cam = main.camera
	game.state = "playing"
	riders.peaceful = true
	main.hud.message("", 0.01)
	main.hud.visible = false
	main.hud.popups.modulate.a = 0.0
	for c in main.hud.game_ui.get_children():   # in the scope shot: only the scope
		if c != main.hud._scope:
			(c as CanvasItem).modulate.a = 0.0
	if main._fps_label:
		main._fps_label.visible = false
	for w in main.weapons.list:
		w.cooldown = 0.0
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), true)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("SFX"), true)
	if shot.begins_with("scout"):
		_scout()
	else:
		call("_shot_" + shot)


func _process(_delta: float) -> void:
	frame += 1
	if frame == 3:
		_begin()
	if not started:
		return
	t = (frame - 4) / FPS - pre
	game.time = 50.0
	game.next_refill = INF
	game.hearts = 3
	riders.spawn_timer = 99.0
	for r in riders.list:
		r.shout_timer = 9.0
		r.knife_cooldown = 9.0
	game._coaster_t = 99.0
	var live := t >= -0.5 / FPS
	if live and not extra.has("live"):
		extra.live = true
		AudioServer.set_bus_mute(AudioServer.get_bus_index("SFX"), false)
		print("[trailer] first=%d" % frame)
	if not game.bullet_cam.active:
		Engine.time_scale = float(slow.call(t)) if slow.is_valid() else 1.0
	for i in range(events.size() - 1, -1, -1):
		if t >= events[i][0]:
			var f: Callable = events[i][1]
			events.remove_at(i)
			f.call()
	if aim.is_valid():
		var d: Vector3 = ((aim.call(t) as Vector3) - world.eye).normalized()
		main.inp.yaw = atan2(-d.x, -d.z)
		main.inp.pitch = asin(d.y)
	main.inp.aim_held = scope
	if not fps_view:
		main.weapons.root.visible = false
	if view.is_valid() and not game.bullet_cam.active:
		var v: Array = view.call(t)
		var from: Vector3 = v[0]
		var shake: float = main.effects.shake
		cam.global_transform = Transform3D(Basis(), from).looking_at(v[1], Vector3.UP)
		cam.rotate_object_local(Vector3.BACK, deg_to_rad(v[3] if v.size() > 3 else 0.0) + randf_range(-1, 1) * shake * 0.012)
		cam.rotate_object_local(Vector3.RIGHT, randf_range(-1, 1) * shake * 0.012)
		cam.rotate_object_local(Vector3.UP, randf_range(-1, 1) * shake * 0.012)
		cam.fov = v[2]
	if extra.has("tick"):
		extra.tick.call(t)
	var soon: bool = live and stills == ""
	for s in at:
		if absf(s - t) < 0.1:
			soon = true
	RenderingServer.render_loop_enabled = soon   # the run-up doesn't need drawing (software rendering is slow)
	if stills != "":
		for s in at.duplicate():
			if t >= s - 0.5 / FPS:
				at.erase(s)
				_snap("%s/%s_%s_%03d.png" % [stills, shot, Config.map_id, int(round(s * 100))])
		if at.is_empty():
			extra.quit = extra.get("quit", 0) + 1
			if extra.quit > 2:
				get_tree().quit()
	elif t >= dur + 0.05:
		get_tree().quit()


func _snap(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)


# ------------------------------------------------------------ the toolbox

## A fatbiker on a path of [x, y] points, `head` metres along it when the run-up starts.
func ride(pts: Array, speed: float, variant := "", type := "normal", head := 0.0, hops := []) -> Dictionary:
	riders.force_variant = variant
	var r := riders.spawn_path(type, pts.map(func(p): return P(p[0], p[1])), 1.0, 0.0, hops)
	riders.force_variant = ""
	r.speed = speed
	r.dist = head
	actors.append(r)
	return r


func off(r: Dictionary, dir: Vector3, power := 8.0, boom := false) -> void:
	if r.alive:
		Sfx.hit(true)
		main.effects._spawn("puff", Color("fff3d0", 0.5), 0.12, at_head(r), Vector3(0, 0.6, 0), 0.12, 1.5)   # short: in slow motion a puff hangs around
		riders.knock_off(r, dir, power, boom)


func at_head(r: Dictionary) -> Vector3:
	return (r.model as Node3D).global_transform * Vector3(0.05, 1.6, 0)


func boom(p: Vector3) -> void:
	game._explode(p, {"w": main.weapons.list[3]})


static func ez(k: float) -> float:
	k = clampf(k, 0.0, 1.0)
	return k * k * (3.0 - 2.0 * k)


# ------------------------------------------------------------ the shots, in order

## 't Pleintje: your ice cream, a sunny square. A bell in the distance.
func _shot_ijsje() -> void:
	dur = 3.0
	ride([[34, -4.5], [2, -4.5], [-30, -4.5]], 7.0, "V01", "normal", 0.0)
	view = func(x: float):
		var k := x / dur
		return [P(0.12 - 0.1 * k, -11.95 + 0.35 * k, 1.02), P(-0.02, 0, 1.75), 46.0]


## A fat tyre, very close.
func _shot_wiel() -> void:
	dur = 1.6
	for i in 3:
		ride([[-20, -4.4 + i * 0.9], [0, -4.4 + i * 0.9], [22, -4.4 + i * 0.9]], 8.0, ["V01", "V06", "V11"][i], "normal", 7.6 - i * 2.4)
	slow = func(_x: float): return 0.65
	view = func(x: float):
		main.effects.shake = 0.35
		return [P(0.6, -5.5, 0.26), P(-3.4 + x * 1.2, -4.2, 0.55), 58.0, -4.0]


## The whole gang through a long lens, against the light.
func _shot_bende() -> void:
	dur = 1.8
	var vs := ["V01", "V03", "V08", "V09", "V04", "V11", "V05", "V02"]
	for i in 8:
		var y := -6.9 + (i % 4) * 1.55 + (0.7 if i > 3 else 0.0)
		ride([[-34, y], [-10, y], [24, y]], 7.4, vs[i], "wheelie" if i == 2 else "normal", 14.0 - (i / 4) * 3.0 - (i % 3) * 0.6)
	slow = func(_x: float): return 0.55
	view = func(x: float):
		return [P(17.5 - x * 0.4, -4.9, 1.05), P(-14, -4.7, 1.3), 7.0]


## Through your own eyes: the sniper comes up, the scope closes in, bang, and along with the bullet.
func _shot_sniper() -> void:
	dur = 4.4
	pre = 2.0
	fps_view = true
	main.hud.visible = true
	main.hud._scope.pivot_offset = main.hud._scope.size / 2.0
	main.hud._scope.scale = Vector2.ONE * 1.35
	main.weapons.select(2, true)
	var r := ride([[19, 9.5], [8, 9.8], [-16, 9.8]], 3.2, "V01")
	ride([[15, 12], [4, 12.4], [-20, 12]], 3.0, "V09")
	aim = func(x: float):
		if not r.alive:
			return extra.get("last", at_head(r))
		extra.last = at_head(r) + Vector3(sin(x * 2.1) * 0.05, sin(x * 3.3) * 0.04, 0)
		return P(-3, 2, 1.0).lerp(extra.last, ez((x + 0.3) / 0.8))
	events = [
		[0.55, func(): scope = true],
		[1.6, func():
			Sfx.shot("sniper")
			main.weapons.kick = 1.0
			main.effects.add_shake(0.5)
			game.fire_hitscan(main.weapons.list[2], world.eye, [(at_head(r) - world.eye).normalized()], null)
			scope = false],
	]


## He takes off.
func _shot_salto() -> void:
	dur = 1.5
	var r := ride([[-16, -1.6], [0, -1.6], [16, -1.6]], 7.5, "V02", "normal", 5.4)
	events = [[0.12, func(): off(r, P(0.5, -1.0).normalized(), 5.0)]]
	slow = func(x: float): return 1.0 if x < 0.12 else 0.3
	view = func(x: float):
		return [P(4.2, -7.4, 0.35), P(1.4 + x * 1.3, -2.4, 1.6 + ez(x / 0.9) * 1.6), 52.0, 5.0]


## 't Pleintje: shotgun, from the hip.
func _shot_plein_shotgun() -> void:
	dur = 1.6
	fps_view = true
	main.weapons.select(1, true)
	var a := ride([[-20, -7.4], [0, -7.2], [20, -7.4]], 8.5, "V08", "duo", 5.0)
	var b := ride([[20, -6.2], [0, -6.0], [-20, -6.2]], 8.5, "V03", "normal", 2.6)
	aim = func(x: float): return P(lerpf(-1.8, 0.4, ez(x / 0.5)), -6.6, 1.2)
	events = [
		[0.42, func(): main.inp.fire_pressed = true],
		[0.46, func():
			off(a, P(0.2, 1).normalized(), 9.0)
			off(b, P(-0.2, 1).normalized(), 9.0)],
	]
	slow = func(x: float): return 1.0 if x < 0.5 else 0.42


## 't Pleintje: next to him, until he's gone.
func _shot_plein_langs() -> void:
	dur = 1.6
	var r := ride([[-19, -2.4], [-8, -2.8], [8, -2.8], [19, -2.4]], 9.0, "V10", "normal", 0.0)
	events = [[0.5, func(): off(r, P(-0.55, 1.0).normalized(), 7.0)]]
	slow = func(x: float): return 1.0 if x < 0.5 else 0.35
	view = func(x: float):
		var px: float = extra.get("px", 0.0)
		if r.alive:
			px = (r.root as Node3D).position.x
			extra.px = px
			extra.t0 = x
		else:
			px += 3.0 * (1.0 - exp(-(x - extra.t0) * 1.6))
		return [P(px + 2.3, -6.3, 0.55), P(px + 0.2, -2.8, 1.25 + (0.0 if r.alive else ez((x - extra.t0) / 0.8) * 0.9)), 50.0, -3.0]


## Donutplein: along the market stalls at full speed.
func _shot_donut_markt() -> void:
	dur = 1.6
	var r := ride([[5.2, 30], [5.4, 14], [5.0, 0], [4.5, -8]], 10.5, "V05", "normal", 0.0)
	var q := ride([[6.3, 34], [6.5, 14], [6.1, 0], [5.6, -8]], 10.5, "V04", "normal", 1.3)
	events = [[0.5, func(): off(r, P(1.0, 0.25).normalized(), 7.0)], [0.72, func(): off(q, P(0.9, 0.5).normalized(), 7.0)]]
	slow = func(x: float): return 1.0 if x < 0.5 else 0.42
	view = func(x: float):
		if r.alive:
			extra.y = -(r.root as Node3D).position.z
			extra.t0 = x
		var y: float = extra.y - (0.0 if r.alive else 3.0 * (1.0 - exp(-(x - extra.t0) * 1.6)))
		return [P(0.9, y - 1.9, 0.6), P(5.3, y + 0.3, 1.3), 54.0, 3.0]


## Donutplein: a rocket into the fruit and cheese.
func _shot_donut_boem() -> void:
	dur = 1.6
	var rs := []
	for i in 4:
		rs.append(ride([[4.2 + i * 0.7, 26], [4.4 + i * 0.7, 10], [3.0 + i * 0.7, -6]], 7.5, ["V11", "V09", "V01", "V12"][i], "normal", 6.4 - i * 1.4))
	events = [[0.3, func():
		boom(P(6.6, 7.0, 0.4))
		for r in rs:
			off(r, P(-0.8, -0.9).normalized(), 9.0, true)]]
	slow = func(x: float): return 1.0 if x < 0.42 else 0.34
	view = func(x: float): return [P(1.6 - x * 0.3, 0.6, 0.45), P(4.9, 7.4, 2.3), 60.0, 4.0]


## Wollahbi: over the turnstiles without a ticket.
func _shot_wollahbi_sprong() -> void:
	dur = 1.8
	var rs := []
	for i in 2:
		var x := -8.2 - i * 4.4
		rs.append(ride([[x, 34], [x, 27], [x, 14.5], [x + 3, 0]], 9.0, ["V06", "V03"][i], "normal", -1.0 - i * 2.2 + 1.2, [[P(x, 23.5), P(x, 15.0), 2.1]]))
	events = [[0.36, func(): off(rs[0], P(0.5, -0.5).normalized(), 2.5)], [0.6, func(): off(rs[1], P(0.6, -0.4).normalized(), 4.0)]]
	slow = func(x: float): return 1.0 if x < 0.4 else 0.4
	view = func(x: float): return [P(-5.6, 11.2 - x * 0.3, 0.4), P(-8.3, 19, 3.3 + x * 0.8), 62.0, -4.0]


## Wollahbi: upside down in De Gillende Gozer.
func _shot_wollahbi_looping() -> void:
	dur = 1.6
	var c: Coaster = world.coaster()
	var top := 0.0
	var best := INF
	for i in int(c.length):
		var u := c.curve.sample_baked_up_vector(float(i), true).y
		if u < best:
			best = u
			top = float(i)
	var start := fposmod(top - 34.0, c.length)
	c.head = fposmod(top + c.length * 0.5, c.length)
	var r := riders.spawn_rails("normal", c.path_points(start, c.length - 10.0), func(_d): return 17.0)
	r.dist = 34.0 - 17.0 * (pre + 0.35)
	var tp := c.to_global(c.curve.sample_baked(top, true))
	var fw := (c.curve.sample_baked(top + 1.0, true) - c.curve.sample_baked(top - 1.0, true)).normalized()
	var side := fw.cross(Vector3.UP).normalized()
	print("[trailer] loop top ", tp, " side ", side)
	extra.tick = func(x: float):
		if x > 0.4 and r.alive:
			off(r, side * 0.7 + Vector3.UP * 0.2, 6.0)
	slow = func(x: float): return 1.0 if x < 0.4 else 0.6
	var body: Node3D = r.model.find_child("Rider", false, false)
	extra.look = tp + Vector3(0, -2.6, 0)
	view = func(x: float):
		if not r.alive and is_instance_valid(body):   # follow him down
			extra.look = (extra.look as Vector3).lerp(body.global_position, 0.12)
		return [tp + side * 11.0 + Vector3(0, -6.5, 0) - fw * (3.0 - x), extra.look, 56.0, 5.0]


## Oude Markt: fairy lights at dusk.
func _shot_markt_boem() -> void:
	dur = 1.8
	var rs := []
	for i in 5:
		var x := 4.9 + i * 1.05
		rs.append(ride([[x + 0.6, 40], [x + 0.3, 22], [x, 8], [x - 0.6, -8]], 8.0, ["V02", "V08", "V07", "V04", "V11"][i], "normal", 17.5 - (i % 2) * 2.2))
	events = [[0.62, func():
		boom(P(7.2, 10.0, 0.4))
		for r in rs:
			off(r, (P((r.root as Node3D).position.x - 7.0, -1.6)).normalized(), 9.0, true)]]
	slow = func(x: float): return 0.8 if x < 0.7 else 0.32
	view = func(x: float): return [P(6.6, -1.6 + x * 0.3, 0.38), P(6.9, 14, 3.0), 50.0]


## Oude Markt: the IJSMACHINE.
func _shot_markt_ijs() -> void:
	dur = 1.6
	fps_view = true
	main.weapons.select(4, true)
	var rs := []
	for i in 3:
		rs.append(ride([[-16, -5.6 + i], [0, -5.8 + i * 0.8], [18, -5.6 + i]], 7.0, ["V12", "V09", "V01"][i], "normal", 5.0 - i * 2.4))
	extra.tick = func(x: float): main.inp.fire_down = x > -0.7
	aim = func(x: float):
		for r in rs:
			if r.alive:
				extra.a = (extra.get("a", at_head(r)) as Vector3).lerp(at_head(r) - Vector3(0, 0.4, 0), 0.3)
				break
		return extra.get("a", P(0, 0, 1))
	events = [[0.35, func(): off(rs[0], P(0.3, 1).normalized(), 7.0)], [0.75, func(): off(rs[1], P(0.2, 1).normalized(), 7.0)], [1.15, func(): off(rs[2], P(0.1, 1).normalized(), 7.0)]]


## Elfbiketocht: over the snow bump, under the northern lights.
func _shot_winter_sprong() -> void:
	dur = 1.8
	var r := ride([[-34, 2.5], [-19.5, 2.4], [-11.5, 2.4], [4, 2.0]], 9.0, "V08", "normal", 0.0, [[P(-19.5, 2.4), P(-10.5, 2.4), 2.1]])
	r.dist = 18.8 - 9.0 * (pre + 0.6)
	events = [[0.62, func(): off(r, P(0.5, -0.7).normalized(), 4.0)]]
	slow = func(x: float): return 1.0 if x < 0.4 else 0.36
	view = func(x: float): return [P(-11.0 + x * 0.3, -1.7, 0.35), P(-13.6 + x * 1.6, 2.6, 2.7), 60.0, -4.0]


## Elfbiketocht: bowling.
func _shot_winter_kegelen() -> void:
	dur = 1.8
	var rs := []
	for i in 5:
		rs.append(ride([[-22, -3.9], [-2, -4.0 + (i % 2) * 0.7], [22, -3.6]], 4.5, ["V01", "V09", "V03", "V11", "V05"][i], "normal", 5.0 + i * 1.7))
	var b := ride([[-40, -3.8], [-2, -3.7], [22, -3.7]], 15.0, "V10", "normal", 0.0)
	b.dist = 28.0 - 15.0 * (pre + 0.1)
	events = [[0.12, func(): off(b, P(1, 0.1).normalized(), 7.0)]]
	for i in 5:
		events.append([0.34 + i * 0.13, func(): off(rs[i], P(1, 0.9 if i % 2 else -0.7).normalized(), 5.5)])
	slow = func(x: float): return 1.0 if x < 0.3 else 0.5
	view = func(x: float): return [P(4.6, -6.4, 0.45), P(-2.5 + x * 1.5, -3.7, 1.55), 56.0, 3.0]


## The big one, with the title on top of it, and fade to black.
func _shot_finale() -> void:
	dur = 3.4
	pre = 2.2
	var rs := []
	for i in 9:
		var left := i % 2 == 0
		var y := -4.6 + (i % 3) * 1.5
		var s := -1.0 if left else 1.0
		rs.append(ride([[s * 26, y], [0, y], [-s * 26, y]], 7.0, ["V01", "V09", "V03", "V11", "V05", "V08", "V02", "V12", "V04"][i], "normal", 26.0 - 7.0 * (pre + 0.25) - 0.8 - (i / 2) * 1.35))
	events = [[0.25, func():
		boom(P(0, -2.6, 0.4))
		main.effects.explosion(P(-3.5, -1.0, 0.4))
		main.effects.explosion(P(3.5, -1.0, 0.4))
		for r in rs:
			var p: Vector3 = (r.root as Node3D).position
			off(r, (P(p.x * 0.5, -0.8)).normalized(), 7.5, true)]]
	slow = func(x: float): return 1.0 if x < 0.36 else maxf(0.12, 0.3 - x * 0.06)
	view = func(x: float): return [P(0, -10.6 + x * 0.25, 0.45), P(0, -2, 2.7), 62.0]


## After the black: him. Night, fog, a red glow behind him, and he looks at you.
func _shot_tron() -> void:
	dur = 3.4
	pre = 1.0
	var b: Fatbiketron = game.bosses.fatbiketron
	b.reset()
	b.model.visible = true
	var spot := P(0, 7.5)
	b.model.position = spot
	b.model.rotation.y = -PI / 2
	b.player_eye = P(0, -6, 1.0)
	var red := SpotLight3D.new()
	red.light_color = Color(1.0, 0.12, 0.06)
	red.spot_range = 60.0
	red.spot_angle = 55.0
	red.shadow_enabled = true
	add_child(red)
	red.look_at_from_position(P(-3.0, 17, 9), P(0, 5, 6), Vector3.UP)
	var rim := SpotLight3D.new()
	rim.light_color = Color(0.45, 0.6, 1.0)
	rim.spot_range = 50.0
	rim.spot_angle = 50.0
	add_child(rim)
	rim.look_at_from_position(P(9, 10, 12), P(0, 7, 7), Vector3.UP)
	var face := OmniLight3D.new()
	face.light_color = Color(1.0, 0.25, 0.12)
	face.omni_range = 9.0
	add_child(face)
	var eyes := func(x: float):
		if x < 0.35:
			return 0.0
		if x < 0.6:
			return 3.0 * float(int(x * 24.0) % 2)   # they flicker on
		return 3.0 + 4.0 * ez((x - 1.6) / 0.3)
	extra.tick = func(x: float):
		var dt := 1.0 / FPS
		# every frame: a new round fades the daylight in
		world.env.background_energy_multiplier = 0.05
		world.env.ambient_light_energy = 0.12
		world.env.fog_light_color = Color(0.3, 0.03, 0.03)
		world.env.fog_sky_affect = 0.75
		world.env.fog_density = 0.02
		world.env.glow_intensity = 1.0
		world.sun.light_energy = 0.0
		world.haze.visible = false   # no sun, no sunbeams
		b._t += dt
		b.state = "fight"
		b._smoke_t = 1.0
		var k := ez((x - 0.7) / 0.7)
		b.model.position = spot.lerp(P(0, 5.6), k)
		b._lift.L = sin(clampf((x - 0.7) / 0.75, 0.0, 1.0) * PI) * 0.9
		b._kneel = 0.35 * ez((x - 1.5) / 0.5)
		if x > 1.65:
			b._jaw_kick = 1.6
		b._pose(dt)
		b._eye_glow(eyes.call(x))
		var up := ez((x - 0.3) / 0.6)
		red.light_energy = 42.0 * up
		rim.light_energy = 9.0 * up
		face.light_energy = 0.8 * float(eyes.call(x))
		face.global_position = b._head_pos() + P(0, -2.6, -0.4)
		if x > 0.2 and randf() < 0.5:
			main.effects.puff(P(randf_range(-6, 6), randf_range(9, 13), 0.4), Color(0.3, 0.06, 0.06, 0.5), 1, 3.0)
	events = [[1.45, func():
		main.effects.add_shake(1.0)
		Sfx.stomp(1.0)
		main.effects.puff(P(0, 5, 0.2), Color(0.4, 0.2, 0.18), 8, 1.6)],
		[1.75, func():
			main.effects.add_shake(1.3)
			Sfx.roar()]]
	view = func(x: float):
		var h: Vector3 = b._head_pos()
		var k := ez((x - 1.5) / 0.35)
		return [P(0.8 - x * 0.1, -5.4, 0.7).lerp(P(0.9, -0.6, 4.6), k), P(0, 6, 5.6).lerp(h + Vector3(0, -0.3, 0), k), lerpf(66.0, 46.0, k) - x, -2.0]


# ------------------------------------------------------------ setting up: stand still and look round

const SCOUTS := [[[0, -4, 7], [0, 12, 2], 65], [[-14, -2, 1.2], [6, 14, 3], 60], [[14, -2, 1.2], [-6, 14, 3], 60], [[0, 16, 1.2], [0, -4, 1.5], 60],
	[[0, 2, 24], [0, 8, 0], 75], [[0, 0, 0.7], [0, 20, 3], 50]]


func _scout() -> void:
	pre = 0.7
	at = range(SCOUTS.size()).map(func(i): return 0.3 + i * 0.3)
	view = func(x: float):
		var s: Array = SCOUTS[clampi(int((x - 0.15) / 0.3), 0, SCOUTS.size() - 1)]
		return [P(s[0][0], s[0][1], s[0][2]), P(s[1][0], s[1][1], s[1][2]), s[2]]
