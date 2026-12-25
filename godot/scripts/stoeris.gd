class_name LaStoeris
extends Node3D
## LA STOERIS, the end boss on the Oude Markt: the king of the fatbike shops on his candy-red rocket fatbike
## (blender/build_stoeris.py; his shop is in blender/build_oudemarkt.py: marker Stoeris_Door, Stoeris_Shutter).
## Intro: the roller shutter of his megastore goes up and he rides out into the orange light.
## Phase 1 PERSONEEL: he stays at his door bellowing orders while his staff, in orange shirts on brand-new fatbikes,
##   ride out at you. He can't be hurt yet.
## Phase 2 RAKETTEN: he rides round the square and stops to fire salvos from his two rocket pods (shoot the rockets
##   down). Shoot both pods and the accu off his bike.
## Phase 3 WOEDEND: turbo lit, he throws batteries at you and charges the terrace head-on; hit him hard enough during
##   a charge and he wipes out. Now he himself takes the damage. Beaten, he flies over his handlebars.
## Same interface as Fatbiketron (game.gd talks to whichever boss the square has).

signal player_hit(vel: Vector3, reason: String)

const S := 1.9                # he and his bike, scaled up: he is big
const WHEEL_R := 0.33
const SHOUTS := ["HET IS NIET DE SCHULD VAN DE FIETS!", "HET ZIJN DE GEBRUIKERS DIE HET IMAGE VERSTIEREN!",
	"NUL PROCENT RENTE!", "WIE REMT, VERLIEST!", "GARANTIE? NIET OP RAKETTEN!", "IK VERKOOP ALLEEN FIETSEN!",
	"FATBIKES ZIJN VEILIG! MEESTAL!", "DIT IS GEEN BROMMER, DIT IS EEN FIETS!"]
const ORDERS := ["PERSONEEL! PAK HEM!", "VERKOPEN, JONGENS!", "DIT IS MIJN PLEIN!", "SNELLER! DIT IS GEEN PROEFRIT!",
	"WIE ZIJN TIJD VERDOET, VLIEGT ERUIT!", "HET IS NIET DE SCHULD VAN DE FIETS!"]
const STAFF_SHOUTS := ["Wilt u een proefrit?", "Nu met 0% rente!", "Garantie verlengen?", "Accu inbegrepen!",
	"Vandaag nog meenemen!", "De klant is koning!", "Gratis bezorgd!", "Ook in het roze!"]
const PAIN := ["MIJN RAKETTEN!", "DAT IS EEN DURE FIETS!", "KRAS OP MIJN LAK!", "WEET JE WEL WAT DAT KOST?!", "DAT VALT NIET ONDER DE GARANTIE!"]
const RAGE := ["NU BEN IK BOOS!", "TURBOSTAND!", "IK RIJD JE OMVER!", "HET ZIJN DE GEBRUIKERS!", "DIT IS MIJN PLEIN!"]
const PART_NAMES := {"PodL": "RAKETPOD", "PodR": "RAKETPOD", "Accu": "ACCU"}
const BAR := [["Staff", "PERSONEEL", "#ff6410"], ["PodL", "POD L", "#ff3b3b"], ["PodR", "POD R", "#ff3b3b"],
	["Accu", "ACCU", "#ffc44d"], ["Body", "LA STOERIS", "#ff6410"]]
const HP := {"PodL": 9.0, "PodR": 9.0, "Accu": 12.0, "Body": 34.0}

# hit capsules in the bike's own space (Blender x, y, z -> Godot x, z, -y), radius before scaling: [a, b, r, part]
const CAPS := [
	[Vector3(-0.22, 0.88, 0), Vector3(-0.02, 1.32, 0), 0.32, "Body"],
	[Vector3(-0.2, 0.62, 0), Vector3(0.25, 0.7, 0), 0.24, "Body"],
	[Vector3(0.05, 1.5, 0), Vector3(0.09, 1.72, 0), 0.27, "Head"],
	[Vector3(-0.64, 0.95, -0.4), Vector3(0.04, 1.1, -0.4), 0.17, "PodL"],
	[Vector3(-0.64, 0.95, 0.4), Vector3(0.04, 1.1, 0.4), 0.17, "PodR"],
	[Vector3(-0.87, 0.82, 0), Vector3(-0.57, 0.82, 0), 0.18, "Accu"],
	[Vector3(-0.6, 0.45, 0), Vector3(0.62, 0.55, 0), 0.3, "Bike"],
]

var game
var riders: Riders
var effects: Effects
var player_eye := Vector3.ZERO
var settings := {"accuracy": 0.6, "windup": 0.75, "hp": 1.0, "speed": 1.0}

var state := "hidden"   # hidden | intro | fight | dying | dead
var phase := 0          # 1 staff, 2 rockets, 3 furious
var projectiles: Array = []
var parts := {}
var cam_focus := Vector3.ZERO
var head_open := false
var _intro := {}

var _scene: PackedScene
var _libs := {}
var _lib: Node3D
var root: Node3D        # on the ground, turned to his heading
var body: Node3D        # scaled up, leans into the corners
var bike: Node3D
var rider: Node3D
var anim := {}
var _nodes := {}        # PodL, PodR, Accu, Turbo, wheels
var _flash_mat: StandardMaterial3D
var _flash := {}
var _rocket_tpl: Node3D
var _t := 0.0
var _shout_t := 3.0
var _pain_t := 0.0
var _tip_t := 0.0

# the shop
var _door := Vector3.ZERO
var _out := Vector3.FORWARD
var _shutter: Node3D

# riding
var _yaw := 0.0
var _speed := 0.0
var _want := 0.0
var _curve: Curve3D
var _len := 0.0
var _cd := 0.0
var _loop := false
var _then := ""
var _roll := 0.0
var _face_player := false
var _act := {}
var _act_cd := 3.0

# phase 1
var _staff: Array = []
var _staff_total := 0
var _staff_spawned := 0
var _staff_t := 0.0

# phase 3
var _turbo := {}
var _smoke_t := 0.0
var _die := {}


func setup(g, r: Riders, fx: Effects, eye: Vector3) -> void:
	game = g
	riders = r
	effects = fx
	player_eye = eye
	_scene = load("res://assets/models/stoeris.glb")
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.albedo_color = Color(1, 0.95, 0.85, 0.55)
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_rocket_tpl = _make_rocket()
	_build_model()


