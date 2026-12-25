class_name Bot
extends RefCounted
## Plays one hero. Looks at the World and fills in a Cmd, exactly like a player does.

var h: Hero
var w: World
var lane := 0
var goal := Vector2.ZERO
var target: Unit = null
var mode := "lane"         # lane, resupply, boss, carry, intel, errand
var point: Goals.Point = null    # errand: capture this supply point
var camp: Goals.Camp = null      # errand: destroy these camp robots
var errand_t := 0.0              # > 0: time left for the errand, < 0: wait before the next one
var path := PackedVector2Array()
var path_goal := Vector2.INF
var path_age := 0.0
var decide_t := 0.0
var strafe := 1.0
var strafe_t := 0.0
var err := 0.0
var err_t := 0.0
var trigger := false       # simple on/off switch for "press again" buttons
var hold_shot := 0.5
var look_t := 0            # ticks until the next line check
var direct := false        # true: the way to the goal is free


func _init(hero: Hero, world: World) -> void:
	h = hero
	w = world


func on_spawn() -> void:
	path.clear()
	target = null
	mode = "lane"
	_end_errand()
	_pick_lane()


## Go where fewer friends are; if equal, where the enemy pushed further.
func _pick_lane() -> void:
	var need := [0.0, 0.0]
	for o in w.heroes:
		if o == h or not o.alive or o.team != h.team:
			continue
		if o.bot != null:
			need[o.bot.lane] -= 1.0
		else:
			need[0 if o.pos.x < Arena.SIZE.x * 0.5 else 1] -= 0.8
	for t in w.towers:
		if t.team == h.team and not t.alive:
			need[t.lane] += 0.45
	need[0] += w.rng.randf_range(0.0, 0.3)
	need[1] += w.rng.randf_range(0.0, 0.3)
	lane = 0 if need[0] > need[1] else 1


func think(dt: float) -> Cmd:
	var c := Cmd.new()
	decide_t -= dt
	path_age += dt
	strafe_t -= dt
	err_t -= dt
	if strafe_t <= 0.0:
		strafe_t = w.rng.randf_range(0.5, 1.3)
		strafe = -strafe
	if err_t <= 0.0:
		err_t = 0.35
		err = w.rng.randf_range(-0.075, 0.075)
	if decide_t <= 0.0:
		decide_t = 0.2
		_decide()
	trigger = not trigger
	if not Levels.offer(h).is_empty():
		c.pick = 1 + w.rng.randi() % 2
	c.aim = h.pos + (h.vel if h.vel.length() > 10.0 else Arena.forward(h.team)) * 2.0
	c.move = _walk_to(goal)
	if target != null and target.alive:
		_combat(c)
	_kit(c)
	return c


# --- decisions --------------------------------------------------------------

