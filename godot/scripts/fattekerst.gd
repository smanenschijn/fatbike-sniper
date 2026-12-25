class_name FatteKerst
extends Node3D
## FATTE KERST, the end boss of DE ELFBIKETOCHT: a Santa in a tracksuit on a chopped turbo sleigh pulled by four
## reindeer-fatbikes (blender/build_fattekerst.py; the bikes themselves come from riders.glb).
## Intro: he comes round the windmill, low over the drawbridge, and swoops over your head.
## Phase 1: he flies his rounds above the canal and throws presents (shoot them down). Shoot the reindeer-bikes off the
##   sleigh; every one he loses costs him height, and the sack of presents on the back can go too.
## Phase 2: two reindeer or less: bombing runs along the quay that leave holes in the ice.
## Phase 3: no reindeer left: he drops through the air onto the ice and races round on his runners, charging the quay.
##   Now he himself takes the damage. Beaten, he goes through the ice.
## The whole team follows the trail of the first reindeer, like a snake. Same interface as Fatbiketron and LaStoeris.

signal player_hit(vel: Vector3, reason: String)

const S := 1.45
const PAIR := [2.6, 5.5]          # how far ahead of the sleigh the pairs of reindeer run
const DEER := ["Deer0", "Deer1", "Deer2", "Deer3"]   # 0/1 lead pair (left, right), 2/3 the pair behind them
const NAMES := {"Deer0": "RUDOLF", "Deer1": "DONNER EN BLIKSEM", "Deer2": "PRANSER", "Deer3": "KNALPOT", "Sack": "ZAK"}
const HP := {"Deer0": 7.0, "Deer1": 7.0, "Deer2": 7.0, "Deer3": 7.0, "Sack": 9.0, "Body": 30.0}
const BAR := [["Deer0", "RUDOLF", "#ff4a3a"], ["Deer1", "BLIKSEM", "#c98a4a"], ["Deer2", "PRANSER", "#c98a4a"], ["Deer3", "KNALPOT", "#c98a4a"],
	["Sack", "ZAK", "#ffc44d"], ["Body", "FATTE KERST", "#e0262b"]]
const SHOUTS := ["HO, HO, HOGER DAN 25 KM/U!", "BEN JE BRAAF GEWEEST? NOPE!", "GRATIS BEZORGD!", "FATTE KERST, MATTIE!", "DIT IS GEEN BROMMER, DIT IS EEN SLEE!",
	"MIJN RENDIEREN ZIJN OPGEVOERD!", "KIJK UIT, BREEKBAAR!", "JINGLE BELLS, JONGEN!"]
const PAIN := ["MIJN TRAININGSPAK!", "NIET MIJN KETTING!", "HO, HO, AU!", "JIJ KRIJGT NIKS VAN MIJ!", "DIT KOMT OP DE LIJST!"]
const CAPS := {
	"Body": [Vector3(-0.45, 1.05, 0), Vector3(-0.42, 1.7, 0), 0.5],
	"Head": [Vector3(-0.42, 2.05, 0), Vector3(-0.42, 2.4, 0), 0.32],
	"Sack": [Vector3(-1.75, 1.35, 0), Vector3(-1.75, 2.3, 0), 0.5],
	"Hull": [Vector3(-1.2, 0.75, 0), Vector3(1.2, 0.8, 0), 0.55],
}
const DEER_CAP := [Vector3(-0.45, 0.55, 0), Vector3(0.6, 1.0, 0), 0.62]

var game
var riders: Riders
var effects: Effects
var player_eye := Vector3.ZERO
var settings := {"accuracy": 0.6, "windup": 0.75, "hp": 1.0, "speed": 1.0}
var state := "hidden"   # hidden | intro | fight | dying | dead
var phase := 0
var projectiles: Array = []
var parts := {}
var cam_focus := Vector3.ZERO
var head_open := false
var _intro := {}

var root: Node3D
var body: Node3D
var _lib: Node3D
var _n := {}               # Santa, Santa_Head, Santa_ArmR, Santa_ArmL, Sack
var _home := {}
var _deer := {}            # name -> {node, wheels, ph, pair, side}
var _ropes: Array = []
var _gifts: Array = []
var _rope_mat: StandardMaterial3D
var _flash_mat: StandardMaterial3D
var _flash := {}
var _fill: OmniLight3D

var _t := 0.0
var _pos := Vector3.ZERO   # the front of the team
var _vel := Vector3.ZERO
var _trail: Array = []     # where the front has been, newest first
var _goal := Vector3.ZERO
var _goal_t := 0.0
var _act := {}
var _act_cd := 3.0
var _shout_t := 4.0
var _pain_t := 0.0
var _tip_t := 0.0
var _jingle := 0.0
var _roll := 0.0
var _smoke := 0.0
var _die := {}
var _yaw := 0.0            # phase 3: the sleigh on the ice
var _spin := 0.0


func setup(g, r: Riders, fx: Effects, eye: Vector3) -> void:
	game = g
	riders = r
	effects = fx
	player_eye = eye
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.albedo_color = Color(1, 0.95, 0.85, 0.55)
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_rope_mat = StandardMaterial3D.new()
	_rope_mat.albedo_color = Color("d8a52c")
	_rope_mat.metallic = 0.8
	_rope_mat.roughness = 0.35


