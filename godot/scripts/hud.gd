class_name Hud
extends CanvasLayer
## HUD + menus (title, pause, end) built in code, styled like the web version.

signal start_pressed
signal mode_selected(adventure: bool)
signal back_pressed
signal menu_pressed
signal resume_pressed
signal option_changed(key: String, value)
signal music_toggle
signal save_name(name: String)
signal coop_pressed
signal coop_host(name: String)
signal coop_join(name: String, code: String)
signal coop_leave
signal coop_share

const INK := Color("121216")
const YELLOW := Color("ffd23f")
const ORANGE := Color("ff8a1f")
const RED := Color("e63946")
const PANEL := Color(0.07, 0.07, 0.09, 0.85)

var font: Font
var font_ui: Font
var root: Control
var game_ui: Control
var popups: Control
var title_screen: Control
var end_screen: Control
var pause_screen: Control

var _score: Label
var _timer: Label
var _hearts: HBoxContainer
var _crosshair: Crosshair
var _hit: Crosshair
var _hit_t := 0.0
var _scope: Control
var _weapons: HBoxContainer
var _reload: Control
var _reload_bar: ColorRect
var _meter_fill: ColorRect
var _meter_box: PanelContainer
var _center: Label
var _center_t := 0.0
var _damage: ColorRect
var _letterbox: Array = []
var _bt_banner: Label
var _zoom_btn: Button
var _threats: ThreatOverlay
var _last := {}
var _opt_buttons := {}
var _hs_title: VBoxContainer
var _hs_mode: Label
var _home: VBoxContainer
var _setup: VBoxContainer
var _info: VBoxContainer
var _setup_title: Label
var _setup_sub: Label
var _classic_only: Array = []
var _end_reason: Label
var _end_rank: Label
var _end_mode: Label
var _end_score: Label
var _end_stats: GridContainer
var _name_row: HBoxContainer
var _name_edit: LineEdit
var _hs_end: VBoxContainer
var touch := false
var _play_widgets: Array = []   # hidden during cut-scenes
var _touch_ctrls := {}          # in-game touch buttons by kind; main.gd hit-tests them per finger
var _boss_box: VBoxContainer
var _boss_bar: BossBar
var _name_card: VBoxContainer
var _skip: Label
var _cinematic := false
var _fade: ColorRect
var _font_ammo: Font
var _fade_tw: Tween


# co-op
var _coop: VBoxContainer
var _coop_name: LineEdit
var _coop_code: LineEdit
var _coop_status: Label
var _coop_buttons: Array = []
var _lobby: PanelContainer
var _lobby_code: Label
var _lobby_link: Label
var _lobby_qr: TextureRect
var _lobby_players: VBoxContainer
var _share: Button
var _start: Button
var _hs_card: PanelContainer
var _in_lobby := false
var _team: TeamList
var _end_team: VBoxContainer
var _again: Button
var _again_wait: Label
var _pause_title: Label
var _pause_menu: Button


func _ready() -> void:
	font = load("res://assets/fonts/Bangers-Regular.ttf")
	font_ui = load("res://assets/fonts/Nunito.ttf")
	# Bangers has no ∞, and on the web there is no system font to fall back on. Only here: it makes lines taller.
	_font_ammo = font.duplicate()
	_font_ammo.fallbacks = [font_ui]
	touch = Config.is_touch()
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_game_ui()
	popups = _full(root)
	_build_title()
	_build_pause()
	_build_end()


# ------------------------------------------------------------ helpers

func _full(parent: Node) -> Control:
	var c = Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


func _label(text: String, size: int, col := Color.WHITE, outline := 10, ui := false) -> Label:
	var lb = Label.new()
	lb.text = text
	lb.add_theme_font_override("font", font_ui if ui else font)
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_color", col)
	lb.add_theme_color_override("font_outline_color", INK)
	lb.add_theme_constant_override("outline_size", outline)
	lb.add_theme_color_override("font_shadow_color", INK)
	lb.add_theme_constant_override("shadow_offset_x", 3 if outline > 0 else 0)
	lb.add_theme_constant_override("shadow_offset_y", 3 if outline > 0 else 0)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lb


func _panel(col := PANEL, border := INK, radius := 14) -> PanelContainer:
	var p = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_color = border
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_color = INK
	sb.shadow_offset = Vector2(4, 4)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _button(text: String, size := 40, secondary := false) -> Button:
	var b = Button.new()
	b.text = text
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", size)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, INK)
	b.add_theme_color_override("font_disabled_color", INK)
	for state_name in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color("fff8ea") if secondary else (ORANGE if state_name == "pressed" else YELLOW)
		if state_name == "hover" and not secondary:
			sb.bg_color = Color("ffde66")
		sb.border_color = INK
		sb.set_border_width_all(4)
		sb.set_corner_radius_all(14)
		sb.shadow_color = INK
		sb.shadow_offset = Vector2(2, 2) if state_name == "pressed" else Vector2(5, 5)
		sb.content_margin_left = 30
		sb.content_margin_right = 30
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		b.add_theme_stylebox_override(state_name, sb)
	b.focus_mode = Control.FOCUS_NONE
	return b


## A round touch button. The square around the circle still counts as a press, so near-misses fire too.
func _round_button(text: String, size: int, diameter: float, secondary := false) -> Button:
	var b = _button(text, size, secondary)
	b.custom_minimum_size = Vector2(diameter, diameter)
	for state_name in ["normal", "hover", "pressed", "focus"]:
		var sb: StyleBoxFlat = b.get_theme_stylebox(state_name)
		sb.set_corner_radius_all(int(diameter / 2.0))
		sb.corner_detail = 16
		sb.content_margin_left = 0
		sb.content_margin_right = 0
	return b


func _logo(parent: Node) -> void:
	var v = VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -40)
	v.rotation = deg_to_rad(-4)
	var l1 = _label("FATBIKE", 120, Color.WHITE, 16)
	var l2 = _label("SNIPER", 150, YELLOW, 16)
	l1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l1)
	v.add_child(l2)
	parent.add_child(v)


func _screen() -> Control:
	var bg = ColorRect.new()
	bg.color = Color(0, 0, 0, 0.42)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var scroll = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bg.add_child(scroll)
	var center = CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.custom_minimum_size = Vector2(0, 0)
	scroll.add_child(center)
	var v = VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 16)
	center.add_child(v)
	bg.set_meta("content", v)
	bg.resized.connect(func(): center.custom_minimum_size = bg.size)
	return bg


# ------------------------------------------------------------ in-game HUD

