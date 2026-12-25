class_name Hud
extends Control
## Information on top of the match: health, ammo, abilities, map, kills, results.

signal action(id: String)

const BACK := Color(0.106, 0.11, 0.118, 0.86)   # background of every panel
const LINE_OFF := Color(0, 0, 0, 0)

var world: World
var me: Hero
var view: GameView
var net: Online = null      # not null: a match with friends
var paused := false
var feed: Array[Dictionary] = []
var banner := ""
var banner_t := 0.0
var banner_col := Art.CREAM
var time := 0.0
var empty_click_t := 0.0
var buttons: Array[Dictionary] = []
var mouse := Vector2.ZERO
var _last_xp := 0.0         # all XP of this match, to show "+50 XP"
var _xp_sum := 0.0
var _xp_t := 0.0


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
	show_banner("Break the towers, then the core. Fight for supply points and camps to get stronger.", Art.CREAM, 6.0)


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
			"point":
				show_banner("%s took the %s supply point" % [World.TEAM_NAMES[e.team], _side_name(e.pos)], Art.TEAM_LIGHT[e.team], 2.5)


func _side_name(pos: Vector2) -> String:
	return "left" if view.vp(pos).x < Arena.SIZE.x * 0.5 else "right"


func _total_xp() -> float:
	var sum := me.xp
	for l in range(1, me.level):
		sum += Levels.need(l)
	return sum


func _process(dt: float) -> void:
	time += dt
	banner_t -= dt
	# XP comes slowly all the time; only bigger parts are worth a number
	var xp := _total_xp()
	_xp_t -= dt
	if xp - _last_xp > 3.0:
		_xp_sum = (_xp_sum if _xp_t > 0.0 else 0.0) + xp - _last_xp
		_xp_t = 1.6
	_last_xp = xp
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
	_draw_pointers()
	_draw_top()
	_draw_minimap()
	_draw_feed()
	_draw_health()
	_draw_ammo()
	_draw_abilities()
	_draw_banner()
	if net != null:
		_draw_net()
	if world.winner < 0 and not paused:
		_draw_offer()
	if world.winner >= 0:
		_draw_result()
	elif paused:
		_draw_pause()
	elif not me.alive:
		_draw_respawn()


## The mouse is on an upgrade card: a click there must not shoot.
func on_card() -> bool:
	for b in buttons:
		if b.id.begins_with("pick:") and b.r.has_point(mouse):
			return true
	return false


func _clock(s: float) -> String:
	return "%d:%02d" % [int(s) / 60, int(s) % 60]


func _draw_top() -> void:
	var cx := size.x * 0.5
	Art.panel(self, Rect2(cx - 62, 14, 124, 56), BACK)
	Art.text(self, Vector2(cx, 34), _clock(world.time), 32, Art.CREAM, 1, 0, Art.BOLD)
	var g := world.goals
	var note := ("Boss " if world.next_is_boss else "Intel ") + _clock(world.boss_timer)
	var note_col := Art.TEAM_LIGHT[2] if world.next_is_boss else Art.GOLD
	if world.boss != null:
		note = "Boss awake"
		note_col = Art.TEAM_LIGHT[2]
	elif g.intel == Goals.Intel.LYING:
		note = "Intel: free"
		note_col = Art.GOLD
	elif g.intel == Goals.Intel.CARRIED:
		note = "Intel: %s" % World.TEAM_NAMES[g.carrier.team]
		note_col = Art.TEAM_LIGHT[g.carrier.team]
	Art.label(self, Vector2(cx, 58), note, 14, note_col, 1)
	# supply points: color = owner, the moving part = somebody is taking it
	for p in g.points:
		var left := view.vp(p.pos).x < Arena.SIZE.x * 0.5
		var r := Rect2(cx - 62 if left else cx + 2, 73, 60, 20)
		Art.panel(self, r, BACK)
		var back := Color(Art.TEAM[p.owner], 0.95) if p.owner >= 0 else Color(1, 1, 1, 0.08)
		draw_rect(r.grow(-2), back)
		if p.part > 0.0:
			draw_rect(Rect2(r.position + Vector2(2, 2), Vector2(56 * p.part, 16)), Art.TEAM_LIGHT[p.taker])
		if p.fight and fmod(time, 0.5) < 0.25:
			draw_rect(r.grow(-1), Art.GOLD, false, 2.0)
		Art.label(self, r.get_center(), "Left" if left else "Right", 13, Art.CREAM if p.part < 0.5 else Art.INK, 1)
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
		if g.has_plans(t):   # this team hits towers harder now
			var box := Rect2(mid - 95, 65, 190, 24)
			Art.panel(self, box, BACK, Color(Art.GOLD, 0.6))
			Art.label(self, box.get_center(), "Tower damage +30%%  %s" % _clock(g.plans[t] - world.time + 0.9), 14, Art.GOLD, 1)