## Loaded when he is needed: nobody pays for him on the other squares.
func _build_model() -> void:
	_drop_head()
	for x in [root, _lib, _fill]:
		if x:
			x.queue_free()
	for d in _deer.values():
		if is_instance_valid(d.node):
			d.node.queue_free()
	for x in _ropes:
		x.queue_free()
	_deer.clear()
	_ropes.clear()
	_gifts.clear()
	_n.clear()
	_lib = load("res://assets/models/fattekerst.glb").instantiate()
	add_child(_lib)
	_lib.visible = false
	for mi in _lib.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		for s in m.get_surface_count():
			var mat := m.surface_get_material(s) as BaseMaterial3D
			if mat:
				mat.vertex_color_use_as_albedo = true
				Look.edge(mat)
	root = Node3D.new()
	add_child(root)
	body = Node3D.new()
	body.scale = Vector3.ONE * S
	root.add_child(body)
	for nm in ["Sleigh", "Santa", "Santa_Head", "Santa_ArmR", "Santa_ArmL", "Sack"]:
		var x: Node3D = _lib.find_child(nm, true, false)
		var xf := x.transform
		x.reparent(body, false)
		x.transform = xf
		_n[nm] = x
		_home[nm] = xf
	for i in 3:
		_gifts.append(_lib.find_child("Gift_%d" % i, true, false))
	var deer: Node3D = _lib.find_child("Deer", true, false)
	var nose: Node3D = _lib.find_child("Deer_Nose", true, false)
	for i in 4:
		var h := Node3D.new()
		add_child(h)
		var b: Node3D = riders.make_bike(["#6b3f22", "#7a4a28", "#5c3820", "#835432"][i], "#e0262b")
		h.add_child(b)
		h.add_child(deer.duplicate())
		if i == 0:
			h.add_child(nose.duplicate())
		h.scale = Vector3.ONE * S
		h.visible = false
		_deer[DEER[i]] = {"node": h, "wheels": [b.find_child("Bike_WheelFront", true, false), b.find_child("Bike_WheelRear", true, false)],
			"ph": randf() * TAU, "pair": i / 2, "side": -1.0 if i % 2 == 0 else 1.0}
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.025
	cm.height = 1.0
	cm.radial_segments = 6
	for i in 6:
		var r := MeshInstance3D.new()
		r.mesh = cm
		r.material_override = _rope_mat
		r.visible = false
		add_child(r)
		_ropes.append(r)
	if not Config.is_web():   # the neon under the hull lights the ice
		var l := OmniLight3D.new()
		l.light_color = Color("38c8ff")
		l.light_energy = 3.0
		l.omni_range = 9.0
		l.position = Vector3(0, -0.4, 0)
		body.add_child(l)
		_fill = OmniLight3D.new()   # and a fill light from your side: against the evening sky he'd be a silhouette
		_fill.light_color = Color("ffd9b0")
		_fill.light_energy = 2.5
		_fill.omni_range = 17.0
		_fill.omni_attenuation = 0.7
		_fill.visible = false
		add_child(_fill)
	root.visible = false
	Winter.light_actor(root)
	for d in _deer.values():
		Winter.light_actor(d.node)


# ------------------------------------------------------------ lifecycle

func reset() -> void:
	state = "hidden"
	phase = 0
	for p in projectiles:
		p.node.queue_free()
	projectiles.clear()
	parts.clear()
	for k in HP:
		var mx: float = HP[k] * settings.hp
		parts[k] = {"hp": mx, "max": mx, "alive": true}
	_act = {}
	_act_cd = 2.5
	_flash.clear()
	_die = {}
	_intro = {}
	_trail.clear()
	_roll = 0.0
	_spin = 0.0
	_drop_head()
	if root:
		root.visible = false
	if _fill:
		_fill.visible = false
	for d in _deer.values():
		if is_instance_valid(d.node):
			d.node.visible = false
	for r in _ropes:
		r.visible = false


func card() -> Array:
	return ["FATTE KERST", "Ho, ho, hoger dan 25 kilometer per uur"]


func defeat_text() -> String:
	return "KERST IS GERED!"


func broken_text(part: String) -> Array:
	if part == "Sack":
		return ["CADEAUTJESREGEN!", ""]
	var n := bikes_left()
	return ["%s UITGESPANNEN!" % NAMES[part], "NOG %d RENDIEREN" % n if n > 1 else ("NOG ÉÉN RENDIER!" if n == 1 else "HIJ STORT NEER!")]


func bikes_left() -> int:
	return DEER.filter(func(k): return parts[k].alive).size()


func targets() -> Array:
	var out := []
	if state != "fight":
		return out
	for k in DEER:
		if parts[k].alive:
			out.append({"part": k, "pos": (_deer[k].node as Node3D).global_transform * Vector3(0.1, 0.8, 0)})
	if phase == 3:
		for k in ["Body", "Head"]:
			out.append({"part": k, "pos": body.global_transform * (CAPS[k][0] as Vector3)})
	return out


func bar_state() -> Array:
	return BAR.map(func(b): return {"name": b[1], "frac": parts[b[0]].hp / parts[b[0]].max, "color": Color(b[2]), "alive": parts[b[0]].alive,
		"locked": b[0] == "Body" and phase < 3})


# ------------------------------------------------------------ intro

func start_intro() -> void:
	_build_model()
	reset()
	state = "intro"
	_intro = {"t": 0.0, "stage": "fly", "card": false}
	_place_team(Vector3(6, 19, -95), Vector3(0.0, -0.12, 1.0).normalized())
	_goal = Vector3(1.5, 9.5, -34)
	root.visible = true
	for d in _deer.values():
		d.node.visible = true
	cam_focus = _pos
	Sfx.play("sleigh", 0.0)
	Sfx.play("hoho", -4.0, 0.8)
	effects.bubble(game.world.square, Vector3(0, 6, -20), "WAT HOOR IK DAAR?", false, 2.2)