func _build_game_ui() -> void:
	game_ui = _full(root)
	game_ui.visible = false
	_damage = ColorRect.new()
	_damage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage.color = Color(0.9, 0.12, 0.16, 0.0)
	_damage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_ui.add_child(_damage)
	_fade = ColorRect.new()   # the blink between the squares and the streets in the adventure mode
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color("1a1410", 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_ui.add_child(_fade)
	_scope = ScopeOverlay.new()
	_scope.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope.visible = false
	game_ui.add_child(_scope)
	for i in 2:
		var bar = ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.set_anchors_preset(Control.PRESET_TOP_WIDE if i == 0 else Control.PRESET_BOTTOM_WIDE)
		if i == 1:
			bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
		bar.custom_minimum_size = Vector2(0, 0)
		game_ui.add_child(bar)
		_letterbox.append(bar)
	_bt_banner = _label("BULLET TIME", 52, Color("7cf0ff"), 10)
	_bt_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_bt_banner.position.y = 70
	_bt_banner.modulate.a = 0.0
	game_ui.add_child(_bt_banner)

	var score_box = VBoxContainer.new()
	score_box.position = Vector2(24, 12)
	score_box.add_theme_constant_override("separation", -10)
	score_box.add_child(_label("SCORE", 22, YELLOW, 6))
	_score = _label("0", 60, Color.WHITE, 10)
	score_box.add_child(_score)
	game_ui.add_child(score_box)
	_play_widgets.append(score_box)

	_team = TeamList.new()
	_team.font = font
	_team.position = Vector2(24, 112)
	_team.scale = Vector2.ONE * 1.2
	game_ui.add_child(_team)
	_play_widgets.append(_team)

	_timer = _label("60", 70, Color.WHITE, 12)
	_timer.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_timer.position.y = 6
	game_ui.add_child(_timer)

	_hearts = HBoxContainer.new()
	_hearts.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_hearts.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hearts.position = Vector2(-24, 20)
	_hearts.add_theme_constant_override("separation", 8)
	game_ui.add_child(_hearts)
	_play_widgets.append(_hearts)

	_threats = ThreatOverlay.new()
	_threats.set_anchors_preset(Control.PRESET_FULL_RECT)
	_threats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_ui.add_child(_threats)

	_crosshair = Crosshair.new()
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	game_ui.add_child(_crosshair)
	_build_boss_ui()
	_hit = Crosshair.new()
	_hit.mode = "hit"
	_hit.set_anchors_preset(Control.PRESET_CENTER)
	_hit.modulate.a = 0.0
	game_ui.add_child(_hit)

	_center = _label("", 120, YELLOW, 16)
	_center.set_anchors_preset(Control.PRESET_CENTER)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_center.grow_vertical = Control.GROW_DIRECTION_BOTH
	_center.position.y = -140
	game_ui.add_child(_center)

	_reload = VBoxContainer.new()
	_reload.set_anchors_preset(Control.PRESET_CENTER)
	_reload.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_reload.position = Vector2(-60, 70)
	var rb_bg = ColorRect.new()
	rb_bg.color = Color(0, 0, 0, 0.5)
	rb_bg.custom_minimum_size = Vector2(120, 10)
	_reload_bar = ColorRect.new()
	_reload_bar.color = YELLOW
	_reload_bar.size = Vector2(0, 10)
	rb_bg.add_child(_reload_bar)
	_reload.add_child(rb_bg)
	var rl = _label("HERLADEN", 22, Color.WHITE, 6)
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reload.add_child(rl)
	_reload.visible = false
	game_ui.add_child(_reload)

	_weapons = HBoxContainer.new()
	_weapons.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_weapons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_weapons.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_weapons.position = Vector2(-20, -20)
	_weapons.add_theme_constant_override("separation", 8)
	_weapons.alignment = BoxContainer.ALIGNMENT_END
	game_ui.add_child(_weapons)
	_play_widgets.append(_weapons)

	_meter_box = _panel()
	_meter_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_meter_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_meter_box.position = Vector2(20, -20)
	var mv = VBoxContainer.new()
	mv.add_child(_label("BULLET TIME" + ("" if touch else "  [B]"), 22, Color.WHITE, 6))
	var mbg = ColorRect.new()
	mbg.color = Color(0, 0, 0, 0.55)
	mbg.custom_minimum_size = Vector2(170, 12)
	_meter_fill = ColorRect.new()
	_meter_fill.color = Color("35c2ff")
	_meter_fill.size = Vector2(0, 12)
	mbg.add_child(_meter_fill)
	mv.add_child(mbg)
	_meter_box.add_child(mv)
	game_ui.add_child(_meter_box)
	_play_widgets.append(_meter_box)
	if touch:
		_touch_ctrls.bt = _meter_box
		_build_touch_buttons()


func _build_touch_buttons() -> void:
	var fire = _round_button("VUUR", 40, 180)
	fire.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	fire.position = Vector2(-230, -470)
	game_ui.add_child(fire)
	_play_widgets.append(fire)
	var reload = _round_button("R", 30, 84, true)
	reload.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	reload.position = Vector2(-340, -575)
	game_ui.add_child(reload)
	_play_widgets.append(reload)
	_zoom_btn = _round_button("ZOOM", 24, 110, true)
	_zoom_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_zoom_btn.position = Vector2(-400, -350)
	game_ui.add_child(_zoom_btn)
	_play_widgets.append(_zoom_btn)
	var pause = _button("II", 22, true)
	pause.set_anchors_preset(Control.PRESET_CENTER_TOP)
	pause.position = Vector2(110, 14)
	game_ui.add_child(pause)
	_play_widgets.append(pause)
	_touch_ctrls.merge({"fire": fire, "reload": reload, "zoom": _zoom_btn, "pause": pause})
	for c in _touch_ctrls.values():
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE


## The in-game touch control under a finger: {kind, idx} or {}. Hit areas are a bit larger than the
## drawn buttons. Done by hand rather than through the GUI because the web build reports multi-touch
## with Safari's touch ids and garbage drag deltas, which made buttons and two-finger play flaky.
func touch_hit(pos: Vector2) -> Dictionary:
	if _cinematic:
		return {}
	for kind in ["fire", "reload", "zoom", "pause", "bt"]:
		var c: Control = _touch_ctrls.get(kind)
		if c and c.is_visible_in_tree() and c.get_global_rect().grow(22.0 if kind != "bt" else 10.0).has_point(pos):
			return {"kind": kind, "idx": 0}
	var i := 0
	for p in _weapons.get_children():
		if p.is_queued_for_deletion():
			continue
		if _weapons.is_visible_in_tree() and p.get_global_rect().grow(6.0).has_point(pos):
			return {"kind": "weapon", "idx": i}
		i += 1
	return {}


## Pressed look for a touch control while a finger holds it.
func touch_visual(kind: String, down: bool) -> void:
	var c: Control = _touch_ctrls.get(kind)
	if c:
		c.modulate = Color(0.7, 0.7, 0.7) if down else Color.WHITE
		c.scale = Vector2.ONE * (0.94 if down else 1.0)
		c.pivot_offset = c.size / 2.0


# ------------------------------------------------------------ end boss

func _build_boss_ui() -> void:
	_boss_box = VBoxContainer.new()
	_boss_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_boss_box.position = Vector2(-300, 10)
	_boss_box.custom_minimum_size = Vector2(600, 0)
	_boss_box.add_theme_constant_override("separation", 0)
	var nm = _label("FATBIKETRON", 40, RED, 10)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_box.add_child(nm)
	_boss_bar = BossBar.new()
	_boss_bar.font = font_ui
	_boss_bar.custom_minimum_size = Vector2(600, 46)
	_boss_box.add_child(_boss_bar)
	_boss_box.visible = false
	game_ui.add_child(_boss_box)

	_name_card = VBoxContainer.new()
	_name_card.set_anchors_preset(Control.PRESET_CENTER)
	_name_card.anchor_top = 0.7
	_name_card.anchor_bottom = 0.7
	_name_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_name_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_name_card.alignment = BoxContainer.ALIGNMENT_CENTER
	_name_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t = _label("", 150, RED, 22)
	var sub = _label("", 34, Color.WHITE, 8, true)
	for lb in [t, sub]:
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name_card.add_child(lb)
	_name_card.modulate.a = 0.0
	game_ui.add_child(_name_card)

	_skip = _label("tik om over te slaan" if touch else "klik om over te slaan", 22, Color(1, 1, 1, 0.75), 6, true)
	_skip.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_skip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_skip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_skip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skip.position.y = -18
	_skip.visible = false
	game_ui.add_child(_skip)


## Cut-scene mode: black bars, gameplay widgets hidden.
func set_cinematic(on: bool) -> void:
	if on == _cinematic:
		return
	Net.tap(self, "set_cinematic", [on])
	_cinematic = on
	for w in _play_widgets:
		w.visible = not on
	_crosshair.visible = not on
	_timer.visible = not on and not _boss_box.visible
	_skip.visible = on
	var tw = create_tween().set_parallel()
	for bar in _letterbox:
		tw.tween_property(bar, "custom_minimum_size:y", root.size.y * 0.11 if on else 0.0, 0.6)


func show_boss(on: bool, title := "") -> void:
	Net.tap(self, "show_boss", [on, title])
	_boss_box.visible = on
	if title != "":
		(_boss_box.get_child(0) as Label).text = title
	_timer.visible = not on and not _cinematic


func set_boss(parts: Array) -> void:
	_boss_bar.items = parts
	_boss_bar.queue_redraw()


func boss_card(title: String, sub: String) -> void:
	(_name_card.get_child(0) as Label).text = title
	(_name_card.get_child(1) as Label).text = sub
	_name_card.pivot_offset = _name_card.size / 2.0
	_name_card.scale = Vector2.ONE * 2.2
	_skip.visible = false
	var tw = create_tween()
	tw.set_parallel()
	tw.tween_property(_name_card, "modulate:a", 1.0, 0.25)
	tw.tween_property(_name_card, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(2.0)
	tw.chain().tween_property(_name_card, "modulate:a", 0.0, 0.5)


func show_game(on: bool) -> void:
	game_ui.visible = on


## The bullet camera wants a clean picture.
func game_dim(on: bool) -> void:
	game_ui.modulate.a = 0.0 if on else 1.0


func set_score(s: int) -> void:
	if _last.get("score") == s:
		return
	_last.score = s
	_score.text = str(s)


func set_time(t: float) -> void:
	var s = maxi(0, ceili(t))
	if _last.get("time") == s:
		return
	_last.time = s
	_timer.text = ("%d:%02d" % [s / 60, s % 60]) if s >= 60 else str(s)
	_timer.add_theme_color_override("font_color", RED if s <= 10 else Color.WHITE)


## Free text in the timer spot (the adventure shows the metres left to walk).
func set_timer_text(text: String) -> void:
	_last.time = -1
	_timer.text = text
	_timer.add_theme_color_override("font_color", Color.WHITE)


func fade(alpha: float, secs := 0.5) -> void:
	if _fade_tw:
		_fade_tw.kill()
	_fade_tw = create_tween()
	_fade_tw.tween_property(_fade, "color:a", alpha, secs)


func fade_alpha() -> float:
	return _fade.color.a


func set_hearts(n: int, max_n: int) -> void:
	var key = "%d/%d" % [n, max_n]
	if _last.get("hearts") == key:
		return
	_last.hearts = key
	for c in _hearts.get_children():
		c.queue_free()
	for i in max_n:
		var h = HeartIcon.new()
		h.lost = i >= n
		_hearts.add_child(h)


func set_weapons(st: Dictionary) -> void:
	var key = str(st.list) + str(st.index)
	if _last.get("weapons") != key:
		_last.weapons = key
		for c in _weapons.get_children():
			c.queue_free()
		for i in st.list.size():
			var w: Dictionary = st.list[i]
			var active: bool = i == st.index
			var p = _panel(PANEL, YELLOW if active else INK, 12)
			p.modulate.a = 1.0 if active else 0.6
			var v = VBoxContainer.new()
			v.add_theme_constant_override("separation", -6)
			var ammo = "∞" if w.mag < 0 else ("%d/%s" % [w.ammo, "∞" if w.reserve < 0 else str(w.reserve)])
			for t in [[str(i + 1), 14, YELLOW], [w.name, 22, Color.WHITE], [ammo, 24, YELLOW]]:
				var lb = _label(t[0], t[1], t[2], 4)
				if t[0] == ammo:
					lb.add_theme_font_override("font", _font_ammo)
				lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				v.add_child(lb)
			p.add_child(v)
			p.custom_minimum_size = Vector2(96, 0)
			_weapons.add_child(p)
	_crosshair.mode = st.key
	_crosshair.visible = not st.zoom and not _cinematic
	_crosshair.queue_redraw()
	_scope.visible = st.zoom
	_reload.visible = st.reload >= 0
	if st.reload >= 0:
		_reload_bar.size.x = 120 * st.reload
	if _zoom_btn:
		_zoom_btn.visible = st.key == "sniper" and not _cinematic


## Threat markers: [{screen: Vector2, onscreen: bool, kind, urgency}]
func set_threats(list: Array) -> void:
	_threats.items = list
	_threats.queue_redraw()


func set_aim(pos) -> void:
	for c in [_crosshair, _hit]:
		if pos == null:
			c.set_anchors_preset(Control.PRESET_CENTER)
			c.position = c.get_parent_area_size() / 2.0
		else:
			c.position = pos
	(_scope as ScopeOverlay).center = pos


func set_meter(v: float, active: bool) -> void:
	_meter_fill.size.x = 170 * clampf(v, 0, 1)
	var ready = not active and v >= 1.0
	_meter_fill.color = Color("ff6bf0") if ready else Color("35c2ff")
	_meter_box.scale = Vector2.ONE * (1.0 + (0.04 * sin(Time.get_ticks_msec() * 0.01) if ready else 0.0))


func set_bullet(on: bool) -> void:
	Net.tap(self, "set_bullet", [on])
	var tw = create_tween().set_parallel()
	for i in 2:
		var bar: ColorRect = _letterbox[i]
		tw.tween_property(bar, "custom_minimum_size:y", root.size.y * 0.07 if on else 0.0, 0.35)
	tw.tween_property(_bt_banner, "modulate:a", 1.0 if on else 0.0, 0.3)


func hit(head: bool) -> void:
	_hit.head = head
	_hit.queue_redraw()
	_hit_t = 0.25


func hurt() -> void:
	_damage.color.a = 0.45


func message(text: String, secs := 0.9) -> void:
	Net.tap(self, "message", [text, secs])
	_center.text = text
	_center_t = secs
	_center.scale = Vector2.ONE * 1.6
	_center.pivot_offset = _center.size / 2.0
	create_tween().tween_property(_center, "scale", Vector2.ONE, 0.2)


func _process(dt: float) -> void:
	_hit_t = maxf(0.0, _hit_t - dt)
	_hit.modulate.a = _hit_t / 0.25
	_damage.color.a = maxf(0.0, _damage.color.a - dt * 1.2)
	if _center_t > 0:
		_center_t -= dt
		if _center_t <= 0:
			_center.text = ""


# ------------------------------------------------------------ menus

func _build_title() -> void:
	title_screen = _screen()
	var v: VBoxContainer = title_screen.get_meta("content")
	_logo(v)
	_home = VBoxContainer.new()
	_home.add_theme_constant_override("separation", 16)
	_setup = VBoxContainer.new()
	_setup.add_theme_constant_override("separation", 16)
	v.add_child(_home)
	v.add_child(_setup)
	_info = VBoxContainer.new()
	_info.add_theme_constant_override("separation", 16)
	v.add_child(_info)
	_coop = VBoxContainer.new()
	_coop.add_theme_constant_override("separation", 16)
	v.add_child(_coop)
	_build_coop()
	_build_home()
	_build_info()
	_build_setup()
	show_home()


## A big card-shaped button: a title with a small line of text under it.
func _card_button(title: String, sub: String, w: float, h: float, title_size := 32, sub_size := 13) -> Button:
	var b = _button("", 22, true)
	b.custom_minimum_size = Vector2(w, h)
	b.set_meta("card", true)
	var bv = VBoxContainer.new()
	bv.set_anchors_preset(Control.PRESET_FULL_RECT)
	bv.offset_left = 14
	bv.offset_right = -14
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_theme_constant_override("separation", 0)
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t = _label(title, title_size, INK, 0)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sl = _label(sub, sub_size, Color("3a3530"), 0, true)
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bv.add_child(t)
	bv.add_child(sl)
	b.add_child(bv)
	return b


## Step 1: pick the mode.
func _build_home() -> void:
	var tag = _label("ZIT. RICHT. SCHIET. HOEVEEL KUN JIJ ER NEERHALEN?", 32, Color.WHITE, 6)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_home.add_child(tag)
	var modes = HBoxContainer.new()
	modes.alignment = BoxContainer.ALIGNMENT_CENTER
	modes.add_theme_constant_override("separation", 22)
	for m in [[false, "KLASSIEK", "Kies een plein en een tijd.\nHaal er zoveel mogelijk van hun fiets."],
			[true, "CAMPAGNE", "Van 't Pleintje met je ijsje door de stad\nnaar het Donutplein en Wollahbi."]]:
		var b = _card_button(m[1], m[2], 360, 150, 60, 15)
		for st in ["normal", "hover"]:
			(b.get_theme_stylebox(st) as StyleBoxFlat).bg_color = YELLOW if st == "normal" else Color("ffde66")
		var adv: bool = m[0]
		b.pressed.connect(func(): mode_selected.emit(adv))
		modes.add_child(b)
	var together = _card_button("CO-OP", "Samen knallen op één terras, ieder op\nz'n eigen telefoon of laptop. Tot 4 spelers.", 360, 150, 60, 15)
	for st in ["normal", "hover"]:
		(together.get_theme_stylebox(st) as StyleBoxFlat).bg_color = Color("6fd3ff") if st == "normal" else Color("93e0ff")
	together.pressed.connect(func(): coop_pressed.emit())
	modes.add_child(together)
	_home.add_child(modes)
	var small = HBoxContainer.new()
	small.alignment = BoxContainer.ALIGNMENT_CENTER
	small.add_theme_constant_override("separation", 16)
	var info = _button("? INFO", 20, true)
	info.pressed.connect(func(): Sfx.click(); show_info(true))
	small.add_child(info)
	var music = _button("MUZIEK", 20, true)
	music.pressed.connect(func(): music_toggle.emit())
	small.add_child(music)
	_home.add_child(small)


## Behind the info button on the home page: controls and points.
func _build_info() -> void:
	var cards = HBoxContainer.new()
	cards.alignment = BoxContainer.ALIGNMENT_CENTER
	cards.add_theme_constant_override("separation", 16)
	var controls = "Slepen: rondkijken\nTik op een fatbiker: schieten\nVUUR: schiet op het vizier (vasthouden\nvoor de IJSMACHINE)\nWapens aantikken, ZOOM voor de sniper\nBullet time: knop linksonder" if touch \
		else "Muis: richten\nLinkermuisknop: schieten\nRechtermuisknop of Shift: inzoomen\n1-5 of scrollwiel: wapen wisselen\nIJSMACHINE: knop ingedrukt houden\nR: herladen   Esc: pauze   M: muziek\nB of spatie: bullet time\nF11 of ⌘F: schermvullend"
	cards.add_child(_card("BESTURING", controls))
	cards.add_child(_card("PUNTEN", "Fatbiker van z'n fiets +100\nHeadshot +50   Wheelie-gozer x2\nMeerdere in één schot +100 per extra\nMes uit de lucht schieten +150\nSpeaker-baas +500 (3 treffers)\nFATBIKETRON: fiets eraf +500, winst +5000\nLA STOERIS: pod/accu +500, winst +5000"))
	_info.add_child(cards)
	var osm = _label("Oude Markt naar kaartdata © OpenStreetMap-bijdragers (ODbL)", 16, Color(1, 1, 1, 0.6), 0, true)
	osm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.add_child(osm)
	var close = _button("‹ TERUG", 30, true)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(func(): Sfx.click(); show_info(false))
	_info.add_child(close)


# ------------------------------------------------------------ co-op

func _line_edit(hint: String, length: int, w: float) -> LineEdit:
	var e = LineEdit.new()
	e.placeholder_text = hint
	e.max_length = length
	e.add_theme_font_override("font", font)
	e.add_theme_font_size_override("font_size", 30)
	e.custom_minimum_size = Vector2(w, 64)
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	return e


## Your name, then a new room or a friend's.
func _build_coop() -> void:
	var t = _label("CO-OP", 64, YELLOW, 10)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_coop.add_child(t)
	var sub = _label("Eén opent een kamer, de rest doet mee met de code, de link of de QR-code.\nIedereen speelt op z'n eigen scherm: telefoon, tablet of laptop.", 18, Color("fff8ea"), 6, true)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_coop.add_child(sub)
	var np = _panel()
	np.mouse_filter = Control.MOUSE_FILTER_PASS
	np.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var nh = HBoxContainer.new()
	nh.add_theme_constant_override("separation", 14)
	nh.add_child(_label("JOUW NAAM", 22, YELLOW, 4))
	_coop_name = _line_edit("Naam", 12, 280)
	nh.add_child(_coop_name)
	np.add_child(nh)
	_coop.add_child(np)
	var row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	var open = _button("NIEUWE KAMER", 40)
	open.pressed.connect(func(): coop_host.emit(_coop_name.text))
	row.add_child(open)
	row.add_child(_label("OF", 26, Color.WHITE, 6))
	_coop_code = _line_edit("CODE", 4, 150)
	_coop_code.text_changed.connect(func(s: String):
		var at := _coop_code.caret_column
		_coop_code.text = Net.clean_code(s)
		_coop_code.caret_column = at)
	_coop_code.text_submitted.connect(func(_s): coop_join.emit(_coop_name.text, _coop_code.text))
	row.add_child(_coop_code)
	var join = _button("MEEDOEN", 40)
	join.pressed.connect(func(): coop_join.emit(_coop_name.text, _coop_code.text))
	row.add_child(join)
	_coop.add_child(row)
	_coop_buttons = [open, join]
	_coop_status = _label("", 20, Color("ffb0a0"), 6, true)
	_coop_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_coop.add_child(_coop_status)
	var back = _button("‹ TERUG", 30, true)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func(): back_pressed.emit())
	_coop.add_child(back)


func show_coop(nm: String, code := "", status := "") -> void:
	_home.visible = false
	_setup.visible = false
	_info.visible = false
	_coop.visible = true
	if nm != "":
		_coop_name.text = nm
	if code != "":
		_coop_code.text = code
	coop_status(status)


func coop_status(text: String, busy := false) -> void:
	_coop_status.text = text
	for b in _coop_buttons:
		b.disabled = busy
		b.modulate.a = 0.5 if busy else 1.0


## The room: code, link, QR and who's in, above the options (the host picks, the others watch).
func _build_lobby() -> void:
	_lobby = _panel()
	_lobby.mouse_filter = Control.MOUSE_FILTER_PASS
	_lobby.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 26)
	_lobby_qr = TextureRect.new()
	_lobby_qr.custom_minimum_size = Vector2(164, 164)
	_lobby_qr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_lobby_qr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	h.add_child(_lobby_qr)
	var mid = VBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 0)
	mid.add_child(_label("CODE", 20, Color.WHITE, 4))
	_lobby_code = _label("", 76, YELLOW, 10)
	mid.add_child(_lobby_code)
	_lobby_link = _label("", 14, Color("fff8ea"), 0, true)
	mid.add_child(_lobby_link)
	_share = _button("DEEL DE LINK", 22, true)
	_share.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_share.pressed.connect(func(): coop_share.emit())
	mid.add_child(_share)
	h.add_child(mid)
	var right = VBoxContainer.new()
	right.custom_minimum_size = Vector2(250, 0)
	right.add_child(_label("AAN TAFEL", 20, Color.WHITE, 4))
	_lobby_players = VBoxContainer.new()
	_lobby_players.add_theme_constant_override("separation", 0)
	right.add_child(_lobby_players)
	h.add_child(right)
	_lobby.add_child(h)
	_lobby.visible = false
	_setup.add_child(_lobby)


