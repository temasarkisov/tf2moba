class_name GameView
extends Node2D
## Draws the match. Everything is drawn in "view space": the player's own base is always at
## the bottom, so a BLU player sees the map turned by 180 degrees and also plays bottom -> top.

const ZOOM := 0.95
const WALL_H := 28.0
const FRIEND := Color("8aa86a")

enum { SMOKE, HOT, SPARK, CHIP }   # kinds of particles


class Layer extends Node2D:
	var painter: Callable
	func _draw() -> void:
		painter.call(self)


var world: World
var me: Hero
var team := 0
var sfx: Sfx
var frozen := false
var time := 0.0
var aim_world := Vector2.ZERO
var mouse_screen := Vector2(800, 300)

var camera := Camera2D.new()
var shake := 0.0
var watching: Hero = null
var _nodes := {}            # unit id -> Layer
var _rigs := {}             # unit id -> Rig, how the body moves
var _units := {}            # unit id -> Unit, also right after its death
var _spin := {}
var _gone := {}             # unit id -> seconds since it was last seen
var _bodies: Array[Dictionary] = []  # fallen heroes and broken robots
var _bush_nodes: Array[Layer] = []
var _floor_fx: Layer
var _shots: Layer
var _fx: Layer
var _bars: Layer
var _glow: Layer
var _bits: Array[Dictionary] = []    # particles
var _marks: Array[Dictionary] = []   # rings, arcs, tracers
var _texts: Array[Dictionary] = []
var _scorch: Array[Dictionary] = []  # black spots after explosions
var _numbers := {}          # unit id -> open damage number


func setup(w: World, player: Hero, sounds: Sfx) -> void:
	world = w
	me = player
	team = player.team
	sfx = sounds
	watching = me
	_layer(_draw_ground, 0)
	_layer(_draw_paint, 0)
	_layer(_draw_camp_floors, 0)
	_floor_fx = _layer(_draw_floor_fx, 1)
	# walls are cut into parts, so the engine can skip the parts outside the screen
	var grit := Ground.material(Ground.GRIT_CODE)
	_layer(_draw_edge, 4).material = grit
	for r in range(0, Arena.ROWS, 7):
		for c in range(0, Arena.COLS, 10):
			_layer(_draw_walls.bind(Rect2i(c, r, 10, 7).intersection(Rect2i(0, 0, Arena.COLS, Arena.ROWS))), 4).material = grit
	_layer(_draw_roof_things, 4).material = grit
	_shots = _layer(_draw_shots, 6)
	for id in w.arena.bush_count:
		var b := _layer(_draw_bush.bind(id), 7)
		_bush_nodes.append(b)
	_fx = _layer(_draw_fx, 8)
	_glow = _layer(_draw_glow, 8)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_bars = _layer(_draw_bars, 9)
	camera.zoom = Vector2(ZOOM, ZOOM)
	camera.position = vp(me.pos)
	add_child(camera)
	camera.make_current()


func _layer(painter: Callable, z: int) -> Layer:
	var l := Layer.new()
	l.painter = painter
	l.z_index = z
	add_child(l)
	return l


# --- view space -------------------------------------------------------------

## The mouse in view space. main.gd fills in mouse_screen from input events.
func mouse_view() -> Vector2:
	return get_canvas_transform().affine_inverse() * mouse_screen

func vp(p: Vector2) -> Vector2:
	return p if team == 0 else Arena.SIZE - p


## The same for a direction or speed.
func vv(v: Vector2) -> Vector2:
	return v if team == 0 else -v


func va(a: float) -> float:
	return a if team == 0 else a + PI


## Position between the last two simulation steps, for smooth motion on fast screens.
func smooth(u: Unit) -> Vector2:
	return vp(u.pos if frozen else u.prev_pos.lerp(u.pos, Engine.get_physics_interpolation_fraction()) + u.off)


func can_see(u: Unit) -> bool:
	return u.team == team or u.team == World.NEUTRAL or not u.hidden[team]


## An enemy Spy in disguise looks like one of our own heroes.
func looks_friendly(h: Hero) -> bool:
	return h.team != team and h.disguise != ""


# --- every frame ------------------------------------------------------------

func _process(dt: float) -> void:
	time += dt
	aim_world = vp(mouse_view())
	_move_camera(dt)
	_sync_units(dt)
	_step_bodies(dt)
	_step_fx(dt)
	for i in _bush_nodes.size():
		var inside := me.alive and me.bush == i
		_bush_nodes[i].modulate.a = move_toward(_bush_nodes[i].modulate.a, 0.5 if inside else 1.0, dt * 4.0)
	_floor_fx.queue_redraw()
	_shots.queue_redraw()
	_fx.queue_redraw()
	_glow.queue_redraw()
	_bars.queue_redraw()


func _move_camera(dt: float) -> void:
	if me.alive:
		watching = me
	elif watching == me or not watching.alive:
		for h in world.heroes:
			if h.team == team and h.alive:
				watching = h
	var goal := smooth(watching)
	if me.alive:
		var lead := 0.5 if me.scoped or (me.charge > 0.0 and me.cls == "sniper") else 0.16
		goal += (mouse_view() - goal).limit_length(1300.0) * lead
	var half := get_viewport_rect().size / ZOOM * 0.5
	goal.x = clampf(goal.x, minf(half.x - 80.0, Arena.SIZE.x * 0.5), maxf(Arena.SIZE.x - half.x + 80.0, Arena.SIZE.x * 0.5))
	goal.y = clampf(goal.y, half.y - 100.0, Arena.SIZE.y - half.y + 130.0)
	var far := camera.position.distance_to(goal) > 1500.0
	camera.position = goal if far else camera.position.lerp(goal, 1.0 - exp(-9.0 * dt))
	shake = maxf(0.0, shake - dt * 26.0)
	camera.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * shake


func _sync_units(dt: float) -> void:
	var screen := Rect2(camera.position - get_viewport_rect().size / ZOOM * 0.5, get_viewport_rect().size / ZOOM).grow(180.0)
	var alive := {}
	for u in world.units:
		if not u.alive or not can_see(u):
			continue
		alive[u.id] = true
		var n: Layer = _nodes.get(u.id)
		if n != null and _units[u.id] != u:   # online: it was hidden for a moment and is a new object now
			n.queue_free()
			n = null
		if n == null:
			n = _layer(_draw_unit.bind(u), 3)
			_nodes[u.id] = n
			_units[u.id] = u
			_rigs[u.id] = _new_rig(u)
		n.position = smooth(u)
		n.z_index = 5 if u.air_t > 0.0 else 3
		n.modulate.a = 1.0
		if u.team == team and (u.bush >= 0 and u.reveal_t <= 0.0):
			n.modulate.a = 0.75
		if u is Hero:
			if u.cloak_t > 0.0: n.modulate.a = 0.35
			_spin[u.id] = _spin.get(u.id, 0.0) + u.spin * dt * 26.0
		n.visible = screen.has_point(n.position)
		if n.visible:
			if not frozen:
				_move_rig(_rigs[u.id], u, n.position, dt)
			n.queue_redraw()
		else:
			_rigs[u.id].forget()
	for id: int in _nodes.keys():
		if alive.has(id):
			_gone.erase(id)
			continue
		# keep it for a moment: the message about its death may come later
		_nodes[id].visible = false
		_rigs[id].forget()
		_gone[id] = _gone.get(id, 0.0) + dt
		if _gone[id] > 0.4:
			_nodes[id].queue_free()
			for d: Dictionary in [_nodes, _rigs, _units, _gone]:
				d.erase(id)


func _new_rig(u: Unit) -> Rig:
	var r := Rig.new(u.id)
	r.health = u.hp_frac()
	match u.kind:
		Unit.Kind.HERO: r.step_rate *= 0.95
		Unit.Kind.MINION:
			r.heavy = u.sub in ["giant", "brute"]
			r.step_rate *= 0.85 if r.heavy else 1.2
		Unit.Kind.BOSS:
			r.heavy = true
			r.step_rate = 0.06
	return r


