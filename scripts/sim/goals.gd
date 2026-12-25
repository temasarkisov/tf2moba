class_name Goals
extends RefCounted
## Things to fight for next to the lanes: two supply points, four robot camps and the
## intelligence briefcase. The boss lives in world.gd; boss and briefcase take turns in the middle.

const POINT_RADIUS := 125.0
const POINT_TIME := 5.0        # one hero needs 5 s, two heroes need 3.3 s
const CAMP_FIRST := 25.0
const CAMP_AGAIN := 65.0
const CAMP_LEASH := 430.0
const CENTER_AGAIN := 75.0     # from boss to briefcase and from briefcase to boss
const INTEL_HOME := 20.0       # a lost briefcase goes back to the middle after this time
const INTEL_SLOW := 0.88
const PLANS_TIME := 60.0
const PLANS_POWER := 1.3       # damage against towers and core with the enemy's plans


class Point:
	var pos: Vector2
	var owner := -1            # team, -1 = nobody
	var taker := -1            # team that is capturing
	var part := 0.0            # 0..1
	var fight := false         # both teams stand on it
	var tick := 0.0


class Camp:
	var pos: Vector2
	var guards: Array[Unit] = []
	var wait := CAMP_FIRST


enum Intel { NONE, LYING, CARRIED }

var w: World
var points: Array[Point] = []
var camps: Array[Camp] = []
var intel := Intel.NONE
var intel_pos := Vector2.ZERO
var intel_t := 0.0
var carrier: Hero = null
var plans: Array[float] = [0.0, 0.0]     # until this time the team hits towers harder


func _init(world: World) -> void:
	w = world
	for i in 2:
		var p := Point.new()
		p.pos = Arena.point_pos(i)
		points.append(p)
	for i in 4:
		var c := Camp.new()
		c.pos = Arena.camp_pos(i)
		camps.append(c)


func dispose() -> void:
	carrier = null
	for c in camps:
		c.guards.clear()
	w = null


func step(dt: float) -> void:
	for p in points:
		_step_point(p, dt)
	for c in camps:
		_step_camp(c, dt)
	_step_intel(dt)


# --- supply points ----------------------------------------------------------

func _step_point(p: Point, dt: float) -> void:
	var on := [0, 0]
	for h in w.heroes:
		if h.alive and h.air_t <= 0.0 and h.cloak_t <= 0.0 and h.pos.distance_to(p.pos) < POINT_RADIUS:
			on[h.team] += 1
	p.fight = on[0] > 0 and on[1] > 0
	if not p.fight:
		var team := 0 if on[0] > 0 else (1 if on[1] > 0 else -1)
		if team < 0 or team == p.owner:
			p.part = maxf(0.0, p.part - dt / POINT_TIME)
		elif p.taker != team and p.part > 0.0:
			p.part = maxf(0.0, p.part - 2.0 * dt / POINT_TIME)
		else:
			p.taker = team
			p.part += dt / POINT_TIME * (1.0 + 0.5 * (on[team] - 1))
			if p.part >= 1.0:
				_captured(p, team)
	if p.owner < 0:
		return
	Levels.give_team(w, p.owner, Levels.XP_POINT_TIME * dt)
	p.tick -= dt
	var supply := p.tick <= 0.0
	if supply:
		p.tick = 1.0
	for h in w.heroes:
		if h.alive and h.team == p.owner and h.pos.distance_to(p.pos) < POINT_RADIUS and not p.fight:
			w.heal(h, h.max_hp * 0.05 * dt, null)
			if supply and h.add_ammo(0.1):
				w.event("resupply", {"pos": h.pos, "id": h.id})


func _captured(p: Point, team: int) -> void:
	p.owner = team
	p.part = 0.0
	p.taker = -1
	for h in w.heroes:
		if h.alive and h.team == team and h.pos.distance_to(p.pos) < POINT_RADIUS:
			Levels.give(w, h, Levels.XP_POINT)
	w.event("point", {"pos": p.pos, "team": team})


# --- robot camps ------------------------------------------------------------

func _step_camp(c: Camp, dt: float) -> void:
	if not c.guards.is_empty():
		return
	c.wait -= dt
	if c.wait > 0.0:
		return
	var out := -1.0 if c.pos.x < Arena.SIZE.x * 0.5 else 1.0
	var down := 1.0 if c.pos.y > Arena.SIZE.y * 0.5 else -1.0
	_add_guard(c, "brute", c.pos)
	_add_guard(c, "guard", c.pos + Vector2(56.0 * out, 40.0 * down))
	_add_guard(c, "guard", c.pos + Vector2(-56.0 * out, 40.0 * down))


func _add_guard(c: Camp, sub: String, at: Vector2) -> void:
	var g := Unit.new()
	g.id = w._new_id()
	g.kind = Unit.Kind.MINION
	g.sub = sub
	g.team = World.NEUTRAL
	g.power = 1.0 + w.time / 400.0
	g.max_hp = (420.0 if sub == "brute" else 140.0) * g.power
	g.hp = g.max_hp
	g.radius = 29.0 if sub == "brute" else 18.0
	g.pos = at
	g.prev_pos = at
	g.home = at
	g.aim = (Arena.BOSS_POS - at).angle()
	w.units.append(g)
	c.guards.append(g)