## A fresh La Stoeris every fight (his parts fly off as debris and get freed).
func _build_model() -> void:
	if root:
		root.queue_free()
	if _lib:
		_lib.queue_free()
	_lib = _scene.instantiate()
	add_child(_lib)
	_lib.visible = false
	if _libs.is_empty():
		_libs = RiderAnim.libraries(_lib)
	root = Node3D.new()
	root.name = "LaStoeris"
	add_child(root)
	body = Node3D.new()
	body.scale = Vector3.ONE * S
	root.add_child(body)
	bike = _lib.find_child("StoerisBike", true, false)
	rider = _lib.find_child("StoerisRider", true, false)
	for n in [bike, rider]:
		n.reparent(body, false)
		(n as Node3D).transform = Transform3D.IDENTITY
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
			if mat:
				mat.vertex_color_use_as_albedo = true   # baked AO (blender/crowdkit.py)
				Look.edge(mat)
				if mat.resource_name.begins_with("Skin"):
					Look.let_through(mat, 0.4)
	for nm in ["Rider_Sunglasses", "Rider_Phone"]:
		var x = rider.find_child(nm, true, false)
		if x:
			(x as Node3D).visible = false
	# what he pulls from his waistband and throws is a battery, not a knife
	var knife := rider.find_child("Rider_Knife", true, false) as MeshInstance3D
	if knife:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.16, 0.1, 0.08)
		knife.mesh = bm
		var km := StandardMaterial3D.new()
		km.albedo_color = Color("ff6410")
		km.emission_enabled = true
		km.emission = Color("ff5a10")
		km.emission_energy_multiplier = 1.2
		knife.material_override = km
	_nodes.clear()
	for nm in ["PodL", "PodR", "Accu", "Turbo", "Flag", "Ram"]:
		_nodes[nm] = bike.find_child("Stoeris_" + nm, true, false)
	_nodes.wf = bike.find_child("Bike_WheelFront", true, false)
	_nodes.wr = bike.find_child("Bike_WheelRear", true, false)
	anim = {}
	if _libs.has("LS"):
		anim = RiderAnim.attach(rider, _libs.LS, bike.find_child("Bike_Crank", true, false))
		anim.idle = "Ride"
		(anim.upper as AnimationPlayer).play("Ride")
		if anim.phone:
			(anim.phone as Node3D).visible = false
	_turbo = {}
	root.visible = false


func _make_rocket() -> Node3D:
	var n := Node3D.new()
	var white := StandardMaterial3D.new()
	white.albedo_color = Color("f1efe8")
	white.roughness = 0.4
	var red := StandardMaterial3D.new()
	red.albedo_color = Color("e0262b")
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color("ffb040")
	glow.emission_enabled = true
	glow.emission = Color("ff7a1a")
	glow.emission_energy_multiplier = 4.0
	var b := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.1
	cm.bottom_radius = 0.1
	cm.height = 0.7
	cm.radial_segments = 10
	b.mesh = cm
	b.material_override = white
	b.rotation.z = -PI / 2   # along +X (the flight direction)
	n.add_child(b)
	var nose := MeshInstance3D.new()
	var nm := CylinderMesh.new()
	nm.top_radius = 0.0
	nm.bottom_radius = 0.1
	nm.height = 0.26
	nm.radial_segments = 10
	nose.mesh = nm
	nose.material_override = red
	nose.rotation.z = -PI / 2
	nose.position.x = 0.48
	n.add_child(nose)
	for k in 4:
		var fin := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.22, 0.02, 0.18)
		fin.mesh = bm
		fin.material_override = red
		fin.rotation.x = k * PI / 2
		fin.position = Vector3(-0.28, 0, 0)
		var off := Vector3(0, cos(k * PI / 2), sin(k * PI / 2)) * 0.12
		fin.position += off
		n.add_child(fin)
	var tail := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.18
	tail.mesh = sm
	tail.material_override = glow
	tail.position.x = -0.38
	n.add_child(tail)
	n.visible = false
	add_child(n)
	return n


# ------------------------------------------------------------ lifecycle

func reset() -> void:
	state = "hidden"
	phase = 0
	for p in projectiles:
		p.node.queue_free()
	projectiles.clear()
	_staff.clear()
	_staff_total = 0
	_staff_spawned = 0
	_build_model()
	parts.clear()
	for k in HP:
		var mx: float = HP[k] * settings.hp
		parts[k] = {"hp": mx, "max": mx, "alive": true}
	_act = {}
	_act_cd = 3.0
	_flash.clear()
	_die = {}
	_intro = {}
	_speed = 0.0
	_want = 0.0
	_curve = null
	_face_player = false
	if _shutter and is_instance_valid(_shutter) and _shutter.has_meta("home"):
		_shutter.transform = _shutter.get_meta("home")


## Where his shop is on the loaded square (door marker facing out, the roller shutter).
func _find_shop() -> void:
	var sq: Node3D = game.world.square
	var door = sq.find_child("Stoeris_Door", true, false) if sq else null
	if door:
		_door = (door as Node3D).global_position
		var o := -(door as Node3D).global_basis.z
		_out = Vector3(o.x, 0, o.z).normalized()
	else:
		_door = Config.MAP.boss_spot
		_out = (player_eye - _door).normalized()
	_shutter = sq.find_child("Stoeris_Shutter", true, false) if sq else null
	if _shutter and not _shutter.has_meta("home"):
		_shutter.set_meta("home", _shutter.transform)


func _set_pose(pos: Vector3, yaw: float) -> void:
	root.position = pos
	_yaw = yaw
	root.rotation = Vector3(0, yaw, 0)


static func _yaw_of(d: Vector3) -> float:
	return atan2(-d.z, d.x)


func card() -> Array:
	return ["LA STOERIS", "Koning van de fatbike · het is niet de schuld van de fiets"]


func defeat_text() -> String:
	return "LA STOERIS VERSLAGEN!"


## What the game shows when a part breaks: [big popup, extra line or ""].
func broken_text(part: String) -> Array:
	if part == "Accu":
		return ["ACCU KAPOT!", "" if _parts_left() > 0 else "HIJ WORDT WOEDEND!"]
	return ["%s ERAF!" % PART_NAMES.get(part, part), "" if _parts_left() > 0 else "HIJ WORDT WOEDEND!"]


func _parts_left() -> int:
	return ["PodL", "PodR", "Accu"].filter(func(k): return parts[k].alive).size()


func bikes_left() -> int:
	return _parts_left()


