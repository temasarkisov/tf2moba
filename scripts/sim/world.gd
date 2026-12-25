class_name World
extends RefCounted
## The whole match, without any drawing. Call step() at a fixed rate.
## The view reads the public state and the `events` list.

const NEUTRAL := 2
const TEAM_NAMES: Array[String] = ["RED", "BLU"]

const WAVE_EVERY := 22.0
const OVERTIME := 360.0         # from now on every wave has a giant
const CRUMBLE := 600.0          # from now on towers and cores get weaker, so every match ends
const BOSS_FIRST := 90.0
const BOSS_LEASH := 620.0
const TOWER_RANGE := 500.0
const HEAL_RANGE := 400.0

## Online: effects that a guest shows at once for their own actions. The host does not send them again.
const PICTURES: Array[String] = ["shot", "tracer", "boom", "swing", "airblast", "ring", "splash", "dash", "land", "build",
	"spark", "resupply"]

var arena := Arena.new()
var rng := RandomNumberGenerator.new()
var time := 0.0
var units: Array[Unit] = []
var heroes: Array[Hero] = []
var projs: Array[Proj] = []
var foes: Array = [[], [], []]   # living enemies of team 0, 1 and of the boss
var cores: Array[Unit] = []
var towers: Array[Unit] = []
var goals := Goals.new(self)     # supply points, robot camps, briefcase
var boss: Unit = null
var boss_timer := BOSS_FIRST     # until the next thing in the middle
var next_is_boss := true         # boss and briefcase take turns
var wave_timer := 6.0
var wave := 0
var giants: Array[int] = [0, 0]
var boss_call: Array[float] = [0.0, 0.0]  # bots of this team go to the boss until this time
var call_timer := 0.0
var kills: Array[int] = [0, 0]
var winner := -1
var events: Array[Dictionary] = []
var flip := false
var tick := 1.0 / 60.0          # length of this step
var _next_id := 1
var _next_shot := 1
var _shot_rng := RandomNumberGenerator.new()

# Online play, see scripts/net/. Without friends nothing of this is used.
var lag: Lag = null             # host: hides the delay of the guests
var acting: Hero = null         # host: the guest whose command runs now
var guess := 0                  # guest: 1 = show my own action before the host answers, 2 = repeat it silently
var cmd_no := 0                 # guest: number of the command that runs now
var jumps := {}                 # guest: command number -> my sticky jump, so it can be repeated


# --- setup ------------------------------------------------------------------

## roster: [{team, cls, items, human, nick}]
func setup(roster: Array[Dictionary], rng_seed := 0) -> void:
	if rng_seed != 0:
		rng.seed = rng_seed
	else:
		rng.randomize()
	cores.resize(2)
	for team in 2:
		cores[team] = _add_fixed(Unit.Kind.CORE, team, Arena.core_pos(team), 1500.0, 92.0)
		for lane in 2:
			for tier in 2:
				var t := _add_fixed(Unit.Kind.TOWER, team, Arena.tower_pos(team, lane, tier),
					1250.0 if tier == 0 else 1000.0, 50.0)
				t.lane = lane
				t.tier = tier
				towers.append(t)
	for entry in roster:
		var h := Hero.new()
		h.id = _new_id()
		h.kind = Unit.Kind.HERO
		h.team = entry.team
		h.nick = entry.get("nick", "")
		h.equip(entry.cls, entry.items)
		if not entry.get("human", false):
			h.bot = Bot.new(h, self)
		heroes.append(h)
		units.append(h)
		_spawn_hero(h)
	_refresh_lists()


## Breaks reference loops so memory is freed after the match.
func dispose() -> void:
	for u in units:
		u.target = null
		u.owner = null
		u.burn_src = null
	for h in heroes:
		h.bot = null
		h.seat = null
		h.beam = null
		h.sentry = null
		h.dispenser = null
		h.teleporter = null
		h.stickies.clear()
	for p in projs:
		p.owner = null
		p.home_on = null
	goals.dispose()
	units.clear()
	projs.clear()
	foes = [[], [], []]
	acting = null
	if lag != null:
		lag.dispose()
		lag = null


func _new_id() -> int:
	_next_id += 1
	return _next_id


func _add_fixed(kind: Unit.Kind, team: int, pos: Vector2, hp: float, radius: float) -> Unit:
	var u := Unit.new()
	u.id = _new_id()
	u.kind = kind
	u.team = team
	u.pos = pos
	u.prev_pos = pos
	u.hp = hp
	u.max_hp = hp
	u.radius = radius
	u.aim = Arena.forward(team).angle() if team < 2 else 0.0
	units.append(u)
	if u.is_structure():
		arena.set_blocked(pos, radius + 30.0, true)
	return u


func _spawn_hero(h: Hero) -> void:
	if h.next_cls != "":
		_remove_buildings(h)
		h.equip(h.next_cls, h.next_items)
		h.next_cls = ""
		h.uber = 0.0
		h.rage = 0.0
	h.reset_for_spawn()
	h.pos = Arena.spawn_pos(h.team) + Vector2(rng.randf_range(-110, 110), rng.randf_range(-50, 50))
	h.prev_pos = h.pos
	h.aim = Arena.forward(h.team).angle()
	if h.bot:
		h.bot.on_spawn()


func event(type: String, data := {}) -> void:
	if guess == 2 or (guess == 1 and type not in PICTURES):
		return
	if acting != null and type in PICTURES:
		data.skip = acting.id   # this guest sees it already
	data.t = type
	events.append(data)


func notice(text: String, team := -1) -> void:
	event("notice", {"text": text, "team": team})


# --- main loop --------------------------------------------------------------

func step(dt: float, cmds: Dictionary = {}) -> void:
	for u in units:
		u.prev_pos = u.pos
	if winner >= 0:
		return
	time += dt
	tick = dt
	_step_waves(dt)
	_step_boss_timer(dt)
	goals.step(dt)
	Levels.step(self, dt)
	_refresh_lists()
	# Change the order every tick, so no team always strikes first.
	flip = not flip
	var hero_order := heroes.duplicate()
	var unit_order := units.duplicate()
	if flip:
		hero_order.reverse()
		unit_order.reverse()
	for h: Hero in hero_order:
		if h.seat != null:
			h.seat.run(dt)
			continue
		var c: Cmd = h.bot.think(dt) if h.bot and h.alive else cmds.get(h.id)
		if c == null:
			c = Cmd.new()
			c.aim = h.pos + Vector2.from_angle(h.aim) * 100.0
		_step_hero(h, c, dt)
	for u: Unit in unit_order:
		if not u.alive or u.kind == Unit.Kind.HERO:
			continue
		u.tick_status(dt)
		_step_burn(u, dt)
		match u.kind:
			Unit.Kind.MINION:
				if u.team == NEUTRAL: goals.step_guard(u, dt)
				else: _step_minion(u, dt)
			Unit.Kind.TOWER: _step_tower(u, dt)
			Unit.Kind.CORE: _step_core(u, dt)
			Unit.Kind.BOSS: _step_boss(u, dt)
			Unit.Kind.SENTRY: _step_sentry(u, dt)
			Unit.Kind.DISPENSER: _step_dispenser(u, dt)
			Unit.Kind.TELEPORTER: _step_teleporter(u, dt)
	_step_projectiles(dt)
	_separate()
	if lag != null:
		lag.after_step()
	for i in range(units.size() - 1, -1, -1):
		if not units[i].alive and units[i].kind != Unit.Kind.HERO:
			units.remove_at(i)


func _refresh_lists() -> void:
	foes = [[], [], []]
	for u in units:
		if not u.alive:
			continue
		for t in 3:
			if u.team != t and not (t == NEUTRAL and u.is_fixed()):
				foes[t].append(u)
	for u in units:
		if not u.alive:
			continue
		u.bush = arena.bush_at(u.pos) if u.air_t <= 0.0 else -1
		for t in 2:
			if u.team == t or u.is_structure() or u.kind == Unit.Kind.MINION:
				u.hidden[t] = false
				u.seen[t] = true
				continue
			u.hidden[t] = _is_hidden(u, t)
			u.seen[t] = not u.hidden[t] and _near_team(u, t, 1000.0)


func _is_hidden(u: Unit, from_team: int) -> bool:
	if u.jar_t > 0.0 or u.burn_t > 0.0:
		return false
	if u is Hero and u.cloak_t > 0.0:
		return not _hero_near(u.pos, from_team, 60.0)
	if u.bush < 0 or u.reveal_t > 0.0:
		return false
	return not _hero_near(u.pos, from_team, 170.0)


func _hero_near(p: Vector2, team: int, dist: float) -> bool:
	for h in heroes:
		if h.alive and h.team == team and h.pos.distance_squared_to(p) < dist * dist:
			return true
	return false


