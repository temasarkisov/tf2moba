class_name GameView
extends Node2D
## Draws the match. Everything is drawn in "view space": the player's own base is always at
## the bottom, so a BLU player sees the map turned by 180 degrees and also plays bottom -> top.

const ZOOM := 0.95
const WALL_H := 28.0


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
var _walk := {}             # unit id -> walk phase
var _spin := {}
var _bush_nodes: Array[Layer] = []
var _floor_fx: Layer
var _shots: Layer
var _fx: Layer
var _bars: Layer
var _bits: Array[Dictionary] = []    # particles
var _marks: Array[Dictionary] = []   # rings, arcs, tracers
var _texts: Array[Dictionary] = []
var _numbers := {}          # unit id -> open damage number


func setup(w: World, player: Hero, sounds: Sfx) -> void:
	world = w
	me = player
	team = player.team
	sfx = sounds
	watching = me
	_layer(_draw_ground, 0)
	_floor_fx = _layer(_draw_floor_fx, 1)
	_layer(_draw_walls, 4)
	_shots = _layer(_draw_shots, 6)
	for id in w.arena.bush_count:
		var b := _layer(_draw_bush.bind(id), 7)
		_bush_nodes.append(b)
	_fx = _layer(_draw_fx, 8)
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


func va(a: float) -> float:
	return a if team == 0 else a + PI


## Position between the last two simulation steps, for smooth motion on fast screens.
func smooth(u: Unit) -> Vector2:
	return vp(u.pos if frozen else u.prev_pos.lerp(u.pos, Engine.get_physics_interpolation_fraction()))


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
	_step_fx(dt)
	for i in _bush_nodes.size():
		var inside := me.alive and me.bush == i
		_bush_nodes[i].modulate.a = move_toward(_bush_nodes[i].modulate.a, 0.5 if inside else 1.0, dt * 4.0)
	_floor_fx.queue_redraw()
	_shots.queue_redraw()
	_fx.queue_redraw()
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
	var alive := {}
	for u in world.units:
		if not u.alive or not can_see(u):
			continue
		alive[u.id] = true
		var n: Layer = _nodes.get(u.id)
		if n == null:
			n = _layer(_draw_unit.bind(u), 3)
			_nodes[u.id] = n
		n.position = smooth(u)
		n.z_index = 5 if u.air_t > 0.0 else 3
		n.modulate.a = 1.0
		if u.team == team and (u.bush >= 0 and u.reveal_t <= 0.0):
			n.modulate.a = 0.75
		if u is Hero:
			if u.cloak_t > 0.0: n.modulate.a = 0.35
			if u.air_t <= 0.0: _walk[u.id] = _walk.get(u.id, 0.0) + u.vel.length() * dt * 0.055
			_spin[u.id] = _spin.get(u.id, 0.0) + u.spin * dt * 26.0
		elif u.kind == Unit.Kind.MINION:
			_walk[u.id] = _walk.get(u.id, 0.0) + u.vel.length() * dt * 0.07
		n.queue_redraw()
	for id: int in _nodes.keys():
		if not alive.has(id):
			_nodes[id].queue_free()
			_nodes.erase(id)


func _draw_unit(ci: Layer, u: Unit) -> void:
	if not (u.is_structure() or u.is_building()):
		Art.ellipse(ci, Vector2(0, u.radius * 0.45), u.radius * 1.05, u.radius * 0.75, Color(0, 0, 0, 0.22), 0.0)
	match u.kind:
		Unit.Kind.HERO:
			_draw_hero(ci, u)
		Unit.Kind.MINION:
			Art.robot(ci, Vector2.ZERO, va(u.aim), u, _walk.get(u.id, 0.0))
		Unit.Kind.BOSS:
			Art.boss(ci, Vector2.ZERO, va(u.aim), u, time)
		Unit.Kind.TOWER:
			Art.tower(ci, Vector2.ZERO, va(u.aim), u, world.structure_open(u), time)
		Unit.Kind.CORE:
			Art.core(ci, Vector2.ZERO, u, world.structure_open(u), time)
		_:
			Art.building(ci, Vector2.ZERO, va(u.aim), u, time)


