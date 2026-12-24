class_name Coop
extends Node3D
## Playing together, on top of Net. The host's game is the real one; this file tells the guests about it and lets a guest's
## game follow: riders along the same paths, the boss node by node, everybody's hearts and score, the mates at the tables.
## What a guest's shots hit comes in as claims, scored by the same Game functions as the host's own shots.

signal start_wanted(settings: Dictionary)   # guest: the host starts a round
signal team_changed(list: Array)

const TICK := 1.0 / 15.0
const AIM_TICK := 0.1
const OUT_SECS := 12.0      # no hearts left: the waiter needs this long to bring a new ice cream
const START_WAIT := 25.0    # the slowest phone gets this long to load the square

static var I: Coop

var game        # Game (untyped: Game also refers to us)
var party: Array = []       # ids of who plays this round
var waiting := false        # loading: the round starts when everybody is ready
var boss_after := 1         # who the boss is after
var mates := {}             # id -> Mate
var _slots := {}            # id -> seat 1..4
var _ready_ids := {}
var _wait_t := 0.0
var _tick := 0.0
var _tick_n := 0
var _aim_t := 0.0
var _aim := []
var _after_t := 0.0
var _silent := 0.0         # guest: this long nothing from the host
var _ghosts: Array = []     # the others' stones, scoops and rockets
var _team := ""
# the boss, node by node
var _nodes: Array = []
var _sent := {}
var _sent_vis := {}
var _gone := {}
var _goal := {}
var _pid := 0
var _projs := {}


func setup(g) -> void:
	I = self
	game = g
	var known := {"effects": g.effects, "sfx": Sfx, "hud": g.hud, "world": g.world, "riders": g.riders, "winter": g.winter,
		"market": g.market, "street": g.street, "game": g}
	for k in known:
		Net.register(k, known[k])
	for b in g.bosses.values():
		Net.register("boss", b)
	Net.objects["boss"] = g.boss
	Net.received.connect(_on_message)
	Net.left.connect(_on_left)
	g.effects.bubbled.connect(_tell_bubble)


# ------------------------------------------------------------ who plays

## This round is (or is about to be) played together.
func playing() -> bool:
	return Net.active() and not party.is_empty()


func my_seat() -> int:
	return _slots.get(Net.me, 1) if playing() else 1


## Whom a rider or a boss picks on: anybody who still has an ice cream.
static func pick_target() -> int:
	if not Net.live or I == null:
		return Net.me
	var up: Array = I.party.filter(func(id): return I._up(id))
	return up.pick_random() if not up.is_empty() else Net.me


static func eye_of(id: int, mine: Vector3) -> Vector3:
	if not Net.live or id == Net.me or I == null:
		return mine
	return I.game.world.home_seat + (Config.seat(I._slots.get(id, 1))[0] as Vector3)


func _up(id: int) -> bool:
	return Net.players.has(id) and Net.players[id].out <= 0.0


## You're waiting for a new ice cream: no shooting.
func benched() -> bool:
	return Net.live and not _up(Net.me)


func hearts_left() -> int:
	return party.reduce(func(sum, id): return sum + Net.players.get(id, {"hearts": 0}).hearts, 0)


## More players, more fatbikes.
func harder(diff: Dictionary) -> Dictionary:
	if Net.live:
		var n := party.size() - 1
		diff.max_alive = roundi(diff.max_alive * minf(1.5, 1.0 + 0.25 * n))
		diff.spawn_interval /= 1.0 + 0.4 * n
	return diff


# ------------------------------------------------------------ starting and stopping

## Host: everybody loads the square; the countdown starts when the last one is there.
func launch(settings: Dictionary) -> void:
	var ids := Net.players.keys()
	ids.sort()
	_take_places(ids)
	Net.send(0, ["start", settings, ids])


func _take_places(ids: Array) -> void:
	Net.live = false
	party = ids.duplicate()
	_slots.clear()
	for i in party.size():
		_slots[party[i]] = i + 1
	waiting = true
	_wait_t = 0.0
	_ready_ids = {Net.me: true}


