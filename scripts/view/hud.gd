class_name Hud
extends Control
## Information on top of the match: health, ammo, abilities, map, kills, results.

signal action(id: String)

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
	var base := Control.new()
	base.show_behind_parent = true
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base.draw.connect(_draw_minimap_base.bind(base))
	add_child(base)
	show_banner("Break the towers, then the core. Ammo is only in your base!", Art.CREAM, 6.0)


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
	Art.panel(self, Rect2(cx - 255, 12, 510, 62), Color(Art.INK, 0.82))
	Art.text(self, Vector2(cx, 34), _clock(world.time), 30, Art.CREAM, 1)
	var note := "Boss in " + _clock(world.boss_timer) if world.boss == null else "BOSS AWAKE"
	Art.text(self, Vector2(cx, 60), note, 16, Art.TEAM_LIGHT[2], 1)
	for side in 2:
		var t := me.team if side == 0 else 1 - me.team
		var dir := -1.0 if side == 0 else 1.0
		Art.panel(self, Rect2(cx + dir * 150 - 95, 18, 190, 50), Art.TEAM[t], Art.INK, 0, 6)
		Art.text(self, Vector2(cx + dir * 215, 43), str(world.kills[t]), 34, Art.CREAM, 1)
		for w in world.towers:
			if w.team != t:
				continue
			var p := Vector2(cx + dir * (92 + w.tier * 0 + (1 - w.tier) * 38) + (-9 if w.lane == 0 else 9), 33)
			ellipse_dot(p, w.alive, w.hp_frac())
		var core := world.cores[t]
		draw_rect(Rect2(cx + dir * 111 - 34, 49, 68, 9), Art.INK)
		draw_rect(Rect2(cx + dir * 111 - 32, 51, 64 * core.hp_frac(), 5), Art.CREAM)


func ellipse_dot(p: Vector2, alive: bool, part: float) -> void:
	draw_circle(p, 8, Art.INK)
	if alive:
		draw_circle(p, 6, Art.CREAM if part > 0.5 else Art.GOLD)


const MAP_AT := Vector2(20, 20)
const MAP_SIZE := Vector2(152, 266)


## Walls, water and bushes never change, so this part is drawn only once.
func _draw_minimap_base(ci: Control) -> void:
	var at := MAP_AT
	var s := MAP_SIZE
	var k := s.x / Arena.SIZE.x
	Art.panel(ci, Rect2(at - Vector2(5, 5), s + Vector2(10, 10)), Color(Art.INK, 0.9))
	var half := Vector2(s.x, s.y * 0.5)
	ci.draw_rect(Rect2(at, half), Art.TEAM_DARK[1 - me.team].lerp(Color.GRAY, 0.35))
	ci.draw_rect(Rect2(at + Vector2(0, half.y), half), Art.TEAM_DARK[me.team].lerp(Color.GRAY, 0.35))
	for x in Arena.LANE_X:
		ci.draw_rect(Rect2(at.x + (x - 200) * k, at.y, 400 * k, s.y), Color(1, 1, 1, 0.10))
	for r in Arena.ROWS:
		for c in Arena.COLS:
			var t := world.arena.tile(c, r)
			if t == Arena.GROUND:
				continue
			var col: Color = {Arena.WALL: Color(Art.INK, 0.75), Arena.WATER: Color("3f8f9e"), Arena.BUSH: Color("4f8f3d")}[t]
			ci.draw_rect(Rect2(at + Vector2(c, r) * 80.0 * k, Vector2(80, 80) * k), col)


