class_name TouchHud
extends Hud
## The match screen of a phone: bigger, health and ammo in the middle, both lower corners free for the thumbs.
## What the fingers do is in touch_pad.gd.

const FAR := Vector2(-9999, -9999)
const TOP := 1.2            # the clock, the score and the towers are this much bigger
const PAUSE_R := 34.0

var pad := TouchPad.new()
var cover: Control          # the class menu: when it is open, the fingers are not for the match
var edge := Vector2.ZERO    # see Touch.edges()
var _base: Control
var _put := Transform2D.IDENTITY   # where the panel that is drawn now stands, so its buttons work there
var _wait := 0.15           # the tap on "Play" must not shoot


func _init(menu: Control) -> void:
	cover = menu


func setup(w: World, player: Hero, v: GameView) -> void:
	super(w, player, v)
	_base = get_child(get_child_count() - 1)   # the drawing of the small map
	mouse = FAR                                # a finger does not hover
	pad.setup(w, player, v)


func _busy() -> bool:
	return cover.visible or paused or world.winner >= 0


func _process(dt: float) -> void:
	super(dt)
	edge = Touch.edges(self)
	_base.position.x = edge.x
	pad.arrange(size, edge)
	_wait = 0.15 if cover.visible else _wait - dt
	if _busy():
		pad.let_go(false)
	view.mouse_screen = pad.pointer()


## Every finger comes here. The mouse events that Godot makes from the first finger are not used.
func _input(ev: InputEvent) -> void:
	if ev is InputEventScreenDrag:
		pad.drag(ev.index, ev.position)
	elif ev is InputEventScreenTouch:
		if not ev.pressed or ev.canceled:
			pad.release(ev.index)
		elif not cover.visible and _wait <= 0.0:
			_press(ev.index, ev.position)


func _press(finger: int, at: Vector2) -> void:
	for b in buttons:
		if b.r.grow(6).has_point(at):
			view.sfx.play("click")
			action.emit(b.id)
			return
	if not _busy() and me.alive:
		pad.press(finger, at, size)


func _gui_input(_ev: InputEvent) -> void:
	pass


# --- drawing ----------------------------------------------------------------

## Everything until _whole() is drawn bigger around one point, or moved.
func _bigger(k: float, around: Vector2, by := Vector2.ZERO) -> void:
	_put = Transform2D(0.0, Vector2(k, k), 0.0, around * (1.0 - k) + by)
	draw_set_transform_matrix(_put)


func _whole() -> void:
	_put = Transform2D.IDENTITY
	draw_set_transform_matrix(_put)


func _button(r: Rect2, title: String, id: String, main := false) -> void:
	super(r, title, id, main)
	buttons[-1].r = _put * r


func _draw() -> void:
	buttons.clear()
	_draw_pointers()
	_bigger(TOP, Vector2(size.x * 0.5, 8))
	_draw_top()
	_bigger(1.0, Vector2.ZERO, Vector2(edge.x, 0))
	_draw_minimap()
	if net != null:
		_draw_net()
	_bigger(1.0, Vector2.ZERO, Vector2(-edge.y, 86))
	_draw_feed()
	_whole()
	_draw_body()
	_bigger(1.0, Vector2.ZERO, Vector2(0, 26))
	_draw_banner()
	_whole()
	if world.winner >= 0:
		_draw_result()
		return
	if paused:
		_bigger(1.25, size * 0.5)
		_draw_pause()
		_whole()
		return
	_draw_menu_button()
	_draw_offer()
	if me.alive:
		_draw_sticks()
		_draw_places()
	else:
		_bigger(1.25, Vector2(size.x * 0.5, size.y * 0.5 - 90))
		_draw_respawn()
		_whole()


func _draw_menu_button() -> void:
	var c := Vector2(size.x - 20 - PAUSE_R - edge.y, 20 + PAUSE_R)
	var r := Rect2(c - Vector2(PAUSE_R, PAUSE_R), Vector2(PAUSE_R, PAUSE_R) * 2.0)
	Art.panel(self, r, BACK)
	for x: float in [-9.0, 3.0]:
		draw_rect(Rect2(c.x + x, c.y - 11, 6, 22), Art.CREAM)
	buttons.append({"r": r, "id": "pause"})


