class_name Finale
extends Node3D
## La Stoeris is beaten: the Oude Markt celebrates as if it's Bevrijdingsdag. Flags out on the facades, orange
## bunting across the square, the Grote Kerk's bell ringing, fireworks over the tower. The Fatbike Sniper gets up
## from the terrace and walks across the square, ice cream in hand, through a crowd that thanks and congratulates
## the hero; past La Stoeris, still flat on the klinkers, to the foot of the tower.

const THANKS := ["DANK JE WEL!", "HELD!", "EINDELIJK RUST OP DE MARKT!", "DE MARKT IS WEER VAN ONS!", "MAG IK EEN SELFIE?",
	"PROOST OP DE FATBIKE SNIPER!", "JIJ KRIJGT EEN STANDBEELD!", "EEN RONDJE VOOR DE HELD!", "BEDANKT, HOOR!",
	"WAT EEN SCHUTTER!", "MIJN HELD!", "WE KUNNEN WEER VEILIG OVERSTEKEN!", "HOERA!", "LANG ZAL HIJ LEVEN!",
	"ENSCHEDE IS VRIJ!", "IK TRAKTEER!", "GEWOON LOPEN, ZOALS VROEGER!", "DIT KOMT IN DE KRANT!", "BRAVO!",
	"HIEP HIEP HOERA!", "JIJ BENT DE BESTE!", "DANKZIJ JOU KAN OMA WEER NAAR DE MARKT!"]
const ORANGE := ["#ff7a00", "#ff8c1a", "#f06a00"]
const WALK_SPEED := 1.8
const PEOPLE := 30

var game
var world: World
var riders: Riders
var effects: Effects
var rail: Rail
var crowd: Array = []   # {root, upper, legs, cd}
var t := 0.0
var active := false
var _fw := 0.6
var _bells := 0
var _bell_t := 0.4
var _shout_t := 1.0
var _applause_t := 0.2
var _tower := Vector3.ZERO
var _stoeris := Vector3.ZERO
var _end_t := -1.0


## path: the walk (Godot points, from your seat), tower: the Grote Kerk's tower, stoeris: where La Stoeris lies.
func start(g, path: Array, look_end: Vector3, tower: Vector3, stoeris: Vector3) -> void:
	game = g
	world = g.world
	riders = g.riders
	effects = g.effects
	_tower = tower
	_stoeris = stoeris
	t = 0.0
	active = true
	_fw = 0.6
	_bells = 0
	_bell_t = 0.4
	_end_t = -1.0
	world.show_party(true)
	world.set_dusk(true, 6.0, 0.55)   # the last light goes: dark enough for the fireworks, light enough for the crowd
	# a pause by La Stoeris on the way: the walk passes his spot, you look at him a moment
	var stop_at: Vector3 = path[0]
	var best := INF
	for p in path:
		var d := (p as Vector3).distance_to(stoeris)
		if d < best:
			best = d
			stop_at = p
	var stops := []
	if best < 9.0:
		stops.append({"at": stop_at, "look": stoeris, "min": 3.2, "max": 3.2, "title": "", "riders": []})
	rail = Rail.new({"pts": path, "speed": WALK_SPEED, "end_look": look_end, "stops": stops, "events": []}, func(_s): return {})
	_spawn_crowd(path)
	effects.popup_screen("ENSCHEDE IS BEVRIJD!", "big", 0.5, 0.3, 3.5)
	effects.popup_screen("Het feest barst los op de Oude Markt", "bonus", 0.5, 0.42, 3.5)
	Sfx.cheer()
	Sfx.applause()


func clear() -> void:
	active = false
	for c in crowd:
		if is_instance_valid(c.root):
			(c.root as Node3D).queue_free()
	crowd.clear()
	rail = null


## People either side of the walk, facing it, in orange or their own clothes, cheering and waving.
func _spawn_crowd(path: Array) -> void:
	var curve := Riders.smooth_curve(path, true)
	var L := curve.get_baked_length()
	for i in PEOPLE:
		# two rows either side of the walk, a crowd rather than a guard of honour
		var d := 3.5 + (L - 5.0) * float(i / 2) / (PEOPLE / 2) + randf_range(-0.8, 0.8)
		var p := curve.sample_baked(d, true)
		var ahead := curve.sample_baked(minf(d + 0.5, L), true)
		var dir := (ahead - p).normalized()
		var side := Vector3(-dir.z, 0, dir.x) * (1.0 if i % 2 == 0 else -1.0)
		var at := p + side * (randf_range(1.9, 2.7) if (i / 2) % 2 == 0 else randf_range(3.1, 4.2)) + dir * randf_range(-0.8, 0.8)
		_person(at, p + dir * randf_range(-1.0, 2.0))