## Shootable targets now, for the autoplay: [{part, pos}]
func targets() -> Array:
	var out := []
	if state != "fight":
		return out
	for c in CAPS:
		var p: String = c[3]
		var ok: bool = (phase == 2 and p in ["PodL", "PodR", "Accu"] and parts[p].alive) or (phase == 3 and (p == "Body" or p == "Head"))
		if ok:
			var xf := body.global_transform
			out.append({"part": p, "pos": xf * ((c[0] as Vector3).lerp(c[1], 0.5))})
	return out


func bar_state() -> Array:
	var out := []
	for b in BAR:
		var k: String = b[0]
		var frac := 1.0
		var alive := true
		var locked := false
		if k == "Staff":
			frac = 1.0 - float(_staff_spawned - _staff_alive()) / maxf(1.0, float(_staff_total)) if phase <= 1 else 0.0
			alive = phase <= 1
		else:
			frac = parts[k].hp / parts[k].max
			alive = parts[k].alive
			locked = phase < 2 or (k == "Body" and phase < 3)
		out.append({"name": b[1], "frac": frac, "color": Color(b[2]), "alive": alive, "locked": locked})
	return out


func _staff_alive() -> int:
	var ids := {}
	for r in riders.list:
		ids[r.id] = true
	return _staff.filter(func(r): return ids.has(r.id)).size()


# ------------------------------------------------------------ intro

func start_intro() -> void:
	reset()
	_find_shop()
	state = "intro"
	_intro = {"t": 0.0, "stage": "wait", "card_shown": false}
	root.visible = true
	var inside := _door - _out * 3.0
	_set_pose(inside, _yaw_of(_out))
	cam_focus = _door + Vector3(0, 3.0, 0)
	Sfx.rumble()


func skip_intro() -> void:
	if state != "intro" or _intro.stage == "card":
		return
	_roll_shutter(1.0)
	_set_pose(_door + _out * 2.5, _yaw_of(player_eye - (_door + _out * 2.5)))
	_speed = 0.0
	_want = 0.0
	_curve = null
	_intro.stage = "card"
	_intro.t = 0.0


func _roll_shutter(k: float) -> void:
	Net.tap(self, "_roll_shutter", [k])
	if _shutter == null or not is_instance_valid(_shutter):
		return
	var home: Transform3D = _shutter.get_meta("home")
	_shutter.transform = home
	_shutter.scale = Vector3(1, lerpf(1.0, 0.06, clampf(k, 0, 1)), 1)


func _step_intro(dt: float) -> void:
	_intro.t += dt
	var t: float = _intro.t
	match _intro.stage:
		"wait":
			if t > 1.0:
				_intro.stage = "shutter"
				_intro.t = 0.0
				Sfx.shutter()
				effects.add_shake(0.25)
		"shutter":
			_roll_shutter(t / 1.8)
			if t >= 1.8:
				_intro.stage = "out"
				_intro.t = 0.0
				effects.puff(_door + Vector3(0, 1.0, 0), Color("ffb070"), 10, 1.4)
				Sfx.rev()
				_set_path([root.position, _door, _door + _out * 2.5], false, "")
				_want = 3.2
		"out":
			cam_focus = cam_focus.lerp(root.position + Vector3(0, 2.6, 0), minf(1.0, dt * 3.0))
			if _curve == null or t > 3.0:
				_intro.stage = "shout"
				_intro.t = 0.0
				_want = 0.0
				_face_player = true
				effects.bubble(root, Vector3(0, 4.6, 0), "WIE SCHIET ER OP MIJN KLANTEN?!", true, 2.4)
				Net.both(self, "play_anim", ["react", "ShakeFist"])
				Sfx.roar()
		"shout":
			if t > 2.0:
				_intro.stage = "card"
				_intro.t = 0.0
		"card":
			if not _intro.card_shown:
				_intro.card_shown = true
				game.boss_card()
			if t > 2.6:
				state = "fight"
				_start_phase1()
				game.boss_fight_start()


# ------------------------------------------------------------ update

func step(dt: float) -> void:
	if state == "hidden" or state == "dead":
		_update_projectiles(dt)
		return
	_t += dt
	for k in _flash.keys():
		_flash[k] -= dt
		if _flash[k] <= 0:
			unflash(k)
	if state == "intro":
		_step_intro(dt)
		_ride(dt)
		return
	if state == "dying":
		_step_dying(dt)
		_update_projectiles(dt)
		return
	match phase:
		1:
			_step_staff(dt)
		2:
			_step_rockets(dt)
		3:
			_step_rage(dt)
	_ride(dt)
	_update_projectiles(dt)
	_shout(dt)


func _shout(dt: float) -> void:
	_shout_t -= dt
	_pain_t -= dt
	_tip_t -= dt
	if _shout_t <= 0:
		_shout_t = randf_range(5.5, 8.5)
		var lines: Array = ORDERS if phase == 1 else (RAGE if phase == 3 and randf() < 0.5 else SHOUTS)
		effects.bubble(root, Vector3(0, 4.6, 0), lines.pick_random(), false, 2.6)
		Net.both(self, "play_anim", ["react", "ShakeFist"])


## Follow the current path (or loop), lean into the corners, spin the wheels, pedal along.
func _ride(dt: float) -> void:
	var acc := 7.0 if _want > _speed else 10.0
	_speed = move_toward(_speed, _want, dt * acc)
	var turn := 0.0
	if _curve and _len > 0.01:
		_cd += _speed * dt
		var d := fposmod(_cd, _len) if _loop else minf(_cd, _len - 0.01)
		var p := _curve.sample_baked(d, true)
		var ahead := _curve.sample_baked(fposmod(d + 0.8, _len) if _loop else minf(d + 0.8, _len), true)
		root.position = Vector3(p.x, 0, p.z)
		var tng := ahead - p
		if not _face_player and tng.length() > 0.05 and _speed > 0.2:
			var want := _yaw_of(tng)
			turn = wrapf(want - _yaw, -PI, PI)
			_yaw = lerp_angle(_yaw, want, minf(1.0, dt * 7.0))
		if not _loop and _cd >= _len - 0.02:
			_curve = null
			var then := _then
			_then = ""
			if then != "":
				call(then)
	if _face_player:
		var want := _yaw_of(player_eye - root.position)
		turn = wrapf(want - _yaw, -PI, PI)
		_yaw = lerp_angle(_yaw, want, minf(1.0, dt * 4.0))
	root.rotation.y = _yaw
	var lean := clampf(turn * _speed * 0.12, -0.35, 0.35)
	_roll = lerpf(_roll, lean, minf(1.0, dt * 4.0))
	if not _act.get("down", false):
		body.rotation = Vector3(-_roll, 0, 0)
	var w := _speed * dt / (WHEEL_R * S)
	for k in ["wf", "wr"]:
		if _nodes.get(k):
			(_nodes[k] as Node3D).rotate_object_local(Vector3(0, 0, 1), -w)
	if not anim.is_empty():
		RiderAnim.ride(anim, maxf(_speed, 0.6) / S)