## Level, health and ammo in one row.
func _draw_body() -> void:
	var o := Vector2(size.x * 0.5 - 210, size.y - 92)
	var part := clampf(me.hp_frac(), 0.0, 1.0)
	var low := part < 0.35 and me.alive
	var col := Art.CREAM if not low else (Art.DANGER.lightened(0.15) if fmod(time, 0.7) < 0.35 else Art.DANGER.darkened(0.15))
	# level
	var a := Rect2(o, Vector2(66, 72))
	Art.panel(self, a, BACK)
	draw_rect(Rect2(a.position, Vector2(3, a.size.y)), Art.TEAM[me.team])
	Art.label(self, o + Vector2(34, 15), "Level", 14, Art.MUTED, 1)
	Art.text(self, o + Vector2(34, 44), str(me.level), 44, Art.CREAM, 1, 0, Art.BOLD)
	# health
	var b := Rect2(o + Vector2(68, 0), Vector2(204, 72))
	Art.panel(self, b, BACK)
	var hp := str(ceili(me.hp))
	Art.text(self, b.position + Vector2(18, 32), hp, 50, col if me.hp_frac() <= 1.0 else Color("b4d683"), 0, 0, Art.BOLD)
	Art.text(self, b.position + Vector2(24 + Art.text_width(hp, 50, Art.BOLD), 39), "/ %d" % int(me.max_hp), 21, Art.MUTED)
	if me.cls == "demoman" and me.wpn.kind == "melee":
		Art.text(self, b.position + Vector2(190, 20), "Heads %d" % me.heads, 17, Art.GOLD if me.heads > 0 else Art.MUTED, 2)
	draw_rect(Rect2(b.position + Vector2(16, 58), Vector2(172, 6)), Color(1, 1, 1, 0.12))
	draw_rect(Rect2(b.position + Vector2(16, 58), Vector2(172 * part, 6)), col)
	# ammo
	var c := Rect2(o + Vector2(274, 0), Vector2(146, 72))
	var frac := me.ammo_frac()
	var dry := me.uses_ammo() and frac < 0.2
	Art.panel(self, c, BACK)
	if not me.uses_ammo():
		Art.label(self, c.get_center(), "No ammo needed", 15, Art.MUTED, 1)
	else:
		var num := Art.DANGER.lightened(0.15) if dry else Art.CREAM
		if me.wpn.reserve > 0:
			Art.text(self, c.position + Vector2(72, 32), str(me.clip), 50, num, 2, 0, Art.BOLD)
			Art.text(self, c.position + Vector2(80, 39), "/ %d" % me.reserve, 25, Art.MUTED if me.reserve > 0 else Art.DANGER.lightened(0.15))
		else:
			Art.text(self, c.position + Vector2(73, 32), str(me.clip), 50, num, 1, 0, Art.BOLD)
		draw_rect(Rect2(c.position + Vector2(14, 58), Vector2(118, 6)), Color(1, 1, 1, 0.12))
		draw_rect(Rect2(c.position + Vector2(14, 58), Vector2(118 * frac, 6)), num)
	if me.cls == "engineer":
		var m := Rect2(c.position - Vector2(0, 32), Vector2(146, 28))
		Art.panel(self, m, BACK)
		Art.label(self, m.position + Vector2(14, 14), "Metal", 15, Art.MUTED)
		Art.text(self, m.position + Vector2(132, 14), str(int(me.metal)), 22, Art.CREAM, 2)
	# the way to the next level
	var xp := me.xp / Levels.need(me.level) if me.level < Levels.MAX else 1.0
	draw_rect(Rect2(o + Vector2(0, 75), Vector2(420, 6)), BACK)
	draw_rect(Rect2(o + Vector2(0, 75), Vector2(420 * xp, 6)), Art.GOLD if me.level < Levels.MAX else Art.GOLD.darkened(0.3))
	if _xp_t > 0.0:
		Art.text(self, o + Vector2(-10, 60), "+%d XP" % roundi(_xp_sum), 19, Color(Art.GOLD, minf(1.0, _xp_t * 2.0)), 2, 4)
	if dry and me.alive and world.winner < 0 and Levels.offer(me).is_empty():
		var s := "Out of ammo. Return to your base" if frac <= 0.0 else "Low ammo. Your base has more"
		Art.text(self, Vector2(size.x * 0.5, o.y - (48 if me.cls == "engineer" else 20)), s, 23, Art.GOLD, 1, 5)