func _decide() -> void:
	var fwd := Arena.forward(h.team)
	var in_base := h.pos.distance_to(Arena.spawn_pos(h.team)) < Arena.BASE_RADIUS
	var at_point := _own_point(Goals.POINT_RADIUS) != null
	if mode == "resupply" and h.hp_frac() > (0.7 if at_point else 0.92) and h.ammo_frac() > 0.9 and (h.cls != "engineer" or h.metal > 180.0):
		mode = "lane"
		_pick_lane()
	var low_ammo := h.ammo_frac() < 0.08 or (h.cls == "engineer" and h.metal < 40.0 and h.sentry == null)
	if in_base and (h.ammo_frac() < 0.9 or h.hp_frac() < 0.9):
		mode = "resupply"
	elif h.hp_frac() < 0.3 or low_ammo:
		mode = "resupply"
	elif mode != "resupply":
		mode = _pick_mode()
	if h.intel:
		mode = "carry"
	if mode != "errand" and errand_t > 0.0:
		_end_errand()

	target = _pick_target()
	if mode == "resupply":
		goal = Arena.spawn_pos(h.team)
		for m in w.heroes:  # a friendly dispenser on the way is better than a long walk
			var d := m.dispenser
			if m.team == h.team and d != null and d.alive and d.build_t <= 0.0:
				if d.pos.distance_to(h.pos) < goal.distance_to(h.pos) * 0.6:
					goal = d.pos + Vector2(50, 0)
		if low_ammo or at_point:  # a supply point is good for ammo, the base is better for health
			var p := _own_point(goal.distance_to(h.pos) * 0.6)
			if p != null and not p.fight:
				goal = p.pos
		return
	if mode == "carry":
		goal = Arena.spawn_pos(h.team)
		return
	if mode == "boss" and h.pos.distance_to(Arena.BOSS_POS) > float(h.def.pref) + 120.0:
		goal = Arena.BOSS_POS
	elif mode == "intel":
		goal = w.goals.intel_pos
	elif mode == "errand":
		goal = point.pos if point != null else camp.pos
		if point != null and target != null and target.pos.distance_to(point.pos) > 500.0:
			target = null
	else:
		goal = _lane_goal(fwd)
	if h.cls == "medic" and mode != "intel":
		var patient := _patient()
		if patient != null:
			goal = patient.pos - Vector2.from_angle(patient.aim) * 130.0
	if h.cls == "engineer" and h.items[1] == "wrench" and h.sentry != null and h.sentry.alive:
		# Stay close to the big sentry unless the front moved far away.
		if h.sentry.pos.distance_to(goal) < 750.0:
			goal = h.sentry.pos - fwd * 70.0
	if h.cls == "spy" and target is Hero and h.reveal_t <= 0.0 and target.pos.distance_to(h.pos) < 900.0:
		goal = target.pos - Vector2.from_angle(target.aim) * 55.0
	goal = _avoid_towers(goal)
	_maybe_take_teleporter(in_base)


func _pick_mode() -> String:
	var g := w.goals
	if g.intel != Goals.Intel.NONE and h.hp_frac() > 0.4 and not (g.carrier != null and g.carrier.team == h.team):
		# The closest bot takes the briefcase, two bots hunt an enemy who carries it.
		var mine := h.pos.distance_to(g.intel_pos)
		var closer := 0
		for o in w.heroes:
			if o != h and o.alive and o.team == h.team and o.pos.distance_to(g.intel_pos) < mine:
				closer += 1
		if closer < (1 if g.carrier == null else 2) and mine < (2600.0 if g.carrier == null else 1500.0):
			return "intel"
	if w.boss != null and w.boss_call[h.team] > w.time:
		return "boss"
	return "errand" if _errand() else "lane"


## Short trips away from the lane: capture a supply point or destroy a robot camp.
## Only one bot of a team does this at a time, so the lanes are not empty.
func _errand() -> bool:
	if errand_t > 0.0:
		errand_t -= 0.2
		var done := point.owner == h.team if point != null else camp.guards.is_empty()
		if errand_t > 0.0 and not done and h.hp_frac() > 0.4:
			return true
		_end_errand()
		return false
	errand_t += 0.2
	if errand_t < 0.0:
		return false
	errand_t = -2.0
	if h.cls == "medic" or h.hp_frac() < 0.6 or h.ammo_frac() < 0.4 or target is Hero or w.time < 20.0:
		return false
	for o in w.heroes:
		if o != h and o.team == h.team and o.alive and o.bot != null and o.bot.mode == "errand":
			return false
	var best := 1250.0
	for p in w.goals.points:
		var d := h.pos.distance_to(p.pos)
		if p.owner != h.team and d < best:
			best = d
			point = p
	for c in w.goals.camps:
		var d := h.pos.distance_to(c.pos) + 150.0
		var ours := absf(c.pos.y - Arena.core_pos(h.team).y) < Arena.SIZE.y * 0.5
		if not c.guards.is_empty() and d < best and (ours or w.kills[h.team] > w.kills[1 - h.team]):
			best = d
			camp = c
			point = null
	if point == null and camp == null:
		return false
	errand_t = 26.0
	return true