## Called at the end of Game.reset.
func begin() -> void:
	for m in mates.values():
		m.queue_free()
	mates.clear()
	for gh in _ghosts:
		gh.node.queue_free()
	_ghosts.clear()
	_nodes.clear()
	_goal.clear()
	_projs.clear()
	_team = ""
	boss_after = Net.me
	if not playing():
		party.clear()
		waiting = false
		team_changed.emit([])
		return
	for id in party:
		if Net.players.has(id):
			Net.players[id].merge({"hearts": game.max_hearts, "out": 0.0, "score": 0}, true)
		if id != Net.me:
			var m := Mate.new()
			game.world.add_child(m)
			m.setup(game, id, _slots[id])
			mates[id] = m
	if Net.is_guest():
		Net.send(1, ["ready"])
	_show_team()


func _go() -> void:
	waiting = false
	Net.live = true
	_silent = 0.0
	Net.quiet = 0
	Net.skip = 0


## Leaving the room, or the connection went: whoever goes on, goes on alone.
func stop() -> void:
	party.clear()
	_slots.clear()
	waiting = false
	for m in mates.values():
		m.queue_free()
	mates.clear()
	game.hearts = maxi(game.hearts, 1)
	game.boss.player_eye = game.world.eye
	_team = ""
	team_changed.emit([])


func finish(reason: String) -> void:
	Net.event(["end", reason, game.score, game.stats, _player_state()])


func hide_mates() -> void:
	for m in mates.values():
		m.visible = false


func _on_left(id: int) -> void:
	if not id in party:
		return
	party.erase(id)
	if mates.has(id):
		mates[id].queue_free()
		mates.erase(id)
	Net.quiet += 1
	game.effects.popup_screen("%s IS VAN TAFEL" % String(Net.players[id].name).to_upper(), "", 0.5, 0.2, 2.0)
	Net.quiet -= 1
	if Net.is_host() and Net.live:
		_all_out.call_deferred("")


func _player_state() -> Dictionary:
	var out := {}
	for id in party:
		if Net.players.has(id):
			var p: Dictionary = Net.players[id]
			out[id] = [p.hearts, p.out, p.score]
	return out


func _take_state(st: Dictionary) -> void:
	for id in st:
		if Net.players.has(id):
			var was_out := not _up(id)
			Net.players[id].merge({"hearts": st[id][0], "out": st[id][1], "score": st[id][2]}, true)
			if id == Net.me:
				game.hearts = st[id][0]
				game.hud.set_hearts(game.hearts, game.max_hearts)
			if was_out and _up(id):
				_show_back(id)


## Everybody's name, hearts and score, for the HUD and the end screen.
func team() -> Array:
	var out := []
	for id in party:
		if Net.players.has(id):
			var p: Dictionary = Net.players[id]
			out.append({"id": id, "name": p.name, "hearts": p.hearts, "out": ceili(p.out), "score": p.score,
				"color": Net.COLORS[_slots.get(id, 1) - 1], "me": id == Net.me})
	return out


func _show_team() -> void:
	var t := team()
	var key := str(t)
	if key != _team:
		_team = key
		team_changed.emit(t)


# ------------------------------------------------------------ hearts

func credit(who: int, n: int) -> void:
	if Net.live and Net.is_host():
		var p: Dictionary = Net.players.get(who if who != 0 else Net.me, {})
		if not p.is_empty():
			p.score = maxi(0, p.score + n)


func hurt(who: int, vel: Vector3, reason: String) -> void:
	if Net.is_guest():
		Net.claim(["hurt", vel, reason])
		return
	if not who in party or not _up(who):
		return
	var p: Dictionary = Net.players[who]
	p.hearts = maxi(0, p.hearts - 1)
	if p.hearts == 0:
		p.out = OUT_SECS
	Net.event(["hurt", who, p.hearts, p.out, vel])
	_show_hurt(who, vel)
	_all_out(reason)


func _all_out(reason: String) -> void:
	if Net.live and not party.any(_up):
		game.end_round(reason if reason != "" else "ALLE IJSJES OM!")