func show_lobby(code: String, link: String, players: Dictionary, me: int, host: bool) -> void:
	_home.visible = false
	_info.visible = false
	_coop.visible = false
	_setup.visible = true
	_in_lobby = true
	_setup_title.visible = false
	_setup_sub.text = "Laat je maatjes de code scannen, kies een plein en knal los." if host else "De host kiest het plein en start de ronde. Zit je goed?"
	_lobby.visible = true
	_hs_card.visible = false
	for c in _classic_only:
		c.visible = true
	if _lobby_code.text != code:
		_lobby_code.text = code
		_lobby_link.text = link.replace("https://", "").replace("http://", "")
		_lobby_qr.texture = Qr.texture(link)
	for c in _lobby_players.get_children():
		_lobby_players.remove_child(c)
		c.queue_free()
	var ids := players.keys()
	ids.sort()
	for i in 4:
		var lb: Label
		if i < ids.size():
			lb = _label(String(players[ids[i]].name) + (" (jij)" if ids[i] == me else "") + (" · host" if ids[i] == 1 else ""), 26, Net.COLORS[i], 6)
		else:
			lb = _label("stoel vrij", 20, Color(1, 1, 1, 0.35), 0, true)
		_lobby_players.add_child(lb)
	for key in _opt_buttons:
		for b in _opt_buttons[key]:
			b.disabled = not host
	_start.visible = host
	_start.disabled = players.size() < 2
	_start.modulate.a = 0.5 if _start.disabled else 1.0
	_start.text = "WACHT OP EEN MAATJE" if _start.disabled else "SPELEN"


