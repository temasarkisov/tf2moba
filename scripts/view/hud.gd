class_name Hud
extends Control
## Information on top of the match: health, ammo, abilities, map, kills, results.

signal action(id: String)

const BACK := Color(0.106, 0.11, 0.118, 0.86)   # background of every panel
const LINE_OFF := Color(0, 0, 0, 0)

var world: World
var me: Hero
var view: GameView
var paused := false
var feed: Array[Dictionary] = []
var banner := ""
var banner_t := 0.0
var banner_col := Art.CREAM
var time := 0.0
var empty_click_t := 0.0
var buttons: Array[Dictionary] = []
var mouse := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func setup(w: World, player: Hero, v: GameView) -> void:
	world = w
	me = player
	view = v
	var dark := TextureRect.new()   # slightly darker screen corners
	dark.texture = _corners()
	dark.show_behind_parent = true
	dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	add_child(dark)
	dark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var base := Control.new()
	base.show_behind_parent = true
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base.draw.connect(_draw_minimap_base.bind(base))
	add_child(base)
	show_banner("Break the towers, then the core. Ammo is only in your base.", Art.CREAM, 6.0)


func _corners() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.55, 1.0])
	g.colors = PackedColorArray([Color(0.03, 0.03, 0.05, 0.0), Color(0.03, 0.03, 0.05, 0.36)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 1.0)
	t.width = 256
	t.height = 256
	return t


func show_banner(s: String, col: Color, secs := 3.5) -> void:
	banner = s
	banner_col = col
	banner_t = secs


func consume(events: Array[Dictionary]) -> void:
	for e in events:
		match e.t:
			"kill":
				feed.push_front({"e": e, "t": 7.0})
				if feed.size() > 6:
					feed.pop_back()
				if e.get("killer_id", -1) == me.id and e.victim_team != me.team:
					show_banner("You killed %s" % e.victim, Art.GOLD, 1.8)
					view.sfx.play("kill")
			"notice":
				show_banner(e.text, Art.TEAM_LIGHT[e.team] if e.team >= 0 else Art.CREAM)
				view.sfx.play("horn")


func _process(dt: float) -> void:
	time += dt
	banner_t -= dt
	for f in feed:
		f.t -= dt
	feed = feed.filter(func(f: Dictionary) -> bool: return f.t > 0.0)
	mouse_default_cursor_shape = CURSOR_CROSS if me.alive and not paused and world.winner < 0 else CURSOR_ARROW
	queue_redraw()


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		mouse = ev.position
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		for b in buttons:
			if b.r.has_point(ev.position):
				view.sfx.play("click")
				action.emit(b.id)
				return


func _draw() -> void:
	buttons.clear()
	_draw_top()
	_draw_minimap()
	_draw_feed()
	_draw_health()
	_draw_ammo()
	_draw_abilities()
	_draw_banner()
	if world.winner >= 0:
		_draw_result()
	elif paused:
		_draw_pause()
	elif not me.alive:
		_draw_respawn()


func _clock(s: float) -> String:
	return "%d:%02d" % [int(s) / 60, int(s) % 60]


func _draw_top() -> void:
	var cx := size.x * 0.5
	Art.panel(self, Rect2(cx - 62, 14, 124, 56), BACK)
	Art.text(self, Vector2(cx, 34), _clock(world.time), 32, Art.CREAM, 1, 0, Art.BOLD)
	var note := "Boss " + _clock(world.boss_timer) if world.boss == null else "Boss awake"
	Art.label(self, Vector2(cx, 58), note, 14, Art.TEAM_LIGHT[2], 1)
	for side in 2:
		var t := me.team if side == 0 else 1 - me.team
		var dir := -1.0 if side == 0 else 1.0
		var mid := cx + dir * 159.0
		Art.panel(self, Rect2(mid - 95, 14, 190, 44), BACK)
		draw_rect(Rect2(mid + dir * 63 - 32, 14, 64, 44), Art.TEAM[t])
		draw_rect(Rect2(mid - 95, 58, 190, 3), Art.TEAM[t])
		Art.text(self, Vector2(mid + dir * 63, 36), str(world.kills[t]), 32, Art.CREAM, 1, 0, Art.BOLD)
		for w in world.towers:
			if w.team == t:
				_tower_pip(Vector2(mid - dir * 32 + (w.lane * 2 - 1) * 28 + (w.tier * 2 - 1) * 12, 28), w.alive, w.hp_frac(), t)
		var core := world.cores[t]
		draw_rect(Rect2(mid - dir * 32 - 50, 42, 100, 6), Color(1, 1, 1, 0.12))
		draw_rect(Rect2(mid - dir * 32 - 50, 42, 100 * core.hp_frac(), 6), Art.TEAM_LIGHT[t])


## One small bar per tower: it empties with the tower's health.
func _tower_pip(p: Vector2, alive: bool, part: float, t: int) -> void:
	draw_rect(Rect2(p.x - 10, p.y - 4, 20, 8), Color(1, 1, 1, 0.12))
	if alive:
		draw_rect(Rect2(p.x - 10, p.y - 4, 20 * part, 8), Art.TEAM_LIGHT[t])


const MAP_AT := Vector2(20, 20)
const MAP_SIZE := Vector2(152, 266)


## Walls, water and bushes never change, so this part is drawn only once.
func _draw_minimap_base(ci: Control) -> void:
	var at := MAP_AT
	var s := MAP_SIZE
	var k := s.x / Arena.SIZE.x
	Art.panel(ci, Rect2(at - Vector2(6, 6), s + Vector2(12, 12)), BACK)
	var half := Vector2(s.x, s.y * 0.5)
	for t in 2:
		var ground := (Color("5a4938") if t == 0 else Color("47525a")).lerp(Art.TEAM_DARK[t], 0.25)
		ci.draw_rect(Rect2(at + Vector2(0, half.y if t == me.team else 0.0), half), ground)
	for x in Arena.LANE_X:
		ci.draw_rect(Rect2(at.x + (x - 220) * k, at.y, 440 * k, s.y), Color(1, 1, 1, 0.09))
	for r in Arena.ROWS:
		for c in Arena.COLS:
			var t := world.arena.tile(c, r)
			if t == Arena.GROUND:
				continue
			var col: Color = {Arena.WALL: Color("1d1e20"), Arena.WATER: Color("2c545c"), Arena.BUSH: Color("66703f")}[t]
			ci.draw_rect(Rect2(at + Vector2(c, r) * 80.0 * k, Vector2(80, 80) * k), col)


func _draw_minimap() -> void:
	var at := MAP_AT
	var s := MAP_SIZE
	var k := s.x / Arena.SIZE.x
	var win := get_viewport_rect().size / GameView.ZOOM * k
	draw_rect(Rect2(at + view.camera.position * k - win * 0.5, win).intersection(Rect2(at, s)), Color(1, 1, 1, 0.4), false, 1.0)
	for u in world.units:
		if not u.alive or (u.team != me.team and not u.seen[me.team] and not u.is_structure()):
			continue
		var p := at + view.vp(u.pos) * k
		var col := Art.TEAM_LIGHT[u.team]
		match u.kind:
			Unit.Kind.MINION:
				draw_circle(p, 1.4, col)
			Unit.Kind.TOWER:
				draw_rect(Rect2(p - Vector2(4.5, 4.5), Vector2(9, 9)), Art.INK)
				draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), col)
			Unit.Kind.CORE:
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -8), p + Vector2(8, 0), p + Vector2(0, 8), p + Vector2(-8, 0)]), Art.INK)
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6), p + Vector2(6, 0), p + Vector2(0, 6), p + Vector2(-6, 0)]), col)
			Unit.Kind.BOSS:
				draw_circle(p, 6.5, Art.INK)
				draw_circle(p, 5, col)
			Unit.Kind.SENTRY, Unit.Kind.DISPENSER, Unit.Kind.TELEPORTER:
				draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), col)
	for h in world.heroes:
		if h == me or not h.alive or (h.team != me.team and not h.seen[me.team]):
			continue
		var p := at + view.vp(h.pos) * k
		draw_circle(p, 5, Art.INK)
		draw_circle(p, 3.6, Art.TEAM_LIGHT[me.team if view.looks_friendly(h) else h.team].lightened(0.2))
	if me.alive:   # the player is an arrow
		var p := at + view.vp(me.pos) * k
		var d := Vector2.from_angle(view.va(me.aim))
		draw_circle(p, 6.5, Art.INK)
		draw_colored_polygon(PackedVector2Array([p + d * 6.0, p - d * 4.0 + d.orthogonal() * 4.2, p - d * 4.0 - d.orthogonal() * 4.2]), Color.WHITE)