func _near_team(u: Unit, team: int, dist: float) -> bool:
	for o in units:
		if o.alive and o.team == team and o.pos.distance_squared_to(u.pos) < dist * dist:
			return true
	return false


## Can computer-controlled things of this team shoot at u?
func ai_sees(team: int, u: Unit, from: Vector2) -> bool:
	if not u.alive or u.hidden[team] if team < 2 else not u.alive:
		return false
	if u is Hero and u.disguise != "" and u.reveal_t <= 0.0:
		return u.pos.distance_to(from) < 110.0
	return true


func structure_open(u: Unit) -> bool:
	if u.kind == Unit.Kind.TOWER:
		if u.tier == 0:
			return true
		for t in towers:
			if t.team == u.team and t.lane == u.lane and t.tier == 0:
				return not t.alive
	if u.kind == Unit.Kind.CORE:
		for t in towers:
			if t.team == u.team and t.tier == 1 and not t.alive:
				return true
		return false
	return true


# --- damage and healing -----------------------------------------------------

func credit(src: Unit) -> Hero:
	if src == null:
		return null
	if src is Hero:
		return src
	return src.owner


func damage(t: Unit, amt: float, src: Unit, weapon: String, crit := false) -> float:
	if guess or not t.alive or amt <= 0.0 or winner >= 0:
		return 0.0
	if t.uber_t > 0.0:
		event("block", {"pos": t.pos})
		return 0.0
	var by := credit(src)
	if t.is_structure():
		if not structure_open(t):
			event("immune", {"pos": t.pos})
			return 0.0
		if t.cover == 0:  # no enemy robots close: the armor is up
			amt *= 0.35
		if src != null and goals.has_plans(src.team):
			amt *= Goals.PLANS_POWER
		amt *= 1.0 + maxf(0.0, time - CRUMBLE) / 200.0
	elif by != null:
		amt *= by.strength()
	if src != null and src.crit_t > 0.0:
		crit = true
	if crit:
		amt *= Defs.CRIT
	elif t.jar_t > 0.0 or (src != null and src.buff_t > 0.0):
		amt *= Defs.MINICRIT
	if t is Hero:
		var th: Hero = t
		if th.items[1] == "targe" and weapon in ["rocket", "directhit", "sticky", "grenade", "flamethrower", "backburner", "flare", "burn", "boss"]:
			amt *= 0.75
		if th.sprint:
			amt *= 1.2
		amt *= float(th.mods.get("hurt", 1.0))
		if th.ringer and src != null and src != t:
			th.ringer = false
			th.cloak_t = 4.0
			th.cd_ability = th.gear.cd
			th.disguise = ""
			amt *= 0.25
			event("kill", {"killer": by.title if by else _unit_name(src), "killer_team": src.team,
				"victim": th.title, "victim_team": th.team, "weapon": weapon, "pos": th.pos, "victim_id": -1})
		th.last_hurt = 0.0
	amt = minf(amt, t.hp)
	t.hp -= amt
	t.hit_flash = 0.1
	t.reveal_t = maxf(t.reveal_t, 1.0)
	if by != null and by != t:
		t.attackers[by.id] = time
		by.damage_done += amt
		if by.items[1] == "banner" and by.buff_t <= 0.0 and not t.is_structure():
			by.rage = minf(1.0, by.rage + amt / by.gear.need)
		if t.milk_t > 0.0:
			heal(by, amt * 0.4, null)
		if t is Hero and by.mods.has("leech"):
			heal(by, amt * float(by.mods.leech), null)
	event("hit", {"pos": t.pos, "amt": amt, "crit": crit, "src": by.id if by else -1, "id": t.id, "team": t.team})
	if t.hp <= 0.001:
		_die(t, src, weapon)
	return amt


func heal(t: Unit, amt: float, src: Hero, cap := 1.0) -> float:
	if guess or not t.alive:
		return 0.0
	var room := t.max_hp * cap - t.hp
	if room <= 0.0:
		return 0.0
	amt = minf(amt, room)
	t.hp += amt
	if src != null and src != t:
		src.healing_done += amt
	return amt


func _unit_name(u: Unit) -> String:
	if u == null:
		return "Fire"
	match u.kind:
		Unit.Kind.MINION:
			if u.team == NEUTRAL: return "Camp Robot"
			return "Giant Robot" if u.sub == "giant" else "Robot"
		Unit.Kind.TOWER: return "Tower"
		Unit.Kind.BOSS: return "Boss"
		Unit.Kind.SENTRY: return "Sentry"
		Unit.Kind.CORE: return "Base"
	return "?"


func _die(t: Unit, src: Unit, weapon: String) -> void:
	t.alive = false
	t.hp = 0.0
	var by := credit(src)
	event("death", {"pos": t.pos, "kind": t.kind, "team": t.team, "radius": t.radius, "id": t.id})
	match t.kind:
		Unit.Kind.HERO:
			_hero_died(t, src, by, weapon)
		Unit.Kind.TOWER:
			arena.set_blocked(t.pos, t.radius + 30.0, false)
			notice("%s lost a tower!" % TEAM_NAMES[t.team], t.team)
		Unit.Kind.CORE:
			winner = 1 - t.team
			event("win", {"team": winner})
		Unit.Kind.BOSS:
			boss = null
			boss_timer = Goals.CENTER_AGAIN
			var team := by.team if by else 0
			giants[team] += 1
			for h in heroes:
				if h.team == team and h.alive:
					h.refill()
					heal(h, h.max_hp * 0.5, null)
			notice("%s killed the boss! Giant robots join both lanes." % TEAM_NAMES[team], 1 - team)
		Unit.Kind.SENTRY:
			var o := t.owner
			if o != null and o.items[0] == "frontier":
				o.crit_shots = mini(6, o.crit_shots + 3)
	if t.kind == Unit.Kind.MINION and t.team == NEUTRAL:
		goals.guard_died(t, by)
	Levels.unit_died(self, t, by)
	if t.is_building() and t.owner != null:
		if t.owner.sentry == t: t.owner.sentry = null
		if t.owner.dispenser == t: t.owner.dispenser = null
		if t.owner.teleporter == t: t.owner.teleporter = null


func _hero_died(h: Hero, src: Unit, by: Hero, weapon: String) -> void:
	h.deaths += 1
	h.respawn_t = minf(14.0, 6.0 + time / 60.0)
	h.killer_text = by.title if by and by != h else _unit_name(src)
	for p in h.stickies:
		p.dead = true
	h.stickies.clear()
	h.beam = null
	# The last enemy hero who hurt the victim gets the kill, even if a tower finished it.
	if by == null or by == h:
		by = null
		var latest := time - 6.0
		for id: int in h.attackers:
			if h.attackers[id] > latest:
				latest = h.attackers[id]
				by = hero_by_id(id)
	if by != null and by.team != h.team:
		by.kills += 1
		kills[by.team] += 1
		Levels.hero_died(self, h, by)
		if by.items[0] == "eyelander" and by.alive and by.heads < 4:
			by.heads += 1
			by.max_hp += 15.0
			heal(by, 60.0, null)
		if src != null and src.kind == Unit.Kind.SENTRY and by.items[0] == "frontier":
			by.crit_shots = mini(6, by.crit_shots + 3)
		for id: int in h.attackers:
			if id != by.id and h.attackers[id] > time - 8.0:
				var a := hero_by_id(id)
				if a != null and a.team == by.team:
					a.assists += 1
		for m in heroes:
			if m.beam == by and m.team == by.team:
				m.assists += 1
	event("kill", {"killer": by.title if by else h.killer_text, "killer_team": by.team if by else 1 - h.team,
		"victim": h.title, "victim_team": h.team, "weapon": weapon, "pos": h.pos, "victim_id": h.id,
		"killer_id": by.id if by else -1})


func hero_by_id(id: int) -> Hero:
	for h in heroes:
		if h.id == id:
			return h
	return null


func _step_burn(u: Unit, dt: float) -> void:
	if u.burn_t <= 0.0:
		return
	u.burn_t -= dt
	u.burn_tick -= dt
	if u.burn_tick <= 0.0:
		u.burn_tick = 0.5
		damage(u, 3.0, u.burn_src, "burn")


func ignite(u: Unit, src: Unit, secs: float) -> void:
	if guess or u.is_fixed() or u.uber_t > 0.0 or not u.alive:
		return
	if u is Hero and u.cls == "pyro":
		return
	u.burn_t = maxf(u.burn_t, secs)
	u.burn_src = src


func push(u: Unit, v: Vector2) -> void:
	if guess or u.is_fixed() or u.kind == Unit.Kind.BOSS or u.sub == "giant" or u.uber_t > 0.0:
		return
	u.knock = (u.knock + v).limit_length(1400.0)