func _move_rig(r: Rig, u: Unit, at: Vector2, dt: float) -> void:
	r.step(dt, at, va(u.aim), u.air_t > 0.0)
	r.health = maxf(u.hp_frac(), move_toward(r.health, u.hp_frac(), dt * 0.5))
	if u is Hero:
		var w: Dictionary = u.wpn
		var loads: bool = w.reserve > 0 and u.clip < w.clip and u.reserve > 0 and u.fire_t <= 0.0 and u.reload_t > 0.0 and u.eat_t <= 0.0 and u.air_t <= 0.0
		r.reload = lerpf(r.reload, 1.0 if loads else 0.0, 1.0 - exp(-10.0 * dt))
		var out: float = sin(PI * clampf(1.0 - u.reload_t / w.reload, 0.0, 1.0)) if loads else 0.0
		r.hand = lerpf(r.hand, out, 1.0 - exp(-22.0 * dt))
	# dust under the feet
	if r.stepped and (r.heavy or (u is Hero and r.speed > 210.0 and u.cloak_t <= 0.0)):
		var red := _side_team(at.y) == 0
		var side := Vector2.from_angle(va(u.aim) + r.legs + PI * 0.5) * (u.radius * 0.45 * signf(cos(r.walk)))
		_bit(at + side, Vector2(randf_range(-12, 12), randf_range(-12, 12)), 0.45, 9.0 if r.heavy else 5.0, Color(Color("b59a76") if red else Color("a9adab"), 0.30), 20.0)


# --- fallen heroes and broken robots ----------------------------------------

func _add_body(data: Dictionary) -> void:
	data.t = 0.0
	data.node = _layer(_draw_body.bind(data), 2)
	_bodies.append(data)
	if _bodies.size() > 26:
		_bodies[0].node.queue_free()
		_bodies.pop_front()


## Bodies slide, stop, stay for some seconds and fade. They are drawn again only while they move.
func _step_bodies(dt: float) -> void:
	if frozen:
		return
	for b in _bodies:
		var moves: bool = b.t < 1.0
		b.t += dt
		if moves:
			for p: Dictionary in b.parts:
				p.p += p.v * dt
				p.v *= exp(-4.5 * dt)
				p.a += p.w * dt
				p.w *= exp(-4.0 * dt)
			if b.has("rig"):
				var r: Rig = b.rig
				r.gait *= exp(-7.0 * dt)
				r.lean *= exp(-7.0 * dt)
				r.drag *= exp(-3.0 * dt)
				r.kick = 0.0
				r.squash = 0.0
				r.twist *= exp(-5.0 * dt)
				r.air = 0.0
			b.node.queue_redraw()
		b.node.modulate.a = clampf((b.life - b.t) / 1.2, 0.0, 1.0)
		if b.t >= b.life:
			b.node.queue_free()
	_bodies = _bodies.filter(func(b: Dictionary) -> bool: return b.t < b.life)


func _draw_body(ci: Layer, b: Dictionary) -> void:
	if b.has("rig"):
		var p: Dictionary = b.parts[0]
		var fall := ease(clampf(b.t / 0.38, 0.0, 1.0), 2.0)
		Art.glow(ci, p.p + Vector2(4, 6), 46, 40, Color(0, 0, 0, 0.55))
		Art.hero(ci, p.p, p.a, b.size * (1.0 + 0.05 * sin(PI * fall)), {"cls": b.cls, "items": b.items, "team": b.team, "rig": b.rig, "dead": maxf(fall, 0.01)})
		return
	for p: Dictionary in b.parts:
		var up: float = maxf(0.0, sin(PI * minf(b.t / 0.42, 1.0))) * float(p.jump)
		Art.glow(ci, p.p + Vector2(3, 5), 15 * b.size, 13 * b.size, Color(0, 0, 0, 0.45))
		var s: float = b.size * (1.0 + 0.3 * up)
		Art.scrap(ci, Transform2D(p.a, Vector2(s, s), 0.0, p.p - Vector2(0, 26.0 * up)), p.id, b.team)


func _draw_unit(ci: Layer, u: Unit) -> void:
	if not (u.is_structure() or u.is_building()):
		var r := u.radius
		Art.glow(ci, Vector2(r * 0.3, r * 0.42), r * 1.55, r * 1.4, Color(0, 0, 0, 0.62))
	var rig: Rig = _rigs[u.id]
	match u.kind:
		Unit.Kind.HERO:
			_draw_hero(ci, u, rig)
		Unit.Kind.MINION:
			Art.robot(ci, Vector2.ZERO, va(u.aim), u, rig)
		Unit.Kind.BOSS:
			Art.boss(ci, Vector2.ZERO, va(u.aim), u, rig, 1.0 - u.windup / 0.9 if u.windup > 0.0 else 0.0)
		Unit.Kind.TOWER:
			Art.tower(ci, Vector2.ZERO, va(u.aim), u, world.structure_open(u), rig)
		Unit.Kind.CORE:
			Art.core(ci, Vector2.ZERO, u, world.structure_open(u), time)
		_:
			Art.building(ci, Vector2.ZERO, va(u.aim), u, time, rig)


func _draw_hero(ci: Layer, h: Hero, rig: Rig) -> void:
	var up := 0.0
	if h.air_t > 0.0:
		up = sin(PI * (1.0 - h.air_t / h.air_total))
	var fake := looks_friendly(h)
	var look_team := team if fake else h.team
	var light := Art.TEAM_LIGHT[look_team]
	var at := Vector2(0, -70.0 * up)
	var size := h.radius / 26.0 * (1.08 + 0.25 * up)
	if h == me:
		Art.ring(ci, Vector2(0, 2), h.radius * 1.3, Color(Art.CREAM, 0.55), 1.6)
	else:
		Art.ring(ci, Vector2(0, 2), h.radius * 1.3, Color(light, 0.45), 1.4)
	if h.uber_t > 0.0:
		Art.glow(ci, at, h.radius * 2.6, h.radius * 2.6, Color(light, 0.85 + 0.15 * sin(time * 12.0)))
		Art.ring(ci, at, h.radius + 11, Color(light.lightened(0.3), 0.8), 2.0)
	if h.crit_t > 0.0 or h.buff_t > 0.0:
		Art.glow(ci, at, h.radius * 2.2, h.radius * 2.2, Color(Art.GOLD, 0.55 + 0.12 * sin(time * 9.0)))
	Art.hero(ci, at, va(h.aim), size, {
		"cls": h.disguise if fake else h.cls, "items": h.disguise_items if fake else h.items, "team": look_team,
		"flash": h.hit_flash, "rig": rig, "spin_angle": _spin.get(h.id, 0.0),
		"swing": h.swing_t / 0.2, "charge": h.charge, "crit": h.crit_shots > 0 or h.shield_crit_t > 0.0 or h.crit_t > 0.0})
	if h.intel:   # the briefcase is on the back
		Art.glow(ci, at, 74, 74, Color(Art.GOLD, 0.30 + 0.10 * sin(time * 5.0)))
		var back := va(h.aim) + PI
		Art.intel(ci, at + Vector2.from_angle(back) * 13.0 * size + rig.drag * 0.5, back + PI * 0.5 + rig.sway() * 0.10, 0.92 * size)
	if h.jar_t > 0.0:
		Art.glow(ci, at, h.radius * 1.6, h.radius * 1.6, Color(0.82, 0.7, 0.2, 0.6))
	if h.milk_t > 0.0:
		Art.glow(ci, at, h.radius * 1.6, h.radius * 1.6, Color(0.95, 0.95, 0.92, 0.55))
	if h.stun_t > 0.0:
		for i in 3:
			var a := time * 5.0 + TAU * i / 3.0
			ci.draw_arc(at, h.radius + 5, a, a + 1.0, 10, Art.GOLD, 2.4, true)
	if h.eat_t > 0.0:
		Art.plate(ci, -11, -50, 22, 5, 2, Color("b98a55"))
		Art.box(ci, -11, -45, 22, 2, Art.GREEN, 0.6)
		Art.plate(ci, -11, -43, 22, 5, 2, Color("b98a55"))


# --- map --------------------------------------------------------------------

func _side_team(view_y: float) -> int:
	return team if view_y >= Arena.SIZE.y * 0.5 else 1 - team