const WEAPON_NAMES := {"backstab": "Backstab", "knife": "Knife", "burn": "Fire", "tower": "Tower", "robot": "Robot",
	"boss": "Boss", "sentry": "Sentry", "fists": "Fists", "base": "Base guns", "grenade": "Grenade", "jetpack": "Landing"}


func _draw_feed() -> void:
	var y := 30.0
	for f in feed:
		var e: Dictionary = f.e
		var how: String = WEAPON_NAMES.get(e.weapon, Defs.ITEMS.get(e.weapon, {"name": e.weapon}).name)
		var a := minf(1.0, f.t)
		var w1 := Art.text_width(e.killer, 18)
		var w2 := Art.text_width(how, 15, Art.BODY)
		var w3 := Art.text_width(e.victim, 18)
		var w := w1 + w2 + w3 + 52
		var x := size.x - 20 - w
		var mine: bool = e.get("killer_id", -1) == me.id or e.get("victim_id", -1) == me.id
		Art.panel(self, Rect2(x, y - 14, w, 28), Color(Art.PANEL, (0.92 if mine else 0.7) * a), Color(Art.CREAM, (0.55 if mine else 0.0) * a))
		Art.text(self, Vector2(x + 12, y), e.killer, 18, Color(Art.TEAM_LIGHT[e.killer_team], a))
		Art.text(self, Vector2(x + 26 + w1, y), how, 15, Color(Art.MUTED, a), 0, 0, Art.BODY)
		Art.text(self, Vector2(x + 40 + w1 + w2, y), e.victim, 18, Color(Art.TEAM_LIGHT[e.victim_team], a))
		y += 32