## Throws a hero through the air, over walls.
func launch(h: Hero, dir: Vector2, dist: float, secs: float) -> void:
	var land := arena.free_point(h.pos + dir.normalized() * dist)
	h.air_t = secs
	h.air_total = secs
	h.air_vel = (land - h.pos) / secs
	h.knock = Vector2.ZERO


func explode(at: Vector2, radius: float, dmg: float, src: Unit, team: int, weapon: String,
		crit := false, direct: Unit = null, throw_allies := false) -> void:
	event("boom", {"pos": at, "r": radius, "team": team})
	for u: Unit in foes[team]:
		if u.lag > 0.0 and u != direct:
			lag.when_seen(u, _blast.bind(u, at, radius, dmg, src, weapon, crit, direct))
		else:
			_blast(u, at, radius, dmg, src, weapon, crit, direct)
	if not (src is Hero) or not src.alive:
		return
	var me: Hero = src
	if throw_allies:
		for h in heroes:
			if not h.alive or h.team != team or h.air_t > 0.0 or h.pos.distance_to(at) > radius + h.radius:
				continue
			if guess and h != me:
				continue
			var dir := h.pos - at
			if dir.length() < 6.0:
				dir = Vector2.from_angle(h.aim)
			launch(h, dir, 430.0, 0.5)
			if h == me:
				_self_hurt(h, 30.0)
				if guess:
					jumps[cmd_no] = h.air_vel
	elif me.team == team and not guess:
		if me.lag > 0.0:
			lag.when_seen(me, _own_blast.bind(me, at, radius, dmg))
		else:
			_own_blast(me, at, radius, dmg)


## An explosion reaches one enemy.
func _blast(u: Unit, at: Vector2, radius: float, dmg: float, src: Unit, weapon: String, crit: bool, direct: Unit) -> void:
	if not u.alive:
		return
	var d := u.pos.distance_to(at)
	if u != direct and (d > radius + u.radius or not arena.clear_shot(at, u.pos)):
		return
	var part := 1.0 if u == direct else lerpf(1.0, 0.5, clampf((d - u.radius) / radius, 0.0, 1.0))
	damage(u, dmg * part, src, weapon, crit)
	push(u, (u.pos - at).normalized() * 260.0 * part)


func _own_blast(me: Hero, at: Vector2, radius: float, dmg: float) -> void:
	if me.alive and me.air_t <= 0.0 and me.pos.distance_to(at) < radius + me.radius * 0.5:
		_self_hurt(me, dmg * 0.4)
		push(me, (me.pos - at).normalized() * 420.0)


## Damage you do to yourself never kills you.
func _self_hurt(h: Hero, amt: float) -> void:
	if h.uber_t > 0.0:
		return
	h.hp = maxf(1.0, h.hp - amt)
	h.hit_flash = 0.1
	h.last_hurt = 0.0


# --- heroes -----------------------------------------------------------------

func _step_hero(h: Hero, c: Cmd, dt: float) -> void:
	if c.pick > 0:
		Levels.pick(self, h, c.pick - 1)
	if not h.alive:
		h.respawn_t -= dt
		if h.respawn_t <= 0.0 and not guess:
			_spawn_hero(h)
		return
	_hero_timers(h, dt)
	_step_burn(h, dt)
	if not h.alive:
		return
	var press_fire := c.fire and not h.was_fire
	var press_alt := c.alt and not h.was_alt
	var press_ability := c.ability and not h.was_ability
	var press_special := c.special and not h.was_special
	h.was_fire = c.fire
	h.was_alt = c.alt
	h.was_ability = c.ability
	h.was_special = c.special
	var to := c.aim - h.pos
	h.aim_dist = to.length()
	if h.aim_dist > 4.0 and h.stun_t <= 0.0:
		h.aim = to.angle() if h.shield_t <= 0.0 else rotate_toward(h.aim, to.angle(), 2.4 * dt)
	h.scoped = false
	h.sprint = false
	if h.stun_t <= 0.0:
		_hero_abilities(h, c, press_alt, press_ability, press_special, dt)
		_hero_weapon(h, c, press_fire, dt)
	else:
		h.beam = null
		h.spin = maxf(0.0, h.spin - dt * 2.0)
	_hero_move(h, c, dt)
	_hero_base(h, dt)


func _hero_timers(h: Hero, dt: float) -> void:
	h.tick_status(dt)
	h.last_hurt += dt
	h.fire_t = maxf(-dt, h.fire_t - dt)  # keeps the leftover, so fast guns fire at their exact rate
	h.cd_alt = maxf(0.0, h.cd_alt - dt)
	h.cd_special = maxf(0.0, h.cd_special - dt)
	if h.cloak_t <= 0.0 and not h.ringer:
		h.cd_ability = maxf(0.0, h.cd_ability - dt)
	h.cloak_t = maxf(0.0, h.cloak_t - dt)
	h.bonk_t = maxf(0.0, h.bonk_t - dt)
	h.razor_cd = maxf(0.0, h.razor_cd - dt)
	h.shield_crit_t = maxf(0.0, h.shield_crit_t - dt)
	h.swing_t = maxf(0.0, h.swing_t - dt)
	if h.eat_t > 0.0:
		h.eat_t -= dt
		heal(h, 140.0 / 2.5 * dt, null)
	if h.disguise_t > 0.0:
		h.disguise_t -= dt
		if h.disguise_t <= 0.0 and not guess:
			var pool: Array[Hero] = []
			for e in heroes:
				if e.team != h.team:
					pool.append(e)
			if not pool.is_empty():
				var model: Hero = pool[rng.randi() % pool.size()]
				h.disguise = model.cls
				h.disguise_items = model.items.duplicate()
				h.disguise_title = model.title
	if h.hp > h.max_hp:  # extra health from a Medic fades
		h.hp = maxf(h.max_hp, h.hp - 8.0 * dt)


func _hero_move(h: Hero, c: Cmd, dt: float) -> void:
	if h.air_t > 0.0:
		h.air_t -= dt
		h.vel = h.air_vel
		h.pos += h.air_vel * dt
		if h.air_t <= 0.0:
			h.air_t = 0.0
			h.pos = arena.resolve(h.pos, h.radius)
			event("land", {"pos": h.pos})
			if h.jet:
				h.jet = false
				event("ring", {"pos": h.pos, "r": 170.0})
				for u: Unit in foes[h.team]:
					if u.alive and u.pos.distance_to(h.pos) < 170.0 + u.radius:
						damage(u, 25.0, h, "jetpack")
						push(u, (u.pos - h.pos).normalized() * 900.0)
		return
	var v := c.move.limit_length(1.0) * h.speed()
	if h.stun_t > 0.0:
		v = Vector2.ZERO
	if h.dash_t > 0.0:
		h.dash_t -= dt
		v = h.dash_vel
	if h.shield_t > 0.0:
		h.shield_t -= dt
		v = Vector2.from_angle(h.aim) * 700.0
		for u: Unit in foes[h.team]:
			if u.alive and u.pos.distance_to(h.pos) < u.radius + h.radius + 8.0 and not u.is_fixed():
				damage(u, 40.0, h, "targe")
				push(u, Vector2.from_angle(h.aim) * 700.0)
				if u.kind == Unit.Kind.HERO:
					h.shield_t = 0.0
					break
	h.vel = v
	h.pos = arena.resolve(h.pos + (v + h.knock) * dt, h.radius)
	h.knock *= exp(-5.0 * dt)
	if h.knock.length_squared() < 100.0:
		h.knock = Vector2.ZERO


## Own base: health and ammo. Enemy base: strong damage.
func _hero_base(h: Hero, dt: float) -> void:
	if h.pos.distance_to(Arena.spawn_pos(1 - h.team)) < Arena.BASE_RADIUS:
		damage(h, 140.0 * dt, cores[1 - h.team], "base")
		return
	if h.pos.distance_to(Arena.spawn_pos(h.team)) > Arena.BASE_RADIUS:
		h.pad_t = 0.0
		return
	heal(h, h.max_hp * 0.4 * dt, null)
	h.reload_t -= dt
	h.burn_t = 0.0
	if h.ammo_frac() < 1.0 or h.metal < Defs.METAL_MAX or h.gear_ammo < h.gear.get("ammo", 0):
		h.pad_t += dt
		if h.pad_t > 0.25:
			h.pad_t = 0.0
			if h.add_ammo(0.25):
				event("resupply", {"pos": h.pos, "id": h.id})
			if h.wpn.reserve > 0:
				h.clip = mini(h.wpn.clip, h.clip + ceili(h.wpn.clip * 0.25))


func reveal(h: Hero) -> void:
	h.reveal_t = 1.2
	h.disguise = ""
	h.disguise_t = 0.0
	h.cloak_t = 0.0