func _person(at: Vector3, look_at_pt: Vector3) -> void:
	var p: Dictionary = riders._person()
	var src: Node3D = riders._variants.filter(func(v): return v.id == p.id)[0].node
	var body: Node3D = src.duplicate()
	body.visible = true
	var colors: Dictionary = p.colors.duplicate()
	if randf() < 0.55:   # orange for the party
		colors.Top = ORANGE.pick_random()
		colors.TopTrim = "#ffffff"
		colors.Cap = "#ff7a00"
	riders._paint(body, colors)
	for nm in ["Rider_Knife", "Rider_Phone"]:
		var k = body.find_child(nm, true, false)
		if k:
			(k as Node3D).visible = false
	var shades = body.find_child("Rider_Sunglasses", true, false)
	if shades:
		(shades as Node3D).visible = p.shades and randf() < 0.4
	var root := Node3D.new()
	root.name = "Cheer"
	add_child(root)
	root.position = Vector3(at.x, -0.195, at.z)   # the standing pose's soles sit 0.195 above the rig (market.gd)
	var d := look_at_pt - at
	root.rotation.y = atan2(-d.z, d.x)
	body.transform = Transform3D.IDENTITY
	root.add_child(body)
	var c := {"root": root, "body": body, "cd": randf_range(0.2, 2.5)}
	var libs: Dictionary = riders._anim_libs.get(p.id, {})
	if not libs.is_empty():
		var skel := body.find_child("Skeleton3D", true, false) as Skeleton3D
		for part in ["legs", "upper"]:
			var ap := AnimationPlayer.new()
			ap.add_animation_library("", libs[part])
			ap.playback_default_blend_time = 0.2
			skel.get_parent().add_child(ap)
			ap.play("Stand" if part == "legs" or randf() < 0.4 else "Shout")
			ap.seek(randf() * ap.current_animation_length)
			c[part] = ap
	crowd.append(c)


## One frame of the party. Returns true when it's over.
func step(dt: float) -> bool:
	if not active:
		return false
	t += dt
	rail.step(dt)
	# the bell: twelve strokes
	_bell_t -= dt
	if _bells < 12 and _bell_t <= 0.0:
		_bells += 1
		_bell_t = 1.7
		Sfx.churchbell()
	# applause comes in waves
	_applause_t -= dt
	if _applause_t <= 0.0:
		_applause_t = randf_range(2.2, 3.2)
		Sfx.applause()
		if randf() < 0.4:
			Sfx.cheer()
	# fireworks over the tower and the square
	_fw -= dt
	if _fw <= 0.0:
		_fw = randf_range(0.35, 0.75)
		var from := _tower + Vector3(randf_range(-14, 14), 2.0, randf_range(-10, 10))
		effects.firework(from, randf_range(26, 44), ["ball", "ball", "ring", "willow"].pick_random())
		if randf() < 0.3:
			effects.firework(from + Vector3(randf_range(-5, 5), 0, randf_range(-5, 5)), randf_range(24, 40), "ball")
		Sfx.firework(from.distance_to(rail.eye))
	# the crowd: wave, shout thanks at you when you pass
	_shout_t -= dt
	for c in crowd:
		if not c.has("upper"):
			continue
		c.cd -= dt
		var up: AnimationPlayer = c.upper
		if c.cd <= 0.0:
			c.cd = randf_range(1.5, 3.5)
			up.play("Shout" if randf() < 0.7 else "Stand", 0.2)
	if _shout_t <= 0.0:
		_shout_t = randf_range(0.45, 0.9)
		var near := crowd.filter(func(c): return (c.root as Node3D).position.distance_to(rail.eye) < 9.0)
		if not near.is_empty():
			var c: Dictionary = near.pick_random()
			effects.bubble(c.root, Vector3(0, 2.1, 0), THANKS.pick_random(), false, 1.8)
			if c.has("upper"):
				(c.upper as AnimationPlayer).play("Shout", 0.1)
	if rail.done and _end_t < 0.0:
		_end_t = t
		effects.popup_screen("BEDANKT, FATBIKE SNIPER!", "big", 0.5, 0.3, 4.0)
		Sfx.cheer()
	return _end_t >= 0.0 and t - _end_t > 5.0