func _show_hurt(who: int, vel: Vector3) -> void:
	var left: int = Net.players[who].hearts
	Net.quiet += 1
	if who == Net.me:
		game.hearts = left
		game.hud.set_hearts(left, game.max_hearts)
		game.hud.hurt()
		game.effects.add_shake(1.0)
		Sfx.hurt()
		var fell: bool = game.world.ijsje_fall.is_empty()
		if fell:
			game.world.knock_over_ijsje(Vector3(vel.x, 0, vel.z).normalized())
		game.effects.popup_screen("IJSJE OP! DE OBER HAALT EEN NIEUW" if left == 0 else ("NEE, MIJN IJSJE!" if fell else ("AUWW! LAATSTE LEVEN!" if left == 1 else "AU!")),
			"bad", 0.5, 0.55, 2.0 if left == 0 else 1.0)
	elif mates.has(who):
		mates[who].hurt(left)
	Net.quiet -= 1


func _show_back(who: int) -> void:
	Net.quiet += 1
	if who == Net.me:
		game.hearts = Net.players[who].hearts
		game.hud.set_hearts(game.hearts, game.max_hearts)
		game.world.reset_ijsje()
		game.effects.popup_screen("NIEUW IJSJE! KNALLEN!", "bonus", 0.5, 0.5, 1.8)
		Sfx.ready_sound()
	elif mates.has(who):
		mates[who].back()
	Net.quiet -= 1


## A heart for everybody; who's waiting for an ice cream gets it right away. True when you needed one yourself.
func heal() -> bool:
	var mine: bool = Net.players[Net.me].hearts < game.max_hearts
	if Net.is_host():
		for id in party:
			var p: Dictionary = Net.players.get(id, {})
			if p.is_empty():
				continue
			var was_out := not _up(id)
			p.hearts = mini(game.max_hearts, p.hearts + 1)
			p.out = 0.0
			if was_out:
				_show_back(id)
		game.hearts = Net.players[Net.me].hearts
		game.hud.set_hearts(game.hearts, game.max_hearts)
	return mine


# ------------------------------------------------------------ every frame

func frame(dt: float) -> void:
	if not playing():
		return
	if waiting:
		_wait_t += dt
		if Net.is_host() and (party.all(func(id): return _ready_ids.has(id)) or _wait_t > START_WAIT):
			Net.send(0, ["go"])
			_go()
	if not Net.live:
		return
	var up_now := benched()
	if Net.is_host():
		for id in party:
			var p: Dictionary = Net.players.get(id, {})
			if not p.is_empty() and p.out > 0.0:
				p.out -= dt
				if p.out <= 0.0:
					p.out = 0.0
					p.hearts = 1
					_show_back(id)
		_tell_projectiles()
		_tick += dt
		if _tick >= TICK:
			_tick = fmod(_tick, TICK)
			_snapshot()
	else:
		_silent += minf(dt, 0.1)   # their phone rang, or their tab is behind another one: then nothing moves
		if _silent > 3.0:
			_silent = 0.0
			game.effects.popup_screen("%s IS EVEN WEG..." % String(Net.players.get(1, {"name": "DE HOST"}).name).to_upper(), "bad", 0.5, 0.3, 2.8)
		for id in party:
			if Net.players.has(id) and Net.players[id].out > 0.0:
				Net.players[id].out = maxf(0.05, Net.players[id].out - dt)   # the host says when it's over
	if up_now:
		game.weapons.root.visible = false
	_aim_t -= dt
	if _aim_t <= 0.0:
		_aim_t = AIM_TICK
		var cam: Camera3D = game.camera
		var a := [snappedf(cam.rotation.y, 0.002), snappedf(cam.rotation.x, 0.002), game.weapons.index]
		if a != _aim:
			_aim = a
			Net.send(0, ["aim"] + a)
	_step_ghosts(dt * maxf(game.bt.scale, 0.5))
	_show_team()


# ------------------------------------------------------------ shots

func tell_shot(key: String, ends: Array) -> void:
	if Net.live:
		Net.send(0, ["shot", key, PackedVector3Array(ends)])