func _hero_abilities(h: Hero, c: Cmd, p_alt: bool, p_ability: bool, p_special: bool, dt: float) -> void:
	var dir := Vector2.from_angle(h.aim)
	var move_dir := c.move.normalized() if c.move.length() > 0.1 else dir
	match h.cls:
		"scout":
			if p_ability and h.cd_ability <= 0.0:
				h.cd_ability = 3.0 * float(h.mods.get("dash", 1.0))
				h.dash_t = 0.2
				h.dash_vel = move_dir * 1250.0
				event("dash", {"pos": h.pos})
			if p_alt and h.cd_alt <= 0.0 and h.bonk_t <= 0.0:
				h.cd_alt = h.gear.cd
				if h.items[1] == "bonk":
					h.bonk_t = 3.0
					h.uber_t = 3.0
				else:
					_throw(h, "milk", c.aim, 520.0, 0.0, 135.0)
		"soldier":
			if p_ability and h.cd_ability <= 0.0 and h.air_t <= 0.0 and h.clip + h.reserve > 0:
				h.cd_ability = 1.2
				if h.clip > 0: h.clip -= 1
				else: h.reserve -= 1
				reveal(h)
				explode(h.pos, 120.0, 40.0, null, h.team, "rocket")
				_self_hurt(h, 16.0 if h.items[1] == "gunboats" else 40.0)
				launch(h, move_dir, 480.0, 0.55)
			if p_alt and h.items[1] == "banner" and h.rage >= 1.0:
				h.rage = 0.0
				event("ring", {"pos": h.pos, "r": 420.0})
				for m in heroes:
					if m.alive and m.team == h.team and m.pos.distance_to(h.pos) < 420.0 and (m == h or not guess):
						m.buff_t = 8.0
		"pyro":
			if p_alt and h.cd_alt <= 0.0 and h.clip >= h.wpn.blast_cost:
				h.clip -= h.wpn.blast_cost
				h.cd_alt = 0.75
				h.fire_t = 0.35
				reveal(h)
				_airblast(h, dir)
			if p_ability and h.cd_ability <= 0.0:
				if h.items[1] == "flare" and h.gear_ammo > 0:
					h.gear_ammo -= 1
					h.cd_ability = h.gear.cd
					reveal(h)
					var p := _shoot(h, "flare", h.aim, 1100.0, 1000.0, 22.0, "flare")
					p.burn = 5.0
					p.radius = 9.0
				elif h.items[1] == "jetpack" and h.air_t <= 0.0:
					h.cd_ability = h.gear.cd
					h.jet = true
					launch(h, move_dir, 540.0, 0.7)
					event("dash", {"pos": h.pos})
		"demoman":
			if h.wpn.kind == "sticky" and p_alt:
				_detonate(h)
			elif h.wpn.kind == "melee" and p_alt:
				p_ability = true
			if p_ability and h.cd_ability <= 0.0:
				if h.items[1] == "targe":
					h.cd_ability = h.gear.cd
					h.shield_t = 0.75
					h.shield_crit_t = 1.6
					event("dash", {"pos": h.pos})
				elif h.gear_ammo > 0:
					h.gear_ammo -= 1
					h.cd_ability = h.gear.cd
					reveal(h)
					_throw(h, "grenade", c.aim, h.gear.range, h.gear.dmg, h.gear.splash)
		"heavy":
			if h.items[1] == "gloves":
				h.sprint = c.ability and c.move.length() > 0.1
			elif p_ability and h.cd_ability <= 0.0 and h.eat_t <= 0.0:
				h.cd_ability = h.gear.cd
				h.eat_t = 2.5
		"engineer":
			if p_alt and h.cd_alt <= 0.0:
				_build(h, Unit.Kind.SENTRY)
			if p_ability and h.cd_ability <= 0.0:
				_build(h, Unit.Kind.DISPENSER)
			if p_special and h.cd_special <= 0.0:
				_build(h, Unit.Kind.TELEPORTER)
			_repair(h, dt)
		"medic":
			_heal_beam(h, c, dt)
			if p_ability and h.uber >= 1.0:
				h.uber = 0.0
				event("ring", {"pos": h.pos, "r": 90.0})
				if h.items[1] == "medigun": h.uber_t = 5.0
				else: h.crit_t = 6.0
		"sniper":
			if p_ability and h.items[1] == "jarate" and h.cd_ability <= 0.0:
				h.cd_ability = h.gear.cd
				reveal(h)
				_throw(h, "jarate", c.aim, 560.0, 0.0, 145.0)
		"spy":
			if p_alt and h.cd_alt <= 0.0 and h.air_t <= 0.0:
				h.cd_alt = 0.8
				_stab(h)
			if p_ability:
				if h.items[1] == "deadringer":
					if h.ringer: h.ringer = false
					elif h.cd_ability <= 0.0 and h.cloak_t <= 0.0: h.ringer = true
				elif h.cloak_t > 0.0:
					h.cloak_t = 0.0
				elif h.cd_ability <= 0.0:
					h.cloak_t = 4.5
					h.cd_ability = h.gear.cd
			if p_special and h.cd_special <= 0.0 and h.disguise == "":
				h.cd_special = 6.0
				h.disguise_t = 1.0


func _airblast(h: Hero, dir: Vector2) -> void:
	event("airblast", {"pos": h.pos, "angle": h.aim})
	for p in projs:
		if p.team == h.team or p.dead or p.kind in ["flame", "pellet", "bullet"]:
			continue
		var d := p.pos - h.pos
		if d.length() < 270.0 and absf(dir.angle_to(d)) < 0.65:
			p.turn += 1
			if p.stuck or p.lob_t >= 0.0:
				p.dead = p.lob_t >= 0.0
				if p.stuck:
					p.pos = arena.raycast(p.pos, p.pos + dir * 220.0) - dir * 6.0
				continue
			p.team = h.team
			p.owner = h
			p.vel = dir * maxf(p.vel.length(), 700.0)
			p.left = 900.0
			p.home_on = null
			p.hit.clear()
			_anchor(p)
			event("block", {"pos": p.pos})
	for u: Unit in foes[h.team]:
		var d := u.pos - h.pos
		if u.alive and d.length() < 250.0 + u.radius and absf(dir.angle_to(d)) < 0.6 and arena.clear_shot(h.pos, u.pos):
			push(u, dir * 1000.0)
			if not guess: u.reveal_t = 1.0
	for m in heroes:
		var d := m.pos - h.pos
		if m != h and m.alive and m.team == h.team and d.length() < 270.0 and absf(dir.angle_to(d)) < 0.65:
			m.burn_t = 0.0


func _heal_beam(h: Hero, c: Cmd, dt: float) -> void:
	if not c.alt:
		h.beam = null
	else:
		if h.beam != null and (not h.beam.alive or h.beam.pos.distance_to(h.pos) > HEAL_RANGE
				or not arena.clear_shot(h.pos, h.beam.pos)):
			h.beam = null
		if h.beam == null:
			var best := INF
			for m in heroes:
				if m == h or not m.alive or m.team != h.team or m.pos.distance_to(h.pos) > HEAL_RANGE - 20.0:
					continue
				var score := m.pos.distance_to(c.aim)
				if score < best and arena.clear_shot(h.pos, m.pos):
					best = score
					h.beam = m
	if h.beam == null:
		return
	h.disguise = ""
	h.reveal_t = maxf(h.reveal_t, 0.3)
	var rate := 33.0 * h.strength() * float(h.mods.get("heal", 1.0)) * (1.8 if h.beam.last_hurt > 6.0 else 1.0)
	var hurt := h.beam.hp < h.beam.max_hp * 1.3
	heal(h.beam, rate * dt, h, 1.3)
	if not guess: h.beam.burn_t = maxf(0.0, h.beam.burn_t - dt)
	if h.uber_t <= 0.0 and h.crit_t <= 0.0:
		h.uber = minf(1.0, h.uber + dt / h.gear.fill * (1.0 if hurt else 0.5))
	elif guess:
		pass
	elif h.items[1] == "medigun":
		h.beam.uber_t = maxf(h.beam.uber_t, minf(h.uber_t, 0.3))
	else:
		h.beam.crit_t = maxf(h.beam.crit_t, minf(h.crit_t, 0.3))


func is_behind(attacker: Unit, victim: Unit) -> bool:
	var back := Vector2.from_angle(victim.aim + PI)
	return absf(back.angle_to(attacker.pos - victim.pos)) < 1.25


