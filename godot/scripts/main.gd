extends Node3D
## Boot, input, screens and the main loop. Port of src/main.js + src/input.js.

class InputState:
	var yaw = 0.0
	var pitch = -0.05
	var sens_scale = 1.0
	var fire_down = false
	var fire_pressed = false
	var aim_held = false
	var zoom_toggle = false
	var keys_pressed = {}
	var keys_down = {}
	var wheel = 0
	var pending_aim = null  # screen position for the next shot (touch taps)

	var zoom_held: bool:
		get:
			return aim_held or zoom_toggle or keys_down.has(KEY_SHIFT)

	func aim_direction(cam: Camera3D) -> Vector3:
		if pending_aim != null:
			return cam.project_ray_normal(pending_aim)
		return -cam.global_basis.z

	func end_frame() -> void:
		fire_pressed = false
		keys_pressed.clear()
		wheel = 0
		pending_aim = null

const HS_FILE := "user://highscores.cfg"
const SETTINGS_FILE := "user://settings.cfg"

var world: World
var effects: Effects
var riders: Riders
var weapons: Weapons
var hud: Hud
var game: Game
var camera: Camera3D
var inp := InputState.new()
var mode := "title"  # title | playing | paused | ended
var settings := {"round_time": 60, "level": "normal", "boss": true, "map": "pleintje"}
var adventure := false   # the last started mode ("OPNIEUW" replays it)
var touch := false
var demo_t := 0.0
var last_score := {}
var _fingers := {}   # touch index -> {pos, start, t, role, moved}
var _auto := {}
var _post: ColorRect
var _post_mat: ShaderMaterial
var _bt_was := false
var _wave := -1.0
var _post_t := 0.0
var _overlay := false    # co-op: the pause menu is up while the game goes on
var _was_host := false
var _map_t := 0.0        # co-op lobby: load the host's square once they stop browsing


func _ready() -> void:
	touch = Config.is_touch()
	_load_settings()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			settings.map = a.substr(6)
	Config.use_map(settings.map)
	world = World.new()
	add_child(world)
	camera = Camera3D.new()
	camera.fov = Config.FOV
	camera.near = 0.02
	camera.far = 1500.0
	camera.rotation_order = EULER_ORDER_YXZ
	add_child(camera)
	camera.position = world.eye
	camera.current = true
	# Web: the browser hands us a canvas at the screen's full pixel density (a retina laptop: ~5 megapixels).
	# Render the 3D world at no more than WEB_3D_PIXELS so the GPU keeps up; the HUD stays sharp.
	if Config.is_web():
		get_viewport().size_changed.connect(_fit_3d_resolution)
		_fit_3d_resolution()

	# bullet-time post-process: a full-screen shader between the 3D view and the HUD
	var post_layer = CanvasLayer.new()
	post_layer.layer = 0
	add_child(post_layer)
	_post = ColorRect.new()
	_post.set_anchors_preset(Control.PRESET_FULL_RECT)
	_post.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_post_mat = ShaderMaterial.new()
	_post_mat.shader = load("res://scripts/bullet_time.gdshader")
	_post.material = _post_mat
	_post.visible = false
	post_layer.add_child(_post)

	hud = Hud.new()
	add_child(hud)
	effects = Effects.new()
	add_child(effects)
	effects.setup(camera, hud.popups, hud.font, hud.font_ui)
	riders = Riders.new()
	world.add_child(riders)
	riders.setup(effects, world.eye)
	weapons = Weapons.new()
	add_child(weapons)
	weapons.setup(camera)
	game = Game.new()
	add_child(game)
	game.setup(world, riders, weapons, effects, hud, camera)
	game.ended.connect(_on_ended)

	hud.start_pressed.connect(start_game)
	hud.mode_selected.connect(_choose_mode)
	hud.back_pressed.connect(_back_home)
	hud.menu_pressed.connect(_back_to_menu)
	hud.resume_pressed.connect(resume)
	hud.option_changed.connect(_on_option)
	hud.music_toggle.connect(func(): Sfx.toggle_mute())
	hud.save_name.connect(_save_name)
	hud.coop_pressed.connect(_open_coop)
	hud.coop_host.connect(func(nm): _coop_connect(nm, ""))
	hud.coop_join.connect(_coop_join)
	hud.coop_share.connect(_share_link)
	Net.lobby_changed.connect(_on_lobby)
	Net.failed.connect(_on_net_failed)
	Net.received.connect(_on_net_message)
	game.coop.start_wanted.connect(_on_start_wanted)
	game.coop.team_changed.connect(hud.set_team)

	Sfx.set_intensity("title")
	Sfx.start_music()
	show_title()
	if Net.invited_to() != "":
		_open_coop()
	_parse_auto_args()
	if OS.is_debug_build() and not _auto.has("shot"):
		_add_fps_label()


## Debug builds (scripts/ios-deploy.sh) show the frame rate top right, to check the graphics on the phone.
var _fps_label: Label


func _add_fps_label() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_fps_label = Label.new()
	_fps_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_fps_label.position = Vector2(-150, 8)
	_fps_label.size = Vector2(140, 30)
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fps_label.add_theme_font_size_override("font_size", 20)
	_fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_fps_label.add_theme_constant_override("outline_size", 6)
	layer.add_child(_fps_label)


func _on_touch_fire(down: bool) -> void:
	inp.fire_down = down
	if down:
		inp.fire_pressed = true
		inp.pending_aim = null


# ------------------------------------------------------------ touch

const TAP_MOVE := 14.0      # px a finger may wander and still count as a tap
const TAP_MS := 350
const FIRE_STEER := 10.0    # px the VUUR finger must slide before it also steers the view