func _set_path(pts: Array, loop: bool, then: String) -> void:
	var clean: Array[Vector3] = []
	for p in pts:
		var v := Vector3((p as Vector3).x, 0, (p as Vector3).z)
		if clean.is_empty() or clean[-1].distance_to(v) > 0.3:
			clean.append(v)
	if clean.size() < 2:
		clean.append(clean[0] + Vector3(0.5, 0, 0))
	_curve = Riders.smooth_curve(clean, true)
	_len = _curve.get_baked_length()
	_cd = 0.0
	_loop = loop
	_then = then


## The big lap round the square (round the Brandmonument), starting at the point nearest to `from`.
func _loop_points(from: Vector3, rx := 10.0, rz := 6.5) -> Array:
	# a lap in front of you: centred a little nearer than the square's middle
	var c: Vector3 = Config.FOUNTAIN + Vector3(player_eye.x - Config.FOUNTAIN.x, 0, player_eye.z - Config.FOUNTAIN.z).normalized() * 2.5
	var a0 := atan2((from.z - c.z) / rz, (from.x - c.x) / rx)
	var pts := []
	for i in 25:
		var a := a0 + TAU * i / 24.0
		pts.append(Vector3(c.x + cos(a) * rx, 0, c.z + sin(a) * rz))
	return pts


func _ride_loop() -> void:
	_set_path(_loop_points(root.position), true, "")
	_face_player = false


## Ride from here onto the lap.
func _join_loop() -> void:
	var lp := _loop_points(root.position)
	_set_path([root.position] + lp.slice(1, 3), false, "_ride_loop")
	_face_player = false


# ------------------------------------------------------------ phase 1: the staff

func _start_phase1() -> void:
	phase = 1
	_staff_total = clampi(roundi(7.0 * settings.hp), 5, 10)
	_staff_spawned = 0
	_staff_t = 1.4
	# he rides out onto the square to direct his staff from close by, then stands facing you
	var post := Config.B(9.0, 2.0) + Config.OFFSET
	_set_path([root.position, root.position.lerp(post, 0.5) + _side() * 2.0, post], false, "_face_you")
	_want = 6.5 * settings.speed
	_face_player = false
	effects.bubble(root, Vector3(0, 4.6, 0), "PERSONEEL! PAK HEM!", true, 2.6)
	effects.popup_screen("SCHAKEL ZIJN PERSONEEL UIT!", "bonus", 0.5, 0.3, 2.4)
	Net.both(self, "play_anim", ["react", "ShakeFist"])


func _face_you() -> void:
	_want = 0.0
	_face_player = true


func _step_staff(dt: float) -> void:
	_staff_t -= dt
	var alive := _staff_alive()
	if _staff_spawned < _staff_total and _staff_t <= 0.0 and alive < 4:
		_staff_t = randf_range(1.4, 2.2) / settings.speed
		_spawn_staff()
	if _staff_spawned >= _staff_total and alive == 0:
		_start_phase2()


func _spawn_staff() -> void:
	_staff_spawned += 1
	# half of them come out of the shop, the others were already out on deliveries: they come in from the side streets
	var entry: Dictionary = {"spawn": _door - _out * 1.5 + _side() * randf_range(-0.8, 0.8), "via": [_door + _out * 6.0],
		"mouth": root.position + _side() * randf_range(-3.0, 3.0) + (player_eye - root.position).normalized() * 3.0}
	if _staff_spawned % 2 == 0:
		entry = riders._weighted_entry(null)
	var exit: Dictionary = riders._weighted_entry(null)
	var attack: bool = not settings.get("peaceful", false) and randf() < 0.8
	var route: Dictionary = riders._route(entry, exit, attack)
	var type: String = ["normal", "normal", "normal", "duo", "wheelie"].pick_random()
	var r: Dictionary = riders._spawn_on(type, route.curve, route.attack_point, settings.speed)
	var uniform := {"Top": "#ff6410", "TopTrim": "#ffffff", "Cap": "#ff6410", "BikeFrame": "#ff6410", "BikeAccent": "#ffffff"}
	riders._paint(r.model, uniform)
	Net.event(["rider+", r.id, {"paint": uniform}])
	r.lines = STAFF_SHOUTS
	r.shout_timer = randf_range(0.5, 2.0)
	_staff.append(r)
	effects.bubble(r.root, Vector3(0, 2.5, 0), STAFF_SHOUTS.pick_random(), false, 2.0)
	Sfx.bell()


func _side() -> Vector3:
	return Vector3(-_out.z, 0, _out.x)


# ------------------------------------------------------------ phase 2: rockets

func _start_phase2() -> void:
	phase = 2
	Sfx.roar()
	Sfx.rev()
	effects.add_shake(0.5)
	effects.bubble(root, Vector3(0, 4.6, 0), "GENOEG! DAN DOE IK HET ZELF!", true, 2.6)
	effects.popup_screen("SCHIET ZIJN RAKETPODS EN ACCU KAPOT!", "bonus", 0.5, 0.3, 2.6)
	_want = 7.5 * settings.speed
	_join_loop()
	_act_cd = 3.0


func _step_rockets(dt: float) -> void:
	if _act.is_empty():
		_act_cd -= dt * settings.speed
		var near := Vector2(root.position.x - player_eye.x, root.position.z - player_eye.z).length() < 14.0
		if _act_cd <= 0.0 and near and not settings.get("peaceful", false):   # he stops on the near side of his lap
			_act = {"kind": "salvo", "stage": "brake", "t": 0.0, "fired": 0}
		return
	_step_salvo(dt)


func _pods() -> Array:
	return ["PodL", "PodR"].filter(func(k): return parts[k].alive)


func _muzzle(i: int) -> Vector3:
	var pods := _pods()
	if pods.is_empty():
		return body.global_position + Vector3(0, 2, 0)
	var pod: String = pods[i % pods.size()]
	var side := "L" if pod == "PodL" else "R"
	var m = (_nodes[pod] as Node3D).find_child("Stoeris_Muzzle%s_%d" % [side, (i / pods.size()) % 4], true, false)
	return (m as Node3D).global_position if m else (_nodes[pod] as Node3D).global_position