func _draw_minimap() -> void:
	var at := MAP_AT
	var s := MAP_SIZE
	var k := s.x / Arena.SIZE.x
	for u in world.units:
		if not u.alive or (u.team != me.team and not u.seen[me.team] and not u.is_structure()):
			continue
		var p := at + view.vp(u.pos) * k
		match u.kind:
			Unit.Kind.MINION:
				draw_circle(p, 1.8, Art.TEAM_LIGHT[u.team])
			Unit.Kind.TOWER:
				draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), Art.INK)
				draw_rect(Rect2(p - Vector2(3.5, 3.5), Vector2(7, 7)), Art.TEAM_LIGHT[u.team])
			Unit.Kind.CORE:
				draw_circle(p, 8, Art.INK)
				draw_circle(p, 6, Art.TEAM_LIGHT[u.team])
			Unit.Kind.BOSS:
				draw_circle(p, 8, Art.INK)
				draw_circle(p, 6, Art.TEAM_LIGHT[2])
			Unit.Kind.SENTRY, Unit.Kind.DISPENSER, Unit.Kind.TELEPORTER:
				draw_rect(Rect2(p - Vector2(2.5, 2.5), Vector2(5, 5)), Art.TEAM_LIGHT[u.team])
	for h in world.heroes:
		if not h.alive or (h.team != me.team and not h.seen[me.team]):
			continue
		var p := at + view.vp(h.pos) * k
		draw_circle(p, 6.5 if h == me else 5.5, Art.INK)
		draw_circle(p, 5 if h == me else 4, Color("8fe36b") if h == me else (Art.TEAM_LIGHT[me.team] if view.looks_friendly(h) else Art.TEAM_LIGHT[h.team].lightened(0.2)))
	var win := get_viewport_rect().size / GameView.ZOOM * k
	draw_rect(Rect2(at + view.camera.position * k - win * 0.5, win).intersection(Rect2(at, s)), Color(1, 1, 1, 0.6), false, 1.5)


const WEAPON_NAMES := {"backstab": "Backstab", "knife": "Knife", "burn": "Fire", "tower": "Tower", "robot": "Robot",
	"boss": "Boss", "sentry": "Sentry", "fists": "Fists", "base": "Base guns", "grenade": "Grenade", "jetpack": "Landing"}


func _draw_feed() -> void:
	var y := 30.0
	for f in feed:
		var e: Dictionary = f.e
		var how: String = WEAPON_NAMES.get(e.weapon, Defs.ITEMS.get(e.weapon, {"name": e.weapon}).name)
		var a := minf(1.0, f.t)
		var w1 := Art.text_width(e.killer, 19)
		var w2 := Art.text_width(how, 15)
		var w3 := Art.text_width(e.victim, 19)
		var w := w1 + w2 + w3 + 52
		var x := size.x - 20 - w
		var mine: bool = e.get("killer_id", -1) == me.id or e.get("victim_id", -1) == me.id
		Art.panel(self, Rect2(x, y - 15, w, 30), Color(Art.CREAM if mine else Art.INK, 0.9 * a), Color(Art.INK, a), 2, 5)
		Art.text(self, Vector2(x + 12, y), e.killer, 19, Color(Art.TEAM[e.killer_team] if mine else Art.TEAM_LIGHT[e.killer_team], a))
		Art.text(self, Vector2(x + 26 + w1, y), how, 15, Color(Art.INK if mine else Art.CREAM, a * 0.8))
		Art.text(self, Vector2(x + 40 + w1 + w2, y), e.victim, 19, Color(Art.TEAM[e.victim_team] if mine else Art.TEAM_LIGHT[e.victim_team], a))
		y += 35


func _draw_health() -> void:
	var at := Vector2(88, size.y - 82)
	var part := clampf(me.hp_frac(), 0.0, 1.0)
	var low := part < 0.35 and me.alive
	var arm := 24.0
	var big := 56.0
	var ink := 6.0
	for grow: float in [ink, 0.0]:
		var c := Art.INK if grow > 0.0 else Color("55433d")
		draw_rect(Rect2(at.x - arm - grow, at.y - big - grow, (arm + grow) * 2, (big + grow) * 2), c)
		draw_rect(Rect2(at.x - big - grow, at.y - arm - grow, (big + grow) * 2, (arm + grow) * 2), c)
	var col := Art.CREAM if not low else (Color("ff5b45") if fmod(time, 0.5) < 0.25 else Color("c8423a"))
	var y0 := at.y + big - big * 2.0 * part
	draw_rect(Rect2(at.x - arm, y0, arm * 2, at.y + big - y0), col)
	var top := maxf(y0, at.y - arm)
	if top < at.y + arm:
		draw_rect(Rect2(at.x - big, top, big * 2, at.y + arm - top), col)
	if me.hp_frac() > 1.0:
		Art.ring(self, at, 74, Color(1, 1, 1, 0.6), 4.0)
	Art.text(self, at, str(ceili(me.hp)), 38, Color("55332a") if part > 0.45 else Art.CREAM, 1, 0 if part > 0.45 else 6)
	Art.text(self, at + Vector2(86, -16), me.title, 28, Art.CREAM, 0, 8)
	Art.text(self, at + Vector2(86, 14), "%s  +  %s" % [me.wpn.name, me.gear.name], 17, Art.TEAM_LIGHT[me.team], 0, 6)