## In-game touch, per finger: a finger that lands on a HUD button presses it (VUUR keeps firing while
## held and steers the view once it slides), any other finger drags the view or, on a quick tap,
## fires at that spot. Deltas come from our own last position per finger: the web build's
## ScreenDrag.relative is wrong as soon as two fingers are down.
func _input(e: InputEvent) -> void:
	if not touch or mode != "playing" or _overlay:
		return
	if e is InputEventScreenTouch:
		get_viewport().set_input_as_handled()
		if e.pressed:
			_finger_down(e.index, e.position)
		else:
			_finger_up(e.index, e.position, e.canceled)
	elif e is InputEventScreenDrag:
		get_viewport().set_input_as_handled()
		var f = _fingers.get(e.index)
		if f == null:   # a finger that landed before play started: adopt it as a look finger
			_finger_down(e.index, e.position, true)
			return
		var d: Vector2 = e.position - f.pos
		f.pos = e.position
		f.moved += d.length()
		if f.role == "look" or (f.role == "fire" and f.moved > FIRE_STEER):
			var s = Config.TOUCH_SENS * inp.sens_scale
			inp.yaw = clampf(inp.yaw - d.x * s, -game.yaw_limit(), game.yaw_limit())
			inp.pitch = clampf(inp.pitch - d.y * s, Config.PITCH_MIN, Config.PITCH_MAX)


func _finger_down(index: int, pos: Vector2, look_only := false) -> void:
	if _fingers.has(index):
		_finger_up(index, pos, true)
	var hit: Dictionary = {} if look_only else hud.touch_hit(pos)
	var role: String = hit.get("kind", "look")
	_fingers[index] = {"pos": pos, "t": Time.get_ticks_msec(), "role": role, "moved": 999.0 if look_only else 0.0}
	if role != "look":
		hud.touch_visual(role, true)
	match role:
		"fire":
			_on_touch_fire(true)
		"reload":
			inp.keys_pressed[KEY_R] = true
		"zoom":
			inp.zoom_toggle = not inp.zoom_toggle
		"pause":
			inp.keys_pressed[KEY_ESCAPE] = true
		"bt":
			inp.keys_pressed[KEY_B] = true
		"weapon":
			inp.keys_pressed[KEY_1 + int(hit.idx)] = true


func _finger_up(index: int, pos: Vector2, canceled := false) -> void:
	var f = _fingers.get(index)
	if f == null:
		return
	_fingers.erase(index)
	if f.role != "look":
		hud.touch_visual(f.role, false)
	if f.role == "fire" and not _fingers.values().any(func(o): return o.role == "fire"):
		_on_touch_fire(false)
	elif f.role == "look" and not canceled and f.moved < TAP_MOVE and Time.get_ticks_msec() - f.t < TAP_MS:
		inp.pending_aim = pos
		inp.fire_pressed = true


## Let go of every finger (pause, round end): nothing stays pressed when play resumes.
func _release_fingers() -> void:
	for i in _fingers.keys():
		_finger_up(i, Vector2.ZERO, true)
	inp.fire_down = false


# ------------------------------------------------------------ screens

func show_title() -> void:
	mode = "title"
	_overlay = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_game(false)
	hud.show_pause(false)
	hud.hide_end()
	hud.show_title(true)
	hud.show_home()
	hud.sync_options(settings)
	game.bullet_cam.cancel()
	game.state = "idle"
	game.phase = ""
	game.view_yaw = 0.0
	adventure = false
	game.coop.party.clear()
	game.coop.begin()
	if Config.map_id != settings.map or world.is_adventure():   # back from the adventure
		Config.use_map(settings.map)
		riders.clear()
		effects.water = []
		world.load_map()
	world.take_seat(1)
	world.hold_ijsje(null)
	riders.player_eye = world.eye
	hud.title_scores(_load_scores(), _mode_label())
	game.boss.reset()
	world.fold_parasol(false)
	world.set_dusk(false, 0.01)
	Sfx.restart_music(false)
	Sfx.set_intensity("title")


## Title step 1 -> 2: classic or the story (adventure), then its options.
func _choose_mode(adv: bool) -> void:
	adventure = adv
	Sfx.click()
	hud.show_setup(adv)
	hud.title_scores(_load_scores(), _mode_label())


## MENU from the pause or end screen: back to the options of the mode you were playing.
func _back_to_menu() -> void:
	if Net.active():
		if mode == "ended":   # another round? back to the room
			show_title()
			_on_lobby()
		else:
			_leave_room()
			_open_coop()
		return
	var adv := adventure
	show_title()
	_choose_mode(adv)


func _back_home() -> void:
	adventure = false
	if Net.active() or Net.connecting():
		_leave_room()
		_open_coop()
		return
	Sfx.click()
	hud.show_home()


func start_game() -> void:
	hud.show_title(false)
	hud.hide_end()
	hud.show_pause(false)
	hud.show_game(true)
	inp.yaw = 0.0
	inp.pitch = -0.05
	inp.zoom_toggle = false
	_overlay = false
	if Net.is_host():
		game.coop.launch(settings)
	game.reset(settings.round_time, settings.level, settings.boss, adventure)
	mode = "playing"
	if not touch:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func pause() -> void:
	if Net.active():   # the others play on
		_overlay = true
		_release_fingers()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.show_pause(true, true)
		return
	game.bullet_cam.finish()
	mode = "paused"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_pause(true)


func resume() -> void:
	hud.show_pause(false)
	_overlay = false
	mode = "playing"
	if not touch:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ------------------------------------------------------------ co-op: the room

func _open_coop(status := "") -> void:
	adventure = false
	hud.show_coop(_player_name(), Net.invited_to(), status)


## Your name from last time, or something to laugh about.
func _player_name() -> String:
	var cfg = ConfigFile.new()
	cfg.load(SETTINGS_FILE)
	if Net.my_name == "":
		Net.my_name = cfg.get_value("coop", "name", Net.NAMES.pick_random())
	return Net.my_name


func _coop_connect(nm: String, room: String) -> void:
	Sfx.click()
	Net.my_name = nm.strip_edges() if nm.strip_edges() != "" else Net.NAMES.pick_random()
	var cfg = ConfigFile.new()
	cfg.load(SETTINGS_FILE)
	cfg.set_value("coop", "name", Net.my_name)
	cfg.save(SETTINGS_FILE)
	hud.coop_status("Kamer openen..." if room == "" else "Naar kamer %s..." % room, true)
	Net.connect_to(room)