func shared(text: String) -> void:
	_share.text = text
	get_tree().create_timer(2.0).timeout.connect(func(): _share.text = "DEEL DE LINK")


func _leave_lobby_look() -> void:
	_in_lobby = false
	_lobby.visible = false
	_setup_title.visible = true
	_hs_card.visible = true
	for key in _opt_buttons:
		for b in _opt_buttons[key]:
			b.disabled = false
	_start.visible = true
	_start.disabled = false
	_start.modulate.a = 1.0
	_start.text = "SPELEN"


## Co-op: who's at the tables, their hearts and their share of the score.
func set_team(list: Array) -> void:
	_team.items = list
	_team.queue_redraw()


## Step 2: the options for the chosen mode, then play.
func _build_setup() -> void:
	_setup_title = _label("", 64, YELLOW, 10)
	_setup_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_setup.add_child(_setup_title)
	_setup_sub = _label("", 18, Color("fff8ea"), 6, true)
	_setup_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_setup.add_child(_setup_sub)
	_build_lobby()
	# level select: one card per square (classic only)
	var maps = HBoxContainer.new()
	maps.alignment = BoxContainer.ALIGNMENT_CENTER
	maps.add_theme_constant_override("separation", 16)
	_opt_buttons["map"] = []
	for id in Config.MAP_ORDER:
		var m: Dictionary = Config.MAPS[id]
		var b = _card_button(m.label, m.sub, 340 if Config.MAP_ORDER.size() < 3 else 270, 88)
		b.set_meta("value", id)
		b.pressed.connect(func(): option_changed.emit("map", id))
		maps.add_child(b)
		_opt_buttons["map"].append(b)
	var mp = _panel()
	mp.mouse_filter = Control.MOUSE_FILTER_PASS
	var mh = HBoxContainer.new()
	mh.add_theme_constant_override("separation", 14)
	mh.add_child(_label("PLEIN", 22, YELLOW, 4))
	mh.add_child(maps)
	mp.add_child(mh)
	mp.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_setup.add_child(mp)
	_classic_only = [mp]
	for group in [["TIJD", "round_time", [[60, "1 MIN"], [180, "3 MIN"], [300, "5 MIN"]]],
			["NIVEAU", "level", [["easy", "MAKKELIJK"], ["normal", "NORMAAL"], ["hard", "MOEILIJK"], ["chill", "CHILL"]]],
			["EINDBAAS", "boss", [[true, "AAN"], [false, "UIT (VUURWERK)"]]]]:
		var p = _panel()
		p.mouse_filter = Control.MOUSE_FILTER_PASS
		p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var h = HBoxContainer.new()
		h.add_child(_label(group[0], 22, YELLOW, 4))
		_opt_buttons[group[1]] = []
		for o in group[2]:
			var b = _button(o[1], 22, true)
			var key: String = group[1]
			var val = o[0]
			b.set_meta("value", val)
			b.pressed.connect(func(): option_changed.emit(key, val))
			h.add_child(b)
			_opt_buttons[group[1]].append(b)
		p.add_child(h)
		_setup.add_child(p)
		if group[1] == "round_time":
			_classic_only.append(p)
	var starts = HBoxContainer.new()
	starts.alignment = BoxContainer.ALIGNMENT_CENTER
	starts.add_theme_constant_override("separation", 24)
	var back = _button("‹ TERUG", 30, true)
	back.pressed.connect(func(): back_pressed.emit())
	starts.add_child(back)
	_start = _button("SPELEN", 48)
	_start.pressed.connect(func(): start_pressed.emit())
	starts.add_child(_start)
	_setup.add_child(starts)
	var hs = _card("HALL OF FAME", "")
	hs.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	hs.custom_minimum_size = Vector2(420, 0)
	_hs_card = hs
	_hs_title = VBoxContainer.new()
	_hs_mode = _label("", 14, Color("c8bfae"), 0, true)
	hs.get_child(0).add_child(_hs_mode)
	hs.get_child(0).add_child(_hs_title)
	_setup.add_child(hs)