func skip_intro() -> void:
	if state != "intro" or _intro.stage == "card":
		return
	_place_team(Vector3(8, 9, -17), Vector3(1, 0, 0.1).normalized())
	_intro.stage = "card"
	_intro.t = 0.0


func _place_team(at: Vector3, dir: Vector3) -> void:
	_pos = at
	_vel = dir * 13.0
	_trail.clear()
	for i in 70:
		_trail.append(at - dir * i * 0.3)
	_pose(0.0)


func _step_intro(dt: float) -> void:
	_intro.t += dt
	var look: Vector3 = body.global_transform * Vector3(0.4, 1.4, 0)
	match _intro.stage:
		"fly":   # in over the bridge, up over your head, round and back in front of you
			if _pos.distance_to(_goal) < 6.0 and not _intro.has("up"):
				_intro.up = true
				_goal = Vector3(-15, 10.0, -8)
				Sfx.play("hoho", 2.0)
				effects.bubble(root, Vector3(0, 4.4, 0), "HO! HO! HO!", true, 2.0)
			elif _intro.has("up") and _pos.distance_to(_goal) < 6.0 and not _intro.has("round"):
				_intro.round = true
				_goal = Vector3(9, 8.5, -17)
			_steer(dt, 15.0, 1.5)
			if _intro.has("round") and _pos.distance_to(_goal) < 5.0 or _intro.t > 11.0:
				_intro.stage = "card"
				_intro.t = 0.0
		"card":
			if not _intro.card:
				_intro.card = true
				game.boss_card()
				Sfx.play("hoho", 2.0)
			_goal = Vector3(sin(_t * 0.5) * 12.0, 8.5, -18 + cos(_t * 0.7) * 5.0)
			_steer(dt * 0.55, 9.0, 1.6)
			if _intro.t > 2.8:
				state = "fight"
				phase = 1
				_new_goal()
				game.boss_fight_start()
	_pose(dt)
	cam_focus = cam_focus.lerp(look, minf(1.0, dt * 6.0))


# ------------------------------------------------------------ flying: the front steers, the rest follows its trail

func _steer(dt: float, speed: float, turn: float) -> void:
	var want := (_goal - _pos).normalized()
	var d := _vel.normalized()
	var a := d.angle_to(want)
	if a > 0.001:
		var ax := d.cross(want)
		if ax.length() < 0.01:
			ax = Vector3.UP
		d = d.rotated(ax.normalized(), minf(a, turn * dt))
	d.y = clampf(d.y, -0.42, 0.42)
	_vel = d.normalized() * lerpf(_vel.length(), speed, minf(1.0, dt * 1.5))
	_pos += _vel * dt
	if _trail.is_empty() or (_trail[0] as Vector3).distance_to(_pos) > 0.3:
		_trail.push_front(_pos)
		if _trail.size() > 90:
			_trail.pop_back()


## A point this many metres behind the front, on the trail, and the direction of travel there.
func _behind(dist: float) -> Array:
	var prev := _pos
	var left := dist
	for p in _trail:
		var l := prev.distance_to(p)
		if l >= left and l > 0.001:
			return [prev.lerp(p, left / l), (prev - (p as Vector3)).normalized()]
		left -= l
		prev = p
	var d := _vel.normalized()
	return [prev - d * left, d]


static func _face(d: Vector3, roll: float) -> Basis:
	var x := d.normalized()
	var z := x.cross(Vector3.UP).normalized()
	var y := z.cross(x)
	return Basis(x, y, z) * Basis(Vector3.RIGHT, roll)


func _pose(dt: float) -> void:
	var fwd := _vel.normalized()
	var turn := 0.0
	if _trail.size() > 12:
		var old: Vector3 = ((_trail[8] as Vector3) - (_trail[12] as Vector3)).normalized()
		turn = wrapf(atan2(-fwd.z, fwd.x) - atan2(-old.z, old.x), -PI, PI)
	_roll = lerpf(_roll, clampf(-turn * 0.9, -0.55, 0.55), minf(1.0, dt * 3.0))
	var gap: float = PAIR[1] * S
	for k in DEER:
		var d: Dictionary = _deer[k]
		if not is_instance_valid(d.node) or not parts.is_empty() and not parts[k].alive:
			continue
		var at := _behind(gap - PAIR[1 - d.pair] * S)
		var b := _face(at[1], _roll)
		var gallop := sin(_t * 9.0 + d.ph)
		var n: Node3D = d.node
		n.global_transform = Transform3D(b * Basis(Vector3.BACK, gallop * 0.09), (at[0] as Vector3) + b.z * d.side * 0.78 * S + b.y * (gallop * 0.12 - 0.3)).scaled_local(Vector3.ONE * S)
		for w in d.wheels:
			if w:
				(w as Node3D).rotate_object_local(Vector3(0, 0, 1), -dt * 26.0)
	if phase < 3:
		var at := _behind(gap)
		# the side that lost its reindeer hangs down
		var lost := 0.0
		if not parts.is_empty():
			for k in DEER:
				if not parts[k].alive:
					lost += _deer[k].side * 0.13
		var b := _face(at[1], _roll + lost + sin(_t * 2.1) * 0.04)
		root.global_transform = Transform3D(b, (at[0] as Vector3) + Vector3(0, sin(_t * 1.7) * 0.15 - 0.6, 0))
	_draw_ropes()
	_animate(dt)