func _draw_ammo() -> void:
	var r := Rect2(size.x - 262, size.y - 122, 240, 98)
	var frac := me.ammo_frac()
	var low := me.uses_ammo() and frac < 0.2
	Art.panel(self, r, Color(Art.INK, 0.85), Art.GOLD if low and fmod(time, 0.6) < 0.3 else Art.INK, 4)
	var c := r.get_center()
	if not me.uses_ammo():
		Art.text(self, c + Vector2(0, -12), "NO AMMO NEEDED", 24, Art.CREAM, 1)
	elif me.wpn.reserve > 0:
		Art.text(self, Vector2(c.x + 12, c.y - 14), str(me.clip), 56, Art.CREAM, 2)
		Art.text(self, Vector2(c.x + 24, c.y - 6), str(me.reserve), 32, Color("ff7a63") if me.reserve == 0 else Art.GOLD)
	else:
		Art.text(self, c + Vector2(0, -14), str(me.clip), 56, Art.CREAM if not low else Color("ff7a63"), 1)
	if me.uses_ammo():
		draw_rect(Rect2(r.position.x + 18, r.end.y - 24, 204, 10), Color("55433d"))
		draw_rect(Rect2(r.position.x + 18, r.end.y - 24, 204 * frac, 10), Art.GOLD if not low else Color("ff5b45"))
	if me.cls == "engineer":
		Art.panel(self, Rect2(r.position.x, r.position.y - 42, 240, 36), Color(Art.INK, 0.85))
		Art.text(self, Vector2(c.x, r.position.y - 24), "METAL  %d" % int(me.metal), 22, Art.STEEL.lightened(0.4), 1)
	if low and me.alive and world.winner < 0:
		var s := "OUT OF AMMO: go back to your base" if frac <= 0.0 else "Low ammo: your base has more"
		Art.text(self, Vector2(size.x * 0.5, size.y - 158), s, 24, Art.GOLD, 1, 8)


func _draw_abilities() -> void:
	var list := me.ability_info()
	var w := 148.0
	var x := size.x * 0.5 - list.size() * (w + 10) * 0.5
	for a in list:
		var r := Rect2(x, size.y - 104, w, 80)
		var ready: bool = a.ready >= 1.0 and not a.get("empty", false)
		Art.panel(self, r, Color(Art.TEAM_DARK[me.team] if ready else Color("3a302c"), 0.92), Art.GOLD if a.active else Art.INK, 4)
		if not ready and a.ready > 0.0:
			draw_rect(Rect2(r.position + Vector2(5, 70 - 65 * a.ready + 4), Vector2(w - 10, 65 * a.ready)), Color(Art.TEAM[me.team], 0.35))
		var fit := mini(19, int(19.0 * (w - 18.0) / Art.text_width(a.label, 19)))
		Art.text(self, r.position + Vector2(w * 0.5, 32), a.label, fit, Art.CREAM if ready else Color("a5968a"), 1)
		var note: String = a.note
		if a.get("cd", 0.0) > 0.0 and not a.active:
			note = "%.1f" % a.cd if a.cd < 3.0 else "%d s" % ceili(a.cd)
		if a.active and a.key != "" and note.begins_with("x") == false:
			note = "ON"
		Art.text(self, r.position + Vector2(w * 0.5, 58), note, 17, Art.GOLD if ready or a.active else Color("a5968a"), 1)
		if a.key != "":
			var kw := Art.text_width(a.key, 16) + 18
			Art.panel(self, Rect2(r.position.x + w * 0.5 - kw * 0.5, r.position.y - 14, kw, 26), Art.CREAM, Art.INK, 3, 5)
			Art.text(self, Vector2(r.position.x + w * 0.5, r.position.y - 1), a.key, 16, Art.INK, 1)
		x += w + 10


func _draw_banner() -> void:
	if banner_t <= 0.0 or world.winner >= 0 or paused:
		return
	var a := minf(1.0, banner_t * 2.0)
	var w := Art.text_width(banner, 30) + 60
	Art.panel(self, Rect2(size.x * 0.5 - w * 0.5, 92, w, 50), Color(Art.INK, 0.8 * a), Color(banner_col, a), 3)
	Art.text(self, Vector2(size.x * 0.5, 117), banner, 30, Color(banner_col, a), 1)