func _draw_offer() -> void:
	var list := Levels.offer(me)
	if list.is_empty():
		return
	var y := size.y - 238
	var glow := 0.65 + 0.35 * sin(time * 5.0)
	Art.label(self, Vector2(size.x * 0.5, y - 16), "Tap an upgrade", 18, Art.GOLD.lerp(Art.CREAM, glow * 0.5), 1, 4)
	var w := minf(280.0, pad.fire_at.x - 182 - TouchPad.BUTTON_R - 12 - size.x * 0.5)   # not under the buttons
	for i in 2:
		var r := Rect2(size.x * 0.5 - 3 - w + i * (w + 6), y, w, 98)
		Art.panel(self, r, Color(Art.PANEL, 0.95), Color(Art.GOLD, 0.35 + 0.35 * glow), 2)
		Art.text(self, r.position + Vector2(16, 24), list[i][0], 24, Art.CREAM)
		draw_multiline_string(Art.BODY, r.position + Vector2(16, 58), list[i][1], HORIZONTAL_ALIGNMENT_LEFT, w - 28, 19, 2, Art.MUTED.lightened(0.2))
		buttons.append({"r": r, "id": "pick:%d" % (i + 1)})


func _keys_help() -> String:
	return "Left thumb: move.   Right thumb: drag to aim and shoot,"


func _pick_help() -> String:
	return "Ready: tap a card in the match"


func _draw_pause() -> void:
	super()
	if net == null:
		Art.text(self, size * 0.5 + Vector2(-170, 188), "or tap to shoot at the closest enemy.", 16, Art.MUTED, 1, 0, Art.BODY)


# --- sticks and ability buttons ---------------------------------------------

func _disc(at: Vector2, r: float, back: Color, line: Color, width := 1.6) -> void:
	draw_circle(at, r, back, true, -1.0, true)
	draw_arc(at, r, 0, TAU, 56, line, width, true)


func _draw_sticks() -> void:
	var team_col := Art.TEAM_LIGHT[me.team]
	# move
	var on := pad.move_finger >= 0
	var at := pad.move_base if on else pad.move_home
	_disc(at, TouchPad.REACH + 14.0, Color(Art.PANEL, 0.34 if on else 0.24), Color(Art.CREAM, 0.30 if on else 0.16))
	_disc(at + pad.move * TouchPad.REACH, 34, Color(Art.CREAM, 0.42 if on else 0.16), Color(Art.CREAM, 0.7 if on else 0.3))
	if not pad.used_move:
		Art.text(self, at + Vector2(0, -TouchPad.REACH - 34), "Move", 22, Art.CREAM, 1, 5)
	# aim and shoot
	on = pad.fire_finger >= 0
	at = pad.fire_base if on else pad.fire_at
	_disc(at, TouchPad.FIRE_R, Color(Art.PANEL, 0.5), Color(team_col, 0.8 if on else 0.45))
	var knob := at + pad.fire * TouchPad.REACH
	_disc(knob, 36, Color(team_col if on else Art.CREAM, 0.6 if on else 0.2), Color(Art.CREAM, 0.8 if on else 0.4))
	for i in 4:   # a small target sign
		var d := Vector2.from_angle(PI * 0.5 * i)
		draw_line(knob + d * 7.0, knob + d * 17.0, Color(Art.CREAM, 0.9), 2.4, true)
	var load_up := me.charge if me.wpn.kind in ["rifle", "bow"] else me.spin
	if load_up > 0.0:
		draw_arc(at, TouchPad.FIRE_R + 7, -PI * 0.5, -PI * 0.5 + TAU * load_up, 56, Art.GOLD, 5.0, true)
	if not pad.used_fire:
		var tip := "Hold to charge, let go to shoot" if me.wpn.kind in ["rifle", "bow"] else "Drag: aim and shoot"
		Art.text(self, Vector2(size.x - 20 - edge.y, size.y - 42), tip, 20, Art.CREAM, 2, 5)
		Art.text(self, Vector2(size.x - 20 - edge.y, size.y - 18), "Tap: shoot the closest enemy", 20, Art.CREAM, 2, 5)
	for b in pad.buttons:
		_draw_ability(b)