func _draw_ropes() -> void:
	var i := 0
	var bow := [root.global_transform * (Vector3(1.55, 0.7, -0.5) * S), root.global_transform * (Vector3(1.55, 0.7, 0.5) * S)]
	for r in _ropes:
		r.visible = false
	if phase >= 3:
		return
	for side in 2:
		var from: Vector3 = bow[side]
		for pair in [1, 0]:
			var k: String = DEER[pair * 2 + side]
			if not parts[k].alive:
				continue
			var n: Node3D = _deer[k].node
			var to: Vector3 = n.global_transform * Vector3(-0.35, 0.8, 0)
			_rope(i, from, to)
			i += 1
			from = n.global_transform * Vector3(0.42, 1.12, 0)
	# the reins in his hand
	var hand: Vector3 = body.global_transform * Vector3(0.1, 1.66, 0.42)
	for pair in [1, 0]:
		if parts[DEER[pair * 2]].alive and i < _ropes.size():
			_rope(i, hand, (_deer[DEER[pair * 2]].node as Node3D).global_transform * Vector3(0.43, 1.35, 0))
			i += 1
			break


func _rope(i: int, a: Vector3, b: Vector3) -> void:
	if i >= _ropes.size() or a.distance_to(b) < 0.05:
		return
	var r: MeshInstance3D = _ropes[i]
	r.visible = true
	var d := b - a
	r.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, d.normalized())).scaled_local(Vector3(1, d.length(), 1)), (a + b) * 0.5)


func _animate(dt: float) -> void:
	if _fill:
		_fill.visible = root.visible
		_fill.global_position = root.global_position + _vel.normalized() * 4.0 + (player_eye - root.global_position).normalized() * 6.5 + Vector3(0, 1.0, 0)
	var laugh := absf(sin(_t * 8.0)) * (0.05 if _shout_t > 3.2 else 0.012)
	(_n.Santa as Node3D).scale = Vector3(1.0 + laugh * 0.5, 1.0 + laugh, 1.0 + laugh * 0.5)
	var h: Node3D = _n.Santa_Head
	h.transform = _home.Santa_Head
	var to := body.global_transform.affine_inverse() * player_eye - h.position
	h.rotation.y = clampf(atan2(-to.z, to.x), -1.25, 1.25)
	h.rotation.z = sin(_t * 3.0) * 0.05 + laugh
	var arm: Node3D = _n.Santa_ArmR
	arm.transform = _home.Santa_ArmR
	var wind := 0.0
	if _act.get("kind", "") == "throw":
		wind = -minf(1.0, _act.t / 0.3) * 1.5 if not _act.thrown else lerpf(1.1, 0.0, clampf(_act.after / 0.5, 0, 1))
	arm.rotation.z = -wind + sin(_t * 2.6) * 0.1
	_jingle -= dt
	if _jingle <= 0.0 and phase < 3 and bikes_left() > 0:
		_jingle = 1.9
		Sfx.play("sleigh", clampf(-2.0 - _pos.distance_to(player_eye) / 8.0, -14.0, -4.0))
	_exhaust(dt)


## The turbine's flames and a trail of stardust.
func _exhaust(dt: float) -> void:
	_smoke -= dt
	if _smoke <= 0.0:
		_smoke = 0.035
		for z in [-0.75, 0.75]:
			var e: Vector3 = root.global_transform * (Vector3(-1.6, 0.72, z) * S)
			effects._spawn("fire", Color("ff8a30") if randf() < 0.7 else Color("60d0ff"), randf_range(0.25, 0.5), e, -_vel * 0.15 + Vector3(0, 0.3, 0), 0.25, 1.8)
		if randf() < 0.5:   # stardust
			effects._spawn("flash", Color(1.0, 0.85, 0.45), randf_range(0.05, 0.13), root.global_position + Vector3(randf_range(-1, 1), randf_range(-0.6, 0.4), randf_range(-1, 1)), Vector3(0, -0.7, 0), randf_range(0.6, 1.3), 0.3)


# ------------------------------------------------------------ the fight

func step(dt: float) -> void:
	if state == "hidden":
		return
	_t += dt
	for k in _flash.keys():
		_flash[k] -= dt
		if _flash[k] <= 0:
			unflash(k)
	_pain_t -= dt
	_tip_t -= dt
	_update_projectiles(dt)
	match state:
		"intro":
			_step_intro(dt)
		"fight":
			_step_fight(dt)
		"dying":
			_step_dying(dt)


func _height() -> float:
	return 5.2 + bikes_left() * 1.1


func _new_goal() -> void:
	_goal_t = randf_range(2.2, 3.6)
	var side: float = -signf(_pos.x) if absf(_pos.x) > 5.0 else [-1.0, 1.0].pick_random()
	_goal = Vector3(side * randf_range(9, 17), _height() + randf_range(-0.8, 1.2), randf_range(-13, 0))