func _stab(h: Hero) -> void:
	var dir := Vector2.from_angle(h.aim)
	var best: Unit = null
	var best_d := INF
	for u: Unit in foes[h.team]:
		var d := u.pos - h.pos
		if u.alive and d.length() - u.radius < 72.0 and absf(dir.angle_to(d)) < 0.9 and d.length() < best_d:
			best_d = d.length()
			best = u
	reveal(h)
	h.swing_t = 0.2
	event("swing", {"pos": h.pos, "angle": h.aim, "range": 80.0, "arc": 1.2, "team": h.team})
	if best == null or guess:
		return
	if best is Hero and is_behind(h, best):
		var v: Hero = best
		if v.items[1] == "razorback" and v.razor_cd <= 0.0:
			v.razor_cd = 30.0
			h.stun_t = 1.0
			event("block", {"pos": v.pos})
			return
		event("backstab", {"pos": v.pos})
		damage(v, 240.0, h, "backstab")
	elif best.kind == Unit.Kind.MINION:
		damage(best, 110.0, h, "knife")
	elif best.is_building():
		damage(best, 75.0, h, "knife")
	else:
		damage(best, 34.0, h, "knife")


func _hero_weapon(h: Hero, c: Cmd, pressed: bool, dt: float) -> void:
	var w := h.wpn
	var kind: String = w.kind
	if kind == "minigun":
		var want: bool = (c.fire or c.alt) and h.can_attack() and h.air_t <= 0.0 and h.clip > 0
		h.spin = clampf(h.spin + dt / (w.spin if want else -0.5), 0.0, 1.0)
		if want and c.fire and h.spin >= 1.0 and h.fire_t <= 0.0:
			_fire(h)
		elif c.fire and h.clip <= 0:
			_fists(h)
		return
	if kind == "rifle":
		h.scoped = c.alt and h.can_attack() and h.clip > 0
		if h.scoped and h.fire_t <= 0.0:
			h.charge = minf(1.0, h.charge + dt / w.charge)
		elif not h.scoped:
			h.charge = 0.0
	elif kind == "bow":
		if h.clip <= 0 or not h.can_attack():
			h.charge = 0.0
		elif c.fire and h.fire_t <= 0.0:
			h.charge = minf(1.0, h.charge + dt / w.charge)
			return
		elif h.charge > 0.0 and not c.fire:
			_fire(h)
			h.charge = 0.0
			return
		if not c.fire or h.clip > 0:
			return
	if c.fire and h.fire_t <= 0.0 and h.can_attack():
		if kind == "melee":
			_swing(h, w.dmg, w.range, w.arc, w.rate, h.items[0])
			return
		if h.clip > 0:
			if kind != "rifle" or pressed:
				_fire(h)
				h.reload_t = w.get("reload", 0.0) + 0.15
			return
		if h.reserve <= 0:
			_fists(h)
			return
	if w.reserve > 0 and h.clip < w.clip and h.reserve > 0 and h.fire_t <= 0.0 and h.eat_t <= 0.0:
		h.reload_t -= dt
		if h.reload_t <= 0.0:
			var n: int = mini(h.reserve, w.clip - h.clip) if w.get("reload_all", false) else 1
			h.clip += n
			h.reserve -= n
			h.reload_t = w.reload


## No ammo left: weak punches until you go home.
func _fists(h: Hero) -> void:
	if h.fire_t <= 0.0 and h.can_attack():
		_swing(h, 24.0, 78.0, 1.4, 0.8, "fists")


func _swing(h: Hero, dmg: float, reach: float, arc: float, rate: float, weapon: String) -> void:
	reveal(h)
	h.fire_t = rate
	h.swing_t = 0.2
	var crit := h.shield_crit_t > 0.0
	h.shield_crit_t = 0.0
	event("swing", {"pos": h.pos, "angle": h.aim, "range": reach, "arc": arc, "team": h.team})
	var dir := Vector2.from_angle(h.aim)
	for u: Unit in foes[h.team]:
		var d := u.pos - h.pos
		if u.alive and d.length() - u.radius < reach and absf(dir.angle_to(d)) < arc * 0.5 + 0.2 and arena.clear_shot(h.pos, u.pos):
			damage(u, dmg, h, weapon, crit)


func _muzzle(h: Hero) -> Vector2:
	var m := h.pos + Vector2.from_angle(h.aim) * (h.radius + 14.0)
	return m if h.air_t > 0.0 or arena.clear_shot(h.pos, m) else h.pos


func _shoot(h: Hero, kind: String, angle: float, speed: float, reach: float, dmg: float, weapon: String) -> Proj:
	var p := Proj.new()
	p.kind = kind
	p.team = h.team
	p.owner = h
	p.weapon = weapon
	p.pos = _muzzle(h)
	p.vel = Vector2.from_angle(angle) * speed
	p.left = reach
	p.total = reach
	p.dmg = dmg
	_add_proj(p)
	return p


func _add_proj(p: Proj) -> void:
	p.prev_pos = p.pos
	_anchor(p)
	if guess:
		p.guess = cmd_no
		if guess == 2:
			return
	else:
		p.id = _next_shot
		_next_shot = _next_shot % 65000 + 1
	projs.append(p)


## Notes where and when a shot starts to fly straight. Guests draw it from these numbers.
func _anchor(p: Proj) -> void:
	p.from = p.pos
	p.born = time - tick
	p.reach = p.left


## The spread of one shot. It depends only on the hero and the number of the shot,
## so a guest and the host get the same bullets.
func _dice(h: Hero) -> RandomNumberGenerator:
	h.shots = h.shots % 65000 + 1
	_shot_rng.seed = hash(Vector2i(h.id, h.shots))
	return _shot_rng


func _fire(h: Hero) -> void:
	var w := h.wpn
	var id := h.items[0]
	reveal(h)
	h.clip -= 1
	h.fire_t = minf(h.fire_t, 0.0) + w.rate
	var crit := false
	if h.crit_shots > 0:
		h.crit_shots -= 1
		crit = true
	event("shot", {"pos": _muzzle(h), "kind": w.kind, "id": h.id, "angle": h.aim})
	var dice := _dice(h)
	match w.kind:
		"pellets":
			for i in int(w.n):
				var a: float = h.aim + w.spread * ((i + 0.5) / w.n - 0.5) + dice.randf_range(-0.02, 0.02)
				var p := _shoot(h, "pellet", a, w.speed * dice.randf_range(0.92, 1.08), w.range, w.dmg, id)
				p.falloff = true
				p.crit = crit
				p.push = w.get("push", 0.0)
		"rocket":
			var p := _shoot(h, "rocket", h.aim, w.speed, w.range, w.dmg, id)
			p.splash = w.splash
			p.radius = 9.0
		"sticky":
			var p := _shoot(h, "sticky", h.aim, w.speed, clampf(h.aim_dist - h.radius, 30.0, w.range), w.dmg, id)
			p.splash = w.splash
			p.radius = 10.0
			if guess != 2: h.stickies.append(p)
			if h.stickies.size() > 8:
				h.stickies[0].dead = true
				h.stickies.remove_at(0)
		"minigun", "bullet":
			var p := _shoot(h, w.get("look", "bullet"), h.aim + dice.randf_range(-w.spread, w.spread), w.speed, w.range, w.dmg, id)
			p.falloff = w.kind == "minigun" or w.get("falloff", false)
		"flame":
			var p := _shoot(h, "flame", h.aim + dice.randf_range(-w.spread, w.spread), w.speed, w.range, w.dmg, id)
			p.radius = 20.0
			p.pierce = true
			p.burn = 4.0
			p.back_crit = w.get("back_crit", false)
		"bolt":
			var p := _shoot(h, "bolt", h.aim, w.speed, w.range, w.dmg, id)
			p.radius = 9.0
			p.heals = true
		"bow":
			var p := _shoot(h, "arrow", h.aim, w.speed + 450.0 * h.charge, w.range, lerpf(w.dmg, w.dmg_full, h.charge), id)
			p.radius = 9.0
		"rifle":
			_snipe(h, w)


func _snipe(h: Hero, w: Dictionary) -> void:
	var from := h.pos
	var to := from + Vector2.from_angle(h.aim) * float(w.range)
	if h.air_t <= 0.0:
		to = arena.raycast(from, to)
	var dmg: float = lerpf(w.dmg, w.dmg_full, h.charge)
	var full := h.charge >= 0.99
	h.charge = 0.0
	var order: Array = []
	for u: Unit in foes[h.team]:
		var near := Geometry2D.get_closest_point_to_segment(u.pos, from, to)
		if near.distance_to(u.pos) < u.radius + 6.0:
			order.append([from.distance_to(near), u, near])
	order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for hit: Array in order:
		var u: Unit = hit[1]
		damage(u, dmg, h, "rifle")
		# A full charge goes through robots, so a lane of robots is not a perfect shield.
		if not full or u.kind != Unit.Kind.MINION:
			to = hit[2]
			break
	event("tracer", {"a": _muzzle(h), "b": to, "team": h.team, "big": full})