func tell_throw(key: String, vel: Vector3, flavour: String) -> void:
	if Net.live:
		Net.send(0, ["toss", key, vel, flavour])


func _weapon(key: String) -> Dictionary:
	for w in game.weapons.list:
		if w.key == key:
			return w
	return {}


func _step_ghosts(dt: float) -> void:
	for i in range(_ghosts.size() - 1, -1, -1):
		var p: Dictionary = _ghosts[i]
		var node: Node3D = p.node
		var d: Dictionary = p.w.projectile
		p.age += dt
		p.vel.y -= d.gravity * dt
		var prev := node.global_position
		var next: Vector3 = prev + p.vel * dt
		var dir: Vector3 = (p.vel as Vector3).normalized()
		if d.has("explode"):
			node.basis = Basis(Quaternion(Vector3.RIGHT, dir))
			game.effects.smoke_trail(prev)
		var far: float = prev.distance_to(next) + d.radius
		var at = null
		var wh: Dictionary = game.world.raycast(prev, dir, far)
		var rh: Array = game.riders.raycast(prev, dir, far, 0.2)
		var bh: Dictionary = game.boss.raycast(prev, dir, far)
		if not rh.is_empty():
			at = rh[0].point
		elif not bh.is_empty():
			at = bh.point
		elif not wh.is_empty():
			at = wh.position
		if at != null or next.y < 0.0 or p.age > 4.0:
			if d.has("ice") and at != null:
				Net.quiet += 1
				game.effects.splat(at, Color(p.flavour), not rh.is_empty())
				Net.quiet -= 1
			node.queue_free()
			_ghosts.remove_at(i)
		else:
			node.global_position = next


# ------------------------------------------------------------ host -> guests

static func tell_spawn(r: Dictionary) -> void:
	if not Net.live or not Net.is_host():
		return
	var c: Curve3D = r.curve
	var pts := PackedVector3Array()
	for i in c.point_count:
		pts.append_array([c.get_point_position(i), c.get_point_in(i), c.get_point_out(i)])
	Net.event(["rider", r.id, r.type, r.look, pts, c.up_vector_enabled, r.speed])


func _tell_bubble(target: Node3D, offset: Vector3, text: String, warn: bool, life: float) -> void:
	if not Net.is_host() or not is_instance_valid(target):
		return
	var who = target.global_position
	for r in game.riders.list:
		if r.root == target:
			who = r.id
	if who is Vector3:
		var i := _nodes.find(target)
		if i >= 0:
			who = -1 - i
	Net.event(["bubble", who, offset, text, warn, life])


func _snapshot() -> void:
	_tick_n += 1
	var rs := PackedFloat32Array()
	for r in game.riders.list:
		rs.append_array([float(r.id), r.dist, r.get("v", r.speed)])
	var c: Coaster = game.world.coaster()
	Net.event(["s", game.state, game.time, game.score, [game.bt.meter, game.bt.active, game.bt.t], _player_state(), rs,
		c.head if c else 0.0, _boss_snapshot()])


## The boss: how he's doing, his projectiles, and every node of him that moved.
func _boss_snapshot() -> Array:
	var b = game.boss
	if b.state == "hidden" or _nodes.is_empty():
		return []
	var ids := PackedInt32Array()
	var xf := PackedFloat32Array()
	var vis := PackedInt32Array()
	for i in _nodes.size():
		var n = _nodes[i]
		if not is_instance_valid(n) or n.is_queued_for_deletion():
			if not _gone.has(i):
				_gone[i] = true
				vis.append(-1 - i)
			continue
		if not b.is_ancestor_of(n):   # shot off: everybody has their own debris
			continue
		var t: Transform3D = n.transform
		if not _sent.has(i) or not t.is_equal_approx(_sent[i]):
			_sent[i] = t
			ids.append(i)
			xf.append_array([t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z,
				t.origin.x, t.origin.y, t.origin.z])
		if _sent_vis.get(i) != n.visible:
			_sent_vis[i] = n.visible
			vis.append(i * 2 + int(n.visible))
	var ps := []
	for p in b.projectiles:
		if p.has("pid"):
			ps.append([p.pid, (p.node as Node3D).global_position, p.vel])
	return [b.state, int(b.get("phase")) if b.get("phase") != null else 0, b.head_open, boss_after, b.cam_focus, ps, _nodes.size(), ids, xf, vis,
		b.bar_state() if _tick_n % 4 == 0 else []]