func _draw_hero(ci: Layer, h: Hero) -> void:
	var up := 0.0
	if h.air_t > 0.0:
		up = sin(PI * (1.0 - h.air_t / h.air_total))
	var fake := looks_friendly(h)
	var look_team := team if fake else h.team
	var at := Vector2(0, -70.0 * up)
	var size := h.radius / 26.0 * (1.0 + 0.25 * up)
	var ring_col := Color("8fe36b") if h == me else Art.TEAM_LIGHT[look_team]
	ci.draw_arc(Vector2(0, h.radius * 0.45), h.radius * 1.2, 0, TAU, 32, Color(ring_col, 0.75 if h == me else 0.4), 3.0, true)
	if h.uber_t > 0.0:
		ci.draw_circle(at, h.radius + 13, Color(Art.TEAM_LIGHT[look_team], 0.55 + 0.2 * sin(time * 18.0)))
	if h.crit_t > 0.0 or h.buff_t > 0.0:
		ci.draw_circle(at, h.radius + 9, Color(Art.GOLD, 0.35 + 0.12 * sin(time * 14.0)))
	Art.hero(ci, at, va(h.aim), size, {
		"cls": h.disguise if fake else h.cls, "items": h.disguise_items if fake else h.items, "team": look_team,
		"flash": h.hit_flash, "walk": _walk.get(h.id, 0.0), "spin_angle": _spin.get(h.id, 0.0),
		"swing": h.swing_t / 0.2, "charge": h.charge, "crit": h.crit_shots > 0 or h.shield_crit_t > 0.0 or h.crit_t > 0.0})
	if h.jar_t > 0.0:
		ci.draw_circle(at, h.radius + 3, Color(0.95, 0.85, 0.2, 0.35))
	if h.milk_t > 0.0:
		ci.draw_circle(at, h.radius + 3, Color(1, 1, 1, 0.35))
	if h.stun_t > 0.0:
		for i in 3:
			ci.draw_circle(at + Vector2.from_angle(time * 6.0 + TAU * i / 3.0) * 24 + Vector2(0, -22), 5, Art.GOLD)
	if h.eat_t > 0.0:
		Art.box(ci, -12, -52, 24, 8, Color("d9a05b"))
		ci.draw_rect(Rect2(-12, -47, 24, 3), Art.GREEN)


# --- map --------------------------------------------------------------------

func _side_team(view_y: float) -> int:
	return team if view_y >= Arena.SIZE.y * 0.5 else 1 - team


func _draw_ground(ci: Layer) -> void:
	var sand: Array[Color] = [Color("d8a873"), Color("a9b7b4")]     # RED desert, BLU concrete
	var path: Array[Color] = [Color("e6bf8d"), Color("c0ccc8")]
	var full := Rect2(Vector2(-900, -700), Arena.SIZE + Vector2(1800, 1400))
	ci.draw_rect(full, Color("3a2f2a"))
	var half := Arena.SIZE.y * 0.5
	for part in 2:
		var side := _side_team(0.0 if part == 0 else Arena.SIZE.y)
		var y0 := part * half
		ci.draw_rect(Rect2(0, y0, Arena.SIZE.x, half), sand[side])
		for x in Arena.LANE_X:
			ci.draw_rect(Rect2(x - 240, y0, 480, half), path[side])
			for edge: float in [x - 240, x + 240]:
				ci.draw_line(Vector2(edge, y0), Vector2(edge, y0 + half), sand[side].darkened(0.12), 5.0)
	# soft tile pattern and small stones
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for r in Arena.ROWS:
		for c in Arena.COLS:
			if (r + c) % 2 == 0:
				ci.draw_rect(Rect2(c * 80, r * 80, 80, 80), Color(0, 0, 0, 0.022))
			if rng.randf() < 0.16:
				var side := _side_team(r * 80.0)
				var p := Vector2(c * 80 + rng.randf() * 80, r * 80 + rng.randf() * 80)
				Art.ellipse(ci, p, rng.randf_range(4, 9), rng.randf_range(3, 6), sand[side].darkened(rng.randf_range(0.08, 0.2)), 0.0)
	# arrows on the lanes: which way to push
	for x in Arena.LANE_X:
		for y in range(1000, 5000, 400):
			var col := Color(Art.TEAM[_side_team(y)], 0.16)
			var a := Vector2(x, y)
			ci.draw_polyline(PackedVector2Array([a + Vector2(-46, 26), a + Vector2(0, -20), a + Vector2(46, 26)]), col, 18.0)
	# middle line and boss pit
	for i in 40:
		ci.draw_rect(Rect2(i * 80 + 10, half - 4, 60, 8), Color(Art.CREAM, 0.45))
	Art.ellipse(ci, Arena.BOSS_POS, 330, 330, Color("6f5670", 0.35), 0.0)
	Art.ring(ci, Arena.BOSS_POS, 330, Color(Art.TEAM_DARK[2], 0.6), 8.0)
	Art.ring(ci, Arena.BOSS_POS, 120, Color(Art.TEAM_DARK[2], 0.4), 6.0)
	# bases
	for t in 2:
		var s := vp(Arena.spawn_pos(t))
		Art.ellipse(ci, s, Arena.BASE_RADIUS, Arena.BASE_RADIUS, Color(Art.TEAM[t], 0.30), 0.0)
		Art.ring(ci, s, Arena.BASE_RADIUS, Color(Art.TEAM_DARK[t], 0.8), 8.0)
		for dx: float in [-150.0, 150.0]:
			var p := s + Vector2(dx, 100 if t == team else -100)
			Art.box(ci, p.x - 34, p.y - 22, 68, 44, Art.TEAM_DARK[t], 4.0)
			Art.box(ci, p.x - 28, p.y - 16, 56, 32, Art.CREAM, 0.0)
			ci.draw_rect(Rect2(p.x - 4, p.y - 12, 8, 24), Art.TEAM[t])
			ci.draw_rect(Rect2(p.x - 12, p.y - 4, 24, 8), Art.TEAM[t])
	# water
	for r in Arena.ROWS:
		for c in Arena.COLS:
			if world.arena.tile(c, r) == Arena.WATER:
				var q := Rect2(c * 80, r * 80, 80, 80)
				ci.draw_rect(q.grow(6), Color("6b5a49"))
	for r in Arena.ROWS:
		for c in Arena.COLS:
			if world.arena.tile(c, r) == Arena.WATER:
				ci.draw_rect(Rect2(c * 80, r * 80, 80, 80), Color("3f8f9e"))
				ci.draw_line(Vector2(c * 80 + 14, r * 80 + 28), Vector2(c * 80 + 44, r * 80 + 28), Color(1, 1, 1, 0.3), 4.0)
				ci.draw_line(Vector2(c * 80 + 38, r * 80 + 56), Vector2(c * 80 + 66, r * 80 + 56), Color(1, 1, 1, 0.2), 4.0)