func _end_errand() -> void:
	point = null
	camp = null
	errand_t = -w.rng.randf_range(2.0, 6.0)


func _own_point(reach: float) -> Goals.Point:
	for p in w.goals.points:
		if p.owner == h.team and p.pos.distance_to(h.pos) < reach:
			return p
	return null


func _lane_goal(fwd: Vector2) -> Vector2:
	var x := Arena.LANE_X[lane]
	var front := -INF
	for u in w.units:
		if u.alive and u.kind == Unit.Kind.MINION and u.team == h.team and u.lane == lane:
			front = maxf(front, u.pos.y * fwd.y)
	var home := -INF  # the furthest own tower that still stands
	for t in w.towers:
		if t.alive and t.team == h.team and t.lane == lane:
			home = maxf(home, t.pos.y * fwd.y)
	if home == -INF:
		home = Arena.core_pos(h.team).y * fwd.y
	var y := maxf(front - minf(float(h.def.pref) * 0.5, 200.0), home + 60.0)
	var core_line := Arena.core_pos(1 - h.team).y * fwd.y
	if y > core_line - 400.0:  # end of the lane: turn to the core
		return Arena.core_pos(1 - h.team) + Vector2((x - Arena.SIZE.x * 0.5) * 0.35, 0) - fwd * 230.0
	return Vector2(x + strafe * 70.0, y * fwd.y)


## Never stand in tower range without robots to take the shots.
func _avoid_towers(p: Vector2) -> Vector2:
	for t in w.towers:
		if not t.alive or t.team == h.team or p.distance_to(t.pos) > World.TOWER_RANGE + 70.0:
			continue
		if t.cover < 2 or (t.target == h and h.hp_frac() < 0.6):
			return t.pos - Arena.forward(h.team) * (World.TOWER_RANGE + 130.0) + Vector2(Arena.LANE_X[t.lane] - t.pos.x, 0)
	return p


func _pick_target() -> Unit:
	var best: Unit = null
	var best_score := INF
	var sight := maxf(700.0, float(h.def.pref) + 350.0)
	for u: Unit in w.foes[h.team]:
		var d := h.pos.distance_to(u.pos) - u.radius
		if d > sight or not w.ai_sees(h.team, u, h.pos):
			continue
		var score := d
		match u.kind:
			Unit.Kind.HERO:
				score -= 260.0 + 200.0 * (1.0 - u.hp_frac())
				if u.uber_t > 0.0: score += 600.0
				if u.intel: score -= 700.0
			Unit.Kind.TOWER, Unit.Kind.CORE:
				if not w.structure_open(u): continue
				score += -120.0 if u.cover > 0 else 350.0
			Unit.Kind.BOSS:
				if mode != "boss": continue
				score -= 100.0
			Unit.Kind.SENTRY: score -= 60.0
			Unit.Kind.MINION:
				if u.team == World.NEUTRAL:
					var angry: bool = u.target == h and h.last_hurt < 2.0
					if not angry and (mode != "errand" or camp == null or not (u in camp.guards)): continue
				if h.cls == "spy" or h.cls == "sniper": score += 200.0
		if not w.arena.clear_shot(h.pos, u.pos):
			score += 250.0
		if score < best_score:
			best_score = score
			best = u
	return best


func _patient() -> Hero:
	var best: Hero = null
	var best_score := INF
	for m in w.heroes:
		if m == h or not m.alive or m.team != h.team or m.cls == "spy":
			continue
		var score := m.pos.distance_to(h.pos) + m.hp_frac() * 350.0
		if m.cls in ["heavy", "soldier", "demoman"]: score -= 250.0
		if m == h.beam: score -= 200.0
		if m.bot != null and m.bot.mode == "resupply": score += 700.0
		if score < best_score:
			best_score = score
			best = m
	return best