func show_home() -> void:
	_home.visible = true
	_setup.visible = false
	_info.visible = false
	_coop.visible = false


func show_info(on: bool) -> void:
	_info.visible = on
	_home.visible = not on


## A sub page of the title (setup or info) is open, so Esc should go back to the home page.
func on_sub_page() -> bool:
	return title_screen.visible and (_setup.visible or _info.visible or _coop.visible)


func show_setup(adventure: bool) -> void:
	_leave_lobby_look()
	_coop.visible = false
	_home.visible = false
	_setup.visible = true
	_setup_title.text = "CAMPAGNE" if adventure else "KLASSIEK"
	_setup_sub.text = "Overleef 1 minuut op 't Pleintje, het Henri Donutplein en Wollahbi, en loop met je ijsje van plein naar plein.\nHinderlagen bij de brug, in de speeltuin en op de markt. Op Wollahbi wacht de eindbaas." \
		if adventure else "Kies een plein en een tijd. Haal er zoveel mogelijk van hun fiets."
	for c in _classic_only:
		c.visible = not adventure


func _card(title: String, body: String) -> PanelContainer:
	var p = _panel()
	p.custom_minimum_size = Vector2(300, 0)
	var v = VBoxContainer.new()
	v.add_child(_label(title, 28, YELLOW, 4))
	if body != "":
		v.add_child(_label(body, 16, Color("fff8ea"), 0, true))
	p.add_child(v)
	return p