func _draw_health() -> void:
	var box := Rect2(20, size.y - 106, 350, 86)
	Art.panel(self, box, BACK)
	draw_rect(Rect2(box.position, Vector2(3, box.size.y)), Art.TEAM[me.team])
	var part := clampf(me.hp_frac(), 0.0, 1.0)
	var low := part < 0.35 and me.alive
	var col := Art.CREAM if not low else (Art.DANGER.lightened(0.15) if fmod(time, 0.7) < 0.35 else Art.DANGER.darkened(0.15))
	# the cross fills from the bottom
	var at := box.position + Vector2(48, 43)
	var arm := 10.0
	var big := 29.0
	draw_rect(Rect2(at.x - arm, at.y - big, arm * 2, big * 2), Color(1, 1, 1, 0.12))
	draw_rect(Rect2(at.x - big, at.y - arm, big - arm, arm * 2), Color(1, 1, 1, 0.12))
	draw_rect(Rect2(at.x + arm, at.y - arm, big - arm, arm * 2), Color(1, 1, 1, 0.12))
	var y0 := at.y + big - big * 2.0 * part
	draw_rect(Rect2(at.x - arm, y0, arm * 2, at.y + big - y0), col)
	var top := maxf(y0, at.y - arm)
	if top < at.y + arm:
		draw_rect(Rect2(at.x - big, top, big - arm, at.y + arm - top), col)
		draw_rect(Rect2(at.x + arm, top, big - arm, at.y + arm - top), col)
	var hp := str(ceili(me.hp))
	Art.text(self, box.position + Vector2(94, 42), hp, 52, col if me.hp_frac() <= 1.0 else Color("b4d683"), 0, 0, Art.BOLD)
	Art.text(self, box.position + Vector2(100 + Art.text_width(hp, 52, Art.BOLD), 52), "/ %d" % int(me.max_hp), 20, Art.MUTED)
	Art.label(self, box.position + Vector2(238, 24), me.title, 20, Art.CREAM)
	Art.text(self, box.position + Vector2(238, 46), me.wpn.name, 16, Art.MUTED, 0, 0, Art.BODY)
	Art.text(self, box.position + Vector2(238, 65), me.gear.name, 16, Art.MUTED, 0, 0, Art.BODY)