func _draw_walls(ci: Layer) -> void:
	var top: Array[Color] = [Color("a5603f"), Color("7a93a4")]
	var front: Array[Color] = [Color("6e3a28"), Color("4a6070")]
	var a := world.arena
	var up := Vector2(0, -WALL_H)
	# frame around the map
	var s := Arena.SIZE
	for q: Rect2 in [Rect2(-60, -60, 60, s.y + 120), Rect2(s.x, -60, 60, s.y + 120)]:
		ci.draw_rect(q, Color("4a3a33"))
	ci.draw_rect(Rect2(-60, -60, s.x + 120, 60), Color("4a3a33"))
	ci.draw_rect(Rect2(-60, s.y, s.x + 120, 60), Color("4a3a33"))
	for r in Arena.ROWS:
		var side := _side_team(r * 80.0)
		for c in Arena.COLS:
			if a.tile(c, r) != Arena.WALL:
				continue
			var p := Vector2(c, r) * 80.0
			if a.tile(c, r + 1) != Arena.WALL:
				ci.draw_rect(Rect2(p + Vector2(0, 80), Vector2(80, 12)), Color(0, 0, 0, 0.18))
				ci.draw_rect(Rect2(p + Vector2(0, 80 - WALL_H), Vector2(80, WALL_H)), front[side])
				for i in 3:
					ci.draw_line(p + Vector2(20 + i * 20, 82 - WALL_H), p + Vector2(20 + i * 20, 79), front[side].darkened(0.25), 3.0)
			ci.draw_rect(Rect2(p + up, Vector2(80, 80)), top[side].lightened(0.05 if (r + c) % 2 == 0 else 0.0))
			if side == 0:
				for i in 3:
					ci.draw_line(p + up + Vector2(4, 20 + i * 20), p + up + Vector2(76, 20 + i * 20), top[side].darkened(0.13), 3.0)
			else:
				ci.draw_rect(Rect2(p + up + Vector2(12, 12), Vector2(56, 56)), top[side].lightened(0.1), false, 3.0)
				for b: Vector2 in [Vector2(12, 12), Vector2(68, 12), Vector2(12, 68), Vector2(68, 68)]:
					ci.draw_circle(p + up + b, 4.0, top[side].darkened(0.3))
	# outlines last, only on outer edges
	for r in Arena.ROWS:
		for c in Arena.COLS:
			if a.tile(c, r) != Arena.WALL:
				continue
			var p := Vector2(c, r) * 80.0
			var down := 0.0 if a.tile(c, r + 1) != Arena.WALL else -WALL_H
			if a.tile(c, r - 1) != Arena.WALL:
				ci.draw_line(p + up + Vector2(-2, 0), p + up + Vector2(82, 0), Art.INK, 4.0)
			if a.tile(c, r + 1) != Arena.WALL:
				ci.draw_line(p + Vector2(-2, 80), p + Vector2(82, 80), Art.INK, 4.0)
				ci.draw_line(p + Vector2(0, 80 - WALL_H), p + Vector2(80, 80 - WALL_H), top[_side_team(r * 80.0)].lightened(0.25), 3.0)
			if a.tile(c - 1, r) != Arena.WALL:
				ci.draw_line(p + up, p + Vector2(0, 80 + down), Art.INK, 4.0)
			if a.tile(c + 1, r) != Arena.WALL:
				ci.draw_line(p + up + Vector2(80, 0), p + Vector2(80, 80 + down), Art.INK, 4.0)