func _maybe_take_teleporter(in_base: bool) -> void:
	if not in_base:
		return
	for m in w.heroes:
		var t := m.teleporter
		if m.team == h.team and t != null and t.alive and t.build_t <= 0.0:
			var saved := h.pos.distance_to(goal) - t.pos.distance_to(goal)
			if saved > 900.0:
				goal = Arena.pad_pos(h.team)
				return


# --- walking ----------------------------------------------------------------

func _walk_to(p: Vector2) -> Vector2:
	if h.pos.distance_to(p) < 26.0:
		return Vector2.ZERO
	# The line checks are the slow part, so they run five times per second, not every tick.
	look_t -= 1
	if look_t <= 0:
		look_t = 6
		direct = h.pos.distance_to(p) < 500.0 and w.arena.walkable_line(h.pos, p)
		if direct:
			path.clear()
		while path.size() > 1 and w.arena.walkable_line(h.pos, path[1]):
			path.remove_at(0)
	if direct:
		return (p - h.pos).normalized()
	if path.is_empty() or path_age > 1.5 or path_goal.distance_to(p) > 160.0:
		if path_age > 0.35:
			path_age = 0.0
			path_goal = p
			path = w.arena.find_path(h.pos, p)
	while not path.is_empty() and h.pos.distance_to(path[0]) < 34.0:
		path.remove_at(0)
	if path.is_empty():
		return (p - h.pos).normalized()
	return (path[0] - h.pos).normalized()


# --- fighting ---------------------------------------------------------------

func _aim_at(u: Unit, speed: float) -> Vector2:
	var d := h.pos.distance_to(u.pos)
	var lead := u.vel * (d / speed) * 0.85 if speed > 0.0 else Vector2.ZERO
	var to := u.pos + lead - h.pos
	var wobble := err if u is Hero else err * 0.3
	return h.pos + to.rotated(wobble)


func _reach() -> float:
	return float(h.wpn.range)


func _combat(c: Cmd) -> void:
	var u := target
	var d := h.pos.distance_to(u.pos) - u.radius
	var see := w.arena.clear_shot(h.pos, u.pos)
	var wpn := h.wpn
	c.aim = _aim_at(u, wpn.get("speed", 0.0))
	var want := minf(float(h.def.pref), _reach() * 0.8)
	if wpn.kind == "melee": want = 40.0
	elif h.wpn.kind == "bow": want = 520.0
	if u.is_fixed(): want = maxf(want, minf(_reach() * 0.8, 380.0)) if wpn.kind != "melee" else 40.0

	# Movement in a fight. Spies and healing medics keep their own goal.
	var sneaking := h.cls == "spy" and h.reveal_t <= 0.0 and u is Hero
	if mode != "resupply" and mode != "carry" and not (mode == "errand" and point != null) and not (mode == "intel" and w.goals.carrier == null) and not sneaking and not (h.cls == "medic" and _patient() != null):
		var chase: bool = u.kind != Unit.Kind.HERO or h.hp_frac() > 0.45 or wpn.kind == "melee"
		var to := (u.pos - h.pos).normalized()
		if d > want * 1.15 and chase:
			var spot := _avoid_towers(u.pos)
			c.move = _walk_to(spot)
		elif d < want * 0.65 and wpn.kind != "melee":
			c.move = (-to + to.orthogonal() * strafe * 0.7).normalized()
		elif u is Hero:
			c.move = (to.orthogonal() * strafe + (goal - h.pos).normalized() * 0.3).normalized()
		elif not see:
			c.move = _walk_to(u.pos)
		else:
			c.move = Vector2.ZERO
		var safe := _avoid_towers(h.pos)
		if safe != h.pos:
			c.move = (safe - h.pos).normalized()

	# Shooting.
	if sneaking or h.cloak_t > 0.0:
		return
	match String(wpn.kind):
		"rifle":
			c.alt = see and d < _reach()
			var ready := h.charge >= hold_shot or (d < 380.0 and h.charge > 0.05) or not (u is Hero)
			if c.alt and ready and trigger and h.fire_t <= 0.0:
				c.fire = true
				hold_shot = w.rng.randf_range(0.35, 0.95)
		"bow":
			c.fire = see and d < _reach() and h.charge < 0.98
		"minigun":
			c.alt = d < _reach() * 1.1 and see
			c.fire = c.alt and d < _reach()
		"sticky":
			c.fire = d < 600.0 and h.stickies.size() < 7
		"melee":
			c.fire = d < 95.0
		"flame":
			c.fire = d < 285.0 and see
		_:
			c.fire = see and d < _reach() * 0.95