func _button(r: Rect2, label: String, id: String, main := false) -> void:
	var hover := r.has_point(mouse)
	var c := Art.GOLD if main else Art.CREAM.darkened(0.1)
	Art.panel(self, r, c.lightened(0.25) if hover else c, Art.INK, 4)
	Art.text(self, r.get_center(), label, 24, Art.INK, 1)
	buttons.append({"r": r, "id": id})


func _draw_respawn() -> void:
	var c := Vector2(size.x * 0.5, size.y * 0.5 - 90)
	Art.panel(self, Rect2(c.x - 270, c.y - 74, 540, 176), Color(Art.INK, 0.86))
	Art.text(self, c + Vector2(0, -46), "%s killed you" % me.killer_text, 26, Art.CREAM, 1)
	Art.text(self, c + Vector2(0, -4), "Back in %d" % ceili(maxf(0.0, me.respawn_t)), 44, Art.GOLD, 1)
	_button(Rect2(c.x - 140, c.y + 40, 280, 46), "Change class", "class")


func _draw_pause() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	var c := size * 0.5
	Art.panel(self, Rect2(c.x - 230, c.y - 220, 460, 440), Art.TEAM_DARK[me.team], Art.INK, 5, 12)
	Art.text(self, c + Vector2(0, -172), "Paused", 46, Art.CREAM, 1)
	_button(Rect2(c.x - 160, c.y - 122, 320, 56), "Continue", "resume", true)
	_button(Rect2(c.x - 160, c.y - 54, 320, 56), "Change class", "class")
	_button(Rect2(c.x - 160, c.y + 14, 320, 56), "Sound: " + ("off" if view.sfx.muted else "on"), "mute")
	_button(Rect2(c.x - 160, c.y + 82, 320, 56), "Leave match", "menu")
	Art.text(self, c + Vector2(0, 178), "WASD move   Mouse aim   Esc pause", 18, Art.CREAM, 1)


func _draw_result() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.6))
	var c := size * 0.5
	var won := world.winner == me.team
	Art.panel(self, Rect2(c.x - 480, c.y - 330, 960, 660), Color("3a2c27"), Art.INK, 6, 14)
	Art.text(self, c + Vector2(0, -278), "VICTORY!" if won else "DEFEAT", 70, Art.GOLD if won else Art.TEAM_LIGHT[1 - me.team], 1, 12)
	Art.text(self, c + Vector2(0, -226), "%s destroyed the enemy core in %s" % [World.TEAM_NAMES[world.winner], _clock(world.time)], 22, Art.CREAM, 1)
	var cols := [["Kills", 80], ["Deaths", 170], ["Assists", 260], ["Damage", 360]]
	for col: Array in cols:
		Art.text(self, c + Vector2(col[1] - 60, -184), col[0], 18, Art.CREAM.darkened(0.2), 1)
	Art.text(self, c + Vector2(396, -184), "Healing", 18, Art.CREAM.darkened(0.2), 1)
	var y := -142.0
	for t: int in [me.team, 1 - me.team]:
		for h in world.heroes:
			if h.team != t:
				continue
			Art.panel(self, Rect2(c.x - 455, c.y + y - 24, 910, 50), Art.TEAM[t] if h != me else Art.TEAM[t].lightened(0.2), Art.CREAM if h == me else Art.INK, 3)
			Art.hero(self, c + Vector2(-425, y), 0.4, 0.62, {"cls": h.cls, "items": h.items, "team": t})
			Art.text(self, c + Vector2(-388, y - 9), h.title + ("  (you)" if h == me else ""), 21, Art.CREAM)
			Art.text(self, c + Vector2(-388, y + 12), "%s + %s" % [h.wpn.name, h.gear.name], 14, Color(Art.CREAM, 0.8))
			var vals := [h.kills, h.deaths, h.assists, roundi(h.damage_done)]
			for i in 4:
				Art.text(self, c + Vector2(cols[i][1] - 60, y), str(vals[i]), 24, Art.CREAM, 1)
			Art.text(self, c + Vector2(396, y), str(roundi(h.healing_done)), 24, Art.CREAM, 1)
			y += 57
		y += 12
	_button(Rect2(c.x - 290, c.y + 250, 280, 58), "Play again", "again", true)
	_button(Rect2(c.x + 10, c.y + 250, 280, 58), "Menu", "menu")