func _draw_bush(ci: Layer, id: int) -> void:
	var a := world.arena
	var spots: Array[Vector3] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = id + 11
	for r in Arena.ROWS:
		for c in Arena.COLS:
			if a.bush_ids[r * Arena.COLS + c] != id:
				continue
			for k: Vector2 in [Vector2(20, 18), Vector2(60, 22), Vector2(40, 42), Vector2(18, 62), Vector2(62, 60)]:
				spots.append(Vector3(c * 80 + k.x + rng.randf_range(-5, 5), r * 80 + k.y + rng.randf_range(-5, 5), rng.randf_range(25, 32)))
	for q in spots:
		ci.draw_circle(Vector2(q.x, q.y + 5), q.z + 4, Color("23391d"))
	for q in spots:
		ci.draw_circle(Vector2(q.x, q.y + 3), q.z, Color("3f7a35"))
	for q in spots:
		ci.draw_circle(Vector2(q.x - 3, q.y - 5), q.z * 0.72, Color("5fa045"))
	for q in spots:
		ci.draw_circle(Vector2(q.x - 7, q.y - 11), q.z * 0.3, Color("8cc862"))


# --- things on the floor, bullets -------------------------------------------

func _draw_floor_fx(ci: Layer) -> void:
	for t in 2:
		var ready := false
		for h in world.heroes:
			if h.team == t and h.teleporter != null and h.teleporter.build_t <= 0.0 and h.teleporter.atk_t <= 0.0:
				ready = true
		Art.pad(ci, vp(Arena.pad_pos(t)), t, time, ready)
	for u in world.units:
		if u.alive and u.kind == Unit.Kind.DISPENSER and u.build_t <= 0.0 and can_see(u):
			Art.ring(ci, vp(u.pos), 200, Color(Art.TEAM_LIGHT[u.team], 0.3), 4.0)
	var b := world.boss
	if b != null and b.windup > 0.0:
		var k := 1.0 - b.windup / 0.9
		ci.draw_circle(vp(b.pos), 240, Color(1, 0.25, 0.15, 0.22))
		ci.draw_circle(vp(b.pos), 240 * k, Color(1, 0.25, 0.15, 0.3))
		Art.ring(ci, vp(b.pos), 240, Color(1, 0.35, 0.2, 0.9), 6.0)
	# enemy tower range, when close to it
	for t in world.towers:
		if t.alive and t.team != team and me.alive and me.pos.distance_to(t.pos) < World.TOWER_RANGE + 260.0:
			var hot := t.target == me
			Art.ring(ci, vp(t.pos), World.TOWER_RANGE + me.radius, Color(1, 0.3, 0.2, 0.8 if hot else 0.35), 6.0 if hot else 4.0)
	for p in world.projs:
		if p.stuck:
			_draw_sticky(ci, vp(p.pos), p)
	_draw_aim(ci)


func _draw_sticky(ci: Layer, at: Vector2, p: Proj) -> void:
	for i in 6:
		var d := Vector2.from_angle(TAU * i / 6.0)
		ci.draw_line(at + d * 8, at + d * 16, Art.INK, 4.0)
	Art.ellipse(ci, at, 11, 11, Color("5a6140"))
	var armed := p.age > 0.55
	ci.draw_circle(at, 4.5, Art.TEAM_LIGHT[p.team] if armed and fmod(time, 0.6) < 0.4 else Art.TEAM_DARK[p.team])
	if p.owner == me:
		Art.ring(ci, at, p.splash, Color(Art.TEAM_LIGHT[team], 0.16), 3.0)