func _press(ready: bool) -> bool:
	return ready and trigger


func _kit(c: Cmd) -> void:
	var u := target if target != null and target.alive else null
	var enemy: Hero = u if u is Hero else null
	var d := h.pos.distance_to(u.pos) if u != null else INF
	var hurt := h.hp_frac() < 0.4 and h.last_hurt < 1.5
	match h.cls:
		"scout":
			c.ability = _press(enemy != null and (hurt or (d > 300.0 and d < 600.0)) and h.cd_ability <= 0.0)
			if h.items[1] == "bonk":
				c.alt = _press(hurt and h.cd_alt <= 0.0)
			else:
				c.alt = _press(enemy != null and d < 480.0 and h.cd_alt <= 0.0)
		"soldier":
			var jump := false
			if h.cd_ability <= 0.0 and h.hp > 75.0:
				jump = enemy != null and enemy.hp_frac() < 0.5 and d > 520.0 and d < 900.0
				if h.items[1] == "gunboats" and u == null and h.pos.distance_to(goal) > 900.0:
					jump = h.ammo_frac() > 0.7
			if mode == "resupply" and enemy != null and h.hp > 45.0 and d < 500.0:
				jump = true
			c.ability = _press(jump)
			c.alt = _press(h.rage >= 1.0 and enemy != null)
		"pyro":
			if h.items[1] == "flare":
				c.ability = _press(enemy != null and d < 850.0 and (d > 280.0 or enemy.burn_t > 0.0) and h.cd_ability <= 0.0)
			else:
				c.ability = _press(enemy != null and h.cd_ability <= 0.0 and d > 320.0 and d < 620.0 and h.hp_frac() > 0.4)
			if h.cd_alt <= 0.0 and h.clip > 60:
				for p in w.projs:
					if p.team != h.team and p.kind in ["rocket", "bossrocket", "arrow", "bolt", "flare"] \
							and p.pos.distance_to(h.pos) < 210.0 and p.vel.dot(h.pos - p.pos) > 0.0:
						c.aim = p.pos
						c.alt = _press(w.rng.randf() < 0.35)
						break
		"demoman":
			if h.wpn.kind == "sticky":
				c.alt = _press(_should_detonate(u))
			if h.items[1] == "targe":
				c.ability = _press(enemy != null and d > 170.0 and d < 540.0 and h.cd_ability <= 0.0 and w.arena.walkable_line(h.pos, enemy.pos))
			else:
				c.ability = _press(u != null and d < 580.0 and h.cd_ability <= 0.0 and (enemy != null or h.gear_ammo > 5))
		"heavy":
			if h.items[1] == "sandwich":
				c.ability = _press(h.hp_frac() < 0.55 and h.last_hurt > 1.5 and h.cd_ability <= 0.0)
			else:
				c.ability = (u == null and h.pos.distance_to(goal) > 300.0) or (mode == "resupply" and h.last_hurt > 1.0)
				if c.ability: c.fire = false; c.alt = false
		"engineer":
			_engineer(c, u)
		"medic":
			var p := _patient()
			var near := p != null and p.pos.distance_to(h.pos) < World.HEAL_RANGE
			c.alt = near and (p.hp < p.max_hp * 1.25 or h.uber < 1.0 or h.uber_t > 0.0 or h.crit_t > 0.0)
			if near and u == null:
				c.aim = p.pos
			if h.uber >= 1.0:
				var danger := hurt or (near and p.hp_frac() < 0.5 and p.last_hurt < 1.0)
				if h.items[1] == "kritzkrieg":
					danger = near and p.target_in_range(w)
				c.ability = _press(danger)
		"sniper":
			if h.items[1] == "jarate":
				c.ability = _press(enemy != null and d < 540.0 and h.cd_ability <= 0.0)
		"spy":
			_spy(c, u, enemy, d)