func sync_options(settings: Dictionary) -> void:
	for key in _opt_buttons:
		for b in _opt_buttons[key]:
			var on: bool = b.get_meta("value") == settings[key]
			b.modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.55)
			if b.has_meta("card"):
				for st in ["normal", "hover", "focus", "disabled"]:
					(b.get_theme_stylebox(st) as StyleBoxFlat).bg_color = YELLOW if on else Color("fff8ea")
			b.add_theme_color_override("font_color", ORANGE.darkened(0.3) if on else INK)


func render_scores(box: VBoxContainer, list: Array, mode_label: String, highlight := -1) -> void:
	for c in box.get_children():
		c.queue_free()
	if box == _hs_title:
		_hs_mode.text = mode_label
	if list.is_empty():
		box.add_child(_label("Nog geen scores. Wees de eerste!", 15, Color("c8bfae"), 0, true))
		return
	for i in list.size():
		var e: Dictionary = list[i]
		var lb = _label("%d. %s  —  %d" % [i + 1, e.name, e.score], 16, YELLOW if i == highlight else Color("fff8ea"), 0, true)
		box.add_child(lb)


func show_title(on: bool) -> void:
	title_screen.visible = on


func _build_pause() -> void:
	pause_screen = _screen()
	var v: VBoxContainer = pause_screen.get_meta("content")
	_pause_title = _label("GEPAUZEERD", 90, YELLOW, 12)
	_pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_pause_title)
	var b = _button("VERDER", 40)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(func(): resume_pressed.emit())
	v.add_child(b)
	var m = _button("MENU", 24, true)
	m.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	m.pressed.connect(func(): menu_pressed.emit())
	v.add_child(m)
	_pause_menu = m
	pause_screen.visible = false