## Soft shape that shows where the player's shot will go.
func _draw_aim(ci: Layer) -> void:
	if not me.alive or frozen or me.air_t > 0.0:
		return
	var w := me.wpn
	var from := smooth(me)
	var aim := (mouse_view() - from).angle()
	var col := Color(1, 1, 1, 0.10)
	match String(w.kind):
		"pellets", "flame", "melee":
			var half: float = (w.arc if w.kind == "melee" else w.spread * (1.0 if w.kind == "flame" else 0.5)) * (0.5 if w.kind == "melee" else 1.0) + 0.03
			var pts := PackedVector2Array([from])
			for i in 11:
				pts.append(from + Vector2.from_angle(aim + lerpf(-half, half, i / 10.0)) * float(w.range))
			ci.draw_colored_polygon(pts, col)
		_:
			var reach: float = w.range
			if w.kind == "sticky":
				reach = minf(reach, from.distance_to(mouse_view()))
			var end := vp(world.arena.raycast(me.pos, vp(from + Vector2.from_angle(aim) * reach)))
			ci.draw_line(from + Vector2.from_angle(aim) * me.radius, end, col, 14.0)
			if w.has("splash"):
				Art.ring(ci, end, w.splash, Color(1, 1, 1, 0.16), 4.0)


func _draw_shots(ci: Layer) -> void:
	var f := 1.0 if frozen else Engine.get_physics_interpolation_fraction()
	for p in world.projs:
		if p.stuck or p.dead:
			continue
		var at := vp(p.prev_pos.lerp(p.pos, f))
		var dir := Vector2.from_angle(va(p.vel.angle()))
		var c := Art.TEAM_LIGHT[p.team]
		match p.kind:
			"pellet":
				ci.draw_line(at - dir * 16, at, Color("fff0b0") if not p.crit else c, 4.0)
			"bullet":
				ci.draw_line(at - dir * 22, at, Color("ffe08a"), 4.0)
			"syringe":
				ci.draw_line(at - dir * 14, at, Art.INK, 7.0)
				ci.draw_line(at - dir * 13, at - dir, Color("d6f5c0"), 4.0)
			"bolt", "arrow":
				ci.draw_line(at - dir * 34, at + dir * 4, Art.INK, 8.0)
				ci.draw_line(at - dir * 32, at + dir * 2, Art.CREAM if p.kind == "arrow" else c, 4.0)
			"rocket", "bossrocket":
				ci.draw_circle(at - dir * 20, randf_range(7, 11), Color("ffb23e"))
				ci.draw_line(at - dir * 17, at + dir * 11, Art.INK, 17.0)
				ci.draw_line(at - dir * 14, at + dir * 6, Art.TEAM[p.team], 11.0)
				ci.draw_line(at + dir * 5, at + dir * 9, Art.CREAM, 10.0)
			"flare":
				ci.draw_circle(at, 12, Color("ff7a2e"))
				ci.draw_circle(at, 6, Color("fff0a0"))
			"flame":
				var k := 1.0 - p.left / p.total
				ci.draw_circle(at, 8 + 20 * k, Color(1.0, lerpf(0.75, 0.3, k), 0.12, 0.75 * (1.0 - k * 0.75)))
				ci.draw_circle(at, 4 + 9 * k, Color(1.0, 0.92, 0.5, 0.8 * (1.0 - k)))
			"shell":
				ci.draw_circle(at, 13, Art.INK)
				ci.draw_circle(at, 10, c)
			"sticky":
				Art.ellipse(ci, at, 10, 10, Color("5a6140"))
				ci.draw_circle(at, 4, c)
			"grenade", "jarate", "milk":
				var k := 1.0 - p.lob_t / p.lob_total
				var high := at + Vector2(0, -sin(k * PI) * 110.0)
				Art.ellipse(ci, at, 9, 6, Color(0, 0, 0, 0.3), 0.0)
				var col: Color = {"grenade": Art.TEAM[p.team], "jarate": Color("f0c92e"), "milk": Color.WHITE}[p.kind]
				Art.ellipse(ci, high, 10, 10, col)


# --- effects ----------------------------------------------------------------

func _bit(pos: Vector2, vel: Vector2, life: float, size: float, col: Color, grow := 0.0) -> void:
	if _bits.size() < 500:
		_bits.append({"p": pos, "v": vel, "t": life, "max": life, "s": size, "c": col, "g": grow})