func _coop_join(nm: String, room: String) -> void:
	room = Net.clean_code(room)
	if room.length() < 4:
		hud.coop_status("Vul de code van vier letters in die bij de host op het scherm staat.")
		return
	_coop_connect(nm, room)


func _on_lobby() -> void:
	if not Net.active():
		return
	_was_host = Net.is_host()
	if Net.is_host():
		Net.send(0, ["settings", settings])
	if mode == "title":
		hud.show_lobby(Net.code, Net.join_link(), Net.players, Net.me, Net.is_host())
		hud.sync_options(settings)


func _leave_room() -> void:
	Net.close()
	game.coop.stop()
	_load_settings()   # a guest had the host's options
	show_title()


func _on_net_failed(why: String) -> void:
	if mode == "playing" and _was_host:   # carry on alone
		game.coop.stop()
		effects.popup_screen(why.to_upper(), "bad", 0.5, 0.3, 2.5)
		if _overlay:
			_overlay = false
			pause()
		return
	game.coop.stop()
	if mode == "ended" and _was_host:
		return
	_load_settings()
	show_title()
	_open_coop(why)


func _on_net_message(from: int, m: Array) -> void:
	if m[0] == "settings" and from == 1 and Net.is_guest() and m.size() > 1 and m[1] is Dictionary:
		_take_settings(m[1])
		if mode == "title":
			hud.sync_options(settings)
			_map_t = 0.8


## The host's options (they stay out of your own settings file).
func _take_settings(s: Dictionary) -> void:
	if s.get("round_time") in Config.ROUND_OPTIONS and Config.LEVELS.has(s.get("level")) and Config.MAPS.has(s.get("map")):
		settings = {"round_time": s.round_time, "level": s.level, "boss": bool(s.get("boss", true)), "map": s.map}


func _load_square() -> void:
	if Config.map_id != settings.map:
		Config.use_map(settings.map)
		riders.clear()
		world.load_map()


func _on_start_wanted(s: Dictionary) -> void:
	_take_settings(s)
	adventure = false
	_map_t = 0.0
	_load_square()
	_auto.t = 0.0
	_auto.erase("coop_join")
	start_game()


func _share_link() -> void:
	var link := Net.join_link()
	Sfx.click()
	if OS.has_feature("web"):
		JavaScriptBridge.eval("(function(){var d={title:'Fatbike Sniper',text:'Kom knallen op het terras! Code %s',url:'%s'};var c=function(){if(navigator.clipboard)navigator.clipboard.writeText(d.url)};if(navigator.share&&matchMedia('(pointer:coarse)').matches)navigator.share(d).catch(c);else c();})()" % [Net.code, link], true)
	else:
		DisplayServer.clipboard_set("Kom knallen op het terras! Code %s: %s" % [Net.code, link])
	hud.shared("GEKOPIEERD!")


func _on_ended(reason: String, score: int, stats: Dictionary) -> void:
	mode = "ended"
	_overlay = false
	hud.show_pause(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	last_score = {"score": score}
	var team: Array = game.coop.team() if Net.active() else []
	await get_tree().create_timer(1.3).timeout
	if mode != "ended":   # the host was quick, or you left
		return
	hud.show_game(false)
	var list = _load_scores()
	var qualifies = score > 0 and (list.size() < 10 or score > list[list.size() - 1].score)
	var scale: float = 2.2 if adventure else {60: 1.0, 180: 2.2, 300: 3.2}.get(int(settings.round_time), 1.0)
	hud.show_end(reason, _rank(score / scale), _mode_label(), score, stats, qualifies, team, Net.is_guest())
	hud.show_end_scores(list)


func _rank(score: float) -> String:
	if score < 400: return "Terrasganger"
	if score < 1200: return "Buurtwacht"
	if score < 2500: return "Fatbike Verdelger"
	if score < 4500: return "Schrik van het Plein"
	return Config.MAP.legend


func _mode_label() -> String:
	if adventure:
		return "CAMPAGNE · %s%s" % [Config.LEVELS[settings.level].label, "" if settings.boss else " · zonder eindbaas"]
	return ("CO-OP · " if Net.active() else "") + "%s · %d min · %s%s" % [Config.MAP.label, settings.round_time / 60, Config.LEVELS[settings.level].label, "" if settings.boss else " · zonder eindbaas"]


func _on_option(key: String, value) -> void:
	if key == "map" and value != settings.map:
		Config.use_map(value)
		riders.clear()
		world.load_map()
	settings[key] = value
	_save_settings()
	if Net.is_host():
		Net.send(0, ["settings", settings])
	Sfx.click()
	hud.sync_options(settings)
	hud.title_scores(_load_scores(), _mode_label())


# ------------------------------------------------------------ persistence

## Separate hall of fame per square and with/without the end boss (the boss is worth a lot of points).
## The original square keeps its old keys so existing scores stay.
func _mode_key() -> String:
	if adventure:
		return "adventure_%s%s" % [settings.level, "" if settings.boss else "_noboss"]
	var prefix = "" if settings.map == "pleintje" else settings.map + "_"
	return "%s%d_%s%s%s" % [prefix, settings.round_time, settings.level, "" if settings.boss else "_noboss", "_coop" if Net.active() else ""]


func _load_scores() -> Array:
	var cfg = ConfigFile.new()
	if cfg.load(HS_FILE) != OK:
		return []
	return cfg.get_value("scores", _mode_key(), [])


func _save_name(name: String) -> void:
	if last_score.is_empty():
		return
	if name == "":
		name = "Anoniem"
	var cfg = ConfigFile.new()
	cfg.load(HS_FILE)
	var list: Array = cfg.get_value("scores", _mode_key(), [])
	list.append({"name": name, "score": last_score.score})
	list.sort_custom(func(a, b): return a.score > b.score)
	list = list.slice(0, 10)
	cfg.set_value("scores", _mode_key(), list)
	cfg.save(HS_FILE)
	var idx = -1
	for i in list.size():
		if list[i].name == name and list[i].score == last_score.score:
			idx = i
			break
	hud.show_end_scores(list, idx)
	last_score = {}


func _load_settings() -> void:
	var cfg = ConfigFile.new()
	if cfg.load(SETTINGS_FILE) == OK:
		var rt = cfg.get_value("round", "round_time", 60)
		var lv = cfg.get_value("round", "level", "normal")
		if rt in Config.ROUND_OPTIONS:
			settings.round_time = rt
		if Config.LEVELS.has(lv):
			settings.level = lv
		settings.boss = bool(cfg.get_value("round", "boss", true))
		var mp = cfg.get_value("round", "map", "pleintje")
		if Config.MAPS.has(mp):
			settings.map = mp


func _save_settings() -> void:
	var cfg = ConfigFile.new()
	cfg.load(SETTINGS_FILE)
	cfg.set_value("round", "round_time", settings.round_time)
	cfg.set_value("round", "level", settings.level)
	cfg.set_value("round", "boss", settings.boss)
	cfg.set_value("round", "map", settings.map)
	cfg.save(SETTINGS_FILE)


# ------------------------------------------------------------ input

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		inp.keys_pressed[e.keycode] = true
		inp.keys_down[e.keycode] = true
		if e.keycode == KEY_M:
			Sfx.toggle_mute()
		if e.keycode == KEY_F11 or (e.keycode == KEY_F and e.meta_pressed):
			var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)
		if e.keycode == KEY_ESCAPE and mode == "playing":
			if _overlay:
				resume()
			else:
				pause()
		elif e.keycode == KEY_ESCAPE and mode == "title" and hud.on_sub_page():
			_back_home()
	elif e is InputEventKey and not e.pressed:
		inp.keys_down.erase(e.keycode)
	if mode != "playing" or _overlay:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s = Config.MOUSE_SENS * inp.sens_scale
		inp.yaw = clampf(inp.yaw - e.relative.x * s, -game.yaw_limit(), game.yaw_limit())
		inp.pitch = clampf(inp.pitch - e.relative.y * s, Config.PITCH_MIN, Config.PITCH_MAX)
	elif e is InputEventMouseButton and not touch:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and e.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				inp.fire_down = e.pressed
				if e.pressed:
					inp.fire_pressed = true
			MOUSE_BUTTON_RIGHT:
				inp.aim_held = e.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if e.pressed:
					inp.wheel -= 1
			MOUSE_BUTTON_WHEEL_DOWN:
				if e.pressed:
					inp.wheel += 1


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and mode == "playing" and _auto.is_empty():
		pause()