func _draw_ammo() -> void:
	var r := Rect2(size.x - 240, size.y - 106, 220, 86)
	var frac := me.ammo_frac()
	var low := me.uses_ammo() and frac < 0.2
	Art.panel(self, r, BACK)
	draw_rect(Rect2(r.end.x - 3, r.position.y, 3, r.size.y), Art.TEAM[me.team])
	if not me.uses_ammo():
		Art.label(self, r.get_center(), "No ammo needed", 18, Art.MUTED, 1)
	else:
		var num := Art.CREAM if not low else Art.DANGER.lightened(0.15)
		var mid := r.position.y + 38
		if me.wpn.reserve > 0:
			Art.text(self, Vector2(r.position.x + 112, mid), str(me.clip), 58, num, 2, 0, Art.BOLD)
			Art.text(self, Vector2(r.position.x + 122, mid + 7), "/ %d" % me.reserve, 30, Art.MUTED if me.reserve > 0 else Art.DANGER.lightened(0.15))
		else:
			Art.text(self, Vector2(r.get_center().x, mid), str(me.clip), 58, num, 1, 0, Art.BOLD)
		draw_rect(Rect2(r.position.x + 18, r.end.y - 14, 184, 4), Color(1, 1, 1, 0.12))
		draw_rect(Rect2(r.position.x + 18, r.end.y - 14, 184 * frac, 4), num)
	if me.cls == "engineer":
		Art.panel(self, Rect2(r.position.x, r.position.y - 36, r.size.x, 30), BACK)
		Art.label(self, Vector2(r.position.x + 18, r.position.y - 21), "Metal", 15, Art.MUTED)
		Art.text(self, Vector2(r.end.x - 18, r.position.y - 21), str(int(me.metal)), 22, Art.CREAM, 2)
	if low and me.alive and world.winner < 0:
		var s := "Out of ammo. Return to your base" if frac <= 0.0 else "Low ammo. Your base has more"
		Art.text(self, Vector2(size.x * 0.5, size.y - 136), s, 22, Art.GOLD, 1, 5)


func _draw_abilities() -> void:
	var list := me.ability_info()
	var w := 148.0
	var x := size.x * 0.5 - (list.size() * (w + 6) - 6) * 0.5
	for a in list:
		var r := Rect2(x, size.y - 88, w, 68)
		var ready: bool = a.ready >= 1.0 and not a.get("empty", false)
		Art.panel(self, r, BACK)
		if not ready and a.ready > 0.0:
			draw_rect(Rect2(r.position.x, r.end.y - r.size.y * a.ready, w, r.size.y * a.ready), Color(1, 1, 1, 0.06))
		draw_rect(Rect2(r.position.x, r.end.y - 3, w, 3), Color(1, 1, 1, 0.12))
		draw_rect(Rect2(r.position.x, r.end.y - 3, w * (1.0 if ready else clampf(a.ready, 0.0, 1.0)), 3),
			Art.GOLD if a.active else (Art.TEAM_LIGHT[me.team] if ready else Art.MUTED))
		var note: String = a.note
		if a.get("cd", 0.0) > 0.0 and not a.active:
			note = "%.1f" % a.cd if a.cd < 3.0 else "%d s" % ceili(a.cd)
		if a.active and a.key != "" and note.begins_with("x") == false:
			note = "Active"
		if a.key != "":
			var kw := Art.text_width(a.key, 14) + 12
			Art.panel(self, Rect2(r.position.x + 10, r.position.y + 10, kw, 20), Color(Art.CREAM, 0.9 if ready else 0.35), LINE_OFF, 0)
			Art.text(self, Vector2(r.position.x + 10 + kw * 0.5, r.position.y + 20), a.key, 14, Art.INK, 1)
		Art.text(self, Vector2(r.end.x - 10, r.position.y + 20), note, 16, Art.GOLD if a.active else Art.MUTED, 2)
		var fit := mini(20, int(20.0 * (w - 20.0) / Art.text_width(a.label, 20)))
		Art.text(self, Vector2(r.position.x + 10, r.position.y + 47), a.label, fit, Art.CREAM if ready else Art.MUTED)
		x += w + 6


func _draw_banner() -> void:
	if banner_t <= 0.0 or world.winner >= 0 or paused:
		return
	var a := minf(1.0, banner_t * 2.0)
	var mid := Vector2(size.x * 0.5, 104)
	var w := Art.text_width(banner, 24) * 0.5 + 34
	# a dark strip that fades out at both ends
	var dark := Color(Art.PANEL, 0.82 * a)
	var none := Color(Art.PANEL, 0.0)
	draw_rect(Rect2(mid.x - w, 85, w * 2, 38), dark)
	for dir: float in [-1.0, 1.0]:
		draw_polygon(PackedVector2Array([Vector2(mid.x + dir * w, 85), Vector2(mid.x + dir * (w + 90), 85), Vector2(mid.x + dir * (w + 90), 123), Vector2(mid.x + dir * w, 123)]),
			PackedColorArray([dark, none, none, dark]))
	Art.text(self, mid, banner, 24, Color(banner_col, a), 1)


func _button(r: Rect2, title: String, id: String, main := false) -> void:
	var hover := r.has_point(mouse)
	if main:
		Art.panel(self, r, Art.GOLD.lightened(0.15) if hover else Art.GOLD, LINE_OFF, 0)
	else:
		Art.panel(self, r, Color(1, 1, 1, 0.14 if hover else 0.06), Color(1, 1, 1, 0.3 if hover else 0.14))
	Art.label(self, r.get_center(), title, 20, Art.INK if main else Art.CREAM, 1)
	buttons.append({"r": r, "id": id})