func _burst(pos: Vector2, n: int, speed: float, life: float, size: float, col: Color, grow := 0.0) -> void:
	for i in n:
		_bit(pos, Vector2.from_angle(randf() * TAU) * speed * randf_range(0.3, 1.0), life * randf_range(0.6, 1.0), size * randf_range(0.6, 1.2), col, grow)


func _mark(kind: String, life: float, data: Dictionary) -> void:
	data.kind = kind
	data.t = life
	data.max = life
	_marks.append(data)


func say(pos: Vector2, s: String, col: Color, size := 22, life := 0.9) -> void:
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
				_mark("tracer", 0.35 if e.big else 0.09, {"a": vp(e.a), "b": vp(e.b), "c": Art.TEAM_LIGHT[e.team], "w": 9.0 if e.big else 4.0})
			"boom":
				_mark("ring", 0.32, {"p": at, "r": e.r, "c": Color("ffd98a")})
				_burst(at, 10, 260.0, 0.45, 20.0, Color("ff9a35"), 24.0)
				_burst(at, 7, 140.0, 0.8, 18.0, Color(0.25, 0.2, 0.18, 0.55), 34.0)
				sfx.play("boom", far, 1.15 if e.r < 100 else 0.95)
				if far < 700.0:
					shake = maxf(shake, 9.0 * (1.0 - far / 700.0))
			"hit":
				_on_hit(e, at, far)
			"death":
				_on_death(e, at, far)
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
				var col := Color("f0c92e", 0.7) if e.kind == "jarate" else Color(1, 1, 1, 0.7)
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
				say(at, "BACKSTAB!", Art.GOLD, 34, 1.3)
			"block":
				_burst(at, 5, 220.0, 0.25, 6.0, Art.CREAM)
			"immune":
				if far < 900.0 and randf() < 0.15:
					say(at + Vector2(0, -50), "LOCKED: break the tower in front first", Art.CREAM, 20)
			"spark":
				_burst(at, 3, 160.0, 0.2, 4.0, Color("ffe08a"))
			"dash":
				_burst(at, 9, 130.0, 0.4, 13.0, Color(1, 1, 1, 0.5), 10.0)
				sfx.play("dash", far)
			"land":
				_burst(at, 10, 200.0, 0.35, 11.0, Color(0.9, 0.8, 0.65, 0.7), 14.0)
			"build":
				sfx.play("build", far)
			"teleport":
				_burst(at, 22, 220.0, 0.6, 9.0, Art.TEAM_LIGHT[team])
				sfx.play("warp", far)


func _on_shot(e: Dictionary, at: Vector2, far: float) -> void:
	var kind: String = e.kind
	if kind != "flame" and kind != "throw":
		_bit(at, Vector2.ZERO, 0.06, 15 if kind != "sentry" else 9, Color("fff2b8"))
	match kind:
		"rocket", "sticky", "tower": sfx.play("rocket", far, 1.0 if kind != "sticky" else 1.5)
		"rifle": sfx.play("rifle", far)
		"minigun", "sentry", "bullet": sfx.play("light", far, 0.8 if kind == "minigun" else 1.1)
		"flame": sfx.play("swing", far, 0.5)
		"throw", "bow", "bolt": sfx.play("swing", far, 1.3)
		_: sfx.play("gun", far)
	if e.id == me.id and kind in ["pellets", "rifle", "rocket"]:
		shake = maxf(shake, 3.0)


func _on_hit(e: Dictionary, at: Vector2, far: float) -> void:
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
			say(at, str(roundi(e.amt)), Art.GOLD if e.crit else Art.CREAM, 30 if e.crit else 25, 0.8)
			var n: Dictionary = _texts[-1]
			n.total = e.amt
			_numbers[e.id] = n
		sfx.play("crit" if e.crit else "hit", 0.0)
	elif e.id == me.id and e.amt >= 3.0:
		sfx.play("hurt", 0.0)
		shake = maxf(shake, minf(10.0, e.amt * 0.12))
	if e.amt >= 3.0 and far < 1300.0:
		_burst(at, 2, 190.0, 0.25, 5.0, Color("ffe08a") if e.team == 2 or e.src < 0 else Art.TEAM_LIGHT[e.team])