func _draw_ground(ci: Layer) -> void:
	ci.material = Ground.ground_material(world.arena, team == 0)
	ci.draw_rect(Rect2(Vector2(-900, -700), Arena.SIZE + Vector2(1800, 1400)), Color.WHITE)


## Worn paint on the ground: lane arrows, middle line, boss circle, bases.
func _draw_paint(ci: Layer) -> void:
	ci.material = Ground.material(Ground.PAINT_CODE)
	var half := Arena.SIZE.y * 0.5
	for x in Arena.LANE_X:
		for k: float in [-1.5, -0.5, 0.5, 1.5]:
			var y := half + k * 800.0
			var col := Color(Art.TEAM_LIGHT[_side_team(y)], 0.30)
			for i in 2:
				var a := Vector2(x, y + i * 26)
				ci.draw_polyline(PackedVector2Array([a + Vector2(-30, 16), a + Vector2(0, -8), a + Vector2(30, 16)]), col, 8.0)
	for i in Arena.COLS:
		var from_end := minf(i * 80 + 40, Arena.SIZE.x - i * 80 - 40)
		if absf(i * 80 + 40 - Arena.BOSS_POS.x) > 330.0 and absf(from_end - Arena.point_pos(0).x) > Goals.POINT_RADIUS + 20.0:
			ci.draw_rect(Rect2(i * 80 + 12, half - 2.5, 56, 5), Color(Art.CREAM, 0.5))
	# boss circle: dark floor with a striped warning edge
	Art.flat(ci, Arena.BOSS_POS, 322, 322, Color(0.12, 0.11, 0.14, 0.40))
	Art.ring(ci, Arena.BOSS_POS, 326, Color(0.1, 0.1, 0.1, 0.6), 16.0)
	for i in 48:
		var a := TAU * i / 48.0
		ci.draw_arc(Arena.BOSS_POS, 326, a, a + TAU / 96.0, 6, Color(Art.GOLD, 0.7), 14.0)
	Art.ring(ci, Arena.BOSS_POS, 122, Color(Art.TEAM_LIGHT[2], 0.4), 3.0)
	for t in 2:
		var s := vp(Arena.spawn_pos(t))
		Art.flat(ci, s, Arena.BASE_RADIUS, Arena.BASE_RADIUS, Color(Art.TEAM_DARK[t], 0.5))
		Art.ring(ci, s, Arena.BASE_RADIUS, Color(Art.TEAM_LIGHT[t], 0.6), 5.0)
		Art.ring(ci, s, Arena.BASE_RADIUS - 14, Color(Art.TEAM_LIGHT[t], 0.4), 1.6)


func _draw_camp_floors(ci: Layer) -> void:
	for i in 4:
		var p := vp(Arena.camp_pos(i))
		Art.camp_floor(ci, p, 1.0 if p.x < Arena.SIZE.x * 0.5 else -1.0)


## Ammo and health cabinets in the bases.
func _draw_lockers(ci: CanvasItem) -> void:
	for t in 2:
		for dx: float in [-150.0, 150.0]:
			var p := vp(Arena.spawn_pos(t)) + Vector2(dx, 100 if t == team else -100)
			Art.glow(ci, p + Vector2(9, 14), 56, 42, Color(0, 0, 0, 0.55))
			Art.plate(ci, p.x - 34, p.y - 22, 68, 44, 4, Art.TEAM[t], 1.4)
			Art.plate(ci, p.x - 28, p.y - 16, 56, 32, 2, Color("b9b4a6"), 1.0)
			ci.draw_rect(Rect2(p.x - 3, p.y - 10, 6, 20), Art.TEAM[t])
			ci.draw_rect(Rect2(p.x - 10, p.y - 3, 20, 6), Art.TEAM[t])


func _is_wall(c: int, r: int) -> bool:
	return world.arena.tile(c, r) == Arena.WALL


## Concrete edge around the map, and the cabinets in the bases.
func _draw_edge(ci: Layer) -> void:
	_draw_lockers(ci)
	var s := Arena.SIZE
	for q: Rect2 in [Rect2(-46, -46, 46, s.y + 92), Rect2(s.x, -46, 46, s.y + 92), Rect2(-46, -46, s.x + 92, 46), Rect2(-46, s.y, s.x + 92, 46)]:
		ci.draw_rect(q, Color("55534f"))
	ci.draw_rect(Rect2(Vector2.ZERO, s), Color("2a2927"), false, 4.0)


## One object on the roof of every bigger block.
func _draw_roof_things(ci: Layer) -> void:
	for r in Arena.ROWS:
		for c in Arena.COLS:
			if _is_wall(c, r) and not _is_wall(c - 1, r) and not _is_wall(c, r - 1) and _is_wall(c + 1, r) and _is_wall(c, r + 1) and _is_wall(c + 1, r + 1):
				_roof_thing(ci, Vector2(c + 1, r + 1) * 80.0 - Vector2(0, WALL_H), (c * 5 + r * 3) % 3)


func _draw_walls(ci: Layer, part: Rect2i) -> void:
	var up := Vector2(0, -WALL_H)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9 + part.position.x + part.position.y * 100
	for r in range(part.position.y, part.end.y):
		var red := _side_team(r * 80.0) == 0
		for c in range(part.position.x, part.end.x):
			if not _is_wall(c, r):
				continue
			var p := Vector2(c, r) * 80.0
			if not _is_wall(c, r + 1):
				_wall_front(ci, p + Vector2(0, 80 - WALL_H), red, rng)
			if red:
				# wooden roof: long boards of slightly different brown
				for i in 5:
					var wood := Color("7d5139").lerp(Color("5f3d2c"), rng.randf())
					ci.draw_rect(Rect2(p + up + Vector2(i * 16, 0), Vector2(16, 80)), wood)
					ci.draw_line(p + up + Vector2(i * 16, 0), p + up + Vector2(i * 16, 80), Color(0.1, 0.05, 0.03, 0.5), 1.4)
					if rng.randf() < 0.4:
						var y := rng.randf_range(10, 70)
						ci.draw_line(p + up + Vector2(i * 16, y), p + up + Vector2(i * 16 + 16, y), Color(0.1, 0.05, 0.03, 0.5), 1.4)
			else:
				# metal roof with ribs
				ci.draw_rect(Rect2(p + up, Vector2(80, 80)), Color("5c6f7a"))
				for i in 5:
					ci.draw_rect(Rect2(p + up + Vector2(i * 16 + 2, 0), Vector2(3, 80)), Color(1, 1, 1, 0.11))
					ci.draw_rect(Rect2(p + up + Vector2(i * 16 + 5, 0), Vector2(3, 80)), Color(0, 0, 0, 0.20))
	# roof edges: a raised border, bright where the light comes from
	for r in range(part.position.y, part.end.y):
		var trim := Color("8f6a4c") if _side_team(r * 80.0) == 0 else Color("84949c")
		for c in range(part.position.x, part.end.x):
			if not _is_wall(c, r):
				continue
			var p := Vector2(c, r) * 80.0 + up
			if not _is_wall(c, r + 1):
				ci.draw_rect(Rect2(p + Vector2(0, 73), Vector2(80, 7)), trim.darkened(0.12))
				ci.draw_rect(Rect2(p + Vector2(0, 71.5), Vector2(80, 1.5)), Color(0, 0, 0, 0.35))
			if not _is_wall(c + 1, r):
				ci.draw_rect(Rect2(p + Vector2(73, 0), Vector2(7, 80)), trim.darkened(0.28))
			if not _is_wall(c - 1, r):
				ci.draw_rect(Rect2(p, Vector2(7, 80)), trim)
				ci.draw_rect(Rect2(p + Vector2(7, 0), Vector2(6, 80)), Color(0, 0, 0, 0.22))
			if not _is_wall(c, r - 1):
				ci.draw_rect(Rect2(p, Vector2(80, 7)), trim.lightened(0.14))
				ci.draw_rect(Rect2(p + Vector2(0, 7), Vector2(80, 8)), Color(0, 0, 0, 0.24))