## One small bar per tower: it empties with the tower's health.
func _tower_pip(p: Vector2, alive: bool, part: float, t: int) -> void:
	draw_rect(Rect2(p.x - 10, p.y - 4, 20, 8), Color(1, 1, 1, 0.12))
	if alive:
		draw_rect(Rect2(p.x - 10, p.y - 4, 20 * part, 8), Art.TEAM_LIGHT[t])


const MAP_AT := Vector2(20, 20)
const MAP_SIZE := Vector2(152, 152 * Arena.SIZE.y / Arena.SIZE.x)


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
	var win := get_viewport_rect().size / view.zoom * k
	draw_rect(Rect2(at + view.camera.position * k - win * 0.5, win).intersection(Rect2(at, s)), Color(1, 1, 1, 0.4), false, 1.0)
	for p in world.goals.points:
		var q := at + view.vp(p.pos) * k
		draw_circle(q, 7.5, Art.INK)
		draw_circle(q, 6, Art.TEAM[p.owner] if p.owner >= 0 else Color("77736a"))
		for x: float in [-2.0, 1.0]:
			draw_rect(Rect2(q.x + x, q.y - 2.5, 1.6, 5), Art.CREAM)
	for c in world.goals.camps:   # full = robots are there, empty ring = they come back later
		var q := at + view.vp(c.pos) * k
		draw_circle(q, 4.4, Art.INK)
		if c.guards.is_empty():
			draw_arc(q, 3.0, 0, TAU, 16, Color("c98f45", 0.6), 1.0, true)
		else:
			draw_circle(q, 3.2, Color("d99b4a"))
	for u in world.units:
		if u.kind == Unit.Kind.MINION and u.team == World.NEUTRAL:
			continue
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
	if world.goals.intel != Goals.Intel.NONE:
		var q := at + view.vp(world.goals.intel_pos) * k
		var big := 1.0 + 0.2 * sin(time * 6.0)
		draw_rect(Rect2(q - Vector2(6, 5) * big, Vector2(12, 10) * big), Art.INK)
		draw_rect(Rect2(q - Vector2(4.5, 3.5) * big, Vector2(9, 7) * big), Art.GOLD)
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
	_draw_level(Rect2(20, size.y - 106, 62, 86))
	var box := Rect2(84, size.y - 106, 356, 86)
	Art.panel(self, box, BACK)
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
	Art.label(self, box.position + Vector2(238, 24), me.def.name, 20, Art.CREAM)
	Art.text(self, box.position + Vector2(238, 46), me.wpn.name, 16, Art.MUTED, 0, 0, Art.BODY)
	Art.text(self, box.position + Vector2(238, 65), me.gear.name, 16, Art.MUTED, 0, 0, Art.BODY)


func _draw_level(r: Rect2) -> void:
	Art.panel(self, r, BACK)
	draw_rect(Rect2(r.position, Vector2(3, r.size.y)), Art.TEAM[me.team])
	Art.label(self, r.position + Vector2(32, 17), "Level", 12, Art.MUTED, 1)
	Art.text(self, r.position + Vector2(32, 46), str(me.level), 44, Art.CREAM, 1, 0, Art.BOLD)
	# the bar under both panels is the way to the next level
	var part := me.xp / Levels.need(me.level) if me.level < Levels.MAX else 1.0
	var bar := Rect2(r.position.x, r.end.y + 3, 420, 6)
	draw_rect(bar, BACK)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * part, 6)), Art.GOLD if me.level < Levels.MAX else Art.GOLD.darkened(0.3))
	if _xp_t > 0.0:
		Art.text(self, r.position + Vector2(32, 73), "+%d XP" % roundi(_xp_sum), 16, Color(Art.GOLD, minf(1.0, _xp_t * 2.0)), 1)
	else:
		Art.text(self, r.position + Vector2(32, 73), "max" if me.level >= Levels.MAX else "%d%%" % int(part * 100), 14, Art.MUTED, 1)


## Two cards when an upgrade waits. Keys 1 and 2, or a click.
func _draw_offer() -> void:
	var list := Levels.offer(me)
	if list.is_empty():
		return
	var y := size.y - 206
	var glow := 0.65 + 0.35 * sin(time * 5.0)
	Art.label(self, Vector2(22, y - 14), "Choose an upgrade: press 1 or 2", 15, Art.GOLD.lerp(Art.CREAM, glow * 0.5), 0, 4)
	for i in 2:
		var r := Rect2(20 + i * 254, y, 248, 84)
		var hot := r.has_point(mouse)
		Art.panel(self, r, Color(Art.PANEL, 0.95).lightened(0.10 if hot else 0.0), Color(Art.GOLD, 1.0 if hot else 0.35 + 0.35 * glow), 2 if hot else 1)
		Art.panel(self, Rect2(r.position.x + 10, r.position.y + 10, 22, 22), Art.GOLD, LINE_OFF, 0)
		Art.text(self, r.position + Vector2(21, 21), str(i + 1), 17, Art.INK, 1)
		Art.text(self, r.position + Vector2(42, 21), list[i][0], 21, Art.CREAM)
		draw_multiline_string(Art.BODY, r.position + Vector2(12, 52), list[i][1], HORIZONTAL_ALIGNMENT_LEFT, 226, 16, 2, Art.MUTED.lightened(0.2))
		buttons.append({"r": r, "id": "pick:%d" % (i + 1)})