func _step_fight(dt: float) -> void:
	_shout_t -= dt
	if _shout_t <= 0.0:
		_shout_t = randf_range(4.5, 7.0)
		effects.bubble(root, Vector3(0, 4.4, 0), SHOUTS.pick_random(), false, 2.0)
		if randf() < 0.6:
			Sfx.play("hoho", 0.0)
	if phase == 3:
		_step_ice(dt)
		return
	_goal_t -= dt
	if _act.get("kind", "") == "bomb":
		_step_bomb(dt)
	elif _goal_t <= 0.0 or _pos.distance_to(_goal) < 4.0:
		_new_goal()
	_steer(dt, 11.5 * settings.speed, 1.25)
	_pose(dt)
	_act_cd -= dt
	if _act.is_empty():
		if _act_cd <= 0.0 and not settings.get("peaceful", false):
			if phase == 2 and randf() < 0.45:
				var sx := -signf(_pos.x) if absf(_pos.x) > 3.0 else 1.0
				_act = {"kind": "bomb", "t": 0.0, "next": 0.0, "to": sx, "n": 0}
				effects.popup_screen("BOMTAPIJT!", "bad", 0.5, 0.36, 1.4)
				Sfx.warn()
			elif riders.in_cone(root.global_position):
				_act = {"kind": "throw", "t": 0.0, "thrown": false, "after": 0.0}
				effects.bubble(root, Vector3(0, 4.6, 0), "!", true, settings.windup + 0.35)
				Sfx.warn()
	elif _act.kind == "throw":
		_act.t += dt
		if not _act.thrown and _act.t >= settings.windup + 0.25:
			_act.thrown = true
			_throw(player_eye, randf() < settings.accuracy)
			if phase == 2:
				_throw(player_eye + Vector3(randf_range(-3, 3), 0, -1.5), false)
		if _act.thrown:
			_act.after += dt
			if _act.after > 0.5:
				_act = {}
				_act_cd = randf_range(1.6, 2.8) * (0.8 if phase == 2 else 1.0)


## A pass along the quay, a present every few metres.
func _step_bomb(dt: float) -> void:
	_act.t += dt
	_goal = Vector3(_act.to * 19.0, 5.5, -3.0)
	if absf(_pos.x) < 15.0 or _act.n > 0:
		_act.next -= dt
		if _act.next <= 0.0 and _act.n < 6:
			_act.next = 0.33
			_act.n += 1
			var p := _spawn_gift(root.global_position + Vector3(0, 0.3, 0))
			p.vel = _vel * 0.45 + Vector3(0, 1.0, randf_range(-1.0, 2.0))
			p.bomb = true
	if _pos.distance_to(_goal) < 5.0 or _act.t > 6.0:
		_act = {}
		_act_cd = randf_range(1.8, 2.8)
		_new_goal()


func _spawn_gift(from: Vector3) -> Dictionary:
	var n := (_gifts.pick_random() as Node3D).duplicate() as Node3D
	add_child(n)
	n.visible = true
	n.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * 1.35), from)
	var p := {"node": n, "kind": "rocket", "vel": Vector3.ZERO, "age": 0.0, "label": "CADEAUTJE GERAAKT!", "bomb": false,
		"ax": Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.5).normalized()}
	projectiles.append(p)
	return p


func _throw(target: Vector3, accurate: bool) -> void:
	var from: Vector3 = body.global_transform * Vector3(-0.1, 2.1, -0.75)
	var to := target
	if not accurate:
		to += Vector3(randf_range(-1, 1), randf_range(-0.2, 1), 0).normalized() * randf_range(1.6, 2.8)
	var T := clampf(from.distance_to(to) / 12.5, 1.15, 2.4)
	var p := _spawn_gift(from)
	p.vel = (to - from) / T + Vector3(0, 0.5 * Config.GRAVITY * T, 0)
	Sfx.whoosh()
	effects.bubble(root, Vector3(0, 4.4, 0), ["VANGEN!", "VOOR JOU, MATTIE!", "GEEN BONNETJE!", "UITPAKKEN!"].pick_random(), true, 1.2)


func _update_projectiles(dt: float) -> void:
	for i in range(projectiles.size() - 1, -1, -1):
		var p: Dictionary = projectiles[i]
		var n: Node3D = p.node
		p.age += dt
		p.vel.y -= Config.GRAVITY * dt
		var prev := n.global_position
		var next: Vector3 = prev + p.vel * dt
		n.global_position = next
		n.rotate(p.ax, dt * 5.0)
		if randf() < dt * 25.0:
			effects._spawn("flash", Color(1, 0.85, 0.5), 0.12, prev, Vector3.ZERO, 0.5, 0.3)
		if next.distance_to(player_eye) < 1.0:
			_remove(i)
			effects.explosion(player_eye + (prev - player_eye).normalized() * 6.0)   # closer and the fire fills your whole screen
			Sfx.explosion(2.0)
			player_hit.emit(p.vel, "INGEPAKT!")
			continue
		var wh: Dictionary = {}
		if next.distance_to(player_eye) > 3.0 and p.age > 0.1:
			wh = game.world.raycast(prev, (next - prev).normalized(), prev.distance_to(next) + 0.1)
		if not wh.is_empty() or next.y < 0.1 or p.age > 7.0:
			var at: Vector3 = wh.position if not wh.is_empty() else Vector3(next.x, 0.0, next.z)
			_remove(i)
			effects.explosion(player_eye + (at - player_eye).normalized() * maxf(6.0, at.distance_to(player_eye)))
			_confetti(at)
			Sfx.explosion(at.distance_to(player_eye))
			if p.bomb and at.y < 0.6:
				game.winter.crack(at, 1.5)


func _confetti(at: Vector3) -> void:
	Net.tap(self, "_confetti", [at])
	for i in 14:
		effects._spawn("puff", [Color("ffcf3a"), Color("e0262b"), Color("2fbf6b"), Color("ffffff"), Color("4a90ff")].pick_random(), randf_range(0.08, 0.16), at + Vector3(0, 0.4, 0),
			Vector3(randf_range(-5, 5), randf_range(3, 9), randf_range(-5, 5)), randf_range(0.9, 1.7), 0.8, 6.0, 0.97)


func _remove(i: int) -> void:
	projectiles[i].node.queue_free()
	projectiles.remove_at(i)


# ------------------------------------------------------------ phase 3: down on the ice