func _wall_front(ci: Layer, p: Vector2, red: bool, rng: RandomNumberGenerator) -> void:
	if red:
		for i in 5:
			ci.draw_rect(Rect2(p + Vector2(i * 16, 0), Vector2(16, WALL_H)), Color("71302a").lerp(Color("5a2723"), rng.randf()))
			ci.draw_line(p + Vector2(i * 16, 0), p + Vector2(i * 16, WALL_H), Color(0, 0, 0, 0.4), 1.4)
	else:
		ci.draw_rect(Rect2(p, Vector2(80, WALL_H)), Color("35546a"))
		for i in 8:
			ci.draw_rect(Rect2(p + Vector2(i * 10, 0), Vector2(4, WALL_H)), Color(0, 0, 0, 0.18))
	ci.draw_rect(Rect2(p, Vector2(80, 7)), Color(0, 0, 0, 0.30))
	ci.draw_rect(Rect2(p + Vector2(0, WALL_H - 4), Vector2(80, 4)), Color(0, 0, 0, 0.38))


func _roof_thing(ci: Layer, p: Vector2, kind: int) -> void:
	Art.glow(ci, p + Vector2(9, 12), 44, 40, Color(0, 0, 0, 0.6))
	match kind:
		0:   # fan
			Art.plate(ci, p.x - 24, p.y - 24, 48, 48, 4, Color("7f807b"))
			Art.ellipse(ci, p, 17, 17, Color("2c2e30"))
			for i in 4:
				Art.turn(ci, Transform2D(TAU * i / 4.0 + 0.4, p))
				Art.shape(ci, PackedVector2Array([Vector2(3, -2), Vector2(15, -6), Vector2(15, 3), Vector2(3, 2)]), Color("6d7073"), 0.6)
			Art.unturn(ci)
			Art.ellipse(ci, p, 4, 4, Color("8f9291"), 0.8)
		1:   # hatch
			Art.plate(ci, p.x - 22, p.y - 18, 44, 36, 3, Color("6b6a64"))
			Art.plate(ci, p.x - 17, p.y - 13, 34, 26, 2, Color("7d7c75"), 0.8)
			Art.limb(ci, p + Vector2(-6, 7), p + Vector2(6, 7), 1.6, Color("3a3b3c"), 0.6)
		2:   # pipes
			for y: float in [-9.0, 9.0]:
				Art.limb(ci, p + Vector2(-24, y), p + Vector2(20, y), 5.0, Color("7b7a74"))
				Art.ellipse(ci, p + Vector2(20, y), 7.5, 7.5, Color("8b8a83"))
				Art.flat(ci, p + Vector2(20, y), 4, 4, Color("202224"))


## Tall dry grass. All blades of one bush go to the graphics card as one list of triangles.
func _draw_bush(ci: Layer, id: int) -> void:
	var a := world.arena
	var rng := RandomNumberGenerator.new()
	rng.seed = id + 11
	var tufts: Array[Vector2] = []
	for r in Arena.ROWS:
		for c in Arena.COLS:
			if a.bush_ids[r * Arena.COLS + c] != id:
				continue
			var p := Vector2(c * 80, r * 80)
			Art.glow(ci, p + Vector2(48, 54), 82, 78, Color(0.05, 0.06, 0.03, 0.9))
			for i in 25:
				tufts.append(p + Vector2(i % 5, i / 5) * 16.0 + Vector2(8, 16) + Vector2(rng.randf_range(-11, 11), rng.randf_range(-9, 9)))
	tufts.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.y < q.y)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for t in tufts:
		var red := _side_team(t.y + rng.randf_range(-70, 70)) == 0
		var low := Color("2b3019") if red else Color("1d2d20")
		var tip := (Color("8f8a4c") if red else Color("66814f")).lerp(Color("6c7038") if red else Color("46653f"), rng.randf())
		for i in 8:
			var lean := lerpf(-1.05, 1.05, (i + rng.randf()) / 8.0)
			var dir := Vector2.from_angle(-PI * 0.5 + lean)
			var side := dir.orthogonal() * rng.randf_range(2.4, 4.0)
			var foot := t + Vector2(lean * 5.0, 0)
			var mid := foot + dir * rng.randf_range(12, 22)
			var top := mid + (dir + Vector2(lean * 0.4, 0.15)) * rng.randf_range(10, 23)
			var n := pts.size()
			var bright := tip.lightened(0.10) if lean < 0.0 else tip.darkened(0.16)
			pts.append_array([foot - side, foot + side, mid + side * 0.8, mid - side * 0.8, top])
			cols.append_array([low, low, low.lerp(bright, 0.6), low.lerp(bright, 0.75), bright])
			idx.append_array([n, n + 1, n + 2, n, n + 2, n + 3, n + 3, n + 2, n + 4])
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, pts, cols)


# --- things on the floor, bullets -------------------------------------------

func _draw_floor_fx(ci: Layer) -> void:
	for s in _scorch:
		Art.glow(ci, s.p, s.r, s.r, Color(0.05, 0.04, 0.04, 0.6 * minf(1.0, s.t / 4.0)))
	_draw_goals(ci)
	for t in 2:
		var ready := false
		for h in world.heroes:
			if h.team == t and h.teleporter != null and h.teleporter.build_t <= 0.0 and h.teleporter.atk_t <= 0.0:
				ready = true
		Art.pad(ci, vp(Arena.pad_pos(t)), t, time, ready)
	for u in world.units:
		if u.alive and u.kind == Unit.Kind.DISPENSER and u.build_t <= 0.0 and can_see(u):
			Art.ring(ci, vp(u.pos), 200, Color(Art.TEAM_LIGHT[u.team], 0.3), 1.6)
	var b := world.boss
	if b != null and b.windup > 0.0:
		var k := 1.0 - b.windup / 0.9
		var red := Art.DANGER
		Art.flat(ci, vp(b.pos), 240, 240, Color(red, 0.16))
		Art.flat(ci, vp(b.pos), 240 * k, 240 * k, Color(red, 0.20))
		Art.ring(ci, vp(b.pos), 240, Color(red, 0.95), 3.0)
	# enemy tower range, when close to it
	for t in world.towers:
		if t.alive and t.team != team and me.alive and me.pos.distance_to(t.pos) < World.TOWER_RANGE + 260.0:
			var hot := t.target == me
			Art.ring(ci, vp(t.pos), World.TOWER_RANGE + me.radius, Color(Art.DANGER, 0.9 if hot else 0.4), 3.0 if hot else 1.8)
	for p in world.projs:
		if p.stuck:
			_draw_sticky(ci, vp(p.pos), p)
	_draw_aim(ci)


## Supply points, camps that wait for new robots, the briefcase.
func _draw_goals(ci: Layer) -> void:
	var g := world.goals
	for p in g.points:
		Art.supply(ci, vp(p.pos), p.owner, p.taker, p.part, p.fight, Goals.POINT_RADIUS, time)
	for c in g.camps:
		if c.guards.is_empty():   # a clock that fills until the robots come back
			var at := vp(c.pos)
			var part := 1.0 - clampf(c.wait / Goals.CAMP_AGAIN, 0.0, 1.0)
			Art.ring(ci, at, 34, Color(0, 0, 0, 0.35), 7.0)
			ci.draw_arc(at, 34, -PI * 0.5, -PI * 0.5 + TAU * part, 40, Color("c98f45"), 5.0, true)
	if g.intel == Goals.Intel.LYING:
		var at := vp(g.intel_pos)
		var pulse := fmod(time * 0.7, 1.0)
		Art.glow(ci, at, 110, 110, Color(Art.GOLD, 0.42 + 0.10 * sin(time * 4.0)))
		Art.ring(ci, at, 30 + 60 * pulse, Color(Art.GOLD, 0.7 * (1.0 - pulse)), 2.5)
		Art.glow(ci, at + Vector2(6, 12), 34, 26, Color(0, 0, 0, 0.6))
		Art.intel(ci, at + Vector2(0, -5.0 - 3.0 * sin(time * 2.6)), sin(time * 1.3) * 0.08, 1.45)
		if g.intel_pos != Arena.BOSS_POS:   # time until it goes back to the middle
			ci.draw_arc(at, 38, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - g.intel_t / Goals.INTEL_HOME), 40, Art.CREAM, 3.0, true)
	if me.intel:   # the way home
		var home := vp(Arena.spawn_pos(team))
		var k := fmod(time * 0.8, 1.0)
		Art.ring(ci, home, Arena.BASE_RADIUS * (1.0 - 0.5 * k), Color(Art.GOLD, 0.8 * k), 5.0)