func _on_death(e: Dictionary, at: Vector2, far: float) -> void:
	var c := Art.TEAM[e.team]
	match e.kind:
		Unit.Kind.HERO:
			_burst(at, 22, 330.0, 0.7, 11.0, c)
			_burst(at, 8, 120.0, 0.7, 16.0, Color(1, 1, 1, 0.5), 20.0)
			sfx.play("die", far)
		Unit.Kind.MINION:
			_burst(at, 8, 240.0, 0.45, 7.0, Art.STEEL)
			_burst(at, 3, 200.0, 0.4, 7.0, c)
		_:
			_burst(at, 40, 480.0, 1.0, 18.0, Color("ff9a35"), 20.0)
			_burst(at, 24, 420.0, 1.1, 14.0, Art.STEEL)
			_mark("ring", 0.6, {"p": at, "r": e.radius * 4.0, "c": Color("ffd98a")})
			sfx.play("boom", far, 0.7)
			if far < 1300.0:
				shake = maxf(shake, 16.0)


func _step_fx(dt: float) -> void:
	for b in _bits:
		b.t -= dt
		b.p += b.v * dt
		b.v *= exp(-3.5 * dt)
		b.s += b.g * dt
	for m in _marks:
		m.t -= dt
	for s in _texts:
		s.t -= dt
		s.p.y -= 46.0 * dt
	var on := func(x: Dictionary) -> bool: return x.t > 0.0
	_bits = _bits.filter(on)
	_marks = _marks.filter(on)
	_texts = _texts.filter(on)
	# fire and healing leave small particles
	for u in world.units:
		if not u.alive or not can_see(u):
			continue
		if u.burn_t > 0.0 and randf() < dt * 22.0:
			_bit(smooth(u) + Vector2(randf_range(-14, 14), randf_range(-14, 14)), Vector2(0, -90), 0.45, 9, Color("ff9a35", 0.85))
	for h in world.heroes:
		if h.beam != null and h.alive and randf() < dt * 14.0:
			var q := smooth(h.beam) + Vector2(randf_range(-20, 20), randf_range(-16, 16))
			_marks.append({"kind": "plus", "p": q, "c": Art.GREEN, "t": 0.6, "max": 0.6})


func _draw_fx(ci: Layer) -> void:
	for h in world.heroes:
		if not h.alive or not can_see(h):
			continue
		if h.beam != null and h.beam.alive:
			var a := smooth(h) + Vector2.from_angle(va(h.aim)) * 30.0
			var b := smooth(h.beam)
			var mid := (a + b) * 0.5 + Vector2.from_angle(va(h.aim)) * a.distance_to(b) * 0.25
			var pts := PackedVector2Array()
			for i in 17:
				var k := i / 16.0
				pts.append(a.lerp(mid, k).lerp(mid.lerp(b, k), k) + Vector2(0, sin(k * 14.0 - time * 14.0) * 4.0))
			ci.draw_polyline(pts, Color(Art.TEAM[h.team], 0.45), 17.0)
			ci.draw_polyline(pts, Color(Art.TEAM_LIGHT[h.team].lightened(0.3), 0.9), 6.0)
		if h.scoped:
			var from := h.pos + Vector2.from_angle(h.aim) * 60.0
			var to := world.arena.raycast(h.pos, h.pos + Vector2.from_angle(h.aim) * float(h.wpn.range))
			ci.draw_line(vp(from), vp(to), Color(Art.TEAM_LIGHT[h.team], 0.25 + 0.5 * h.charge), 2.0 + 2.5 * h.charge)
			ci.draw_circle(vp(to), 5.0 + 4.0 * h.charge, Art.TEAM_LIGHT[h.team])
	for m in _marks:
		var k: float = m.t / m.max
		match m.kind:
			"ring":
				Art.ring(ci, m.p, m.r * (1.0 - k * 0.55), Color(m.c, k * 0.9), 4.0 + 12.0 * k)
			"arc":
				ci.draw_arc(m.p, m.r * 0.72, m.a - m.w * 0.5, m.a + m.w * 0.5, 18, Color(m.c, k * 0.75), m.r * 0.4 * k + 4.0)
			"tracer":
				ci.draw_line(m.a, m.b, Color(m.c, k), m.w * k + 1.0)
				ci.draw_line(m.a, m.b, Color(1, 1, 1, k), m.w * k * 0.4 + 0.5)
			"plus":
				var p: Vector2 = m.p + Vector2(0, -(1.0 - k) * 34.0)
				ci.draw_rect(Rect2(p.x - 2.5, p.y - 7, 5, 14), Color(m.c, k))
				ci.draw_rect(Rect2(p.x - 7, p.y - 2.5, 14, 5), Color(m.c, k))
	for b in _bits:
		var k: float = b.t / b.max
		ci.draw_circle(b.p, b.s * (0.5 + 0.5 * k), Color(b.c, b.c.a * k))