func _step_salvo(dt: float) -> void:
	var a := _act
	a.t += dt
	var windup: float = settings.windup
	match a.stage:
		"brake":
			_want = 0.0
			if _speed < 0.4 or a.t > 1.2:
				a.stage = "aim"
				a.t = 0.0
				_face_player = true
		"aim":
			if a.t >= 0.6:
				a.stage = "windup"
				a.t = 0.0
				effects.bubble(root, Vector3(0, 4.6, 0), "!", true, windup * 1.3 + 0.3)
				Sfx.warn()
				a.count = 1 + _pods().size() + (1 if not parts.Accu.alive else 0)
		"windup":
			if a.t >= windup * 1.3 + 0.2:
				a.stage = "fire"
				a.t = 0.0
		"fire":
			if a.t >= 0.3 * a.fired:
				_fire_rocket(a.fired)
				a.fired += 1
				if a.fired >= a.count:
					a.stage = "recover"
					a.t = 0.0
		"recover":
			if a.t >= 0.7:
				_act = {}
				_act_cd = randf_range(2.8, 4.2) - (3 - _parts_left()) * 0.4
				_want = 7.5 * settings.speed
				_join_loop()


func _fire_rocket(i: int) -> void:
	if _pods().is_empty():
		return
	var from := _muzzle(i)
	var fwd := Vector3(cos(_yaw), 0.25, -sin(_yaw)).normalized()
	var accurate: bool = randf() < settings.accuracy + 0.15
	var target := player_eye + Vector3(randf_range(-0.2, 0.2), randf_range(-0.1, 0.2), 0)
	if not accurate:
		target += Vector3(randf_range(-1, 1), randf_range(-0.2, 1.0), 0).normalized() * randf_range(2.2, 3.5)
	var node: Node3D = _rocket_tpl.duplicate()
	node.visible = true
	node.scale = Vector3.ONE * 1.3
	add_child(node)
	node.global_position = from
	var spd: float = 11.0 * settings.speed
	projectiles.append({"kind": "rocket", "node": node, "vel": fwd * spd, "speed": spd, "target": target, "age": 0.0,
		"trail": 0.0, "accurate": accurate})
	effects.puff(from, Color("dddddd"), 5, 0.8)
	effects.flash_light(from, Color("ffaa55"), 6.0, 0.12, 15.0)
	Sfx.rocket()


# ------------------------------------------------------------ phase 3: furious

func _start_phase3() -> void:
	phase = 3
	head_open = true
	_act = {}
	_act_cd = 1.6
	Sfx.roar()
	effects.add_shake(0.8)
	effects.bubble(root, Vector3(0, 4.6, 0), "NU BEN IK BOOS!", true, 2.6)
	effects.popup_screen("RAAK LA STOERIS ZELF!", "bonus", 0.5, 0.42, 2.4)
	_turbo_on()
	_want = 9.0 * settings.speed
	_join_loop()


func _turbo_on() -> void:
	var t: Node3D = _nodes.get("Turbo")
	if t == null:
		return
	var pivot := Node3D.new()
	t.add_child(pivot)
	pivot.position = Vector3(-1.04, 0.6, 0)
	pivot.rotation.z = -PI / 2   # flame along -X, out of the back
	var flame := _flame_mesh(0.14, Color(1.0, 0.36, 0.06, 0.65))
	var core := _flame_mesh(0.07, Color(1.0, 0.82, 0.35, 0.9))
	pivot.add_child(flame)
	pivot.add_child(core)
	var light: OmniLight3D = null
	if not Config.is_web():
		light = OmniLight3D.new()
		light.light_color = Color("ff9a40")
		light.omni_range = 7.0
		pivot.add_child(light)
		light.position.y = -0.4
	_turbo = {"pivot": pivot, "flame": flame, "core": core, "light": light, "power": 1.0, "puff": 0.0}
	Sfx.rocket()


func _flame_mesh(r: float, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = 0.01
	m.height = 1.0
	m.radial_segments = 10
	m.rings = 1
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = col
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _step_turbo(dt: float) -> void:
	if _turbo.is_empty():
		return
	var want := 2.2 if _act.get("stage", "") in ["dash", "rev"] else (0.6 + _speed / 12.0)
	_turbo.power = lerpf(_turbo.power, want, minf(1.0, dt * 5.0))
	var flick := randf_range(0.85, 1.15)
	var length: float = (0.4 + 0.7 * _turbo.power) * flick
	for k in ["flame", "core"]:
		var f: MeshInstance3D = _turbo[k]
		f.scale = Vector3(flick, length * (1.0 if k == "flame" else 0.6), flick)
		f.position.y = -length * (0.5 if k == "flame" else 0.3)
	if _turbo.light:
		(_turbo.light as OmniLight3D).light_energy = 2.0 * _turbo.power * flick
	_turbo.puff -= dt
	if _turbo.puff <= 0.0:
		_turbo.puff = 0.06
		var piv: Node3D = _turbo.pivot
		var tip: Vector3 = piv.global_transform * Vector3(0, -length, 0)
		effects.thruster(tip, -piv.global_basis.y * 4.0 * _turbo.power, 0.0, minf(1.0, _turbo.power * 0.6))
	# the wrecked bike smokes
	_smoke_t -= dt
	if _smoke_t <= 0.0:
		_smoke_t = 0.25
		effects.puff(body.global_transform * Vector3(-0.6, 0.9, 0), Color(0.3, 0.3, 0.32, 0.7), 1, 0.7)


func _step_rage(dt: float) -> void:
	_step_turbo(dt)
	if _act.is_empty():
		_act_cd -= dt * settings.speed
		if _act_cd <= 0.0 and not settings.get("peaceful", false):
			if randf() < 0.55:
				_start_charge()
			else:
				_act = {"kind": "throw", "stage": "windup", "t": 0.0}
				var wu: float = settings.windup + 0.25
				if not anim.is_empty():
					Net.both(self, "play_anim", ["windup", wu])
				effects.bubble(root, Vector3(0, 4.6, 0), "!", true, wu + 0.2)
				Sfx.warn()
		return
	match _act.kind:
		"throw":
			_step_throw(dt)
		"charge":
			_step_charge(dt)
		"stun":
			_step_stun(dt)


func _step_throw(dt: float) -> void:
	var a := _act
	a.t += dt
	if a.stage == "windup" and a.t >= settings.windup + 0.25:
		a.stage = "throw"
		a.t = 0.0
		if not anim.is_empty():
			Net.both(self, "play_anim", ["throw", true])
		_throw_accu()
	elif a.stage == "throw" and a.t >= 0.8:
		_act = {}
		_act_cd = randf_range(1.6, 2.8)


## A battery from the box on his rack, lobbed at you. Shoot it out of the air.
func _throw_accu() -> void:
	var from := body.global_transform * Vector3(0.1, 1.55, -0.25)
	var n := _accu_node()
	n.global_position = from
	var accurate: bool = randf() < settings.accuracy + 0.1
	var target := player_eye + Vector3(randf_range(-0.15, 0.15), randf_range(-0.1, 0.1), 0)
	if not accurate:
		target += Vector3(randf_range(-1, 1), randf_range(0.3, 1.2), 0).normalized() * randf_range(1.8, 2.8)
	var T := clampf(from.distance_to(target) / 13.0, 1.4, 2.3)
	var vel := (target - from) / T + Vector3(0, 0.5 * Config.GRAVITY * T, 0)
	projectiles.append({"kind": "accu", "label": "ACCU GERAAKT!", "node": n, "vel": vel, "age": 0.0, "spin": randf_range(5, 9),
		"accurate": accurate, "bounced": false})
	Sfx.whoosh()


func _accu_node() -> Node3D:
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.5, 0.36, 0.3)
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("ff6410")
	mat.emission_enabled = true
	mat.emission = Color("ff5a10")
	mat.emission_energy_multiplier = 1.5
	mi.material_override = mat
	n.add_child(mi)
	add_child(n)
	return n