## Arrow at the edge of the screen: where the briefcase is, or the way home with it.
func _draw_pointers() -> void:
	var g := world.goals
	if g.intel == Goals.Intel.NONE or world.winner >= 0:
		return
	var goal := Arena.spawn_pos(me.team) if me.intel else g.intel_pos
	var title := "Your base" if me.intel else "Intel"
	var p: Vector2 = view.get_canvas_transform() * view.vp(goal)
	var area := Rect2(Vector2(70, 150), size - Vector2(140, 330))
	if area.grow(30).has_point(p):
		return
	var mid := area.get_center()
	var d := p - mid
	var k := minf(area.size.x * 0.5 / maxf(absf(d.x), 0.01), area.size.y * 0.5 / maxf(absf(d.y), 0.01))
	var at := mid + d * k
	var way := d.normalized()
	var col := Art.GOLD if g.carrier == null or g.carrier.team == me.team else Art.TEAM_LIGHT[g.carrier.team]
	var tip := at + way * (28.0 + 3.0 * sin(time * 6.0))
	draw_circle(at, 21, BACK)
	draw_arc(at, 21, 0, TAU, 40, Color(col, 0.8), 1.6, true)
	draw_colored_polygon(PackedVector2Array([tip + way * 9.0, tip + way.orthogonal() * 7.0, tip - way.orthogonal() * 7.0]), col)
	Art.intel(self, at, 0.0, 0.75)
	Art.label(self, at + Vector2(0, 33 if way.y < 0.3 else -33), title, 13, col, 1, 4)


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


## The connection to the friends.
func _draw_net() -> void:
	var bad := net.in_trouble()
	Art.text(self, MAP_AT + Vector2(-5, MAP_SIZE.y + 20), net.note(), 16, Art.GOLD if bad else Art.CREAM.darkened(0.15), 0, 4, Art.BODY)
	if bad and world.winner < 0:
		Art.text(self, Vector2(size.x * 0.5, 150), "No answer from the host. Please wait…", 24, Art.GOLD, 1, 5)