# --- health bars and names --------------------------------------------------

func _bar(ci: Layer, c: Vector2, w: float, h: float, part: float, col: Color, extra := 0.0) -> void:
	ci.draw_rect(Rect2(c.x - w * 0.5 - 3, c.y - 3, w + 6, h + 6), Art.INK)
	ci.draw_rect(Rect2(c.x - w * 0.5, c.y, w, h), Color("4a3a36"))
	ci.draw_rect(Rect2(c.x - w * 0.5, c.y, w * clampf(part, 0, 1), h), col)
	if extra > 0.0:
		ci.draw_rect(Rect2(c.x - w * 0.5, c.y, w * minf(extra, 1.0), h * 0.4), Color(1, 1, 1, 0.75))


func _draw_bars(ci: Layer) -> void:
	for u in world.units:
		if not u.alive or not can_see(u) or u is Hero:
			continue
		var p := smooth(u)
		var col := Art.GREEN if u.team == team else Color("e5523f")
		match u.kind:
			Unit.Kind.MINION:
				if u.hp < u.max_hp:
					_bar(ci, p + Vector2(0, -u.radius - 16), u.radius * 2.0, 5, u.hp_frac(), col)
			Unit.Kind.TOWER:
				_bar(ci, p + Vector2(0, -92), 110, 11, u.hp_frac(), col)
			Unit.Kind.CORE:
				_bar(ci, p + Vector2(0, -140), 190, 15, u.hp_frac(), col)
			Unit.Kind.BOSS:
				_bar(ci, p + Vector2(0, -112), 190, 14, u.hp_frac(), Art.TEAM_LIGHT[2])
				Art.text(ci, p + Vector2(0, -130), "BOSS", 22, Art.CREAM, 1, 7)
			_:
				if u.build_t <= 0.0:
					_bar(ci, p + Vector2(0, -48), 48, 6, u.hp_frac(), col)
	for h in world.heroes:
		if not h.alive or not can_see(h):
			continue
		var p := smooth(h)
		if h.air_t > 0.0:
			p.y -= 70.0 * sin(PI * (1.0 - h.air_t / h.air_total))
		var top := p + Vector2(0, -h.radius - 34)
		var ours := h.team == team or looks_friendly(h)
		var col := Color("8fe36b") if h == me else (Art.TEAM_LIGHT[team] if ours else Color("e5523f"))
		var shown: String = Defs.CLASSES[h.disguise].name if looks_friendly(h) else h.title
		if h == me and h.disguise != "":
			shown = "Disguised: " + Defs.CLASSES[h.disguise].name
		elif h == me:
			shown = "YOU"
		Art.text(ci, top + Vector2(0, -12), shown, 18, Art.CREAM if ours else Color("ffb3a3"), 1, 6)
		_bar(ci, top, 78, 9, h.hp_frac(), col, h.hp_frac() - 1.0)
		if h == me and h.uses_ammo():
			_draw_clip(ci, top + Vector2(0, 14), h)
		if h.cls == "medic" and ours and h.team == team:
			ci.draw_rect(Rect2(top.x - 39, top.y + 14, 78 * h.uber, 5), Art.GOLD)
		if h == me and h.cls == "sniper" and h.charge > 0.0:
			_bar(ci, p + Vector2(0, h.radius + 16), 90, 8, h.charge, Art.GOLD if h.charge < 1.0 else Color("ff6a3d"))
		if h == me and h.wpn.kind == "minigun" and h.spin > 0.0 and h.spin < 1.0:
			_bar(ci, p + Vector2(0, h.radius + 16), 60, 6, h.spin, Art.CREAM)
	for s in _texts:
		var k: float = minf(1.0, s.t / s.max * 2.0)
		Art.text(ci, s.p, s.s, s.size, Color(s.c, k), 1, 8)


## Small boxes under the player's health bar: bullets that are loaded now.
func _draw_clip(ci: Layer, at: Vector2, h: Hero) -> void:
	var n: int = h.wpn.clip
	ci.draw_rect(Rect2(at.x - 42, at.y - 3, 84, 11), Art.INK)
	if n > 12:
		ci.draw_rect(Rect2(at.x - 39, at.y, 78.0 * h.clip / n, 5), Art.GOLD)
		return
	var w := 78.0 / n
	for i in n:
		ci.draw_rect(Rect2(at.x - 39 + i * w + 1, at.y, w - 2, 5), Art.GOLD if i < h.clip else Color("5a4a3a"))