func _tell_projectiles() -> void:
	var there := {}
	for p in game.boss.projectiles:
		if not p.has("pid"):
			_pid += 1
			p.pid = _pid
			_projs[_pid] = p
			Net.event(["bp+", _pid, p.kind, (p.node as Node3D).global_position, p.vel, p.get("target", Vector3.ZERO), p.get("speed", 0.0),
				p.get("bomb", false)])
		there[p.pid] = true
	for pid in _projs.keys():
		if not there.has(pid):
			if not _projs[pid].has("told"):
				Net.event(["bp-", pid, false])
			_projs.erase(pid)


## Host: now and then the boss turns to somebody else, but never halfway an attack.
func aim_boss(dt: float) -> void:
	if not Net.live:
		return
	var b = game.boss
	_after_t -= dt
	var act = b.get("_act") if b.get("_act") != null else b.get("_attack")
	if (_after_t <= 0.0 or not _up(boss_after)) and b.projectiles.is_empty() and act is Dictionary \
			and (act.is_empty() or act.get("kind", "") in ["race", "stun"]):
		_after_t = randf_range(4.0, 7.0)
		var others := party.filter(func(id): return _up(id) and id != boss_after)
		if not others.is_empty():
			boss_after = others.pick_random()
	b.player_eye = eye_of(boss_after, game.world.eye)


## Both sides, right after the boss' intro began: number his nodes, so they can be told apart over the line.
func watch_boss() -> void:
	_nodes.clear()
	_sent.clear()
	_sent_vis.clear()
	_gone.clear()
	_goal.clear()
	_projs.clear()
	boss_after = 1
	if playing():
		_number(game.boss)


func _number(n: Node) -> void:
	for c in n.get_children():
		# lights differ between the web and the app; skeletons play their own animation
		if c.is_queued_for_deletion() or c is Light3D or c is Skeleton3D or not c is Node3D:
			continue
		_nodes.append(c)
		_number(c)


# ------------------------------------------------------------ guest: following the host

func _on_message(from: int, m: Array) -> void:
	match m[0]:
		"start":
			if from == 1 and Net.is_guest() and m.size() > 2 and Net.me in m[2]:
				_take_places(m[2])
				start_wanted.emit(m[1])
			return
		"go":
			if from == 1 and waiting:
				_go()
			return
		"ready":
			_ready_ids[from] = true
			return
	if not Net.live or not from in party:
		return
	match m[0]:
		"aim":
			if mates.has(from):
				mates[from].aim(m[1], m[2], m[3])
		"shot":
			_mate_shot(from, m[1], m[2])
		"toss":
			_mate_toss(from, m[1], m[2], m[3])
		_:
			if Net.is_host():
				_on_claim(from, m)
			elif from == 1:
				_on_event(m)


func _mate_shot(from: int, key: String, ends: PackedVector3Array) -> void:
	var m: Mate = mates.get(from)
	if m == null or not m.visible:
		return
	if Net.is_host():
		game.stats.shots += 1
	Net.quiet += 1
	m.kick(key)
	game.effects.muzzle_flash(m.muzzle(), 0.45)
	Sfx.shot(key, 7.0)
	if key == "sniper" and not ends.is_empty():
		game._tracer(m.muzzle(), ends[0])
	for i in mini(ends.size(), 4):
		game.effects.puff(ends[i], Color("d8cbb5"), 2, 0.3)
	Net.quiet -= 1


func _mate_toss(from: int, key: String, vel: Vector3, flavour: String) -> void:
	var m: Mate = mates.get(from)
	var w := _weapon(key)
	if m == null or not m.visible or not w.has("projectile"):
		return
	if Net.is_host():
		game.stats.shots += 1
	Net.quiet += 1
	m.kick(key)
	Sfx.shot(key, 7.0)
	Net.quiet -= 1
	var node: Node3D = game._projectile_node(w, flavour)
	game.world.add_child(node)
	node.global_position = m.muzzle()
	_ghosts.append({"node": node, "vel": vel, "w": w, "flavour": flavour, "age": 0.0})