## together: co-op, where the others play on.
func show_pause(on: bool, together := false) -> void:
	_pause_title.text = "DE REST KNALT DOOR!" if together else "GEPAUZEERD"
	_pause_menu.text = "VAN TAFEL GAAN" if together else "MENU"
	pause_screen.visible = on


func _build_end() -> void:
	end_screen = _screen()
	var v: VBoxContainer = end_screen.get_meta("content")
	_end_reason = _label("TIJD OP!", 90, YELLOW, 12)
	_end_rank = _label("", 44, Color.WHITE, 8)
	_end_mode = _label("", 16, Color("c8bfae"), 0, true)
	_end_score = _label("0", 110, ORANGE, 12)
	for lb in [_end_reason, _end_rank, _end_mode, _end_score]:
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(lb)
	var sp = _panel()
	_end_stats = GridContainer.new()
	_end_stats.columns = 3
	_end_stats.add_theme_constant_override("h_separation", 30)
	sp.add_child(_end_stats)
	sp.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_end_team = VBoxContainer.new()
	_end_team.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_end_team.add_theme_constant_override("separation", -4)
	v.add_child(_end_team)
	v.add_child(sp)
	_name_row = HBoxContainer.new()
	_name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Jouw naam"
	_name_edit.max_length = 14
	_name_edit.add_theme_font_override("font", font)
	_name_edit.add_theme_font_size_override("font_size", 28)
	_name_edit.custom_minimum_size = Vector2(300, 64)
	_name_row.add_child(_name_edit)
	var save = _button("OPSLAAN", 26)
	save.pressed.connect(func(): save_name.emit(_name_edit.text.strip_edges()))
	_name_edit.text_submitted.connect(func(t): save_name.emit(t.strip_edges()))
	_name_row.add_child(save)
	v.add_child(_name_row)
	_hs_end = VBoxContainer.new()
	_hs_end.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(_hs_end)
	var row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	var menu = _button("MENU", 26, true)
	menu.pressed.connect(func(): menu_pressed.emit())
	var again = _button("NOG EEN KEER", 40)
	again.pressed.connect(func(): start_pressed.emit())
	_again = again
	_again_wait = _label("De host start de volgende ronde", 20, Color.WHITE, 6, true)
	row.add_child(menu)
	row.add_child(again)
	row.add_child(_again_wait)
	v.add_child(row)
	end_screen.visible = false


## Touch never turns into mouse clicks in this project (emulate_mouse_from_touch is off), and a LineEdit only
## starts editing (and opens the on-screen keyboard) on a mouse click, so on a phone or tablet do that ourselves.
func _input(e: InputEvent) -> void:
	if not (e is InputEventScreenTouch and e.pressed):
		return
	for ed in [_name_edit, _coop_name, _coop_code]:
		if ed.is_visible_in_tree() and ed.get_global_rect().has_point(e.position):
			ed.grab_focus()
			ed.edit()
			get_viewport().set_input_as_handled()


## team: co-op, everybody's share (Coop.team). guest: only the host can start again.
func show_end(reason: String, rank: String, mode_label: String, score: int, stats: Dictionary, qualifies: bool, team := [], guest := false) -> void:
	for c in _end_team.get_children():
		c.queue_free()
	team.sort_custom(func(a, b): return a.score > b.score)
	for i in team.size():
		var lb = _label("%d. %s   %d" % [i + 1, team[i].name, team[i].score], 30, team[i].color, 6)
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_end_team.add_child(lb)
	_again.visible = not guest
	_again_wait.visible = guest
	_end_reason.text = reason
	_end_rank.text = rank
	_end_mode.text = mode_label
	_end_score.text = str(score)
	for c in _end_stats.get_children():
		c.queue_free()
	var acc = roundi(100.0 * stats.hits / stats.shots) if stats.shots > 0 else 0
	for pair in [["Van de fiets", stats.kills], ["Headshots", stats.headshots], ["Nauwkeurigheid", "%d%%" % acc],
			["Messen geraakt", stats.knives], ["Beste combo", "%dx" % stats.best_multi],
			[stats.get("boss_label", "Fatbiketron"), ("VERSLAGEN!" if stats.get("boss_win", false) else "%d/%d delen" % [stats.get("boss_parts", 0), stats.get("boss_parts_total", 6)]) if stats.get("boss_on", true) else "UIT"]]:
		var v = VBoxContainer.new()
		v.add_child(_label(pair[0], 15, Color("fff8ea"), 0, true))
		v.add_child(_label(str(pair[1]), 28, YELLOW, 4))
		_end_stats.add_child(v)
	_name_row.visible = qualifies
	_name_edit.text = Net.my_name if not team.is_empty() else ""
	end_screen.visible = true


func show_end_scores(list: Array, highlight := -1) -> void:
	render_scores(_hs_end, list, "", highlight)
	_name_row.visible = false if highlight >= 0 else _name_row.visible


func hide_end() -> void:
	end_screen.visible = false


func title_scores(list: Array, mode_label: String) -> void:
	render_scores(_hs_title, list, mode_label)


# ------------------------------------------------------------ small drawn widgets

class HeartIcon extends Control:
	var lost = false

	func _init() -> void:
		custom_minimum_size = Vector2(44, 40)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var col = Color("e63946") if not lost else Color(0.9, 0.2, 0.25, 0.25)
		var pts = PackedVector2Array()
		for i in 64:
			var t = float(i) / 64.0 * TAU
			var x = 16.0 * pow(sin(t), 3)
			var y = -(13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t))
			pts.append(Vector2(22 + x * 1.2, 20 + y * 1.2))
		var shadow = PackedVector2Array()
		for p in pts:
			shadow.append(p + Vector2(3, 3))
		draw_colored_polygon(shadow, Color("121216"))
		draw_colored_polygon(pts, col)
		pts.append(pts[0])
		draw_polyline(pts, Color("121216"), 2.5, true)


class TeamList extends Control:
	var items: Array = []   # Coop.team()
	var font: Font

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var ink := Color("121216")
		for i in items.size():
			var it: Dictionary = items[i]
			var y := i * 30.0
			draw_rect(Rect2(0, y, 250, 26), Color(ink, 0.8))
			draw_rect(Rect2(0, y, 6, 26), it.color)
			var out: bool = it.out > 0
			draw_string(font, Vector2(14, y + 19), it.name, HORIZONTAL_ALIGNMENT_LEFT, 104, 16, Color(it.color, 0.6) if out else it.color)
			if out:
				draw_string(font, Vector2(122, y + 19), "ijsje %d" % it.out, HORIZONTAL_ALIGNMENT_LEFT, 60, 15, Color("ff8a80"))
			else:
				for k in it.hearts:
					var c := Vector2(128 + k * 14, y + 13)
					draw_circle(c + Vector2(-2.6, -1.8), 3.4, Color("e63946"))
					draw_circle(c + Vector2(2.6, -1.8), 3.4, Color("e63946"))
					draw_colored_polygon(PackedVector2Array([c + Vector2(-5.6, -0.4), c + Vector2(5.6, -0.4), c + Vector2(0, 6)]), Color("e63946"))
			draw_string(font, Vector2(186, y + 19), str(it.score), HORIZONTAL_ALIGNMENT_RIGHT, 58, 16, Color.WHITE)