func _throw(h: Hero, kind: String, at: Vector2, reach: float, dmg: float, splash: float) -> void:
	var land := h.pos + (at - h.pos).limit_length(reach)
	var p := Proj.new()
	p.kind = kind
	p.weapon = kind
	p.team = h.team
	p.owner = h
	p.pos = h.pos
	p.lob_total = clampf(h.pos.distance_to(land) / 800.0, 0.3, 0.8)
	p.lob_t = p.lob_total
	p.vel = (land - h.pos) / p.lob_total
	p.dmg = dmg
	p.splash = splash
	p.radius = 10.0
	_add_proj(p)
	event("shot", {"pos": h.pos, "kind": "throw", "id": h.id, "angle": h.aim})


func _detonate(h: Hero) -> void:
	if guess == 2:
		if jumps.has(cmd_no) and h.air_t <= 0.0:
			h.air_t = 0.5
			h.air_total = 0.5
			h.air_vel = jumps[cmd_no]
			h.knock = Vector2.ZERO
			_self_hurt(h, 30.0)
		return
	var any := false
	for p: Proj in h.stickies.duplicate():
		if p.stuck and p.age > 0.55:
			any = true
			p.dead = true
			p.gone = time
			h.stickies.erase(p)
			explode(p.pos, p.splash, p.dmg, h, h.team, "sticky", false, null, true)
	if any:
		h.reveal_t = 1.2


# --- engineer buildings -----------------------------------------------------

func _build(h: Hero, kind: Unit.Kind) -> void:
	var cost: int = Defs.DISPENSER_COST
	if kind == Unit.Kind.SENTRY: cost = h.gear.cost
	elif kind == Unit.Kind.TELEPORTER: cost = Defs.TELEPORTER_COST
	if h.metal < cost or h.air_t > 0.0:
		return
	h.metal -= cost
	if guess:
		if kind == Unit.Kind.SENTRY: h.cd_alt = 1.0
		elif kind == Unit.Kind.DISPENSER: h.cd_ability = 1.0
		else: h.cd_special = 1.0
		event("build", {"pos": h.pos})
		return
	var at := arena.free_point(h.pos + Vector2.from_angle(h.aim) * 72.0)
	if not arena.clear_shot(h.pos, at):
		at = h.pos
	var u: Unit
	match kind:
		Unit.Kind.SENTRY:
			_scrap(h.sentry)
			h.cd_alt = 1.0
			u = _add_fixed(kind, h.team, at, h.gear.sentry_hp, 24.0)
			u.sub = "mini" if h.items[1] == "gunslinger" else "full"
			u.build_total = h.gear.build
			u.ammo = 150.0
			h.sentry = u
		Unit.Kind.DISPENSER:
			_scrap(h.dispenser)
			h.cd_ability = 1.0
			u = _add_fixed(kind, h.team, at, 180.0, 22.0)
			u.build_total = 2.0
			h.dispenser = u
		Unit.Kind.TELEPORTER:
			_scrap(h.teleporter)
			h.cd_special = 1.0
			u = _add_fixed(kind, h.team, h.pos, 140.0, 26.0)
			u.build_total = 2.0
			h.teleporter = u
	u.owner = h
	u.build_t = u.build_total
	u.aim = h.aim
	event("build", {"pos": u.pos})


func _scrap(b: Unit) -> void:
	if b != null and b.alive:
		b.alive = false
		event("death", {"pos": b.pos, "kind": b.kind, "team": b.team, "radius": b.radius, "id": b.id})


func _remove_buildings(h: Hero) -> void:
	_scrap(h.sentry)
	_scrap(h.dispenser)
	_scrap(h.teleporter)
	h.sentry = null
	h.dispenser = null
	h.teleporter = null


## Stand next to your buildings: metal turns into repairs and sentry bullets.
func _repair(h: Hero, dt: float) -> void:
	if guess:
		return
	for b: Unit in [h.sentry, h.dispenser, h.teleporter]:
		if b == null or not b.alive or b.build_t > 0.0 or b.pos.distance_to(h.pos) > 115.0 or h.metal <= 0.0:
			continue
		if b.hp < b.max_hp:
			b.hp = minf(b.max_hp, b.hp + 25.0 * dt)
			h.metal = maxf(0.0, h.metal - 9.0 * dt)
		if b.kind == Unit.Kind.SENTRY and b.ammo < 150.0:
			b.ammo = minf(150.0, b.ammo + 25.0 * dt)
			h.metal = maxf(0.0, h.metal - 7.0 * dt)


func _under_construction(b: Unit, dt: float) -> bool:
	if b.build_t <= 0.0:
		return false
	b.build_t -= dt
	return true


func _step_sentry(s: Unit, dt: float) -> void:
	if _under_construction(s, dt):
		return
	s.atk_t -= dt
	s.think_t -= dt
	var reach: float = s.owner.gear.sentry_range
	if s.think_t <= 0.0:
		s.think_t = 0.2
		s.target = null
		var best := INF
		for u: Unit in foes[s.team]:
			var d := u.pos.distance_to(s.pos) - u.radius
			if d > reach or u.team == NEUTRAL or not ai_sees(s.team, u, s.pos) or not arena.clear_shot(s.pos, u.pos):
				continue
			if u.is_structure() and not structure_open(u):
				continue
			var score := d - (250.0 if u.kind == Unit.Kind.HERO else 0.0)
			if score < best:
				best = score
				s.target = u
	if s.target == null or not s.target.alive or s.ammo < 1.0:
		return
	s.aim = rotate_toward(s.aim, (s.target.pos - s.pos).angle(), 7.0 * dt)
	if s.atk_t <= 0.0 and absf(angle_difference(s.aim, (s.target.pos - s.pos).angle())) < 0.25:
		s.atk_t = maxf(s.atk_t, -dt) + 0.13
		s.ammo -= 1.0
		s.reveal_t = 1.0
		event("shot", {"pos": s.pos, "kind": "sentry", "id": s.id, "angle": s.aim})
		event("tracer", {"a": s.pos + Vector2.from_angle(s.aim) * 26.0, "b": s.target.pos, "team": s.team, "big": false})
		damage(s.target, s.owner.gear.sentry_dmg, s, "sentry")


func _step_dispenser(b: Unit, dt: float) -> void:
	if _under_construction(b, dt):
		return
	b.atk_t -= dt
	for h in heroes:
		if h.alive and h.team == b.team and h.pos.distance_to(b.pos) < 200.0:
			heal(h, 18.0 * dt, b.owner)
			if b.atk_t <= 0.0:
				h.add_ammo(0.07)
	if b.owner.sentry != null and b.owner.sentry.pos.distance_to(b.pos) < 220.0:
		b.owner.sentry.ammo = minf(150.0, b.owner.sentry.ammo + 6.0 * dt)
	if b.atk_t <= 0.0:
		b.atk_t = 1.0


## The entrance is always the pad in the base; this building is the exit.
func _step_teleporter(b: Unit, dt: float) -> void:
	if _under_construction(b, dt):
		return
	b.atk_t = maxf(0.0, b.atk_t - dt)
	if b.atk_t > 0.0:
		return
	for h in heroes:
		if h.alive and h.team == b.team and h.pos.distance_to(Arena.pad_pos(b.team)) < 55.0:
			b.think_t += dt
			if b.think_t > 0.7:
				b.think_t = 0.0
				b.atk_t = 5.0
				event("teleport", {"pos": h.pos})
				h.pos = arena.resolve(b.pos, h.radius)
				h.prev_pos = h.pos
				event("teleport", {"pos": h.pos})
				if h.bot:
					h.bot.path.clear()
			return
	b.think_t = 0.0


# --- robots, towers, boss ---------------------------------------------------

func _step_waves(dt: float) -> void:
	wave_timer -= dt
	if wave_timer > 0.0:
		return
	wave_timer = WAVE_EVERY
	wave += 1
	if time >= OVERTIME:
		if time - OVERTIME < WAVE_EVERY:
			notice("Overtime! Giant robots in every wave.")
		giants = [maxi(1, giants[0]), maxi(1, giants[1])]
	for team in 2:
		for lane in 2:
			var kinds: Array[String] = ["melee", "melee", "melee", "ranged", "ranged"]
			if giants[team] > 0:
				kinds.push_front("giant")
			for i in kinds.size():
				_add_minion(team, lane, kinds[i], i)
		giants[team] = maxi(0, giants[team] - 1)


func _add_minion(team: int, lane: int, sub: String, i: int) -> void:
	var m := Unit.new()
	m.id = _new_id()
	m.kind = Unit.Kind.MINION
	m.sub = sub
	m.team = team
	m.lane = lane
	m.power = 1.0 + 0.05 * wave  # later waves are stronger, so matches always end
	match sub:
		"melee": m.max_hp = 130.0; m.radius = 19.0
		"ranged": m.max_hp = 85.0; m.radius = 17.0
		"giant": m.max_hp = 800.0; m.radius = 38.0
	m.max_hp *= m.power
	m.hp = m.max_hp
	var out := -1.0 if lane == 0 else 1.0
	m.pos = Arena.core_pos(team) + Vector2(out * (150.0 + 48.0 * i), (i % 2) * 34.0 - 17.0)
	m.prev_pos = m.pos
	m.aim = Arena.forward(team).angle()
	units.append(m)