func _draw_ability(b: Dictionary) -> void:
	var a: Dictionary = b.info
	var r := TouchPad.BUTTON_R
	var ready: bool = a.ready >= 1.0 and not a.get("empty", false)
	var active: bool = a.active or pad.switches.has(b.id)
	var down := false
	for f: int in pad.held:
		var h: Dictionary = pad.held[f]
		if h.id == b.id:
			down = true
			if h.drag:
				_disc(b.at + h.vec * TouchPad.REACH, 20, Color(Art.CREAM, 0.5), Color(Art.CREAM, 0.9))
	_disc(b.at, r, Color(Art.TEAM_DARK[me.team].lerp(Art.PANEL, 0.35) if ready else Art.PANEL, 0.86 if ready or active else 0.66),
		Art.GOLD if active or down else Color(Art.TEAM_LIGHT[me.team], 0.75) if ready else Color(1, 1, 1, 0.16), 3.0 if active or down else 1.6)
	if not ready and a.ready > 0.0:
		draw_arc(b.at, r - 3, -PI * 0.5, -PI * 0.5 + TAU * clampf(a.ready, 0.0, 1.0), 48, Art.MUTED, 4.0, true)
	var cd: float = a.get("cd", 0.0)
	var note: String = a.note
	if note == "hold": note = "on" if active else "off"
	if cd > 0.0 and not a.active:
		note = "%.1f" % cd if cd < 3.0 else "%d s" % ceili(cd)
	var words: PackedStringArray = String(a.label).replace("-", " ").split(" ")
	var col := Art.CREAM if ready or active else Art.MUTED
	var rows := words.size() + int(note != "")
	var y := -(rows - 1) * 9.0
	for w in words:
		var fit := mini(19, int(19.0 * (r * 1.72) / maxf(1.0, Art.text_width(w, 19))))
		Art.text(self, b.at + Vector2(0, y), w, fit, col, 1)
		y += 18.0
	if note != "":
		Art.text(self, b.at + Vector2(0, y), note, 17, Art.GOLD if active else Art.MUTED.lightened(0.1), 1)


## While an ability button is dragged: where it will go.
func _draw_places() -> void:
	for f: int in pad.held:
		var h: Dictionary = pad.held[f]
		if not h.drag or h.vec.length() <= TouchPad.AIM_FROM:
			continue
		var m := view.get_canvas_transform()
		var from := m * view.smooth(me)
		var to := from + pad.aim_for(h.id, h.vec) * view.zoom
		var d := (to - from).normalized()
		var near := from + d * 34.0
		if near.distance_to(to) > 8.0 and (to - near).dot(d) > 0.0:
			draw_line(near, to, Color(Art.GOLD, 0.5), 2.0, true)
		var splash: float = {"milk": 135.0, "jarate": 145.0, "grenade": me.gear.get("splash", 0.0), "jetpack": 170.0}.get(h.id, 0.0)
		if splash > 0.0:
			draw_circle(to, splash * view.zoom, Color(Art.GOLD, 0.10), true, -1.0, true)
			draw_arc(to, splash * view.zoom, 0, TAU, 56, Color(Art.GOLD, 0.8), 2.0, true)
		else:
			draw_colored_polygon(PackedVector2Array([to + d * 12.0, to + d.orthogonal() * 9.0, to - d.orthogonal() * 9.0]), Art.GOLD)
