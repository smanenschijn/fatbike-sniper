class_name Mate
extends Node3D
## Somebody you play with (co-op), at the table next to yours: a fatbiker who chose the right side, with a name tag, their
## own ice cream and the weapon they're holding, aimed where they aim.

const LOOKS := {1: "V02", 2: "V10", 3: "V05", 4: "V08"}   # by seat
const SIT := Vector3(-0.08, -1.66, 0)   # the riding pose on a terrace chair: from the eyes to the rig
const GRIP := Vector3(0.2, -0.4, 0.0)       # the weapon from the eyes, looking along +X: on their hands
const HEAVY := {"katapult": Vector3(0.12, -0.12, 0), "bazooka": Vector3(-0.15, 0.24, 0.27)}   # that one goes on the shoulder

var game
var id := 0
var color := Color.WHITE
var _body: Node3D
var _anim := {}
var _pivot: Node3D      # turns with the aim
var _tilt: Node3D       # and up and down
var _guns: Array = []
var _gun := 0
var _yaw := 0.0
var _pitch := 0.0
var _to := Vector2.ZERO
var _kick := 0.0
var _tag: Label3D
var _ijsje: Node3D
var _ijs_basis := Basis()
var _name := ""
var _down := 0.0


func setup(g, player: int, slot: int) -> void:
	game = g
	id = player
	color = Net.COLORS[slot - 1]
	_name = Net.players[player].name if Net.players.has(player) else "Maatje"
	var seat: Array = Config.seat(slot)
	position = g.world.home_seat + (seat[0] as Vector3)
	_pivot = Node3D.new()
	add_child(_pivot)
	_build_body(LOOKS[slot])
	if slot == 1 or (slot == 4 and Config.map_id == "winter"):   # the squares have no chair where the camera sits
		_build_stool()
	_tilt = Node3D.new()
	_pivot.add_child(_tilt)
	for w in g.weapons.list:
		var gun := Node3D.new()
		var model: Node3D = (w.vm as Node3D).duplicate()
		model.transform = Transform3D.IDENTITY
		gun.add_child(model)
		for gi in model.find_children("*", "GeometryInstance3D", true, false):
			gi.visible = not String(gi.name).contains("Arm") and not String(gi.name).ends_with("Shell")
			(gi as GeometryInstance3D).extra_cull_margin = 0.0
		gun.visible = false
		gun.position = GRIP + HEAVY.get(w.key, Vector3.ZERO)
		gun.set_meta("muzzle", w.muzzle)
		_tilt.add_child(gun)
		_guns.append(gun)
	_guns[0].visible = true
	_tag = Label3D.new()
	_tag.font = g.hud.font
	_tag.font_size = 64
	_tag.outline_size = 18
	_tag.pixel_size = 0.0016
	_tag.modulate = color
	_tag.outline_modulate = Color("121216")
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.position = Vector3(0, 0.42, 0)
	add_child(_tag)
	_tag.text = _name
	_ijsje = g.world.ijsje.duplicate()
	add_child(_ijsje)
	_ijsje.basis = g.world._ijs_init.basis
	_ijs_basis = _ijsje.basis
	_ijsje.position = seat[1]


func _build_body(variant: String) -> void:
	var riders: Riders = game.riders
	var was := riders.force_variant
	riders.force_variant = variant
	var p: Dictionary = riders._person()
	riders.force_variant = was
	var src: Node3D = riders._variants.filter(func(v): return v.id == variant)[0].node
	_body = src.duplicate()
	_body.visible = true
	var colors: Dictionary = p.colors.duplicate()
	colors.Top = "#" + color.to_html(false)
	colors.TopTrim = "#1a1a20"
	colors.Cap = colors.Top
	riders._paint(_body, colors)
	_body.transform = Transform3D(Basis(), SIT)
	_pivot.add_child(_body)
	var libs: Dictionary = riders._anim_libs.get(variant, {})
	if not libs.is_empty():
		_anim = RiderAnim.attach(_body, libs, null)
	for nm in ["Rider_Knife", "Rider_Phone"]:
		var k = _body.find_child(nm, true, false)
		if k:
			(k as Node3D).visible = false


func _build_stool() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("8a5a34")
	mat.roughness = 0.7
	for part in [[0.21, 0.05, Vector3(0, -0.72, 0)], [0.03, 0.46, Vector3(0.13, -0.97, 0.13)], [0.03, 0.46, Vector3(-0.13, -0.97, 0.13)],
			[0.03, 0.46, Vector3(0.13, -0.97, -0.13)], [0.03, 0.46, Vector3(-0.13, -0.97, -0.13)]]:
		var cm := CylinderMesh.new()
		cm.top_radius = part[0]
		cm.bottom_radius = part[0]
		cm.height = part[1]
		var mi := MeshInstance3D.new()
		mi.mesh = cm
		mi.material_override = mat
		mi.position = part[2] + Vector3(-0.1, 0, 0)
		_pivot.add_child(mi)


func aim(yaw: float, pitch: float, weapon: int) -> void:
	_to = Vector2(yaw, pitch)
	if weapon != _gun and weapon >= 0 and weapon < _guns.size():
		_guns[_gun].visible = false
		_gun = weapon
		_guns[_gun].visible = true


func muzzle() -> Vector3:
	return _guns[_gun].to_global(_guns[_gun].get_meta("muzzle"))


func kick(_key: String) -> void:
	_kick = 1.0


## left: hearts they still have.
func hurt(left: int) -> void:
	if not _anim.is_empty():
		RiderAnim.react(_anim, "Shock")
	game.effects.bubble(self, Vector3(0, 0.55, 0), "MIJN IJSJE!" if left > 0 else "OBER! NIEUW IJSJE!", true, 1.6)
	if left == 0:
		_down = 1.0


func back() -> void:
	_down = 0.0
	game.effects.bubble(self, Vector3(0, 0.55, 0), "DAAR GAAN WE WEER!", false, 1.6)


func _process(dt: float) -> void:
	var k := minf(1.0, dt * 14.0)
	_yaw = lerp_angle(_yaw, _to.x, k)
	_pitch = lerpf(_pitch, _to.y, k)
	_kick = maxf(0.0, _kick - dt * 6.0)
	_pivot.rotation.y = _yaw + PI / 2
	_tilt.rotation.z = _pitch * (1.0 - _down) - 0.7 * _down + _kick * 0.06
	_tilt.position.x = -_kick * 0.06
	_ijsje.basis = _ijs_basis.rotated(Vector3.RIGHT, 1.5 * _down)
	var p: Dictionary = Net.players.get(id, {})
	if _down > 0.0 and not p.is_empty() and p.out > 0.0:
		_tag.text = "%s · %d" % [_name, ceili(p.out)]
	elif _tag.text != _name:
		_tag.text = _name