func _step_minion(m: Unit, dt: float) -> void:
	m.think_t -= dt
	m.atk_t -= dt
	var reach := 34.0
	if m.sub == "ranged": reach = 330.0
	elif m.sub == "giant": reach = 60.0
	if m.think_t <= 0.0:
		m.think_t = 0.25
		m.target = null
		var best := 400.0
		for u: Unit in foes[m.team]:
			var d := u.pos.distance_to(m.pos) - u.radius - m.radius
			if u.kind == Unit.Kind.HERO: d += 130.0
			if d >= best or u.team == NEUTRAL or not ai_sees(m.team, u, m.pos):
				continue
			if u.is_structure() and not structure_open(u):
				continue
			if not arena.clear_shot(m.pos, u.pos):
				continue
			best = d
			m.target = u
	var goal: Vector2
	var t := m.target
	if t != null and t.alive:
		goal = t.pos
		m.aim = lerp_angle(m.aim, (t.pos - m.pos).angle(), 0.2)
		if t.pos.distance_to(m.pos) - t.radius - m.radius <= reach:
			m.vel = Vector2.ZERO
			if m.atk_t <= 0.0 and m.stun_t <= 0.0:
				_minion_attack(m, t)
			goal = m.pos
	else:
		var path := Arena.lane_path(m.team, m.lane)
		while m.wp < path.size() - 1 and (m.pos.distance_to(path[m.wp]) < 90.0
				or (m.wp == 1 and (m.pos.y - path[1].y) * Arena.forward(m.team).y > 0.0)):
			m.wp += 1
		goal = path[m.wp]
		if m.wp == 1:  # come back to the lane before walking on
			goal.y = m.pos.y + Arena.forward(m.team).y * 220.0
		m.aim = lerp_angle(m.aim, (goal - m.pos).angle(), 0.1)
	var to := goal - m.pos
	var speed := 120.0 if m.sub == "giant" else 165.0
	if m.slow_t > 0.0: speed *= m.slow_mul
	m.vel = to.normalized() * speed if to.length() > 2.0 and m.stun_t <= 0.0 else Vector2.ZERO
	m.pos = arena.resolve(m.pos + (m.vel + m.knock) * dt, m.radius)
	m.knock *= exp(-5.0 * dt)


func _minion_attack(m: Unit, t: Unit) -> void:
	event("strike", {"pos": m.pos, "id": m.id})
	match m.sub:
		"ranged", "guard":
			m.atk_t = 1.15
			var p := Proj.new()
			p.kind = "bullet"
			p.weapon = "robot"
			p.team = m.team
			p.owner = m
			p.pos = m.pos
			p.vel = (t.pos - m.pos).normalized() * 700.0
			p.left = 420.0
			p.total = 420.0
			p.dmg = 11.0 * m.power
			_add_proj(p)
		"giant":
			m.atk_t = 1.1
			event("swing", {"pos": m.pos, "angle": m.aim, "range": 100.0, "arc": 1.8, "team": m.team})
			damage(t, 40.0 * (3.0 if t.is_structure() else 1.0), m, "robot")
		"brute":
			m.atk_t = 1.2
			damage(t, 26.0 * m.power, m, "robot")
		_:
			m.atk_t = rng.randf_range(0.7, 0.9)
			damage(t, 9.0 * m.power, m, "robot")


func _count_cover(t: Unit) -> void:
	t.cover = 0
	for u: Unit in foes[t.team]:
		if u.kind == Unit.Kind.MINION and u.team != NEUTRAL and u.pos.distance_squared_to(t.pos) < 520.0 * 520.0:
			t.cover += 1


func _step_core(t: Unit, dt: float) -> void:
	t.think_t -= dt
	if t.think_t <= 0.0:
		t.think_t = 0.2
		_count_cover(t)


func _step_tower(t: Unit, dt: float) -> void:
	t.atk_t -= dt
	t.think_t -= dt
	if t.think_t <= 0.0:
		t.think_t = 0.2
		_count_cover(t)
		t.target = null
		var best := INF
		for u: Unit in foes[t.team]:
			var d := u.pos.distance_to(t.pos) - u.radius
			if d > TOWER_RANGE or u.team == NEUTRAL or not ai_sees(t.team, u, t.pos):
				continue
			var score := d
			if u is Hero:
				score += 1000.0
				# Attack a hero next to the tower and the tower attacks you.
				for h in heroes:
					if h.team == t.team and h.attackers.get(u.id, -9.0) > time - 1.5 and h.pos.distance_to(t.pos) < 600.0:
						score -= 3000.0
						break
			if score < best:
				best = score
				t.target = u
	if t.target == null or not t.target.alive:
		return
	t.aim = lerp_angle(t.aim, (t.target.pos - t.pos).angle(), 0.25)
	if t.atk_t <= 0.0:
		t.atk_t = 0.9
		var p := Proj.new()
		p.kind = "shell"
		p.weapon = "tower"
		p.team = t.team
		p.owner = t
		p.pos = t.pos + (t.target.pos - t.pos).normalized() * 40.0
		p.vel = (t.target.pos - t.pos).normalized() * 950.0
		p.left = 1200.0
		p.home_on = t.target
		p.radius = 10.0
		p.dmg = 46.0 if t.target is Hero else 62.0
		_add_proj(p)
		event("shot", {"pos": p.pos, "kind": "tower", "id": t.id, "angle": t.aim})


func _step_boss_timer(dt: float) -> void:
	call_timer -= dt
	if call_timer <= 0.0:
		call_timer = 5.0
		_boss_votes()
	if boss != null or goals.intel != Goals.Intel.NONE:
		return
	boss_timer -= dt
	if boss_timer <= 0.0:
		next_is_boss = not next_is_boss
		if next_is_boss:   # it was the turn of the briefcase
			goals.drop_intel()
			return
		boss = _add_fixed(Unit.Kind.BOSS, NEUTRAL, Arena.BOSS_POS, 2600.0 + time * 1.5, 70.0)
		boss.home = Arena.BOSS_POS
		notice("The boss woke up in the middle of the map!")


## Bots go for the boss together, when they have at least as many heroes alive.
func _boss_votes() -> void:
	if boss == null:
		return
	for team in 2:
		if boss_call[team] > time:
			continue
		var alive := [0, 0]
		var strong := 0
		for h in heroes:
			if h.alive:
				alive[h.team] += 1
				if h.team == team and h.hp_frac() > 0.6 and h.ammo_frac() > 0.4:
					strong += 1
		if strong >= 2 and alive[team] >= alive[1 - team] and (rng.randf() < 0.45 or boss.hp_frac() < 0.5):
			boss_call[team] = time + 35.0


func _step_boss(b: Unit, dt: float) -> void:
	b.atk_t -= dt
	var best := INF
	b.target = null
	for h in heroes:
		if h.alive and b.attackers.get(h.id, -99.0) > time - 7.0 and h.pos.distance_to(b.home) < BOSS_LEASH + 250.0 and h.cloak_t <= 0.0:
			var d := h.pos.distance_to(b.pos)
			if d < best:
				best = d
				b.target = h
	if b.windup > 0.0:
		b.windup -= dt
		b.vel = Vector2.ZERO
		if b.windup <= 0.0:
			event("boom", {"pos": b.pos, "r": 240.0, "team": NEUTRAL})
			for u: Unit in foes[NEUTRAL]:
				if u.lag > 0.0: lag.when_seen(u, _stomp.bind(b, u))
				else: _stomp(b, u)
		return
	var goal := b.home
	if b.target != null:
		goal = b.target.pos
		b.aim = lerp_angle(b.aim, (goal - b.pos).angle(), 0.12)
		if b.atk_t <= 0.0:
			if best < 220.0:
				b.atk_t = 2.6
				b.windup = 0.9
				return
			b.atk_t = 2.0
			for i in 3:
				var p := Proj.new()
				p.kind = "bossrocket"
				p.weapon = "boss"
				p.team = NEUTRAL
				p.owner = b
				var a := (goal - b.pos).angle() + (i - 1) * 0.24
				p.pos = b.pos + Vector2.from_angle(a) * 60.0
				p.vel = Vector2.from_angle(a) * 560.0
				p.left = 900.0
				p.total = 900.0
				p.dmg = 38.0
				p.splash = 85.0
				p.radius = 12.0
				_add_proj(p)
			event("shot", {"pos": b.pos, "kind": "rocket", "id": b.id, "angle": b.aim})
	elif b.pos.distance_to(b.home) < 30.0:
		b.hp = minf(b.max_hp, b.hp + b.max_hp * 0.08 * dt)
	var to := goal - b.pos
	var stop := 150.0 if b.target != null else 8.0
	b.vel = to.normalized() * 130.0 if to.length() > stop else Vector2.ZERO
	var next := arena.resolve(b.pos + b.vel * dt, b.radius)
	if next.distance_to(b.home) < 330.0 or next.distance_to(b.home) < b.pos.distance_to(b.home):
		b.pos = next