func _draw_sticky(ci: Layer, at: Vector2, p: Proj) -> void:
	Art.glow(ci, at + Vector2(4, 5), 20, 18, Color(0, 0, 0, 0.55))
	for i in 6:
		var d := Vector2.from_angle(TAU * i / 6.0 + p.pos.x)
		Art.limb(ci, at + d * 7, at + d * 13, 1.6, Art.GUNMETAL, 0.7)
	Art.ellipse(ci, at, 9.5, 9.5, Color("50563c"))
	var on := p.age > 0.55 and fmod(time, 0.6) < 0.4
	ci.draw_circle(at, 3.0, Art.TEAM_LIGHT[p.team] if on else Art.TEAM_DARK[p.team])
	if on:
		Art.glow(ci, at, 16, 16, Color(Art.TEAM_LIGHT[p.team], 0.6))
	if p.owner == me:
		Art.ring(ci, at, p.splash, Color(Art.TEAM_LIGHT[team], 0.22), 1.2)


## Thin lines that show where the player's shot will go.
func _draw_aim(ci: Layer) -> void:
	if not me.alive or frozen or me.air_t > 0.0:
		return
	var w := me.wpn
	var from := smooth(me)
	var aim := (mouse_view() - from).angle()
	var near := Color(Art.CREAM, 0.05)
	var far := Color(Art.CREAM, 0.42)
	match String(w.kind):
		"pellets", "flame", "melee":
			var half: float = (w.arc if w.kind == "melee" else w.spread * (1.0 if w.kind == "flame" else 0.5)) * (0.5 if w.kind == "melee" else 1.0) + 0.03
			var reach: float = w.range
			for side: float in [-half, half]:
				var d := Vector2.from_angle(aim + side)
				ci.draw_polyline_colors(PackedVector2Array([from + d * reach * 0.45, from + d * reach]), PackedColorArray([near, far]), 1.4, true)
			ci.draw_arc(from, reach, aim - half, aim + half, 24, far, 1.4, true)
		_:
			var reach: float = w.range
			if w.kind == "sticky":
				reach = minf(reach, from.distance_to(mouse_view()))
			var end := vp(world.arena.raycast(me.pos, vp(from + Vector2.from_angle(aim) * reach)))
			var d := Vector2.from_angle(aim)
			ci.draw_polyline_colors(PackedVector2Array([from + d * me.radius * 2.0, end]), PackedColorArray([near, far]), 1.4, true)
			ci.draw_line(end - d.orthogonal() * 7, end + d.orthogonal() * 7, far, 1.4, true)
			if w.has("splash"):
				Art.ring(ci, end, w.splash, Color(Art.CREAM, 0.22), 1.4)


func _draw_shots(ci: Layer) -> void:
	var f := 1.0 if frozen else Engine.get_physics_interpolation_fraction()
	for p in world.projs:
		if p.stuck or p.dead:
			continue
		var at := vp(p.prev_pos.lerp(p.pos, f))
		var dir := Vector2.from_angle(va(p.vel.angle()))
		var c := Art.TEAM_LIGHT[p.team]
		match p.kind:
			"syringe":
				Art.limb(ci, at - dir * 13, at, 1.7, Color("b9cfa4"), 0.8)
			"bolt", "arrow":
				Art.limb(ci, at - dir * 32, at, 1.3, Color("a58a62") if p.kind == "arrow" else c, 0.8)
				Art.limb(ci, at, at + dir * 5, 1.9, Art.STEEL, 0.8)
				Art.limb(ci, at - dir * 33, at - dir * 26, 2.6, Art.TEAM[p.team], 0.6)
			"rocket", "bossrocket":
				Art.limb(ci, at - dir * 15, at + dir * 5, 4.2, Color("6a6d5c"))
				Art.limb(ci, at + dir * 4, at + dir * 9, 3.4, Art.TEAM[p.team])
				Art.limb(ci, at - dir * 16, at - dir * 12, 6.0, Art.GUNMETAL, 0.8)
			"shell":
				Art.limb(ci, at - dir * 8, at + dir * 6, 5.0, Art.GUNMETAL)
			"sticky":
				Art.ellipse(ci, at, 9, 9, Color("50563c"))
				ci.draw_circle(at, 3, c)
			"grenade", "jarate", "milk":
				var k := 1.0 - p.lob_t / p.lob_total
				var high := at + Vector2(0, -sin(k * PI) * 110.0)
				Art.glow(ci, at, 17, 13, Color(0, 0, 0, 0.6))
				if p.kind == "grenade":
					Art.ellipse(ci, high, 8, 8, Color("4c5340"))
					ci.draw_line(high - Vector2(7, 0), high + Vector2(7, 0), c, 2.4)
				else:
					var spin := Vector2.from_angle(time * 11.0)
					Art.limb(ci, high - spin * 4, high + spin * 4, 6.0, Color("c2a233") if p.kind == "jarate" else Color("dfddd4"))
					Art.limb(ci, high + spin * 9, high + spin * 11, 3.4, Art.STEEL)


## Everything that gives light: fire, bullets, flashes. Colors here are added to the picture.
func _draw_glow(ci: Layer) -> void:
	var f := 1.0 if frozen else Engine.get_physics_interpolation_fraction()
	for p in world.projs:
		if p.stuck or p.dead:
			continue
		var at := vp(p.prev_pos.lerp(p.pos, f))
		var dir := Vector2.from_angle(va(p.vel.angle()))
		match p.kind:
			"pellet", "bullet":
				var c := Color("ffcf87") if not p.crit else Art.TEAM_LIGHT[p.team]
				ci.draw_polyline_colors(PackedVector2Array([at - dir * 30, at]), PackedColorArray([Color(c, 0.0), c]), 2.4, true)
			"rocket", "bossrocket", "shell":
				Art.glow(ci, at - dir * 19, 24, 24, Color(1.0, 0.55, 0.2, randf_range(0.6, 0.9)))
				Art.glow(ci, at - dir * 17, 9, 9, Color(1.0, 0.9, 0.6, 0.9))
			"flare":
				Art.glow(ci, at, 32, 32, Color(1.0, 0.4, 0.15, 0.85))
				Art.glow(ci, at, 10, 10, Color(1.0, 0.95, 0.7))
			"flame":
				var k := 1.0 - p.left / p.total
				var r := 22.0 + 38.0 * k
				Art.glow(ci, at, r, r, Color(1.0, lerpf(0.58, 0.22, k), lerpf(0.2, 0.04, k), 0.62 * (1.0 - k * k)))
				Art.glow(ci, at, r * 0.45, r * 0.45, Color(1.0, 0.85, 0.5, 0.5 * (1.0 - k)))
	for b in _bits:
		var k: float = b.t / b.max
		if b.kind == HOT:
			Art.glow(ci, b.p, b.s * 1.7, b.s * 1.7, Color(b.c, b.c.a * k))
		elif b.kind == SPARK:
			ci.draw_line(b.p - b.v * 0.035, b.p, Color(b.c, b.c.a * k), 1.6, true)
	for m in _marks:
		if m.kind == "tracer":
			var k: float = m.t / m.max
			ci.draw_line(m.a, m.b, Color(m.c, k * 0.7), m.w * k + 0.8, true)
			ci.draw_line(m.a, m.b, Color(1, 0.95, 0.85, k), m.w * k * 0.35 + 0.4, true)


# --- effects ----------------------------------------------------------------

func _bit(pos: Vector2, vel: Vector2, life: float, size: float, col: Color, grow := 0.0, kind := SMOKE) -> void:
	if _bits.size() < 500:
		_bits.append({"p": pos, "v": vel, "t": life, "max": life, "s": size, "c": col, "g": grow, "kind": kind})


func _burst(pos: Vector2, n: int, speed: float, life: float, size: float, col: Color, grow := 0.0, kind := SMOKE) -> void:
	for i in n:
		_bit(pos, Vector2.from_angle(randf() * TAU) * speed * randf_range(0.3, 1.0), life * randf_range(0.6, 1.0), size * randf_range(0.6, 1.2), col, grow, kind)