func _on_event(m: Array) -> void:
	var riders: Riders = game.riders
	var r: Dictionary = riders.by_id(m[1]) if m.size() > 1 and m[1] is int else {}
	match m[0]:
		"s":
			_silent = maxf(0.0, _silent - 0.5)   # a hidden browser tab still crawls on, a step per second
			_take_snapshot(m)
		"rider":
			var c := Curve3D.new()
			c.bake_interval = 0.25
			c.up_vector_enabled = m[5]
			var pts: PackedVector3Array = m[4]
			for i in range(0, pts.size() - 2, 3):
				c.add_point(pts[i], pts[i + 1], pts[i + 2])
			var nr := riders._spawn_on(m[2], c, null, 1.0, m[3])
			nr.id = m[1]
			nr.speed = m[6]
		"rider+":
			if r.is_empty():
				return
			var d: Dictionary = m[2]
			if d.has("hops"):
				r.hops = d.hops
			if d.has("air"):
				riders.go_airborne(r)
			if d.has("paint"):
				riders._paint(r.model, d.paint)
		"off":
			if not r.is_empty():
				riders.bowl_chain = m[5]
				riders.plunge = m[6]
				riders.knock_off(r, m[2], m[3], m[4])
				riders.bowl_chain = 0
				riders.plunge = false
		"ouch":
			if not r.is_empty():
				for a in r.anims:
					RiderAnim.react(a, "Shock")
		"scoop":
			if not r.is_empty():
				riders.stick(r, (r.model as Node3D).to_global(m[2]), game._ice_scoop((m[3] as Color).to_html(false)))
		"windup":
			if not r.is_empty():
				r.windup = m[2]
				r.windup_total = m[2]
				r.target = m[3]
				if not r.anims.is_empty():
					RiderAnim.windup(r.anims[0], m[2])
		"throw":
			if not r.is_empty():
				r.windup = 0.0
				if not r.anims.is_empty():
					RiderAnim.throw(r.anims[0], m[2])
		"knife":
			riders.add_knife(m[1], m[2], m[3], m[4], m[5])
		"knife-":
			for k in riders.knives.duplicate():
				if k.id == m[1]:
					riders.destroy_knife(k)
		"hurt":
			if Net.players.has(m[1]):
				Net.players[m[1]].hearts = m[2]
				Net.players[m[1]].out = m[3]
				_show_hurt(m[1], m[4])
		"bubble":
			var target: Node3D = null
			if m[1] is Vector3:
				target = Node3D.new()
				game.world.add_child(target)
				target.global_position = m[1]
				get_tree().create_timer(m[5] + 0.5).timeout.connect(target.queue_free)
			elif m[1] < 0:
				if -1 - m[1] < _nodes.size() and is_instance_valid(_nodes[-1 - m[1]]):
					target = _nodes[-1 - m[1]]
			elif not r.is_empty():
				target = r.root
			if target:
				game.effects.bubble(target, m[2], m[3], m[4], m[5])
		"bp+":
			var node: Node3D = game.boss.twin(m[2])
			node.global_position = m[3]
			var p := {"pid": m[1], "kind": m[2], "node": node, "vel": m[4], "age": 0.0, "bomb": m[7], "s": node.scale.x}
			if m[6] > 0.0:
				p.merge({"target": m[5], "speed": m[6]})
			game.boss.projectiles.append(p)
		"bp-":
			for i in range(game.boss.projectiles.size() - 1, -1, -1):
				var p: Dictionary = game.boss.projectiles[i]
				if p.pid == m[1]:
					game.boss.projectiles.remove_at(i)
					if m[2] and p.kind == "tyre":
						game.effects.add_debris(p.node, p.node.global_position, p.vel * -0.25 + Vector3(randf_range(-2, 2), 6, 0),
							Vector3(randf() * 10, randf() * 10, 0), {"radius": 0.45, "life": 2.5, "bounce": 0.5})
					else:
						p.node.queue_free()
		"end":
			game.score = m[2]
			game.stats = m[3]
			_take_state(m[4])
			_show_team()
			Net.live = false
			game.end_round(m[1])