func _stomp(b: Unit, u: Unit) -> void:
	var d := u.pos - b.pos
	if u.alive and d.length() < 240.0 + u.radius * 0.5:
		damage(u, 80.0, b, "boss")
		push(u, d.normalized() * 1000.0)


# --- projectiles ------------------------------------------------------------

func _step_projectiles(dt: float) -> void:
	for p: Proj in projs.duplicate():
		if not p.dead:
			_fly(p, dt)
	var keep: Array[Proj] = []
	for p in projs:
		if not p.dead:
			keep.append(p)
	projs = keep


## One shot flies for a short time.
func _fly(p: Proj, dt: float) -> void:
	p.age += dt
	p.prev_pos = p.pos
	if p.stuck:
		if p.age > 45.0:
			p.dead = true
			if p.owner is Hero:
				p.owner.stickies.erase(p)
		return
	if p.lob_t >= 0.0:
		p.lob_t -= dt
		p.pos += p.vel * dt
		if p.lob_t < 0.0:
			p.dead = true
			_lob_lands(p)
		return
	if p.home_on != null:
		if p.home_on.alive:
			p.vel = (p.home_on.pos - p.pos).normalized() * p.vel.length()
		else:
			p.home_on = null
			p.left = minf(p.left, 60.0)
			_anchor(p)
	var dist := minf(p.vel.length() * dt, p.left)
	var dir: Vector2 = p.vel.normalized()
	var to: Vector2 = p.pos + dir * dist
	var wall := false
	if p.home_on == null and arena.tile_at(p.pos) != Arena.WALL:
		var stop := arena.raycast(p.pos, to)
		if stop != to:
			wall = true
			to = stop - dir * 5.0
	if p.kind != "sticky":
		if lag != null:
			lag.note(p, to)
		_proj_hits(p, to)
		if p.dead:
			return
	p.pos = to
	p.left -= dist
	if wall or p.left <= 0.01:
		if p.kind == "sticky":
			p.stuck = true
			p.age = 0.0
			return
		p.dead = true
		if p.splash > 0.0:
			_soon(p, explode.bind(p.pos, p.splash, p.dmg, p.owner, p.team, p.weapon, p.crit))
		elif wall:
			event("spark", {"pos": p.pos})


## The end of a shot. If it just flew past the hero of a guest, first wait: maybe it hits them on their screen.
func _soon(p: Proj, act: Callable) -> void:
	if lag != null and p.wait_until > time:
		lag.wait(p, act)
	else:
		act.call()


func _proj_hits(p: Proj, to: Vector2) -> void:
	var from := p.pos
	var span := from.distance_to(to)
	var best: Unit = null
	var best_d := INF
	for u: Unit in foes[p.team]:
		if not u.alive:
			continue
		if u.lag > 0.0 and p.home_on == null and lag.passes(p, u, to):
			continue
		var reach := u.radius + p.radius
		var far := span + reach
		if from.distance_squared_to(u.pos) > far * far or p.hit.has(u.id):
			continue
		if p.home_on != null and u != p.home_on:
			continue
		var near := Geometry2D.get_closest_point_to_segment(u.pos, from, to)
		if near.distance_squared_to(u.pos) > reach * reach:
			continue
		if p.pierce:
			p.hit[u.id] = true
			_proj_touch(p, u)
		elif from.distance_squared_to(near) < best_d:
			best_d = from.distance_squared_to(near)
			best = u
	if p.heals:
		for h in heroes:
			if h == p.owner or not h.alive or h.team != p.team or h.hp >= h.max_hp:
				continue
			var near := Geometry2D.get_closest_point_to_segment(h.pos, from, to)
			if near.distance_to(h.pos) < h.radius + p.radius + 6.0 and from.distance_squared_to(near) < best_d:
				p.dead = true
				var far := 1.0 - p.left / p.total
				var done := heal(h, lerpf(50.0, 110.0, far), p.owner)
				if p.owner is Hero:
					p.owner.uber = minf(1.0, p.owner.uber + done / 900.0)
				event("healed", {"pos": h.pos, "amt": done})
				return
	if best != null:
		p.dead = true
		p.pos = Geometry2D.get_closest_point_to_segment(best.pos, from, to)
		_soon(p, _proj_touch.bind(p, best))


func _proj_touch(p: Proj, u: Unit) -> void:
	if not u.alive:
		return
	if p.splash > 0.0:
		explode(p.pos, p.splash, p.dmg, p.owner, p.team, p.weapon, p.crit, u)
		return
	var dmg := p.dmg
	var flown := 1.0 - p.left / p.total
	if p.falloff:
		dmg *= lerpf(1.15, 0.5, flown)
	if p.kind == "bolt":
		dmg = lerpf(p.dmg, p.dmg * 2.0, flown)
	var crit := p.crit or (p.back_crit and u is Hero and p.owner != null and is_behind(p.owner, u))
	if p.kind == "flare" and u.burn_t > 0.0:
		crit = true
	damage(u, dmg, p.owner, p.weapon, crit)
	if p.push > 0.0:
		push(u, p.vel.normalized() * p.push)
	if p.burn > 0.0:
		ignite(u, p.owner, p.burn)


func _lob_lands(p: Proj) -> void:
	if p.kind == "grenade":
		explode(p.pos, p.splash, p.dmg, p.owner, p.team, "grenade")
		return
	event("splash", {"pos": p.pos, "r": p.splash, "kind": p.kind})
	if guess:
		return
	for u: Unit in foes[p.team]:
		if u.lag > 0.0: lag.when_seen(u, _splash_one.bind(p, u))
		else: _splash_one(p, u)
	if p.kind == "jarate":
		for h in heroes:
			if h.team == p.team and h.pos.distance_to(p.pos) < p.splash:
				h.burn_t = 0.0


func _splash_one(p: Proj, u: Unit) -> void:
	if not u.alive or u.is_fixed() or u.uber_t > 0.0 or u.pos.distance_to(p.pos) > p.splash + u.radius * 0.5:
		return
	if p.kind == "jarate":
		u.jar_t = 6.0
	else:
		u.milk_t = 6.0
		u.slow_t = 3.0
		u.slow_mul = 0.7


# --- crowd ------------------------------------------------------------------

func _separate() -> void:
	var movers: Array[Unit] = []
	var fixed: Array[Unit] = []
	for u in units:
		if not u.alive or u.air_t > 0.0:
			continue
		if u.is_fixed():
			fixed.append(u)
		else:
			movers.append(u)
	for i in movers.size():
		var a := movers[i]
		var ap := a.pos
		for j in range(i + 1, movers.size()):
			var b := movers[j]
			if absf(b.pos.y - ap.y) > 110.0:
				continue
			var gap := a.radius + b.radius
			var d := b.pos - a.pos
			if d.length_squared() >= gap * gap or (a.kind == Unit.Kind.HERO and b.kind == Unit.Kind.HERO):
				continue
			var n := d.normalized() if d.length_squared() > 0.01 else Vector2.RIGHT.rotated(a.id)
			var depth := gap - d.length()
			var part := 0.5  # heroes and the boss push robots, not the other way round
			if a.kind != Unit.Kind.MINION: part = 0.0
			elif b.kind != Unit.Kind.MINION: part = 1.0
			a.pos -= n * depth * part * 0.5
			b.pos += n * depth * (1.0 - part) * 0.5
		_push_out(a, fixed)
	for m in movers:
		m.pos = arena.resolve(m.pos, m.radius)


## Towers, cores and enemy buildings do not let anybody through.
func _push_out(a: Unit, fixed: Array[Unit]) -> void:
	for f in fixed:
		if f.team == a.team and f.is_building():
			continue
		if f.kind == Unit.Kind.TELEPORTER:
			continue
		var d := a.pos - f.pos
		var gap := a.radius + f.radius
		if d.length_squared() < gap * gap:
			var n := d.normalized() if d.length_squared() > 0.01 else Vector2.RIGHT
			# A small sideways slip, so nobody gets stuck behind a tower.
			a.pos = f.pos + n.rotated(0.02 if n.cross(a.vel) > 0.0 else -0.02) * gap


## The same for only one hero. A guest uses it for their own hero.
func separate_one(h: Hero) -> void:
	if not h.alive or h.air_t > 0.0:
		return
	var fixed: Array[Unit] = []
	for u in units:
		if u.alive and u.is_fixed():
			fixed.append(u)
	_push_out(h, fixed)
	h.pos = arena.resolve(h.pos, h.radius)