func _crash() -> void:
	phase = 3
	_act = {"kind": "fall", "vy": 1.0}
	_yaw = atan2(-_vel.z, _vel.x)
	_vel = Vector3(_vel.x, 0, _vel.z) * 0.9
	_spin = 3.0
	head_open = true
	Sfx.play("hoho", 2.0, 1.35)
	effects.bubble(root, Vector3(0, 4.4, 0), "HO! HO! HOOOOOOO!", true, 1.8)


func _step_ice(dt: float) -> void:
	var p := root.global_position
	var kind: String = _act.get("kind", "")
	var fwd := Vector3(cos(_yaw), 0, -sin(_yaw))
	match kind:
		"fall":
			_act.vy -= 13.0 * dt
			p += Vector3(_vel.x, _act.vy, _vel.z) * dt
			p.x = clampf(p.x, -17, 17)
			p.z = clampf(p.z, -17, 3)
			_yaw += dt * 1.6
			if p.y <= 0.0:
				p.y = 0.0
				effects.explosion(p)
				effects.add_shake(1.0)
				Sfx.clank_heavy()
				Sfx.stomp(6.0)
				game.winter.crack(p + fwd * 4.5, 1.7)
				for i in 10:
					effects.puff(p + Vector3(randf_range(-2, 2), 0.2, randf_range(-2, 2)), Color("e8f4ff"), 3, 1.3)
				effects.popup_screen("NU HIJ ZELF!", "big", 0.5, 0.3, 1.8)
				_act = {"kind": "stun", "t": 3.2}
		"stun":
			_act.t -= dt
			_vel *= exp(-0.9 * dt)
			_yaw += _spin * dt
			_spin *= exp(-0.9 * dt)
			p = _slide(p, dt)
			if _act.t <= 0.0:
				_act = {"kind": "race", "t": randf_range(3.5, 5.0), "goal": 0}
				effects.bubble(root, Vector3(0, 4.4, 0), "ZONDER RENDIEREN KAN IK HET OOK!", true, 1.8)
				Sfx.rev()
		"race":   # laps round the ring, drifting
			_act.t -= dt
			var c := Vector3(0, 0, -5)
			var a := atan2(p.z - c.z, p.x - c.x) + 0.55
			var g := c + Vector3(cos(a) * 11.0, 0, sin(a) * 8.0)
			_drive(g, 11.5, 2.4, dt)
			p = _slide(p, dt)
			if _act.t <= 0.0 and not settings.get("peaceful", false):
				if randf() < 0.5:
					_act = {"kind": "aim", "t": 0.0, "dmg": 0.0}
					effects.bubble(root, Vector3(0, 4.6, 0), "!", true, 1.6)
					Sfx.rev()
				else:
					_act = {"kind": "race", "t": randf_range(1.6, 2.6)}
					_throw(player_eye, randf() < settings.accuracy)
			elif _act.t <= 0.0:
				_act.t = 3.0
		"aim":   # turns to you, turbine howling
			_act.t += dt
			_vel *= exp(-2.2 * dt)
			var to := player_eye - p
			_yaw = lerp_angle(_yaw, atan2(-to.z, to.x), minf(1.0, dt * 4.0))
			p = _slide(p, dt) + Vector3(randf_range(-0.02, 0.02), 0, randf_range(-0.02, 0.02))
			if _act.t > settings.windup + 0.8:
				_act = {"kind": "charge", "t": 0.0, "dmg": _act.dmg}
				Sfx.rocket()
		"charge":
			_act.t += dt
			_drive(Vector3(clampf(player_eye.x, -6, 6), 0, 14.0), 17.0, 1.2, dt)
			p += _vel * dt
			if p.z > 6.4:   # rammed the quay: a wall of snow in your face
				effects.add_shake(1.2)
				Sfx.stomp(3.0)
				for i in 14:
					effects.puff(Vector3(p.x + randf_range(-3, 3), 1.2, 9.6), Color("f2f8ff"), 3, 1.5)
				if absf(p.x - player_eye.x) < 4.5:
					player_hit.emit(_vel, "OVERREDEN DOOR DE KERSTMAN!")
				_vel = Vector3(_vel.x * 0.4, 0, -6.0)
				_spin = 4.0
				_act = {"kind": "stun", "t": 1.6}
	root.global_transform = Transform3D(Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, clampf(fwd.cross(_vel).y * -0.03, -0.3, 0.3)), p)
	_animate(dt)
	if _vel.length() > 3.0 and randf() < dt * 45.0:   # the runners cut the ice
		var b: Vector3 = root.global_transform * (Vector3(-1.2, 0.05, [-0.52, 0.52].pick_random()) * S)
		effects._spawn("puff", Color(0.88, 0.95, 1.0, 0.6), randf_range(0.3, 0.7), b, -_vel * 0.12 + Vector3(0, randf_range(1, 2.4), 0), 0.8, 2.5, 2.0)


func _drive(goal: Vector3, speed: float, grip: float, dt: float) -> void:
	var to := goal - root.global_position
	_yaw = lerp_angle(_yaw, atan2(-to.z, to.x), minf(1.0, dt * grip))
	_vel = _vel.lerp(Vector3(cos(_yaw), 0, -sin(_yaw)) * speed * settings.speed, minf(1.0, dt * 1.7))


func _slide(p: Vector3, dt: float) -> Vector3:
	p += _vel * dt
	if absf(p.x) > 19.0:
		_vel.x *= -0.6
		p.x = clampf(p.x, -19, 19)
	if p.z < -19.0 or p.z > 5.0:
		_vel.z *= -0.6
		p.z = clampf(p.z, -19, 5)
	return p


# ------------------------------------------------------------ hits