## Fire, smoke, sparks and a black spot on the ground. size 1.0 = a rocket.
func _explode(at: Vector2, size: float) -> void:
	_bit(at, Vector2.ZERO, 0.12, 80.0 * size, Color(1.0, 0.86, 0.6, 0.8), 0.0, HOT)
	_burst(at, 12, 230.0 * size, 0.42, 34.0 * size, Color(1.0, 0.42, 0.16, 0.55), 30.0, HOT)
	_burst(at, 12, 170.0 * size, 1.1, 26.0 * size, Color(0.13, 0.12, 0.12, 0.6), 36.0)
	_burst(at, 16, 720.0 * size, 0.45, 2.0, Color(1.0, 0.75, 0.4), 0.0, SPARK)
	_scorch.append({"p": at, "r": 62.0 * size, "t": 12.0})
	if _scorch.size() > 40:
		_scorch.pop_front()


func _mark(kind: String, life: float, data: Dictionary) -> void:
	data.kind = kind
	data.t = life
	data.max = life
	_marks.append(data)


func say(pos: Vector2, s: String, col: Color, size := 20, life := 0.9) -> void:
	_texts.append({"p": pos + Vector2(randf_range(-10, 10), -40), "s": s, "c": col, "size": size, "t": life, "max": life})


func consume(events: Array[Dictionary]) -> void:
	for e in events:
		if not e.has("pos") and e.t not in ["tracer"]:
			continue
		var at := vp(e.pos) if e.has("pos") else vp(e.a)
		var far := at.distance_to(camera.position)
		match e.t:
			"shot":
				_on_shot(e, at, far)
			"tracer":
				_mark("tracer", 0.35 if e.big else 0.09, {"a": vp(e.a), "b": vp(e.b), "c": Art.TEAM_LIGHT[e.team], "w": 5.0 if e.big else 2.4})
			"boom":
				_mark("ring", 0.25, {"p": at, "r": e.r, "c": Color("e8c898")})
				if e.team == World.NEUTRAL and world.boss != null and _rigs.has(world.boss.id):
					_rigs[world.boss.id].thump(-3.2)      # the boss stamps
				_explode(at, clampf(e.r / 130.0, 0.6, 1.6))
				sfx.play("boom", far, 1.15 if e.r < 100 else 0.95)
				if far < 700.0:
					shake = maxf(shake, 9.0 * (1.0 - far / 700.0))
			"hit":
				_on_hit(e, at, far)
			"death":
				_on_death(e, at, far)
			"kill":
				if e.victim_id == -1:      # Dead Ringer: the Spy lives, but a body falls
					for h in world.heroes:
						if h.title == e.victim and h.team == e.victim_team:
							_fall(h, vv(h.vel * 0.6), Rig.new())
			"swing":
				_mark("arc", 0.16, {"p": at, "a": va(e.angle), "r": e.range, "w": e.arc, "c": Art.CREAM})
				sfx.play("swing", far)
			"airblast":
				for i in 14:
					var a: float = va(e.angle) + randf_range(-0.6, 0.6)
					_bit(at + Vector2.from_angle(a) * 30, Vector2.from_angle(a) * randf_range(500, 800), 0.3, 14, Color(1, 1, 1, 0.45), 30.0)
				sfx.play("dash", far, 0.8)
			"ring":
				_mark("ring", 0.5, {"p": at, "r": e.r, "c": Art.GOLD})
				sfx.play("horn", far, 1.4)
			"splash":
				var col := Color(0.76, 0.64, 0.2, 0.6) if e.kind == "jarate" else Color(0.9, 0.9, 0.87, 0.6)
				_burst(at, 18, e.r * 2.2, 0.5, 16.0, col, 8.0)
				_mark("ring", 0.35, {"p": at, "r": e.r, "c": col})
				sfx.play("hurt", far, 1.6)
			"healed":
				say(at, "+%d" % e.amt, Art.GREEN)
				sfx.play("heal", far)
			"resupply":
				if e.id == me.id:
					say(at, "+AMMO", Art.GOLD, 20, 0.6)
					sfx.play("ammo", far)
			"backstab":
				say(at, "BACKSTAB", Art.GOLD, 28, 1.3)
			"block":
				_burst(at, 6, 420.0, 0.25, 2.0, Art.CREAM, 0.0, SPARK)
			"immune":
				if far < 900.0 and randf() < 0.15:
					say(at + Vector2(0, -50), "LOCKED: break the tower in front first", Art.CREAM, 20)
			"spark":
				_burst(at, 4, 380.0, 0.2, 2.0, Color(1.0, 0.8, 0.5), 0.0, SPARK)
			"dash":
				_burst(at, 9, 130.0, 0.5, 14.0, Color(0.75, 0.7, 0.62, 0.4), 16.0)
				sfx.play("dash", far)
			"land":
				_burst(at, 10, 200.0, 0.35, 11.0, Color(0.7, 0.62, 0.5, 0.5), 20.0)
			"build":
				sfx.play("build", far)
			"strike":
				_on_strike(e, at, far)
			"level":
				_on_level(e, at, far)
			"upgrade":
				if e.id == me.id:
					say(at, e.name, Art.GOLD, 24, 1.4)
					sfx.play("pick")
			"salvage":
				if e.id == me.id:
					say(at, "+SUPPLIES", Art.GOLD, 22, 1.1)
				_burst(at, 8, 160.0, 0.5, 5.0, Color(Art.GOLD, 0.7), 0.0, HOT)
				sfx.play("ammo", far, 0.8)
			"point":
				_mark("ring", 0.7, {"p": at, "r": Goals.POINT_RADIUS * 2.0, "c": Art.TEAM_LIGHT[e.team]})
				_burst(at, 20, 260.0, 0.7, 6.0, Art.TEAM_LIGHT[e.team], 0.0, HOT)
				sfx.play("build", far, 0.7)
			"intel":
				_mark("ring", 0.6, {"p": at, "r": 130.0, "c": Art.GOLD})
				sfx.play("pick", 0.0, 1.0 if e.what != "lost" else 0.6)
			"teleport":
				_burst(at, 22, 220.0, 0.6, 9.0, Art.TEAM_LIGHT[team], 0.0, HOT)
				sfx.play("warp", far)


## Hard kick for a rocket, a small one for every bullet of a minigun.
const RECOIL := {"rocket": 330.0, "rifle": 380.0, "pellets": 300.0, "sticky": 230.0, "tower": 330.0, "bullet": 230.0,
	"bolt": 170.0, "bow": 90.0, "minigun": 75.0, "sentry": 110.0, "syringe": 80.0, "flame": 22.0, "throw": -160.0}


func _on_shot(e: Dictionary, at: Vector2, far: float) -> void:
	var kind: String = e.kind
	if _rigs.has(e.id):
		_rigs[e.id].recoil(RECOIL.get(kind, 180.0))
	if kind not in ["flame", "throw", "bow", "bolt"]:
		_bit(at, Vector2.ZERO, 0.07, 26 if kind != "sentry" else 16, Color(1.0, 0.78, 0.45), 0.0, HOT)
		_bit(at, Vector2(randf_range(-20, 20), -25), 0.4, 8, Color(0.7, 0.7, 0.68, 0.22), 26.0)
	match kind:
		"rocket", "sticky", "tower": sfx.play("rocket", far, 1.0 if kind != "sticky" else 1.5)
		"rifle": sfx.play("rifle", far)
		"minigun", "sentry", "bullet": sfx.play("light", far, 0.8 if kind == "minigun" else 1.1)
		"flame": sfx.play("swing", far, 0.5)
		"throw", "bow", "bolt": sfx.play("swing", far, 1.3)
		_: sfx.play("gun", far)
	if e.id == me.id and kind in ["pellets", "rifle", "rocket"]:
		shake = maxf(shake, 3.0)