const WEB_3D_PIXELS := 2.2e6


func _fit_3d_resolution() -> void:
	var px := DisplayServer.window_get_size()
	get_viewport().scaling_3d_scale = clampf(sqrt(WEB_3D_PIXELS / maxf(1.0, px.x * px.y)), 0.35, 1.0)


# ------------------------------------------------------------ loop

const DEMO_DIFF := {"spawn_interval": 1.4, "max_alive": 8, "attack_chance": 0.0, "speed_mul": 1.1}


func _process(delta: float) -> void:
	if _fps_label:
		_fps_label.text = "%d fps" % Engine.get_frames_per_second()
	var dt = minf(delta, 0.05)
	var flying: bool = mode == "playing" and game.bullet_cam.active
	if flying:   # the bullet camera: the world crawls (Engine.time_scale), the camera doesn't
		game.step_bullet_cam(dt, minf(delta / Engine.time_scale, 0.05), inp)
		weapons.root.visible = false
	if mode == "title" or mode == "ended":
		demo_t += dt
		riders.step(dt, DEMO_DIFF, 30.0)
		camera.rotation = Vector3(-0.08 + sin(demo_t * 0.15) * 0.05, sin(demo_t * 0.12) * 0.6, 0)
		weapons.root.visible = false
	elif mode == "playing":
		if touch and inp.keys_pressed.has(KEY_ESCAPE) and not _overlay:
			pause()
		if _overlay:   # hands off the gun
			inp.fire_down = false
			inp.aim_held = false
			inp.keys_down.clear()
			inp.end_frame()
	if mode != "playing" and not _fingers.is_empty():
		_release_fingers()
	hud.game_dim(flying)
	if mode == "playing" and not flying:
		game.step(dt, inp)
		camera.rotation = Vector3(inp.pitch, inp.yaw + game.view_yaw, 0)
		if inp.pending_aim == null:
			hud.set_aim(null)
	if mode == "playing" or mode == "paused":
		hud.set_weapons(weapons.hud_state())
		hud.set_threats(_screen_threats())
	var bt: float = game.bullet_amount() if mode == "playing" or mode == "paused" else 0.0
	_apply_bullet_look(bt, dt)
	camera.position = world.eye
	if effects.shake > 0:
		var s = effects.shake * effects.shake * 0.06
		camera.position += Vector3(randf_range(-0.5, 0.5) * s, randf_range(-0.5, 0.5) * s, 0)
		camera.rotation.z = randf_range(-0.5, 0.5) * s * 0.5
	if mode == "playing" and game.bullet_cam.active:
		camera.global_transform = game.bullet_cam.xf
		camera.fov = game.bullet_cam.fov
	if mode != "paused":
		var wdt = dt * game.time_scale() if mode == "playing" else dt
		effects.step(wdt)
		game.market.player_eye = world.eye
		game.market.step(wdt)
	inp.end_frame()
	_auto_step(dt)
	if _map_t > 0.0:
		_map_t -= dt
		if _map_t <= 0.0 and mode == "title":
			_load_square()
	game.coop.frame(delta)
	Net.flush()