func _camp_of(g: Unit) -> Camp:
	for c in camps:
		if g in c.guards:
			return c
	return null


## Guards leave everybody in peace until somebody hurts one of them.
func step_guard(g: Unit, dt: float) -> void:
	g.think_t -= dt
	g.atk_t -= dt
	var c := _camp_of(g)
	if g.think_t <= 0.0 and c != null:
		g.think_t = 0.25
		g.target = null
		var best := INF
		for h in w.heroes:
			if not h.alive or h.pos.distance_to(c.pos) > CAMP_LEASH + 120.0 or not w.ai_sees(World.NEUTRAL, h, g.pos):
				continue
			var angry := false
			for o in c.guards:
				if o.attackers.get(h.id, -99.0) > w.time - 5.0:
					angry = true
			var d := h.pos.distance_to(g.pos)
			if angry and d < best:
				best = d
				g.target = h
	var goal := g.home
	var stop := 4.0
	if g.target != null and g.target.alive:
		var t := g.target
		goal = t.pos
		var reach := 300.0 if g.sub == "guard" else 34.0
		var gap := t.pos.distance_to(g.pos) - t.radius - g.radius
		g.aim = lerp_angle(g.aim, (t.pos - g.pos).angle(), 0.2)
		if gap <= reach and w.arena.clear_shot(g.pos, t.pos):
			goal = g.pos
			if g.atk_t <= 0.0 and g.stun_t <= 0.0:
				w._minion_attack(g, t)
		elif goal.distance_to(g.home) > CAMP_LEASH:
			goal = g.pos
	else:
		g.hp = minf(g.max_hp, g.hp + g.max_hp * 0.2 * dt)
	var to := goal - g.pos
	var speed := 175.0 if g.sub == "guard" else 150.0
	if g.slow_t > 0.0: speed *= g.slow_mul
	g.vel = to.normalized() * speed if to.length() > stop and g.stun_t <= 0.0 else Vector2.ZERO
	if g.target == null and g.vel != Vector2.ZERO:
		g.aim = lerp_angle(g.aim, g.vel.angle(), 0.12)
	g.pos = w.arena.resolve(g.pos + (g.vel + g.knock) * dt, g.radius)
	g.knock *= exp(-5.0 * dt)


## The last guard drops supplies for everybody who fought there.
func guard_died(g: Unit, by: Hero) -> void:
	var c := _camp_of(g)
	if c == null:
		return
	c.guards.erase(g)
	if not c.guards.is_empty():
		return
	c.wait = CAMP_AGAIN
	if by == null:
		return
	for h in w.heroes:
		if h.alive and h.team == by.team and h.pos.distance_to(g.pos) < 600.0:
			h.add_ammo(0.35)
			w.heal(h, h.max_hp * 0.25, null)
			w.event("salvage", {"pos": h.pos, "id": h.id})


# --- briefcase --------------------------------------------------------------

func drop_intel() -> void:
	intel = Intel.LYING
	intel_pos = Arena.BOSS_POS
	intel_t = 0.0
	w.event("intel", {"pos": intel_pos, "team": -1, "what": "ready"})
	w.notice("The intelligence is in the middle. Bring it to your base!")


func _step_intel(dt: float) -> void:
	if intel == Intel.NONE:
		return
	if intel == Intel.CARRIED:
		if not carrier.alive:
			_lose_intel()
			return
		intel_pos = carrier.pos
		carrier.reveal_t = maxf(carrier.reveal_t, 0.5)
		carrier.disguise = ""
		carrier.disguise_t = 0.0
		carrier.cloak_t = 0.0
		if carrier.pos.distance_to(Arena.spawn_pos(carrier.team)) < Arena.BASE_RADIUS:
			_deliver(carrier.team)
		return
	if intel_pos != Arena.BOSS_POS:
		intel_t += dt
		if intel_t > INTEL_HOME:
			intel_pos = Arena.BOSS_POS
			w.event("intel", {"pos": intel_pos, "team": -1, "what": "ready"})
	var best := INF
	var who: Hero = null
	for h in w.heroes:
		var d := h.pos.distance_to(intel_pos)
		if h.alive and h.air_t <= 0.0 and d < h.radius + 24.0 and d < best:
			best = d
			who = h
	if who != null:
		intel = Intel.CARRIED
		carrier = who
		who.intel = true
		w.event("intel", {"pos": who.pos, "team": who.team, "what": "taken"})
		w.notice("%s has the intelligence!" % World.TEAM_NAMES[who.team], who.team)


func _lose_intel() -> void:
	carrier.intel = false
	intel = Intel.LYING
	intel_t = 0.0
	intel_pos = w.arena.free_point(carrier.pos)
	w.event("intel", {"pos": intel_pos, "team": carrier.team, "what": "lost"})
	carrier = null


func _deliver(team: int) -> void:
	carrier.intel = false
	carrier = null
	intel = Intel.NONE
	plans[team] = w.time + PLANS_TIME
	Levels.give_team(w, team, Levels.XP_INTEL)
	w.boss_timer = CENTER_AGAIN
	w.event("intel", {"pos": Arena.spawn_pos(team), "team": team, "what": "home"})
	w.notice("%s knows the enemy's plans: more damage to towers for 1 minute." % World.TEAM_NAMES[team], team)


func has_plans(team: int) -> bool:
	return team < 2 and plans[team] > w.time