func _take_snapshot(m: Array) -> void:
	if m[1] == "boss_won" or (m[1] == "playing" and game.state != "countdown"):
		game.state = m[1]
	if absf(game.time - m[2]) > 0.25:
		game.time = m[2]
	game.score = m[3]
	if not game.bt.active or m[4][1] or game.bt.t < 0.2:
		game.bt.meter = m[4][0]
	game.bt.active = m[4][1]
	game.bt.t = m[4][2]
	_take_state(m[5])
	var seen := {}
	var rs: PackedFloat32Array = m[6]
	for i in range(0, rs.size() - 2, 3):
		seen[int(rs[i])] = i
	var riders: Riders = game.riders
	for i in range(riders.list.size() - 1, -1, -1):
		var r: Dictionary = riders.list[i]
		if seen.has(r.id):
			r.net = rs[seen[r.id] + 1]
			r.v = rs[seen[r.id] + 2]
		else:   # rode off the square over there
			r.root.queue_free()
			riders.list.remove_at(i)
	var c: Coaster = game.world.coaster()
	if c and absf(c.head - m[7]) > 1.5:
		c.head = m[7]
	if not m[8].is_empty():
		_take_boss(m[8])


func _take_boss(s: Array) -> void:
	var b = game.boss
	b.state = s[0]
	if b.get("phase") != null:
		b.phase = s[1]
	b.head_open = s[2]
	boss_after = s[3]
	b.cam_focus = s[4]
	for q in s[5]:
		for p in b.projectiles:
			if p.pid == q[0]:
				p.fix = q[1] - (p.node as Node3D).global_position
				p.vel = q[2]
	if s[6] != _nodes.size():
		push_warning("co-op: the boss has %d nodes here and %d over there" % [_nodes.size(), s[6]])
		return
	var ids: PackedInt32Array = s[7]
	var f: PackedFloat32Array = s[8]
	for k in ids.size():
		var o := k * 12
		_goal[ids[k]] = Transform3D(Basis(Vector3(f[o], f[o + 1], f[o + 2]), Vector3(f[o + 3], f[o + 4], f[o + 5]), Vector3(f[o + 6], f[o + 7], f[o + 8])),
			Vector3(f[o + 9], f[o + 10], f[o + 11]))
	for v in s[9]:
		var i: int = -1 - v if v < 0 else v / 2
		var n = _nodes[i]
		if is_instance_valid(n) and b.is_ancestor_of(n):
			n.visible = v >= 0 and v % 2 == 1
	if not s[10].is_empty():
		game.hud.set_boss(s[10])


## Guest: glide the boss and what he threw to where the host has them.
func step_boss(dt: float) -> void:
	var b = game.boss
	for k in b._flash.keys():
		b._flash[k] -= dt
		if b._flash[k] <= 0.0:
			b.unflash(k)
	b.mirror_step(dt)
	var k := minf(1.0, dt * 16.0)
	for i in _goal.keys():
		var n = _nodes[i]
		if not is_instance_valid(n) or not b.is_ancestor_of(n):
			_goal.erase(i)
			continue
		var to: Transform3D = _goal[i]
		var now: Transform3D = n.transform
		if now.origin.distance_to(to.origin) > 5.0 or absf(now.basis.determinant()) < 1e-5 or absf(to.basis.determinant()) < 1e-5 or now.is_equal_approx(to):
			n.transform = to
			_goal.erase(i)
		else:
			n.transform = now.interpolate_with(to, k)
	for i in range(b.projectiles.size() - 1, -1, -1):
		var p: Dictionary = b.projectiles[i]
		var node: Node3D = p.node
		p.age += dt
		if p.has("speed"):
			if node.global_position.distance_to(p.target) > 3.0:
				p.vel = (p.vel as Vector3).lerp((p.target - node.global_position).normalized() * p.speed, minf(1.0, dt * 1.6))
			node.basis = Basis(Quaternion(Vector3.RIGHT, (p.vel as Vector3).normalized())).scaled(Vector3.ONE * p.s)
			game.effects.smoke_trail(node.global_position)
		else:
			p.vel.y -= Config.GRAVITY * dt
			node.rotate_object_local(Vector3(0.2, 0.1, 1).normalized(), -7.0 * dt)
		var fix: Vector3 = p.get("fix", Vector3.ZERO) * minf(1.0, dt * 8.0)
		if p.has("fix"):
			p.fix -= fix
		node.global_position += p.vel * dt + fix
		if p.age > 8.0:
			node.queue_free()
			b.projectiles.remove_at(i)