class BossBar extends Control:
	var items: Array = []   # [{name, frac, color, alive, locked}]
	var font: Font

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if items.is_empty():
			return
		var ink = Color("121216")
		var gap = 6.0
		var w = (size.x - gap * (items.size() - 1)) / items.size()
		for i in items.size():
			var it: Dictionary = items[i]
			var r = Rect2(i * (w + gap), 0, w, 18)
			draw_rect(r.grow(3), ink)
			draw_rect(r, Color(0.2, 0.2, 0.22))
			if it.locked:
				for k in 6:  # hatched: not hittable yet
					var x = r.position.x + k * w / 6.0
					draw_line(Vector2(x, r.end.y), Vector2(x + 10, r.position.y), Color(0.45, 0.45, 0.5), 3)
			elif it.alive:
				draw_rect(Rect2(r.position, Vector2(w * it.frac, r.size.y)), it.color)
			var col = Color(1, 1, 1, 0.9) if it.alive else Color(1, 1, 1, 0.35)
			if font:
				draw_string(font, Vector2(r.position.x, 38), it.name, HORIZONTAL_ALIGNMENT_CENTER, w, 14, col)
			if not it.alive:
				draw_line(r.position + Vector2(4, 4), r.end - Vector2(4, 4), Color("e63946"), 3)
				draw_line(Vector2(r.position.x + 4, r.end.y - 4), Vector2(r.end.x - 4, r.position.y + 4), Color("e63946"), 3)


class Crosshair extends Control:
	var mode = "katapult"
	var head = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var ink = Color("121216")
		if mode == "hit":
			var c = Color("e63946") if head else Color.WHITE
			for s in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
				draw_line(s * 8, s * 20, ink, 7)
				draw_line(s * 8, s * 20, c, 4)
			return
		if mode == "shotgun":
			draw_arc(Vector2.ZERO, 34, 0, TAU, 48, ink, 6)
			draw_arc(Vector2.ZERO, 34, 0, TAU, 48, Color.WHITE, 3)
			draw_circle(Vector2.ZERO, 4, Color.WHITE)
			return
		if mode == "ijsmachine":
			draw_arc(Vector2.ZERO, 22, 0, TAU, 40, ink, 6)
			draw_arc(Vector2.ZERO, 22, 0, TAU, 40, Color("ff8fb8"), 3)
			for i in 6:
				var a = float(i) / 6.0 * TAU
				draw_circle(Vector2(cos(a), sin(a)) * 22, 4, Color("fff1d0"))
			draw_circle(Vector2.ZERO, 3, Color.WHITE)
			return
		if mode == "bazooka":
			for i in 12:
				var a = float(i) / 12.0 * TAU
				draw_arc(Vector2.ZERO, 26, a, a + 0.3, 6, Color("ffd23f"), 3)
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(d * 6, d * 17, ink, 6)
			draw_line(d * 6, d * 17, Color.WHITE, 3)


class ThreatOverlay extends Control:
	## Red pulsing rings around incoming knives; arrows on the screen edge for danger out of view.
	var items: Array = []

	func _draw() -> void:
		var t := Time.get_ticks_msec() / 1000.0
		var c := size / 2.0
		var margin := 56.0
		for it in items:
			var u: float = it.urgency
			var knife: bool = it.kind == "knife"
			if it.kind == "mate":   # meant for a friend: shoot it down for them if you like
				if it.onscreen:
					draw_arc(it.screen, lerpf(16.0, 34.0, u), 0, TAU, 32, Color(0.35, 0.8, 1.0, 0.7), 2.5)
				continue
			var col := Color("ff2a3a") if knife else Color("ff9a1f")
			var pulse := 0.5 + 0.5 * sin(t * (10.0 + 8.0 * u))
			if it.onscreen:
				if not knife:
					continue  # wind-ups already show a "!" bubble above the rider
				var p: Vector2 = it.screen
				var r := lerpf(22.0, 58.0, u) + pulse * 4.0
				draw_arc(p, r, 0, TAU, 40, Color(0, 0, 0, 0.55), 7.0)
				draw_arc(p, r, 0, TAU, 40, Color(col, 0.75 + 0.25 * pulse), 4.0)
				for k in 4:
					var a := float(k) / 4.0 * TAU + t * 2.0
					var dir := Vector2(cos(a), sin(a))
					draw_line(p + dir * (r + 4), p + dir * (r + 14), Color(0, 0, 0, 0.6), 6.0)
					draw_line(p + dir * (r + 4), p + dir * (r + 14), col, 3.0)
			else:
				var d: Vector2 = it.screen - c
				if d.length() < 0.001:
					d = Vector2(0, 1)
				d = d.normalized()
				var half := c - Vector2(margin, margin)
				var s := minf(half.x / maxf(absf(d.x), 0.001), half.y / maxf(absf(d.y), 0.001))
				var tip := c + d * s
				var size_ := lerpf(22.0, 40.0, u) * (1.0 + 0.15 * pulse)
				var side := Vector2(-d.y, d.x)
				var pts := PackedVector2Array([tip, tip - d * size_ + side * size_ * 0.6, tip - d * size_ - side * size_ * 0.6])
				var outline := PackedVector2Array([tip + d * 4, tip - d * (size_ + 4) + side * (size_ * 0.6 + 4), tip - d * (size_ + 4) - side * (size_ * 0.6 + 4)])
				draw_colored_polygon(outline, Color(0, 0, 0, 0.7))
				draw_colored_polygon(pts, Color(col, 0.8 + 0.2 * pulse))


class ScopeOverlay extends Control:
	var center = null

	func _draw() -> void:
		var c: Vector2 = center if center != null else size / 2.0
		var r = size.y * 0.34
		var w = size.length() * 2.0
		draw_arc(c, r + w / 2.0, 0, TAU, 128, Color.BLACK, w)
		draw_arc(c, r, 0, TAU, 96, Color("111111"), 8)
		draw_line(c + Vector2(-r, 0), c + Vector2(r, 0), Color("111111"), 2)
		draw_line(c + Vector2(0, -r), c + Vector2(0, r), Color("111111"), 2)

	func _process(_dt: float) -> void:
		if visible:
			queue_redraw()