func raycast_projectiles(origin: Vector3, dir: Vector3, max_dist := 300.0) -> Array:
	var out := []
	for p in projectiles:
		var c: Vector3 = (p.node as Node3D).global_position - origin
		var tca := c.dot(dir)
		if tca >= 0 and tca <= max_dist and c.length_squared() - tca * tca < 0.95 * 0.95:
			out.append({"proj": p, "t": tca})
	out.sort_custom(func(a, b): return a.t < b.t)
	return out


func destroy_projectile(p: Dictionary) -> Vector3:
	var i := projectiles.find(p)
	var pos: Vector3 = (p.node as Node3D).global_position
	if i >= 0:
		_remove(i)
		effects.explosion(pos)
		_confetti(pos)
		Sfx.explosion(pos.distance_to(player_eye))
	return pos


func threats() -> Array:
	var out := []
	if state != "fight":
		return out
	for p in projectiles:
		if p.bomb:
			continue
		var pos: Vector3 = (p.node as Node3D).global_position
		out.append({"pos": pos, "kind": "knife", "urgency": clampf(1.0 - pos.distance_to(player_eye) / 30.0, 0.0, 1.0)})
	var k: String = _act.get("kind", "")
	if (k == "throw" and not _act.thrown) or k == "aim" or k == "charge":
		out.append({"pos": body.global_transform * Vector3(0, 1.6, 0), "kind": "windup", "urgency": 1.0 if k == "charge" else clampf(_act.t / (settings.windup + 0.5), 0.0, 1.0)})
	return out


func raycast(origin: Vector3, dir: Vector3, max_dist := 300.0) -> Dictionary:
	if state != "fight":
		return {}
	var best := {}
	for k in DEER:
		if parts[k].alive:
			var xf := (_deer[k].node as Node3D).global_transform
			var t := Fatbiketron._ray_capsule(origin, dir, xf * (DEER_CAP[0] as Vector3), xf * (DEER_CAP[1] as Vector3), DEER_CAP[2] * S)
			if t >= 0 and t <= max_dist and (best.is_empty() or t < best.t):
				best = {"part": k, "t": t}
	var bx := body.global_transform
	for k in CAPS:
		if k == "Sack" and not parts.Sack.alive:
			continue
		var c: Array = CAPS[k]
		var t := Fatbiketron._ray_capsule(origin, dir, bx * (c[0] as Vector3), bx * (c[1] as Vector3), c[2] * S)
		if t >= 0 and t <= max_dist and (best.is_empty() or t < best.t):
			best = {"part": k, "t": t}
	if not best.is_empty():
		best.point = origin + dir * best.t
	return best


func parts_in_radius(point: Vector3, radius: float) -> Array:
	var out := []
	if state != "fight":
		return out
	for k in DEER:
		if parts[k].alive and (_deer[k].node as Node3D).global_position.distance_to(point) < radius + S:
			out.append(k)
	var d := root.global_position.distance_to(point)
	if parts.Sack.alive and d < radius + S:
		out.append("Sack")
	if phase == 3 and d < radius + S * 1.4:
		out.append("Body")
	return out


func damage(part: String, amount: float, point: Vector3) -> Dictionary:
	if state != "fight":
		return {"result": "none"}
	if part == "Hull" or (phase < 3 and (part == "Body" or part == "Head")):
		effects.puff(point, Color("ffd27a"), 2, 0.3)
		if _tip_t <= 0.0:
			_tip_t = 3.5
			effects.popup_world(point, "SCHIET EERST ZIJN RENDIEREN LOS!" if phase < 3 else "RAAK HEM, NIET DE SLEE!", "bad", 1.6)
		return {"result": "armor", "part": part}
	var key := "Body" if part == "Head" else part
	var p: Dictionary = parts[key]
	if not p.alive:
		return {"result": "armor", "part": part}
	var dmg := amount * (1.6 if part == "Head" else 1.0) * (1.5 if key == "Body" and _act.get("kind", "") == "stun" else 1.0)
	p.hp = maxf(0.0, p.hp - dmg)
	Net.both(self, "flash_part", [key])
	effects.puff(point, Color("f4f9ff"), 3, 0.5)
	if _pain_t <= 0.0 and key == "Body":
		_pain_t = 2.4
		effects.bubble(root, Vector3(0, 4.4, 0), PAIN.pick_random(), false, 1.4)
	if key == "Body" and _act.get("kind", "") in ["aim", "charge"]:
		_act.dmg += dmg
		if _act.dmg >= 5.0 * settings.hp:   # shot off course
			_spin = [-7.0, 7.0].pick_random()
			_vel *= 0.6
			_act = {"kind": "stun", "t": 3.0}
			effects.popup_screen("HIJ TOLT!", "bonus", 0.5, 0.36, 1.4)
			Sfx.clank_heavy()
	if p.hp > 0.0:
		return {"result": "hit", "part": part}
	p.alive = false
	if key == "Body":
		Net.both(self, "_start_dying")
		game.boss_defeated()
		return {"result": "dead", "part": part}
	Net.both(self, "_break", [key])
	return {"result": "broken", "part": key}


func flash_part(part: String) -> void:
	_flash[part] = 0.08
	_overlay(part, _flash_mat)


func unflash(part: String) -> void:
	_flash.erase(part)
	_overlay(part, null)


# ------------------------------------------------------------ co-op: a guest's Fatte Kerst follows the host's (Coop)

## The node of a present the host's Fatte Kerst just threw.
func twin(_kind: String) -> Node3D:
	var n := (_gifts.pick_random() as Node3D).duplicate() as Node3D
	add_child(n)
	n.visible = true
	n.scale = Vector3.ONE * 1.35
	return n