## Line up on the far side of the square, rev with the turbo roaring, then come straight for your table.
func _start_charge() -> void:
	var c: Vector3 = Config.FOUNTAIN
	var away := Vector3(c.x - player_eye.x, 0, c.z - player_eye.z).normalized()
	var start := c + away * 3.0 + Vector3(randf_range(-5, 5), 0, 0)   # a short run-up: about 17 m from you
	_act = {"kind": "charge", "stage": "line_up", "t": 0.0, "dmg": 0.0}
	_set_path([root.position, root.position.lerp(start, 0.5) + _side_of(start) * 3.0, start], false, "_charge_rev")
	_want = 9.0 * settings.speed
	_face_player = false


func _side_of(to: Vector3) -> Vector3:
	var d := (to - root.position).normalized()
	return Vector3(-d.z, 0, d.x)


func _charge_rev() -> void:
	if _act.get("kind", "") != "charge":
		return
	_act.stage = "rev"
	_act.t = 0.0
	_want = 0.0
	_face_player = true
	effects.bubble(root, Vector3(0, 4.6, 0), "!", true, 1.5)
	Sfx.warn()
	Sfx.rev()


func _step_charge(dt: float) -> void:
	var a := _act
	a.t += dt
	match a.stage:
		"line_up":
			if a.t > 4.0:   # never got there: just go
				_charge_rev()
		"rev":
			if fmod(a.t, 0.45) < dt:
				Sfx.rev()
				effects.add_shake(0.1)
			if a.t >= 1.4:
				a.stage = "dash"
				a.t = 0.0
				var flat := Vector3(player_eye.x, 0, player_eye.z)
				var dir := (flat - root.position).normalized()
				_set_path([root.position, flat - dir * 1.0], false, "")
				_face_player = false
				_want = 15.0 * settings.speed
				effects.bubble(root, Vector3(0, 4.6, 0), "AAAAAAH!", false, 1.2)
				Sfx.roar()
		"dash":
			var flat := Vector3(player_eye.x, 0, player_eye.z)
			if root.position.distance_to(flat) < 4.0:
				# he swerves at the last moment, but takes your table (and your ice cream) with him
				player_hit.emit(Vector3(cos(_yaw), 0, -sin(_yaw)) * 8.0, "OMVERGEREDEN!")
				effects.add_shake(0.9)
				Sfx.clank_heavy()
				var side := 1.0 if randf() < 0.5 else -1.0
				var lat := Vector3(sin(_yaw), 0, cos(_yaw)) * side
				_set_path([root.position, root.position + lat * 6.0 + Vector3(cos(_yaw), 0, -sin(_yaw)) * 2.0,
					Config.FOUNTAIN + lat * 10.0], false, "_ride_loop")
				_want = 9.0 * settings.speed
				_act = {}
				_act_cd = randf_range(2.0, 3.2)


## Hit hard enough while he charges, he wipes out: down on his side for a few seconds (double damage).
func _wipe_out() -> void:
	_act = {"kind": "stun", "t": 0.0, "down": true}
	_want = 0.0
	_curve = null
	_speed = 0.0
	effects.popup_screen("UITGEGLEDEN! RAAK HEM NU!", "big", 0.5, 0.3, 1.8)
	effects.bubble(root, Vector3(0, 3.0, 0), ["AU! MIJN HEUP!", "DAT IS DE SCHULD VAN DE STRATEN!", "WIE HEEFT HIER GEVEEGD?!"].pick_random(), false, 2.0)
	effects.puff(root.position + Vector3(0, 0.3, 0), Color("9a8a78"), 8, 1.4)
	effects.add_shake(0.6)
	Sfx.clank_heavy()
	Sfx.cheer()


func _step_stun(dt: float) -> void:
	var a := _act
	a.t += dt
	var k: float = minf(1.0, a.t / 0.35) if a.t < 2.4 else maxf(0.0, 1.0 - (a.t - 2.4) / 0.5)
	body.rotation = Vector3(-1.25 * k, 0, 0)
	if a.t >= 2.9:
		_act = {}
		_act_cd = randf_range(1.2, 2.0)
		body.rotation = Vector3.ZERO
		_want = 9.0 * settings.speed
		_join_loop()
		effects.bubble(root, Vector3(0, 4.6, 0), RAGE.pick_random(), true, 1.8)


# ------------------------------------------------------------ projectiles (like FATBIKETRON's)