## Debug: walk the current rail (and every scripted rider path on it) with a small upright capsule and print
## what it bumps into: "[path] walk 123m (x, z): Bld_272583712" (Blender frame names, Godot world coords).
func _path_check() -> void:
	var space := world.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.2   # from 0.5 m up: steps and kerbs don't count
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	var hit := func(p: Vector3) -> String:
		q.transform = Transform3D(Basis(), p + Vector3(0, 1.1, 0))
		var res := space.intersect_shape(q, 4)
		var names := []
		for r in res:
			var n: Node = r.collider
			while n and not (n is MeshInstance3D):
				n = n.get_parent()
			var nm := String(n.name) if n else "?"
			if n and n.get_parent():
				nm = String(n.get_parent().name) + "/" + nm
			if not names.has(nm):
				names.append(nm)
		return ", ".join(names)
	var rail: Rail = game.rail
	var last := ""
	var d := 0.0
	while d < rail.length:
		var p := rail.curve.sample_baked(d)
		var h: String = hit.call(p)
		if h != "" and h != last:
			print("[path] walk %.0fm (%.1f, %.1f): %s" % [d, p.x, p.z, h])
		last = h
		d += 0.5
	for st in rail.stops + rail.events:
		for rd in st.riders:
			var pts := []
			var path = rd[2]
			if path is Dictionary:
				continue
			for pp in path:
				pts.append(Config.AP(rd[4] if rd.size() > 4 else "route", pp))
			var c := Riders.smooth_curve(pts, true)
			var L := c.get_baked_length()
			var t := 0.0
			var lastr := ""
			while t < L:
				var p := c.sample_baked(t)
				var h: String = hit.call(p)
				if h != "" and h != lastr:
					print("[path] rider@%.1fs %.0fm (%.1f, %.1f): %s" % [rd[0], t, p.x, p.z, h])
				lastr = h
				t += 0.5
	print("[path] done, walk %.0f m" % rail.length)


## Project the riders' threats to screen space for the HUD (rings on screen, arrows on the edge).
func _screen_threats() -> Array:
	var out = []
	var vs := get_viewport().get_visible_rect().size
	var boss_threats: Array = game.boss.threats()
	if Net.live and game.coop.boss_after != Net.me:   # he's after somebody else
		for th in boss_threats:
			th.kind = "mate"
	for th in riders.threats() + boss_threats:
		var behind := camera.is_position_behind(th.pos)
		var sp := camera.unproject_position(th.pos)
		if behind:
			sp = vs - sp  # mirror so the arrow points the right way
		var onscreen := not behind and sp.x > 0 and sp.y > 0 and sp.x < vs.x and sp.y < vs.y
		out.append({"screen": sp, "onscreen": onscreen, "kind": th.kind, "urgency": th.urgency})
	return out


## Bullet-time look: post shader (grade, fringe, vignette, grain, speed lines) + a ripple when it starts.
func _apply_bullet_look(amount: float, dt: float) -> void:
	var active: bool = game.bt.active and mode == "playing"
	if active and not _bt_was:
		_wave = 0.0  # time ripple
	_bt_was = active
	if _wave >= 0.0:
		_wave += dt * 2.6
		if _wave > 1.4:
			_wave = -1.0
	_post_t += dt
	_post.visible = amount > 0.001 or _wave >= 0.0
	if _post.visible:
		_post_mat.set_shader_parameter("amount", amount)
		_post_mat.set_shader_parameter("wave", _wave)
		_post_mat.set_shader_parameter("time_s", _post_t)
	# focus: a slight zoom-in while time crawls
	if mode == "playing":
		camera.fov -= 6.0 * amount * (camera.fov / Config.FOV)


# ------------------------------------------------------------ automation (screenshots / smoke tests)
# Usage: Godot --path godot -- --autoshot=/tmp/shot.png [--autoplay] [--wait=6]

func _parse_auto_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autoshot="):
			_auto.shot = a.substr(11)
		elif a == "--autoplay":
			_auto.play = true
		elif a == "--knife":
			_auto.knife = true
		elif a == "--bullet":
			_auto.bullet = true
		elif a == "--adventure":
			adventure = true
			_auto.play = true
		elif a.begins_with("--phase="):   # jump ahead in the adventure: walk_out | route | walk_in | square2 | walk2 | route2 | walk_in2 | square3 | walk3 | route3 | walk_in3 | square4 | finale
			adventure = true
			_auto.phase = a.substr(8)
		elif a.begins_with("--routeat="):  # with --phase=route: skip to this many metres along the walk
			_auto.route_at = float(a.substr(10))
		elif a == "--boom":   # perf test: a bazooka explosion in front of you every 1.5 s, frame-time stats per second
			_auto.boom = 0.0
			_auto.play = true
		elif a == "--nolegs":   # with --bossfight: shoot both of FATBIKETRON's leg bikes off as soon as the fight starts
			_auto.nolegs = true
		elif a == "--coaster":   # a fatbiker on the roller coaster right away; autoplay aims at the ones on the rails
			_auto.coaster = true
		elif a == "--bulletcam":   # as soon as someone is far enough: a sniper headshot with the bullet camera, 7 screenshots of it
			_auto.bcam = 0
			_auto.still = true
		elif a == "--toytest":   # shoot the square's own toy (Street): the clock, the cheese stall, the balloons, the kegs
			_auto.toy = 0
			_auto.still = true
		elif a == "--icetest":   # DE ELFBIKETOCHT: riders into a hole in the ice, then one that goes down and bowls three others over
			_auto.icetest = 0
			_auto.still = true
		elif a == "--god":   # can't lose hearts (smoke tests)
			_auto.god = true
		elif a == "--noboss":
			settings.boss = false
		elif a == "--boss":
			_auto.boss = true
			settings.boss = true
		elif a == "--bossfight":
			_auto.boss = true
			_auto.skip_intro = true
			settings.boss = true
		elif a.begins_with("--shots="):   # extra screenshots at these seconds: <autoshot>_<t>.png
			_auto.shots = Array(a.substr(8).split(",")).map(func(x): return float(x))
		elif a.begins_with("--smooth="):   # with --autoplay: glide the aim onto riders at this rate (promo videos)
			_auto.smooth = float(a.substr(9))
		elif a == "--fast":   # with --shots: low-res 3D between screenshots (software rendering)
			_auto.fast = true
		elif a.begins_with("--wait="):
			_auto.wait = float(a.substr(7))
		elif a.begins_with("--menu="):   # open the title's second step: klassiek | campagne | info
			if a.substr(7) == "info":
				hud.show_info(true)
			else:
				_choose_mode(a.substr(7) == "campagne")
		elif a.begins_with("--map="):   # pleintje | donut | wollahbi
			settings.map = a.substr(6)
		elif a.begins_with("--level="):   # easy | normal | hard | chill
			settings.level = a.substr(8)
		elif a.begins_with("--coop-host"):   # open a room and start when it has this many players: --coop-host=2
			_auto.coop = int(a.substr(12)) if a.length() > 12 else 2
		elif a.begins_with("--coop-join="):
			_auto.coop_join = a.substr(12)
		elif a == "--coop-again":   # host: 3 s after a round, another one
			_auto.again = 0.0
		elif a.begins_with("--rider="):   # every fatbiker is this variant (V01 ... V12)
			riders.force_variant = a.substr(8)
		elif a.begins_with("--weapon="):   # start with this weapon (1 = katapult ... 5 = ijsmachine)
			_auto.weapon = int(a.substr(9)) - 1
		elif a == "--pathcheck":   # with --phase=walkN: list everything solid the walk and its scripted riders pass through
			_auto.pathcheck = true
		elif a == "--riderlog":   # print the nearest rider's distance (and whether it's in view) every second
			_auto.riderlog = 0.0
		elif a == "--still":   # start a round but don't shoot (look-around screenshots)
			_auto.still = true
		elif a.begins_with("--at="):   # with --still: stand here instead of the seat, Blender "x,y[,eye height]"
			var ap := a.substr(5).split(",")
			_auto.at = Config.B(float(ap[0]), float(ap[1]), float(ap[2]) if ap.size() > 2 else 1.7)
		elif a.begins_with("--mood="):   # day | dusk: compare a square with photos in daylight
			_auto.mood = a.substr(7)
		elif a.begins_with("--look="):   # with --still: look this way, "yaw,pitch" in degrees (yaw + = left)
			var lp := a.substr(7).split(",")
			_auto.look = Vector2(deg_to_rad(float(lp[0])), deg_to_rad(float(lp[1]) if lp.size() > 1 else 0.0))
	if _auto.has("shot"):
		_auto.t = 0.0
		_auto.wait = _auto.get("wait", 6.0)
		if _auto.has("coop") or _auto.has("coop_join"):
			Net.my_name = "Host" if _auto.has("coop") else "Gast"
			_load_square()
			Net.connect_to(_auto.get("coop_join", ""))
			return
		if _auto.get("play", false) or _auto.get("boss", false) or _auto.has("phase") or _auto.get("still", false):
			start_game()