## A robot hits or shoots.
func _on_strike(e: Dictionary, at: Vector2, far: float) -> void:
	var u: Unit = _units.get(e.id)
	if u == null:
		return
	var r: Rig = _rigs[e.id]
	if u.sub in ["ranged", "guard"]:
		r.recoil(260.0)
		_bit(at + Vector2.from_angle(va(u.aim)) * (u.radius + 14.0), Vector2.ZERO, 0.07, 16, Color(1.0, 0.78, 0.45), 0.0, HOT)
	else:
		r.strike = 1.0
		sfx.play("clank", far, 0.6 if r.heavy else 1.0)


func _on_level(e: Dictionary, at: Vector2, far: float) -> void:
	var h: Unit = _units.get(e.id)
	if h == null or not can_see(h):
		return
	_mark("ring", 0.6, {"p": at, "r": 95.0, "c": Art.GOLD})
	for i in 14:
		var d := Vector2.from_angle(TAU * i / 14.0)
		_bit(at + d * 26.0, d * 60.0 + Vector2(0, -110), 0.7, 5.0, Color(Art.GOLD, 0.9), 0.0, HOT)
	if e.id == me.id:
		_texts = _texts.filter(func(x: Dictionary) -> bool: return not x.s.begins_with("LEVEL"))
		say(at + Vector2(0, -34), "LEVEL %d" % e.level, Art.GOLD, 32, 1.5)
		sfx.play("level")
	else:
		sfx.play("level", far + 500.0, 0.8)


func _on_hit(e: Dictionary, at: Vector2, far: float) -> void:
	if _rigs.has(e.id) and e.amt >= 2.0:   # the body gives way to the hit
		var from: Unit = _units.get(e.src)
		var dir := (at - smooth(from)).normalized() if from != null else Vector2.from_angle(randf() * TAU)
		_rigs[e.id].shove(dir * clampf(e.amt * 5.0, 25.0, 210.0))
	if e.src == me.id and e.amt >= 0.5:
		# quick hits on one target add up to one number
		var open: Dictionary = _numbers.get(e.id, {})
		if not open.is_empty() and open.max - open.t < 0.45 and open.t > 0.0 and open.total < 400.0:
			open.total += e.amt
			open.s = str(roundi(open.total))
			open.t = open.max
			open.p = at + Vector2(0, -44)
			if e.crit: open.c = Art.GOLD
		else:
			say(at, str(roundi(e.amt)), Art.GOLD if e.crit else Art.CREAM, 27 if e.crit else 21, 0.8)
			var n: Dictionary = _texts[-1]
			n.total = e.amt
			_numbers[e.id] = n
		sfx.play("crit" if e.crit else "hit", 0.0)
	elif e.id == me.id and e.amt >= 3.0:
		sfx.play("hurt", 0.0)
		shake = maxf(shake, minf(10.0, e.amt * 0.12))
	if e.amt >= 3.0 and far < 1300.0:
		_burst(at, 3, 340.0, 0.22, 2.0, Color(1.0, 0.8, 0.5) if e.team == 2 or e.src < 0 else Art.TEAM_LIGHT[e.team], 0.0, SPARK)


func _on_death(e: Dictionary, at: Vector2, far: float) -> void:
	var c := Art.TEAM[e.team]
	var u: Unit = _units.get(e.id)
	if u != null and far < 1500.0:
		var slide := vv(u.knock * 0.4 + u.vel * 0.6).limit_length(460.0)
		if u is Hero:
			_fall(u, slide, _rigs[e.id])
		elif u.kind == Unit.Kind.MINION:
			var parts: Array[Dictionary] = []
			var size := u.radius / 19.0
			for i in 5:
				var out := Vector2.from_angle(va(u.aim) + [0.0, 0.1, 1.5, -1.5, PI][i] + randf_range(-0.5, 0.5))
				parts.append({"id": i, "p": smooth(u) + out * 9.0 * size, "v": out * randf_range(110, 250) * (0.35 if i == 0 else 1.0) * sqrt(size) + slide * 0.7,
					"a": va(u.aim) + randf_range(-0.4, 0.4), "w": randf_range(-9.0, 9.0) * (0.25 if i == 0 else 1.0), "jump": 0.2 if i == 0 else randf_range(0.7, 1.3)})
			_add_body({"parts": parts, "life": 3.4, "team": u.team, "size": size})
	match e.kind:
		Unit.Kind.HERO:
			_burst(at, 16, 300.0, 0.8, 4.0, c, 0.0, CHIP)
			_burst(at, 10, 90.0, 0.9, 22.0, Color(c.darkened(0.4), 0.5), 24.0)
			sfx.play("die", far)
		Unit.Kind.MINION:
			_burst(at, 9, 260.0, 0.6, 4.0, Art.STEEL_DARK, 0.0, CHIP)
			_burst(at, 8, 420.0, 0.3, 2.0, Color(1.0, 0.75, 0.4), 0.0, SPARK)
			_burst(at, 3, 60.0, 0.8, 15.0, Color(0.15, 0.14, 0.14, 0.5), 22.0)
		_:
			_explode(at, 2.2)
			_burst(at, 34, 520.0, 1.2, 8.0, Art.STEEL_DARK, 0.0, CHIP)
			_mark("ring", 0.5, {"p": at, "r": e.radius * 4.0, "c": Color("e8c898")})
			sfx.play("boom", far, 0.7)
			if far < 1300.0:
				shake = maxf(shake, 16.0)


func _fall(h: Hero, slide: Vector2, r: Rig) -> void:
	_add_body({"parts": [{"p": smooth(h), "v": slide, "a": va(h.aim), "w": randf_range(-2.2, 2.2)}], "life": 5.0,
		"cls": h.cls, "items": h.items.duplicate(), "team": h.team, "rig": r, "size": h.radius / 26.0 * 1.08})


func _step_fx(dt: float) -> void:
	for b in _bits:
		b.t -= dt
		b.p += b.v * dt
		b.v *= exp(-3.5 * dt)
		b.s += b.g * dt
	for m in _marks:
		m.t -= dt
	for s in _scorch:
		s.t -= dt
	for s in _texts:
		s.t -= dt
		s.p.y -= 46.0 * dt
	var on := func(x: Dictionary) -> bool: return x.t > 0.0
	_bits = _bits.filter(on)
	_marks = _marks.filter(on)
	_texts = _texts.filter(on)
	_scorch = _scorch.filter(on)
	for p in world.projs:
		if p.kind in ["rocket", "bossrocket"] and not p.dead and not frozen and randf() < dt * 45.0:
			_bit(vp(p.pos) - Vector2.from_angle(va(p.vel.angle())) * 22.0, Vector2(randf_range(-14, 14), randf_range(-14, 14)), 0.6, 7, Color(0.62, 0.61, 0.6, 0.4), 18.0)
	# fire and healing leave small particles
	for u in world.units:
		if not u.alive or not can_see(u):
			continue
		if u.burn_t > 0.0 and randf() < dt * 22.0:
			_bit(smooth(u) + Vector2(randf_range(-14, 14), randf_range(-14, 14)), Vector2(0, -90), 0.45, 11, Color(1.0, 0.5, 0.16, 0.85), 0.0, HOT)
	for h in world.heroes:
		if h.beam != null and h.alive and randf() < dt * 14.0:
			var q := smooth(h.beam) + Vector2(randf_range(-20, 20), randf_range(-16, 16))
			_marks.append({"kind": "plus", "p": q, "c": Art.GREEN, "t": 0.6, "max": 0.6})