func _draw_respawn() -> void:
	var c := Vector2(size.x * 0.5, size.y * 0.5 - 90)
	Art.panel(self, Rect2(c.x - 210, c.y - 74, 420, 184), BACK)
	draw_rect(Rect2(c.x - 210, c.y - 74, 420, 3), Art.DANGER)
	Art.text(self, c + Vector2(0, -44), "Killed by %s" % me.killer_text, 22, Art.MUTED, 1)
	Art.text(self, c + Vector2(0, 0), "Respawn in %d" % ceili(maxf(0.0, me.respawn_t)), 42, Art.CREAM, 1, 0, Art.BOLD)
	_button(Rect2(c.x - 120, c.y + 46, 240, 44), "Change class", "class")


func _draw_pause() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.04, 0.05, 0.62))
	var c := size * 0.5
	Art.panel(self, Rect2(c.x - 200, c.y - 210, 400, 420), Color(Art.PANEL, 0.97))
	draw_rect(Rect2(c.x - 200, c.y - 210, 400, 3), Art.TEAM[me.team])
	Art.text(self, c + Vector2(-160, -164), "PAUSED", 40, Art.CREAM, 0, 0, Art.BOLD)
	_button(Rect2(c.x - 160, c.y - 120, 320, 52), "Continue", "resume", true)
	_button(Rect2(c.x - 160, c.y - 58, 320, 52), "Change class", "class")
	_button(Rect2(c.x - 160, c.y + 4, 320, 52), "Sound: " + ("off" if view.sfx.muted else "on"), "mute")
	_button(Rect2(c.x - 160, c.y + 66, 320, 52), "Leave match", "menu")
	Art.text(self, c + Vector2(0, 166), "WASD  move      Mouse  aim      Esc  pause", 16, Art.MUTED, 1, 0, Art.BODY)


func _draw_result() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.04, 0.05, 0.7))
	var c := size * 0.5
	var won := world.winner == me.team
	Art.panel(self, Rect2(c.x - 480, c.y - 330, 960, 660), Color(Art.PANEL, 0.97))
	draw_rect(Rect2(c.x - 480, c.y - 330, 960, 4), Art.TEAM[world.winner])
	Art.text(self, c + Vector2(-440, -276), "VICTORY" if won else "DEFEAT", 64, Art.CREAM, 0, 0, Art.BOLD)
	Art.text(self, c + Vector2(-438, -230), "%s destroyed the enemy core in %s" % [World.TEAM_NAMES[world.winner], _clock(world.time)], 20, Art.MUTED, 0, 0, Art.BODY)
	var cols := [["Kills", 20], ["Deaths", 110], ["Assists", 200], ["Damage", 300], ["Healing", 400]]
	for col: Array in cols:
		Art.label(self, c + Vector2(col[1], -190), col[0], 14, Art.MUTED, 1)
	var y := -150.0
	for t: int in [me.team, 1 - me.team]:
		for h in world.heroes:
			if h.team != t:
				continue
			Art.panel(self, Rect2(c.x - 440, c.y + y - 25, 880, 50), Color(1, 1, 1, 0.13 if h == me else 0.04), Color(Art.CREAM, 0.5) if h == me else LINE_OFF)
			draw_rect(Rect2(c.x - 440, c.y + y - 25, 4, 50), Art.TEAM[t])
			Art.hero(self, c + Vector2(-406, y), 0.4, 0.66, {"cls": h.cls, "items": h.items, "team": t})
			Art.text(self, c + Vector2(-366, y - 9), h.title + ("  (you)" if h == me else ""), 21, Art.CREAM)
			Art.text(self, c + Vector2(-366, y + 12), "%s, %s" % [h.wpn.name, h.gear.name], 15, Art.MUTED, 0, 0, Art.BODY)
			var vals := [h.kills, h.deaths, h.assists, roundi(h.damage_done), roundi(h.healing_done)]
			for i in vals.size():
				Art.text(self, c + Vector2(cols[i][1], y), str(vals[i]), 24, Art.CREAM if vals[i] > 0 else Color(Art.MUTED, 0.6), 1)
			y += 54
		y += 16
	_button(Rect2(c.x - 440, c.y + 252, 300, 52), "Play again", "again", true)
	_button(Rect2(c.x - 128, c.y + 252, 220, 52), "Menu", "menu")