# ------------------------------------------------------------ host: what a guest hit

func _on_claim(from: int, m: Array) -> void:
	if m[0] == "hurt":
		if m.size() > 2 and game.state in ["playing", "boss"] and not game.level.get("chill", false):
			hurt(from, m[1], String(m[2]).substr(0, 40))
		return
	if m[0] == "skip":
		if game.state == "boss_intro":
			game.skip_boss_intro()
		return
	if not _up(from):
		return
	game.actor = from
	_score_claim(m)
	game.actor = 0


func _score_claim(m: Array) -> void:
	var riders: Riders = game.riders
	match m[0]:
		"bt":
			game.start_bullet_time()
		"miss":
			game._after_shot(false)
		"hits":
			var w := _weapon(m[1])
			var per_rider := {}
			for h in m[2]:
				var r := riders.by_id(h[0])
				if not r.is_empty():
					per_rider[h[0]] = {"rider": r, "dmg": h[1], "head": h[2], "point": h[3], "dir": h[4]}
			if not w.is_empty() and not per_rider.is_empty():
				game._apply_hits(w, per_rider, true)
		"ice":
			var r := riders.by_id(m[1])
			if not r.is_empty():
				riders.freeze(r, m[3], Color(m[5]), game._ice_scoop(m[5]))
				if riders.damage(r, 0.5, m[4], 6.0, false):
					game._score_kills([{"rider": r, "head": m[2], "point": m[3]}])
				game._after_shot(true)
		"boom":
			game._explode(m[1], {"w": _weapon("bazooka")})
		"kn":
			for k in riders.knives:
				if k.id == m[1]:
					game._knife_shot(k)
					return
		"pr":
			var n: int = game.pts(Market.BONUS)
			game._add_score(n, m[1], "%s +%d" % [Market.BONUS_LABEL.get(m[2], "FRUITSALADE!"), n], "bonus")
		"stall":
			if m[1] >= 0 and m[1] < game.market.stalls.size():
				game.market.burst(game.market.stalls[m[1]], Vector3(m[2].x, 0, m[2].z).normalized() * 3.0, 9)
		"toy":
			var kegs: Array = game.street._kegs
			if m[1] >= 0 and m[1] < kegs.size() and kegs[m[1]].gone <= 0.0:
				game._street_hit(game.street.hit({"keg": kegs[m[1]]}, m[2]))
		"pop":
			var bs: Array = game.street._bunches
			if m[1] >= 0 and m[1] < bs.size() and bs[m[1]].up[m[2]]:
				game._street_hit(game.street.hit({"bunch": bs[m[1]], "i": m[2]}, Vector3.FORWARD))
		"bell":
			game._street_hit(game.street.shot(m[1]))
		"snow":
			var ss: Array = game.winter._snowmen
			if m[1] >= 0 and m[1] < ss.size() and ss[m[1]].alive:
				game._snowman(game.winter.burst(ss[m[1]], m[2]))
		"bp":
			for p in game.boss.projectiles:
				if p.get("pid", -1) == m[1]:
					game._boss_proj_shot(p)
					return
		"bh":
			if game.boss.parts.has(m[1]) or m[1] in ["Head", "Bike", "Hull"]:
				game._boss_hit(m[1], clampf(m[2], 0.0, 8.0), m[3])
				game._after_shot(true)