func _draw_banner() -> void:
	if banner_t <= 0.0 or world.winner >= 0 or paused:
		return
	var a := minf(1.0, banner_t * 2.0)
	var mid := Vector2(size.x * 0.5, 122)
	var w := Art.text_width(banner, 24) * 0.5 + 34
	# a dark strip that fades out at both ends
	var dark := Color(Art.PANEL, 0.82 * a)
	var none := Color(Art.PANEL, 0.0)
	draw_rect(Rect2(mid.x - w, 103, w * 2, 38), dark)
	for dir: float in [-1.0, 1.0]:
		draw_polygon(PackedVector2Array([Vector2(mid.x + dir * w, 103), Vector2(mid.x + dir * (w + 90), 103), Vector2(mid.x + dir * (w + 90), 141), Vector2(mid.x + dir * w, 141)]),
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
	c.x -= 170
	_draw_upgrades(Rect2(c.x + 206, c.y - 210, 340, 420))
	Art.panel(self, Rect2(c.x - 200, c.y - 210, 400, 420), Color(Art.PANEL, 0.97))
	draw_rect(Rect2(c.x - 200, c.y - 210, 400, 3), Art.TEAM[me.team])
	Art.text(self, c + Vector2(-160, -164), "PAUSED" if net == null else "MENU", 40, Art.CREAM, 0, 0, Art.BOLD)
	_button(Rect2(c.x - 160, c.y - 120, 320, 52), "Continue", "resume", true)
	_button(Rect2(c.x - 160, c.y - 58, 320, 52), "Change class", "class")
	_button(Rect2(c.x - 160, c.y + 4, 320, 52), "Sound: " + ("off" if view.sfx.muted else "on"), "mute")
	if net == null:
		_button(Rect2(c.x - 160, c.y + 66, 320, 52), "Leave match", "menu")
		Art.text(self, c + Vector2(0, 166), _keys_help(), 16, Art.MUTED, 1, 0, Art.BODY)
		return
	_button(Rect2(c.x - 160, c.y + 66, 154, 52), "Copy code", "code")
	_button(Rect2(c.x + 6, c.y + 66, 154, 52), "Leave", "menu")
	Art.text(self, c + Vector2(0, 150), "The match goes on while this menu is open.", 17, Art.CREAM, 1, 0, Art.BODY)
	Art.text(self, c + Vector2(0, 176), "It ends for everybody if you leave." if net.role == "host" else "If you leave, a bot plays your hero.", 17, Art.MUTED, 1, 0, Art.BODY)


func _keys_help() -> String:
	return "WASD  move     Mouse  aim     1 / 2  upgrade     Esc  pause"


func _pick_help() -> String:
	return "Ready: press 1 or 2 in the match"


## The list in the pause menu: chosen upgrades and when the next one comes.
func _draw_upgrades(r: Rect2) -> void:
	Art.panel(self, r, Color(Art.PANEL, 0.97))
	draw_rect(Rect2(r.position, Vector2(r.size.x, 3)), Art.GOLD)
	Art.text(self, r.position + Vector2(24, 46), "LEVEL %d" % me.level, 40, Art.CREAM, 0, 0, Art.BOLD)
	var next := "Highest level" if me.level >= Levels.MAX else "%d of %d XP" % [int(me.xp), int(Levels.need(me.level))]
	Art.text(self, r.position + Vector2(r.size.x - 24, 50), next, 18, Art.MUTED, 2, 0, Art.BODY)
	var gain := me.level - 1
	Art.text(self, r.position + Vector2(24, 82), "+%.0f%% health, +%.0f%% damage and healing" % [gain * Levels.HEALTH * 100, gain * Levels.POWER * 100], 17, Art.MUTED, 0, 0, Art.BODY)
	for i in Levels.STEPS.size():
		var box := Rect2(r.position + Vector2(20, 110 + i * 98), Vector2(r.size.x - 40, 88))
		var done := i < me.picks.size()
		Art.panel(self, box, Color(1, 1, 1, 0.07 if done else 0.025), Color(Art.GOLD, 0.45) if done else Art.LINE)
		if done:
			var u: Array = Levels.UPGRADES[me.cls][i][me.picks[i]]
			Art.text(self, box.position + Vector2(14, 22), u[0], 21, Art.CREAM)
			draw_multiline_string(Art.BODY, box.position + Vector2(14, 50), u[1], HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 28, 16, 2, Art.MUTED.lightened(0.15))
		else:
			var ready := me.level >= Levels.STEPS[i]
			Art.label(self, box.get_center(), _pick_help() if ready else "Upgrade at level %d" % Levels.STEPS[i], 16, Art.GOLD if ready else Art.MUTED, 1)


func _draw_result() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.04, 0.05, 0.7))
	var c := size * 0.5
	var won := world.winner == me.team
	Art.panel(self, Rect2(c.x - 480, c.y - 330, 960, 660), Color(Art.PANEL, 0.97))
	draw_rect(Rect2(c.x - 480, c.y - 330, 960, 4), Art.TEAM[world.winner])
	Art.text(self, c + Vector2(-440, -276), "VICTORY" if won else "DEFEAT", 64, Art.CREAM, 0, 0, Art.BOLD)
	Art.text(self, c + Vector2(-438, -230), "%s destroyed the enemy core in %s" % [World.TEAM_NAMES[world.winner], _clock(world.time)], 20, Art.MUTED, 0, 0, Art.BODY)
	var cols := [["Level", -70], ["Kills", 20], ["Deaths", 110], ["Assists", 200], ["Damage", 300], ["Healing", 400]]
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
			Art.text(self, c + Vector2(-366, y + 12), ("" if h.nick == "" else h.def.name + ":  ") + "%s, %s" % [h.wpn.name, h.gear.name], 15, Art.MUTED, 0, 0, Art.BODY)
			var vals := [h.level, h.kills, h.deaths, h.assists, roundi(h.damage_done), roundi(h.healing_done)]
			for i in vals.size():
				Art.text(self, c + Vector2(cols[i][1], y), str(vals[i]), 24, Art.CREAM if vals[i] > 0 else Color(Art.MUTED, 0.6), 1)
			y += 54
		y += 16
	if net != null and net.role == "guest":
		_button(Rect2(c.x - 440, c.y + 252, 220, 52), "Leave", "menu")
		Art.text(self, c + Vector2(-192, 278), "The host can start the next match.", 20, Art.MUTED, 0, 0, Art.BODY)
		return
	_button(Rect2(c.x - 440, c.y + 252, 300, 52), "Play again", "again", true)
	if net != null:
		_button(Rect2(c.x - 128, c.y + 252, 220, 52), "Back to the room", "room")
		return
	_button(Rect2(c.x - 128, c.y + 252, 220, 52), "Menu", "menu")