func _draw_fx(ci: Layer) -> void:
	for b in _bits:
		var k: float = b.t / b.max
		if b.kind == SMOKE:
			Art.glow(ci, b.p, b.s * 1.6, b.s * 1.6, Color(b.c, b.c.a * k))
		elif b.kind == CHIP:
			ci.draw_set_transform(b.p, b.t * 14.0 + b.s, Vector2.ONE)
			ci.draw_rect(Rect2(-b.s, -b.s * 0.5, b.s * 2.0, b.s), Color(b.c, minf(1.0, k * 2.0)))
			ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	for h in world.heroes:
		if not h.alive or not can_see(h):
			continue
		if h.beam != null and h.beam.alive:
			var a := smooth(h) + Vector2.from_angle(va(h.aim)) * 30.0
			var b := smooth(h.beam)
			var mid := (a + b) * 0.5 + Vector2.from_angle(va(h.aim)) * a.distance_to(b) * 0.25
			var pts := PackedVector2Array()
			for i in 25:
				var k := i / 24.0
				pts.append(a.lerp(mid, k).lerp(mid.lerp(b, k), k) + Vector2(0, sin(k * 14.0 - time * 14.0) * 3.0))
			ci.draw_polyline(pts, Color(Art.TEAM_LIGHT[h.team], 0.16), 15.0, true)
			ci.draw_polyline(pts, Color(Art.TEAM_LIGHT[h.team], 0.32), 7.0, true)
			ci.draw_polyline(pts, Color(Art.TEAM_LIGHT[h.team].lightened(0.45), 0.9), 2.0, true)
		if h.scoped:
			var from := h.pos + Vector2.from_angle(h.aim) * 60.0
			var to := world.arena.raycast(h.pos, h.pos + Vector2.from_angle(h.aim) * float(h.wpn.range))
			ci.draw_line(vp(from), vp(to), Color(Art.TEAM_LIGHT[h.team], 0.2 + 0.5 * h.charge), 1.0 + 1.2 * h.charge, true)
			ci.draw_circle(vp(to), 2.5 + 2.0 * h.charge, Art.TEAM_LIGHT[h.team].lightened(0.3))
			Art.glow(ci, vp(to), 16, 16, Color(Art.TEAM_LIGHT[h.team], 0.7))
	for m in _marks:
		var k: float = m.t / m.max
		match m.kind:
			"ring":
				Art.ring(ci, m.p, m.r * (1.0 - k * 0.45), Color(m.c, k * 0.55), 1.5 + 4.0 * k)
			"arc":
				ci.draw_arc(m.p, m.r * 0.8, m.a - m.w * 0.5, m.a + m.w * 0.5, 24, Color(m.c, k * 0.28), m.r * 0.3 * k + 2.0, true)
				ci.draw_arc(m.p, m.r * 0.94, m.a - m.w * 0.5, m.a + m.w * 0.5, 24, Color(m.c, k * 0.8), 1.8, true)
			"plus":
				var p: Vector2 = m.p + Vector2(0, -(1.0 - k) * 30.0)
				ci.draw_rect(Rect2(p.x - 1.3, p.y - 5, 2.6, 10), Color(m.c, k * 0.9))
				ci.draw_rect(Rect2(p.x - 5, p.y - 1.3, 10, 2.6), Color(m.c, k * 0.9))


# --- health bars and names --------------------------------------------------

## ticks: a thin mark after every 50 health, so the player can read how strong a hero is.
func _bar(ci: Layer, c: Vector2, w: float, h: float, part: float, col: Color, extra := 0.0, ticks := 0.0, trail := 0.0) -> void:
	ci.draw_rect(Rect2(c.x - w * 0.5 - 1.5, c.y - 1.5, w + 3, h + 3), Color(0.06, 0.06, 0.07, 0.85))
	var full := w * clampf(part, 0, 1)
	if trail > part:   # the health that was just lost
		ci.draw_rect(Rect2(c.x - w * 0.5, c.y, w * clampf(trail, 0, 1), h), Color(0.95, 0.88, 0.74, 0.85))
	ci.draw_rect(Rect2(c.x - w * 0.5, c.y, full, h), col)
	ci.draw_rect(Rect2(c.x - w * 0.5, c.y + h * 0.6, full, h * 0.4), Color(0, 0, 0, 0.18))
	if extra > 0.0:
		ci.draw_rect(Rect2(c.x - w * 0.5, c.y, w * minf(extra, 1.0), h * 0.4), Color(1, 1, 1, 0.75))
	if ticks > 0.0:
		var x := 50.0 / ticks * w
		while x < w - 1.0:
			ci.draw_rect(Rect2(c.x - w * 0.5 + x, c.y, 1.0, h), Color(0.06, 0.06, 0.07, 0.7))
			x += 50.0 / ticks * w


func _draw_bars(ci: Layer) -> void:
	for u in world.units:
		var n: Layer = _nodes.get(u.id)
		if not u.alive or u is Hero or n == null or not n.visible:
			continue
		var p := smooth(u)
		var trail: float = _rigs[u.id].health
		var col := FRIEND if u.team == team else Art.DANGER
		match u.kind:
			Unit.Kind.MINION:
				if u.hp < u.max_hp:
					_bar(ci, p + Vector2(0, -u.radius - 14), u.radius * 1.8, 3, u.hp_frac(), col, 0.0, 0.0, trail)
			Unit.Kind.TOWER:
				_bar(ci, p + Vector2(0, -88), 104, 6, u.hp_frac(), col, 0.0, 0.0, trail)
			Unit.Kind.CORE:
				_bar(ci, p + Vector2(0, -132), 180, 8, u.hp_frac(), col, 0.0, 0.0, trail)
			Unit.Kind.BOSS:
				_bar(ci, p + Vector2(0, -104), 180, 7, u.hp_frac(), Art.TEAM_LIGHT[2], 0.0, 0.0, trail)
				Art.label(ci, p + Vector2(0, -120), "Boss", 17, Art.CREAM, 1, 4)
			_:
				if u.build_t <= 0.0:
					_bar(ci, p + Vector2(0, -46), 44, 4, u.hp_frac(), col, 0.0, 0.0, trail)
	for h in world.heroes:
		var n: Layer = _nodes.get(h.id)
		if not h.alive or n == null or not n.visible:
			continue
		var p := smooth(h)
		if h.air_t > 0.0:
			p.y -= 70.0 * sin(PI * (1.0 - h.air_t / h.air_total))
		var top := p + Vector2(0, -h.radius - 32)
		var ours := h.team == team or looks_friendly(h)
		var col := Color("b4d683") if h == me else (FRIEND if ours else Art.DANGER)
		var shown: String = h.title
		if looks_friendly(h):
			shown = h.disguise_title if h.disguise_title != "" else String(Defs.CLASSES[h.disguise].name)
		if h == me:
			shown = "" if h.disguise == "" else "Disguised: " + Defs.CLASSES[h.disguise].name
		if shown != "":
			Art.label(ci, top + Vector2(0, -11), shown, 14, Art.CREAM if ours else Color("f0a595"), 1, 4)
		_bar(ci, top, 72, 6, h.hp_frac(), col, h.hp_frac() - 1.0, h.max_hp, _rigs[h.id].health)
		var badge := Rect2(top.x - 55, top.y - 4.5, 16, 15)
		ci.draw_rect(badge, Color(0.06, 0.06, 0.07, 0.85))
		Art.text(ci, badge.get_center(), str(h.level), 14, Art.CREAM if ours else Color("f0a595"), 1)
		if h == me and h.uses_ammo():
			_draw_clip(ci, top + Vector2(0, 10), h)
		if h.cls == "medic" and ours and h.team == team:
			_bar(ci, top + Vector2(0, 17 if h == me else 10), 72, 3, h.uber, Art.TEAM_LIGHT[team])
		if h == me and h.cls == "sniper" and h.charge > 0.0:
			_bar(ci, p + Vector2(0, h.radius + 16), 80, 4, h.charge, Art.CREAM if h.charge < 1.0 else Art.GOLD)
		if h == me and h.wpn.kind == "minigun" and h.spin > 0.0 and h.spin < 1.0:
			_bar(ci, p + Vector2(0, h.radius + 16), 60, 4, h.spin, Art.CREAM)
	for s in _texts:
		var k: float = minf(1.0, s.t / s.max * 2.0)
		Art.text(ci, s.p, s.s, s.size, Color(s.c, k), 1, 4, Art.BOLD)


## Small marks under the player's health bar: bullets that are loaded now.
func _draw_clip(ci: Layer, at: Vector2, h: Hero) -> void:
	var n: int = h.wpn.clip
	if n > 12:
		_bar(ci, at, 72, 3, float(h.clip) / n, Art.GOLD)
		return
	ci.draw_rect(Rect2(at.x - 37.5, at.y - 1.5, 75, 6), Color(0.06, 0.06, 0.07, 0.85))
	var w := 72.0 / n
	for i in n:
		ci.draw_rect(Rect2(at.x - 36 + i * w + 0.5, at.y, w - 1.0, 3), Art.GOLD if i < h.clip else Color(1, 1, 1, 0.12))