func mirror_step(dt: float) -> void:
	_t += dt
	if _fill and root:
		_fill.visible = root.visible
		_fill.global_position = root.global_position + (player_eye - root.global_position).normalized() * 6.5 + Vector3(0, 1.0, 0)
	if root and root.visible and state != "dying":
		_vel = root.global_basis.x.normalized() * 12.0
		_exhaust(dt)


func _overlay(part: String, mat: Material) -> void:
	var nodes := []
	if part == "Body":
		nodes = [_n.Santa, _n.Santa_Head, _n.Santa_ArmL, _n.Santa_ArmR]
	elif part == "Sack":
		nodes = [_n.Sack]
	elif _deer.has(part) and is_instance_valid(_deer[part].node):
		nodes = (_deer[part].node as Node3D).find_children("*", "GeometryInstance3D", true, false)
	for n in nodes:
		if is_instance_valid(n) and n is GeometryInstance3D:
			(n as GeometryInstance3D).material_overlay = mat


func _break(part: String) -> void:
	parts[part].alive = false
	_overlay(part, null)
	_flash.erase(part)
	var spin := Vector3(randf_range(-4, 4), randf_range(-5, 5), randf_range(-6, 6))
	if part == "Sack":
		var s: Node3D = _n.Sack
		var at := s.global_transform * Vector3(0, 0.8, 0)
		effects.explosion(at)
		s.reparent(self, true)
		effects.add_debris(s, at, Vector3(_vel.x * 0.3, 5, _vel.z * 0.3), spin, {"radius": 0.6, "life": 5.0})
		for i in 16:
			var g := (_gifts.pick_random() as Node3D).duplicate() as Node3D
			add_child(g)
			g.visible = true
			g.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * randf_range(0.8, 1.3)), at)
			effects.add_debris(g, at, Vector3(randf_range(-7, 7), randf_range(3, 10), randf_range(-5, 7)), Vector3(randf(), randf(), randf()) * 9.0, {"radius": 0.3, "life": randf_range(4, 6), "bounce": 0.45, "bowl": 0})
		return
	var d: Dictionary = _deer[part]
	var n: Node3D = d.node
	var c := n.global_transform * Vector3(0, 0.7, 0)
	effects.explosion(c)
	effects.add_shake(0.4)
	effects.add_debris(n, c, _vel * 0.8 + Vector3(randf_range(-2, 2), 4.5, 2.0), spin, {"radius": 0.65 * S, "life": 6.0, "bounce": 0.35, "stars": true, "bowl": 0})
	Sfx.play("sleigh", 0.0, 0.7)
	var left := bikes_left()
	if left == 0:
		_crash()
	elif left <= 2 and phase == 1:
		phase = 2


# ------------------------------------------------------------ beaten

func _start_dying() -> void:
	state = "dying"
	_act = {}
	_die = {"t": 0.0, "hole": false, "next": 0.0}
	for p in projectiles:
		p.node.queue_free()
	projectiles.clear()
	Sfx.play("hoho", 3.0, 0.7)
	effects.bubble(root, Vector3(0, 4.4, 0), "HET IJS... HOUDT HET... NIET!", true, 2.4)
	_spin = 8.0


## Head above water, going round in the hole.
func _head_afloat() -> void:
	(_n.Santa_Head as Node3D).reparent(self, true)


## The loose head doesn't go away with `root`. Left behind it floats on into the next round, and in co-op the host and
## the guests then number his nodes differently (Coop._number).
func _drop_head() -> void:
	var h = _n.get("Santa_Head")
	if is_instance_valid(h) and h.get_parent() == self:
		h.queue_free()


func _step_dying(dt: float) -> void:
	_die.t += dt
	var t: float = _die.t
	var p := root.global_position
	_vel *= exp(-1.6 * dt)
	_spin *= exp(-1.0 * dt)
	_yaw += _spin * dt
	p = _slide(p, dt)
	if t > 0.9 and not _die.hole:
		_die.hole = true
		_vel = Vector3.ZERO
		game.winter.crack(p, 3.6)
		effects.explosion(p)
		effects.add_shake(1.0)
		Sfx.play("plons", 3.0, 0.7)
		for i in 4:
			effects.splash(p + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2)))
		Net.both(self, "_head_afloat")
	_die.next -= dt
	if _die.next <= 0.0 and t < 3.5:
		_die.next = 0.35
		effects.firework(Vector3(randf_range(-18, 18), 2, randf_range(-40, -22)), randf_range(17, 27), ["ball", "ring", "willow"].pick_random())
		_confetti(p + Vector3(randf_range(-2, 2), 0.5, randf_range(-2, 2)))
	var sink := clampf((t - 0.9) / 1.6, 0.0, 1.0)
	root.global_transform = Transform3D(Basis(Vector3.UP, _yaw) * Basis(Vector3.BACK, sink * 1.05), p + Vector3(0, -p.y - sink * sink * 6.0, 0))
	if _die.hole:
		var h: Node3D = _n.Santa_Head
		h.global_transform = Transform3D(Basis(Vector3.UP, -PI / 2 + sin(_t) * 0.6).scaled(Vector3.ONE * S), Vector3(p.x + cos(_t * 0.7) * 0.8, -0.12 + sin(_t * 2.4) * 0.07, p.z + sin(_t * 0.7) * 0.8))
		if sink >= 1.0:
			root.visible = false
			if _fill:
				_fill.visible = false
	if t > 6.0:
		(_n.Santa_Head as Node3D).visible = false
		state = "dead"