func _should_detonate(u: Unit) -> bool:
	var ready := 0
	for p in h.stickies:
		if not p.stuck or p.age < 0.6:
			continue
		ready += 1
		if p.pos.distance_to(h.pos) < p.splash + 40.0 and not (mode == "resupply" and h.hp > 60.0):
			return false  # too close to ourselves
	if ready == 0:
		return false
	for p in h.stickies:
		if not p.stuck or p.age < 0.6:
			continue
		for e: Unit in w.foes[h.team]:
			if e.kind == Unit.Kind.HERO and e.pos.distance_to(p.pos) < 95.0 and w.ai_sees(h.team, e, h.pos):
				return true
	if u != null and not (u is Hero):
		var close := 0
		for p in h.stickies:
			if p.stuck and p.age > 0.6 and p.pos.distance_to(u.pos) < p.splash + u.radius * 0.7:
				close += 1
		return close >= (3 if u.is_fixed() else 2)
	return false


func _engineer(c: Cmd, u: Unit) -> void:
	var fwd := Arena.forward(h.team)
	var at_front := h.pos.distance_to(goal) < 260.0 or (u != null and h.pos.distance_to(u.pos) < 480.0)
	if h.pos.distance_to(Arena.spawn_pos(h.team)) < 900.0:
		return
	var s := h.sentry
	var far: bool = s != null and s.pos.distance_to(h.pos) > (520.0 if s.sub == "mini" else 1000.0)
	if at_front and (s == null or far) and h.metal >= h.gear.cost and h.cd_alt <= 0.0:
		if u == null: c.aim = h.pos + fwd * 80.0
		c.alt = _press(true)
	elif at_front and s != null and h.metal >= Defs.TELEPORTER_COST and h.cd_special <= 0.0 \
			and (h.teleporter == null or h.teleporter.pos.distance_to(h.pos) > 1300.0):
		c.special = _press(true)
	elif at_front and s != null and h.metal >= Defs.DISPENSER_COST and h.cd_ability <= 0.0 \
			and (h.dispenser == null or h.dispenser.pos.distance_to(h.pos) > 900.0):
		c.ability = _press(true)


func _spy(c: Cmd, u: Unit, enemy: Hero, d: float) -> void:
	if h.disguise == "" and h.disguise_t <= 0.0 and h.cd_special <= 0.0 and h.last_hurt > 2.0 and (enemy == null or d > 500.0):
		c.special = _press(true)
	if h.items[1] == "deadringer":
		c.ability = _press(not h.ringer and h.cd_ability <= 0.0 and h.cloak_t <= 0.0 and enemy != null)
	else:
		var need := (enemy != null and d < 560.0 and d > 170.0 and h.reveal_t <= 0.0) or (h.hp_frac() < 0.4 and h.last_hurt < 1.0)
		c.ability = _press(need and h.cd_ability <= 0.0 and h.cloak_t <= 0.0)
	if u == null:
		return
	var reach := d - u.radius
	if enemy != null and reach < 66.0:
		c.aim = enemy.pos
		if w.is_behind(h, enemy) or enemy.hp < 34.0:
			c.alt = _press(true)
	elif enemy == null and reach < 60.0 and u.kind == Unit.Kind.MINION:
		c.aim = u.pos
		c.alt = _press(true)