func _auto_step(dt: float) -> void:
	if not _auto.has("shot"):
		return
	if (_auto.has("coop") or _auto.has("coop_join")) and mode == "title":
		_auto.t = 0.0   # the clock starts with the round
	_auto.t += dt
	if _auto.has("coop") and Net.is_host():
		if not _auto.has("coop_said"):
			_auto.coop_said = true
			print("[coop] room ", Net.code)
		if mode == "title" and Net.players.size() >= _auto.coop:
			_auto.erase("coop")
			_auto.t = 0.0
			start_game()
	if _auto.has("again") and mode == "ended":
		_auto.again += dt
		if _auto.again > 3.0:
			_auto.erase("again")
			start_game()
	if _auto.has("weapon") and mode == "playing" and game.state == "playing":
		weapons.select(_auto.weapon, true)
		_auto.erase("weapon")
	if _auto.has("toy") and mode == "playing" and game.state == "playing":
		_auto.toy_t = _auto.get("toy_t", 0.0) + dt
		if not _auto.has("toy_r") and _auto.toy_t > 2.2:
			_auto.toy_r = true
			for i in 5:
				var x := -6.0 + i * 2.6
				riders.spawn_path("normal", [Vector3(x - 6.0, 0, -1.5 - i), Vector3(x + 2.0, 0, -1.0 - i * 0.6), Vector3(x + 26.0, 0, -1.0)], 0.5)
		if _auto.toy_t > 3.5 + 0.5 * _auto.toy and _auto.toy < 9:
			_auto.toy += 1
			var st: Street = game.street
			var at = null
			if not st._bells.is_empty():
				at = st._bells[0].pts[0] if _auto.toy == 1 else null
				for b in st._bells:   # a clock face you can see
					for p in b.pts:
						var w := world.raycast(world.eye, (p - world.eye).normalized(), 200.0)
						if _auto.toy == 1 and not w.is_empty() and w.position.distance_to(p) < 0.3:
							at = p.lerp(b.pts[0], 0.02)
			elif not st._kegs.is_empty():
				var up: Array = st._kegs.filter(func(k): return k.gone <= 0.0)
				at = up[0].n.global_position + Vector3(0, 0.38, 0) if not up.is_empty() else null
			elif not st._bunches.is_empty():
				var b: Dictionary = st._bunches[1]
				var i: int = b.up.find(true)
				at = b.root.to_global(b.pts[i]) if i >= 0 else null
			elif _auto.toy == 1:
				for s in game.market.stalls:
					if s.kind == "kaas" and at == null:
						for up in [-0.5, -0.25, 0.1]:
							var q: Vector3 = s.table + Vector3(0, up, 0)
							var w := world.raycast(world.eye, (q - world.eye).normalized(), 200.0)
							if not w.is_empty() and w.position.distance_to(q) < 1.3:
								at = q
			if at != null:
				game.fire_hitscan(weapons.list[2], world.eye, [(at - world.eye).normalized()], null)
				print("[toy] %d rolling=%d score=%d" % [_auto.toy, st._rolls.size(), game.score])
	if _auto.has("icetest") and mode == "playing" and game.state == "playing":
		_auto.ice_t = _auto.get("ice_t", 0.0) + dt
		riders.spawn_timer = 99.0
		if _auto.icetest == 0:
			_auto.icetest = 1
			game.winter.crack(Vector3(-4.5, 0, 0))
			for i in 2:
				riders.spawn_path("normal", [Vector3(-18 - i * 7, 0, -1.5), Vector3(-10, 0, -0.5), Vector3(-4.5, 0, 0), Vector3(20, 0, 0)], 1.0)
		elif _auto.icetest == 1 and _auto.ice_t > 4.2:
			_auto.icetest = 2
			for i in 4:
				var r := riders.spawn_path("normal", [Vector3(-8 + i * 2.1, 0, 4.5 - i * 0.25), Vector3(0 + i * 2.1, 0, 4.5 - i * 0.25), Vector3(24, 0, 4.5)], 1.0)
				r.speed = 11.0 if i == 0 else 4.0
		elif _auto.icetest == 2 and _auto.ice_t > 4.4:
			_auto.icetest = 3
			riders.damage(riders.list.filter(func(r): return r.speed == 11.0)[0], 9.0, Vector3.RIGHT, 6.0)
	if _auto.has("bcam") and mode == "playing" and game.state == "playing":
		if game.bullet_cam.active:
			_auto.bcam_t = _auto.get("bcam_t", 0.0) + dt / Engine.time_scale
			if _auto.bcam_t > 0.12 + 0.28 * _auto.bcam:
				get_viewport().get_texture().get_image().save_png(_auto.shot.replace(".png", "_cam%d.png" % _auto.bcam))
				_auto.bcam += 1
		elif not _auto.has("bcam_t"):
			for r in riders.list:
				var hp: Vector3 = (r.model as Node3D).global_transform * Vector3(0.075, 1.6, 0)
				var hd := hp.distance_to(world.eye)
				if hd > 15.0 and hd < 30.0 and r.type == "normal" and world.raycast(world.eye, (hp - world.eye).normalized(), hd).is_empty():
					game.fire_hitscan(weapons.list[2], world.eye, [(hp - world.eye).normalized()], null)
					break
	if _auto.has("boom") and mode == "playing" and game.state == "playing":
		var vrid := get_viewport().get_viewport_rid()
		if not _auto.has("perf"):
			RenderingServer.viewport_set_measure_render_time(vrid, true)
			_auto.perf = []
			_auto.calls = 0
		_auto.boom += dt
		_auto.perf.append(dt)
		_auto.calls = maxi(_auto.calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		if _auto.boom > 1.5:
			_auto.boom = 0.0
			var fwd := Vector3(-sin(game.view_yaw), 0, -cos(game.view_yaw))
			game._explode(world.eye + fwd * randf_range(12.0, 25.0) + Vector3(randf_range(-4, 4), -world.eye.y, 0), {"w": weapons.list[3]})
		if _auto.perf.size() >= 60:
			var f: Array = _auto.perf
			print("[perf] avg=%.1fms max=%.1fms draw_calls<=%d render_cpu=%.1fms triangles=%dk" % [f.reduce(func(a, b): return a + b) / f.size() * 1000.0,
				f.max() * 1000.0, _auto.calls, RenderingServer.viewport_get_measured_render_time_cpu(vrid), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
			_auto.perf = []
			_auto.calls = 0
	if _auto.get("god", false) and mode == "playing":
		game.hearts = maxi(game.hearts, 2)
		for id in Net.players:
			Net.players[id].hearts = maxi(Net.players[id].hearts, 2)
	if _auto.get("pathcheck", false) and game.rail and _auto.t > 1.0:
		_auto.pathcheck = false
		_path_check()
	if _auto.has("riderlog") and mode == "playing" and game.state in ["playing", "boss"]:
		_auto.riderlog += dt
		if _auto.riderlog >= 1.0:
			_auto.riderlog = 0.0
			var best := INF
			var seen := 0
			for r in riders.list:
				var p: Vector3 = (r.root as Node3D).global_position
				var dd := p.distance_to(world.eye)
				best = minf(best, dd)
				if dd < 45.0 and not camera.is_position_behind(p + Vector3(0, 1, 0)):
					seen += 1
			var bs := ""
			if game.state == "boss" and game.boss is LaStoeris:
				bs = " stoeris=%.0fm phase=%d" % [(game.boss.root as Node3D).global_position.distance_to(world.eye), game.boss.phase]
			print("[riders] t=%.0f n=%d in_view=%d nearest=%.1fm%s" % [game.elapsed(), riders.list.size(), seen, best, bs])
	if _auto.has("at") and mode == "playing":
		world.eye = _auto.at + Config.OFFSET
	if _auto.has("mood") and mode == "playing" and world.mood != _auto.mood:
		world.set_mood(_auto.mood)
	if _auto.has("look") and mode == "playing":
		inp.yaw = _auto.look.x
		inp.pitch = _auto.look.y
	if _auto.has("phase") and game.state == "playing" and not _auto.has("phase_done"):
		_auto.phase_done = true
		match _auto.phase:
			"walk_out":
				game.time = 0.05
			"route", "walk_in", "square2", "walk2", "route2", "walk_in2", "square3", "walk3", "route3", "walk_in3", "square4", "finale":
				# --routeat: metres past the end of the square you leave (leg 2: the Donutplein's market road)
				var ph: String = _auto.phase
				var target: int = {"square2": 1, "square3": 2, "square4": 3, "finale": 3}.get(ph, 3 if ph.ends_with("3") else (2 if ph.ends_with("2") else 1))
				game._start_walk_out(1)
				var squares := {1: "donut", 2: "wollahbi"}
				for L in range(1, target):
					game._sit_down()   # skip ahead to the next square
					Config.use_map(squares[L], Config.AP(squares[L], [0, 0]))
					game._start_walk_out(L + 1)
				ph = {"walk2": "walk_out", "route2": "route", "walk_in2": "walk_in", "square3": "square2", "walk3": "walk_out",
					"route3": "route", "walk_in3": "walk_in", "square4": "square2", "finale": "square2"}.get(ph, ph)
				var at: float = game._marks.leave + _auto.get("route_at", 0.0)
				if ph == "walk_out":
					at = 0.0
				elif ph == "walk_in":
					at = game._marks.arrive - 4.0
				elif ph == "square2":
					at = game.rail.length
				game.rail.dist = at
				for ev in game.rail.events:
					ev.fired = ev.d < at - 25.0
				for st in game.rail.stops:
					st.done = st.d < at - 0.5
	if _auto.get("boss", false) and game.state == "playing" and not _auto.has("boss_started") and (not game.adventure or game.phase == _auto.get("phase", "")):
		_auto.boss_started = true
		game.time = 0.05
	if _auto.get("phase", "") == "finale" and game.phase == "square4" and game.state == "playing" and not _auto.has("finale_started"):
		_auto.finale_started = true
		game.start_finale()
	if _auto.get("skip_intro", false) and game.state == "boss_intro" and game.boss.state == "intro" and game.boss._intro.get("stage", "") != "card":
		game.boss.skip_intro()
	if _auto.get("nolegs", false) and game.state == "boss" and game.boss.state == "fight" and game.boss is Fatbiketron:
		_auto.erase("nolegs")
		for leg in ["LegL", "LegR"]:
			game.boss.damage(leg, 999.0, game.boss._part_center(leg))
	if _auto.get("play", false) and mode == "playing" and game.state == "boss" and not game.boss.targets().is_empty():
		# aim at a random boss part and fire now and then
		var targets: Array = game.boss.targets()
		var target = null
		for t in targets:
			if t.part == _auto.get("part", ""):
				target = t
		if target == null or fmod(_auto.t, 4.0) < dt:
			target = targets.pick_random() if not targets.is_empty() else null
			if target:
				_auto.part = target.part
		if target:
			var d = (target.pos - world.eye).normalized()
			if _auto.has("smooth"):
				var k := minf(1.0, dt * _auto.smooth)
				inp.yaw = lerp_angle(inp.yaw, atan2(-d.x, -d.z) - game.view_yaw, k)
				inp.pitch = lerpf(inp.pitch, asin(d.y), k)
			else:
				inp.yaw = atan2(-d.x, -d.z) - game.view_yaw
				inp.pitch = asin(d.y)
			if fmod(_auto.t, 0.5) < dt:
				inp.fire_pressed = true
				inp.fire_down = true
	elif _auto.get("play", false) and mode == "playing" and (game.state == "playing" or game.state == "boss"):
		# aim at the nearest rider and fire every now and then (La Stoeris' staff too)
		var best = null
		var watching := false
		if _auto.get("coaster", false):
			if not _auto.has("coaster_set"):
				_auto.coaster_set = true
				game._coaster_t = 0.3
			var air = riders.list.filter(func(r): return r.alive and r.get("air", false))
			_auto.hold = not air.is_empty() and (air[0].root as Node3D).position.y < 12.0
			inp.zoom_toggle = not air.is_empty()
			if not air.is_empty():
				best = air[0]
			elif world.coaster():   # nobody on the rails: watch the train through the scope
				var d: Vector3 = (world.coaster().train_position() - world.eye).normalized()
				inp.yaw = wrapf(atan2(-d.x, -d.z) - game.view_yaw, -PI, PI)
				inp.pitch = asin(d.y)
				inp.zoom_toggle = true
				watching = true
		for r in ([] if best != null or watching else riders.list):
			var p: Vector3 = (r.root as Node3D).position
			var fwd := Vector3(-sin(game.view_yaw), 0, -cos(game.view_yaw))
			if (p - world.eye).dot(fwd) > 4 and r.alive and (best == null or p.distance_to(world.eye) < best.root.position.distance_to(world.eye)):
				best = r
		if best != null:
			var t: Vector3 = (best.model as Node3D).global_transform * Vector3(-0.07, 1.17, 0)
			var d = (t - world.eye).normalized()
			var want_yaw := wrapf(atan2(-d.x, -d.z) - game.view_yaw, -PI, PI)
			if _auto.has("smooth"):
				# glide the crosshair onto the target like a player would, and only fire once it's on it
				var k := minf(1.0, dt * _auto.smooth)
				inp.yaw = lerp_angle(inp.yaw, want_yaw, k)
				inp.pitch = lerpf(inp.pitch, asin(d.y), k)
				var on := absf(angle_difference(inp.yaw, want_yaw)) < 0.02 and absf(inp.pitch - asin(d.y)) < 0.02
				if weapons.current().get("auto", false):
					inp.fire_down = on
				elif on and _auto.t - _auto.get("last_fire", -9.0) > 0.7 and not _auto.get("hold", false):
					_auto.last_fire = _auto.t
					inp.fire_pressed = true
			else:
				inp.yaw = want_yaw
				inp.pitch = asin(d.y)
				if weapons.current().get("auto", false):
					inp.fire_down = not _auto.get("knife", false)
				elif fmod(_auto.t, 1.2) < dt and not _auto.get("knife", false) and not _auto.get("hold", false):
					inp.fire_pressed = true
		elif weapons.current().get("auto", false):
			inp.fire_down = false
	if _auto.get("knife", false) and game.state == "playing" and _auto.t > _auto.wait - 2.0 and not _auto.has("knife_done"):
		_auto.knife_done = true
		var near = riders.list.filter(func(r): return r.alive and (r.root as Node3D).position.distance_to(world.eye) < 30)
		if not near.is_empty():
			riders.start_windup(near[0], true)
	if _auto.get("bullet", false) and mode == "playing" and game.state == "playing" and _auto.t > _auto.wait - 1.2 and not game.bt.active:
		game.bt.meter = 1.0
		game.start_bullet_time()
	if _auto.get("fast", false):
		# render the 3D world at low resolution except for the frames just before a screenshot
		var soon: bool = _auto.wait - _auto.t < 0.25
		for st in _auto.get("shots", []):
			soon = soon or st - _auto.t < 0.25
		get_viewport().scaling_3d_scale = 1.0 if soon else 0.25
	for st in _auto.get("shots", []).duplicate():
		if _auto.t >= st:
			_auto.shots.erase(st)
			get_viewport().get_texture().get_image().save_png(_auto.shot.replace(".png", "_%d.png" % int(st * 10)))
	if _auto.t >= _auto.wait:
		_auto.erase("play")
		var img = get_viewport().get_texture().get_image()
		img.save_png(_auto.shot)
		print("[auto] screenshot saved to ", _auto.shot, " riders=", riders.list.size(), " score=", game.score, " stats=", game.stats)
		get_tree().quit()