func _update_projectiles(dt: float) -> void:
	for i in range(projectiles.size() - 1, -1, -1):
		var p: Dictionary = projectiles[i]
		var node: Node3D = p.node
		p.age += dt
		var prev := node.global_position
		if p.kind == "rocket":
			var want: Vector3 = ((p.target as Vector3) - prev).normalized() * p.speed
			if prev.distance_to(p.target) > 3.0:
				p.vel = (p.vel as Vector3).lerp(want, minf(1.0, dt * 1.6))
			p.trail -= dt
			if p.trail <= 0:
				p.trail = 0.03
				effects.smoke_trail(prev)
		else:
			p.vel.y -= Config.GRAVITY * dt
			node.rotate_object_local(Vector3(1, 0.3, 0).normalized(), -p.spin * dt)
		var next: Vector3 = prev + p.vel * dt
		if p.kind == "rocket":
			node.basis = Basis(Quaternion(Vector3.RIGHT, (p.vel as Vector3).normalized())).scaled(Vector3.ONE * 1.3)
		node.global_position = next
		if next.distance_to(player_eye) < (1.1 if p.kind == "rocket" else 0.85):
			_remove_projectile(i)
			effects.explosion(player_eye + (prev - player_eye).normalized() * 2.2)
			Sfx.explosion(2.0)
			player_hit.emit(p.vel, "OPGEBLAZEN!" if p.kind == "rocket" else "ACCU TEGEN JE HOOFD!")
			continue
		var far := next.distance_to(player_eye) > 3.0
		var wh = game.world.raycast(prev, (next - prev).normalized(), prev.distance_to(next) + 0.1) if far and prev.distance_to(next) > 0.0001 else {}
		var gone: bool = p.age > 7.0 or next.z > player_eye.z + 4.0
		if not wh.is_empty() or next.y < 0.1 or gone:
			var at: Vector3 = wh.position if not wh.is_empty() else next
			_remove_projectile(i)
			effects.explosion(at)
			Sfx.explosion(at.distance_to(player_eye))


func _remove_projectile(i: int) -> void:
	projectiles[i].node.queue_free()
	projectiles.remove_at(i)


func raycast_projectiles(origin: Vector3, dir: Vector3, max_dist := 300.0) -> Array:
	var out = []
	for p in projectiles:
		var c: Vector3 = (p.node as Node3D).global_position - origin
		var tca = c.dot(dir)
		if tca < 0 or tca > max_dist:
			continue
		var r = 1.0 if p.kind == "rocket" else 0.9
		if c.length_squared() - tca * tca < r * r:
			out.append({"proj": p, "t": tca})
	out.sort_custom(func(a, b): return a.t < b.t)
	return out


func destroy_projectile(p: Dictionary) -> Vector3:
	var i = projectiles.find(p)
	var pos: Vector3 = (p.node as Node3D).global_position
	if i < 0:
		return pos
	_remove_projectile(i)
	effects.explosion(pos)
	Sfx.explosion(pos.distance_to(player_eye))
	return pos


func threats() -> Array:
	var out = []
	if state != "fight":
		return out
	for p in projectiles:
		var pos: Vector3 = (p.node as Node3D).global_position
		out.append({"pos": pos, "kind": "knife", "urgency": clampf(1.0 - pos.distance_to(player_eye) / 30.0, 0.0, 1.0)})
	var st: String = _act.get("stage", "")
	if _act.get("kind", "") == "salvo" and st == "windup":
		out.append({"pos": _muzzle(0), "kind": "windup", "urgency": clampf(_act.t / (settings.windup * 1.3 + 0.2), 0.0, 1.0)})
	elif _act.get("kind", "") == "throw" and st == "windup":
		out.append({"pos": body.global_transform * Vector3(0, 1.6, 0), "kind": "windup", "urgency": clampf(_act.t / (settings.windup + 0.25), 0.0, 1.0)})
	elif _act.get("kind", "") == "charge" and (st == "rev" or st == "dash"):
		out.append({"pos": body.global_transform * Vector3(0, 1.6, 0), "kind": "windup", "urgency": 1.0 if st == "dash" else clampf(_act.t / 1.4, 0.0, 1.0)})
	return out


# ------------------------------------------------------------ hits

func raycast(origin: Vector3, dir: Vector3, max_dist := 300.0) -> Dictionary:
	if state != "fight" or not root.visible:
		return {}
	var best = {}
	var xf := body.global_transform
	for c in CAPS:
		var part: String = c[3]
		if part in ["PodL", "PodR", "Accu"] and not parts[part].alive:
			continue
		var t = Fatbiketron._ray_capsule(origin, dir, xf * (c[0] as Vector3), xf * (c[1] as Vector3), c[2] * S)
		if t >= 0 and t <= max_dist and (best.is_empty() or t < best.t):
			best = {"part": part, "t": t}
	if not best.is_empty():
		best.point = origin + dir * best.t
	return best


func parts_in_radius(point: Vector3, radius: float) -> Array:
	var out = []
	if state != "fight" or phase < 2:
		return out
	var xf := body.global_transform
	for c in CAPS:
		var part: String = c[3]
		if out.has(part) or part == "Bike" or part == "Head":
			continue
		if phase == 2 and not (part in ["PodL", "PodR", "Accu"] and parts[part].alive):
			continue
		if phase == 3 and part != "Body":
			continue
		var a: Vector3 = xf * (c[0] as Vector3)
		var b: Vector3 = xf * (c[1] as Vector3)
		var ab := b - a
		var u := clampf((point - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0, 1)
		if (a + ab * u).distance_to(point) < radius + c[2] * S:
			out.append(part)
	return out


func damage(part: String, amount: float, point: Vector3) -> Dictionary:
	if state != "fight":
		return {"result": "none"}
	if part == "Bike" or phase == 1 or (phase == 2 and (part == "Body" or part == "Head")):
		effects.puff(point, Color("ffd27a"), 2, 0.3)
		if _tip_t <= 0:
			_tip_t = 3.5
			var tip := "NOG NIET! EERST ZIJN PERSONEEL!" if phase == 1 else ("SCHIET ZIJN RAKETPODS EN ACCU KAPOT!" if phase == 2 else "RAAK HEM, NIET DE FIETS!")
			effects.popup_world(point, tip, "bad", 1.6)
			if phase <= 2 and part != "Bike":
				effects.bubble(root, Vector3(0, 4.6, 0), ["HAHA! DAT KIETELT!", "IK BEN TE DIK VOOR JOU!", "MIS!"].pick_random(), false, 1.4)
		return {"result": "armor", "part": part}
	var key := "Body" if part == "Head" else part
	var p: Dictionary = parts[key]
	if not p.alive:
		effects.puff(point, Color("ffd27a"), 2, 0.3)
		return {"result": "armor", "part": part}
	var dmg := amount
	if key == "Body":
		dmg *= (1.6 if part == "Head" else 1.0) * (1.5 if _act.get("kind", "") == "stun" else 1.0)
	p.hp = maxf(0.0, p.hp - dmg)
	Net.both(self, "flash_part", [key])
	effects.puff(point, Color("ffcf8a"), 3, 0.5)
	if _pain_t <= 0 and randf() < 0.4:
		_pain_t = 2.8
		effects.bubble(root, Vector3(0, 4.6, 0), PAIN.pick_random(), false, 1.4)
		Net.both(self, "play_anim", ["react", "Shock"])
	if key == "Body" and _act.get("kind", "") == "charge" and _act.get("stage", "") == "dash":
		_act.dmg += dmg
		if _act.dmg >= 4.0 * settings.hp:
			_wipe_out()
	if p.hp > 0:
		return {"result": "hit", "part": part}
	p.alive = false
	if key == "Body":
		Net.both(self, "_start_dying")
		return {"result": "dead", "part": part}
	Net.both(self, "_break_part", [key])
	return {"result": "broken", "part": key}


func _set_overlay(part: String, mat: Material) -> void:
	var nodes := []
	if part == "Body":
		nodes = rider.find_children("*", "MeshInstance3D", true, false) if is_instance_valid(rider) else []
	elif _nodes.get(part) and is_instance_valid(_nodes[part]):
		nodes = [_nodes[part]]
	for mi in nodes:
		(mi as GeometryInstance3D).material_overlay = mat


func unflash(part: String) -> void:
	_flash.erase(part)
	_set_overlay(part, null)


func flash_part(part: String) -> void:
	_flash[part] = 0.08
	_set_overlay(part, _flash_mat)


func _break_part(part: String) -> void:
	parts[part].alive = false
	var node: Node3D = _nodes.get(part)
	var center: Vector3 = node.global_position if node else body.global_position
	if node:
		if node is GeometryInstance3D:
			(node as GeometryInstance3D).material_overlay = null
		var aabb: AABB = (node as MeshInstance3D).get_aabb() if node is MeshInstance3D else AABB()
		center = node.global_transform * aabb.get_center()
		var away := root.position - player_eye
		away.y = 0
		var out := center - root.position
		out.y = 0
		effects.add_debris(node, center, out.normalized() * randf_range(3, 5) + away.normalized() * 2.0 + Vector3(0, randf_range(7, 10), 0),
			Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6)), {"radius": 0.5, "life": 4.0, "bounce": 0.35})
	effects.explosion(center)
	Sfx.explosion(center.distance_to(player_eye))
	Sfx.clank_heavy()
	effects.add_shake(0.5)
	effects.bubble(root, Vector3(0, 4.6, 0), ("MIJN ACCU!" if part == "Accu" else "MIJN RAKETTEN!"), true, 1.8)
	if _parts_left() == 0:
		_act = {}
		_start_phase3()


# ------------------------------------------------------------ the end

## Over the handlebars: he flies, his bike tumbles and blows up, he lands flat on the klinkers and stays there.
func _start_dying() -> void:
	state = "dying"
	_act = {}
	_die = {"t": 0.0, "landed": false, "said": false}
	if not _turbo.is_empty():
		(_turbo.pivot as Node3D).queue_free()
		_turbo = {}
	var fwd := Vector3(cos(_yaw), 0, -sin(_yaw))
	var center := body.global_transform * Vector3(-0.1, 1.1, 0)
	if not anim.is_empty():
		RiderAnim.knocked(anim)
	var opts := {"radius": 0.42 * S, "lie_radius": 0.24 * S, "life": 600.0, "stars": true, "limbs": [], "gravity": 0.8}
	if not anim.is_empty():
		opts.on_land = func():
			RiderAnim.landed(anim)
			_die.landed = true
	var axis := Vector3.UP.cross(fwd)
	effects.add_debris(rider, center, fwd * (4.0 + _speed * 0.4) + Vector3(0, 9.0, 0), axis * 4.0 + Vector3(0, randf_range(-1, 1), 0), opts)
	for nm in ["wf", "wr", "Ram", "Flag"]:
		var part: Node3D = _nodes.get(nm)
		if part and is_instance_valid(part):
			var c := part.global_position
			var out := Vector3(c.x - root.position.x, 0, c.z - root.position.z).normalized() * randf_range(4, 8)
			effects.add_debris(part, c, out + Vector3(0, randf_range(6, 10), 0), Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9)),
				{"radius": 0.4, "life": 6.0, "bounce": 0.5})
	effects.add_debris(bike, body.global_position + Vector3(0, 1.0, 0), fwd * 3.0 + Vector3(0, 5.0, 0),
		Vector3(randf_range(-4, 4), randf_range(-2, 2), randf_range(-4, 4)), {"radius": 0.8, "life": 6.0, "bounce": 0.3})
	effects.explosion(root.position + Vector3(0, 1.0, 0))
	Sfx.explosion(root.position.distance_to(player_eye))
	Sfx.roar()
	effects.add_shake(1.2)
	effects.bubble(root, Vector3(0, 3.5, 0), "NEEEEEE!", true, 1.6)


func _step_dying(dt: float) -> void:
	_die.t += dt
	if _die.t > 0.6 and _die.t < 2.2 and fmod(_die.t, 0.4) < dt:
		var at := root.position + Vector3(randf_range(-2, 2), randf_range(0.5, 2.0), randf_range(-2, 2))
		effects.explosion(at)
		Sfx.explosion(at.distance_to(player_eye) + 4.0)
	if _die.t >= 3.4 and not _die.said and is_instance_valid(rider):
		_die.said = true
		effects.bubble(rider, Vector3(0, 1.6, 0), "...het was tóch de fiets.", false, 4.0)
	if _die.t >= 3.6:
		state = "dead"
		game.boss_defeated()


# ------------------------------------------------------------ co-op: a guest's La Stoeris follows the host's (Coop)

## The node of something the host's La Stoeris just threw or fired.
func twin(kind: String) -> Node3D:
	if kind != "rocket":
		return _accu_node()
	var node: Node3D = _rocket_tpl.duplicate()
	node.visible = true
	node.scale = Vector3.ONE * 1.3
	add_child(node)
	return node


func mirror_step(dt: float) -> void:
	_t += dt
	if state != "dying" and state != "dead" and not anim.is_empty():
		RiderAnim.ride(anim, 7.0 / S)
	_step_turbo(dt)


func play_anim(what: String, arg) -> void:
	if anim.is_empty():
		return
	match what:
		"react":
			RiderAnim.react(anim, arg)
		"windup":
			RiderAnim.windup(anim, arg)
		"throw":
			RiderAnim.throw(anim, arg)


## Where he ended up (the finale walks you past him).
func lying_at() -> Vector3:
	return rider.global_position if is_instance_valid(rider) else root.position
