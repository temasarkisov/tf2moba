class_name TouchPad
extends RefCounted
## Turns fingers into a Cmd. Left thumb: move. Right thumb: aim and shoot, and one round button per ability.
##
## Aim stick:  drag = you aim and shoot.  Tap or hold without dragging = shoot at the closest enemy.
##             Sniper Rifle and bow: hold = charge, let go = shoot. Rifle: back to the middle = no shot.
## Buttons:    most work with one tap. The ones in DRAG can also be dragged to choose the place or the direction.
##             The ones in SWITCH stay on until the next tap, because one thumb cannot hold two buttons.
##
## All directions here are "view" directions: up is up on the screen, for both teams.

const REACH := 78.0        # how far the thumb moves for full speed
const FREE := 0.22         # a smaller movement does not count
const AIM_FROM := 0.32     # from here on the player aims alone
const WAIT := 0.13         # seconds: a finger that rests longer than this shoots at the closest enemy
const HELP := 0.13         # the aim goes to an enemy that is this close to the line (radians)
const HELP_FAR := 0.05     # less help for the long guns
const FIRE_R := 80.0
const BUTTON_R := 47.0

const DRAG: Array[String] = ["milk", "jump", "flare", "jetpack", "grenade", "targe", "jarate", "dash", "sentry"]
const SWITCH: Array[String] = ["spin", "beam", "gloves"]
const LEAP: Array[String] = ["dash", "jump", "jetpack"]    # these go where the hero moves

var world: World
var me: Hero
var view: GameView

var fire_at := Vector2.ZERO        # middle of the aim stick
var move_home := Vector2.ZERO
var buttons: Array[Dictionary] = []   # {id, key, at, info}
var used_move := false             # the help texts go away after the first use
var used_fire := false

var move_finger := -1
var move_base := Vector2.ZERO
var move := Vector2.ZERO           # length 0..1
var fire_finger := -1
var fire_base := Vector2.ZERO
var fire := Vector2.ZERO
var fire_time := 0.0
var fire_drag := false             # the finger was moved: the player aims, not the game
var switches := {}                 # id -> true
var held := {}                     # finger -> {id, key, base, vec, drag}

var look := Vector2.UP             # where the hero looks now, in view space
var dist := 220.0
var _look_t := 0.0                 # keeps the direction for a moment after a shot
var _tap := 0.0                    # time left to do the shot of a short tap
var _let_go := false               # the rifle shoots when the finger goes up
var _pulses: Array[Dictionary] = []   # ability presses: {key, dir, dist, leap, steps}
var _target: Unit = null
var _cls := ""


func setup(w: World, player: Hero, v: GameView) -> void:
	world = w
	me = player
	view = v


## Places everything for this screen size. Call it every frame, abilities change with the class.
func arrange(size: Vector2, edge: Vector2) -> void:
	fire_at = Vector2(size.x - 152 - edge.y, size.y - 146)
	move_home = Vector2(166 + edge.x, size.y - 156)
	if _cls != me.cls + me.items[0] + me.items[1]:
		_cls = me.cls + me.items[0] + me.items[1]
		switches.clear()
		held.clear()
	buttons.clear()
	for a in me.ability_info():
		var id := _id_of(a)
		if a.key == "" or id == "scope":   # the aim stick does this
			continue
		var turn := deg_to_rad([186.0, 236.0, 286.0][buttons.size()])
		buttons.append({"id": id, "key": a.key, "at": fire_at + Vector2.from_angle(turn) * 182.0, "info": a})


func _id_of(a: Dictionary) -> String:
	match me.cls + " " + String(a.key):
		"scout RMB", "demoman SPACE", "sniper SPACE", "spy SPACE", "pyro SPACE": return me.items[1]
		"scout SPACE": return "dash"
		"soldier SPACE": return "jump"
		"pyro RMB": return "airblast"
		"heavy RMB": return "spin"
		"heavy SPACE": return "gloves" if me.items[1] == "gloves" else "sandwich"
		"engineer RMB": return "sentry"
		"medic RMB": return "beam"
		"sniper RMB": return "scope"
		"spy RMB": return "knife"
	return "other"


# --- fingers ----------------------------------------------------------------

func press(finger: int, at: Vector2, size: Vector2) -> void:
	for b in buttons:
		if b.at.distance_to(at) < BUTTON_R + 12.0:
			_press_button(finger, b, at)
			return
	if at.x < size.x * 0.42:
		if move_finger < 0:
			move_finger = finger
			move_base = at
			move = Vector2.ZERO
			used_move = true
	elif fire_finger < 0 and at.x > size.x * 0.58:
		fire_finger = finger
		fire_base = at
		fire = Vector2.ZERO
		fire_time = 0.0
		fire_drag = false
		used_fire = true
		switches.erase("gloves")   # nobody can run fast and shoot


func drag(finger: int, at: Vector2) -> void:
	if finger == move_finger:
		var v := at - move_base
		if v.length() > REACH * 1.35:   # the stick follows a thumb that slides away
			move_base = at - v.limit_length(REACH * 1.35)
		v = (v / REACH).limit_length(1.0)
		move = v if v.length() > FREE else Vector2.ZERO
	elif finger == fire_finger:
		fire = ((at - fire_base) / REACH).limit_length(1.0)
		if fire.length() > AIM_FROM:
			fire_drag = true
	elif held.has(finger):
		var h: Dictionary = held[finger]
		h.vec = ((at - h.base) / REACH).limit_length(1.0)
		if h.vec.length() > AIM_FROM:
			h.drag = true


func release(finger: int) -> void:
	if finger == move_finger:
		move_finger = -1
		move = Vector2.ZERO
	elif finger == fire_finger:
		fire_finger = -1
		if me.wpn.kind == "rifle":
			if not fire_drag or fire.length() > AIM_FROM:   # back in the middle = no shot
				_let_go = true
				_tap = 0.6
		elif fire_time < WAIT and not fire_drag:
			_tap = 0.45
		_look_t = 0.35
	elif held.has(finger):
		var h: Dictionary = held[finger]
		held.erase(finger)
		if not h.drag:
			_use(h.id, h.key)
		elif h.vec.length() > AIM_FROM:   # back in the middle = changed my mind
			_use(h.id, h.key, h.vec)


func _press_button(finger: int, b: Dictionary, at: Vector2) -> void:
	if b.id in SWITCH:
		if switches.has(b.id): switches.erase(b.id)
		else: switches[b.id] = true
	elif b.id in DRAG:
		held[finger] = {"id": b.id, "key": b.key, "base": at, "vec": Vector2.ZERO, "drag": false}
	else:
		_use(b.id, b.key)


## All fingers up: the hero died, a menu opened, the app went away.
func let_go(all := true) -> void:
	move_finger = -1
	fire_finger = -1
	move = Vector2.ZERO
	fire = Vector2.ZERO
	held.clear()
	_pulses.clear()
	_tap = 0.0
	_let_go = false
	if all: switches.clear()


# --- where to aim -----------------------------------------------------------

func _here() -> Vector2:
	return view.vp(me.pos)


func _reach_of(id: String) -> float:
	match id:
		"milk": return 520.0
		"jarate": return 560.0
		"grenade": return me.gear.range
		"flare": return 1000.0
		"knife": return 90.0
		"airblast": return 270.0
		"targe": return 520.0
		"dash": return 250.0
		"jump": return 264.0
		"jetpack": return 378.0
		"sentry": return 90.0
	return 300.0


func _speed_of(id: String) -> float:
	return {"flare": 1100.0, "milk": 0.0, "jarate": 0.0, "grenade": 0.0}.get(id, 0.0)


## Things that the player can see and hurt. A Spy in disguise looks like a friend, so there is no help against them.
func _can_target(u: Unit) -> bool:
	if not u.alive or u.team == me.team or not view.can_see(u) or u.uber_t > 0.0:
		return false
	if u is Hero and (view.looks_friendly(u) or u.cloak_t > 0.0):
		return false
	return not u.is_structure() or world.structure_open(u)


## From the hero to the enemy, a bit ahead of it when it moves.
func _way_to(u: Unit, speed: float) -> Vector2:
	var to := view.vp(u.pos) - _here()
	if speed > 0.0 and not u.is_fixed():
		to += view.vv(u.vel) * minf(to.length() / speed, 0.8) * 0.75
	return to


func closest(reach: float, over_walls := false) -> Unit:
	var best: Unit = null
	var best_score := INF
	for u in world.units:
		if not _can_target(u):
			continue
		var d := u.pos.distance_to(me.pos) - u.radius
		if d > reach or not (over_walls or world.arena.clear_shot(me.pos, u.pos)):
			continue
		var score := d
		if u.kind == Unit.Kind.HERO: score -= 220.0
		elif u.team == World.NEUTRAL: score += 5000.0   # camps and the boss: only when nothing else is there
		if u == _target: score -= 70.0                  # does not jump between two enemies
		if score < best_score:
			best_score = score
			best = u
	return best


## A small help for thumbs: a line that almost hits an enemy hits it.
func _help(dir: Vector2, reach: float, speed: float, width: float) -> Vector2:
	var best := dir
	var best_off := width
	for u in world.units:
		if not _can_target(u) or u.team == World.NEUTRAL:
			continue
		var to := _way_to(u, speed)
		var off := absf(dir.angle_to(to))
		if off < best_off and to.length() - u.radius < reach and world.arena.clear_shot(me.pos, u.pos):
			best_off = off
			best = to.normalized()
	return best


## The friend who needs the heal beam most.
func _patient() -> Vector2:
	var best := look * 200.0
	var worst := INF
	for h in world.heroes:
		if h == me or h.team != me.team or not h.alive or h.pos.distance_to(me.pos) > World.HEAL_RANGE - 20.0:
			continue
		if h.hp_frac() < worst and world.arena.clear_shot(me.pos, h.pos):
			worst = h.hp_frac()
			best = view.vp(h.pos) - _here()
	return best


## A hostile rocket or grenade that comes close: the airblast should send this one back.
func _danger() -> Vector2:
	var best := Vector2.ZERO
	var near := 330.0
	for p in world.projs:
		if p.team == me.team or p.dead or p.stuck or p.kind in ["flame", "pellet", "bullet"]:
			continue
		var d := p.pos.distance_to(me.pos)
		if d < near:
			near = d
			best = view.vp(p.pos) - _here()
	return best


## Direction and distance for an ability.
func aim_for(id: String, vec := Vector2.ZERO) -> Vector2:
	var reach := _reach_of(id)
	if vec != Vector2.ZERO:
		var dir := vec.normalized()
		if id in LEAP or id in ["flare", "targe", "sentry"]:
			return (dir if id != "flare" else _help(dir, reach, _speed_of(id), HELP)) * reach
		return dir * reach * clampf((vec.length() - AIM_FROM) / (1.0 - AIM_FROM), 0.12, 1.0)
	var ahead := move.normalized() if move != Vector2.ZERO else look
	if id in LEAP or id == "sentry":
		return ahead * reach
	if id == "airblast":
		var p := _danger()
		if p != Vector2.ZERO:
			return p
	var u := closest(reach, id in ["grenade", "milk", "jarate"])
	if u != null:
		return _way_to(u, _speed_of(id))
	return ahead * reach * 0.7


func _use(id: String, key: String, vec := Vector2.ZERO) -> void:
	for p in _pulses:
		if p.key == key:
			return
	var aims := id in DRAG or id in ["knife", "airblast"]
	_pulses.append({"id": id, "key": key, "steps": 2, "to": aim_for(id, vec) if aims else Vector2.ZERO, "leap": id in LEAP})


# --- one step ---------------------------------------------------------------

func fill(c: Cmd, dt: float) -> void:
	if not me.alive:
		let_go()
		c.aim = me.pos
		return
	c.move = view.vv(move)
	_look_t -= dt
	var to := Vector2.ZERO          # what this step aims at; zero = nothing special
	if fire_finger >= 0:
		fire_time += dt
	var kind: String = me.wpn.kind
	var manual := fire_finger >= 0 and fire.length() > AIM_FROM
	var auto := fire_finger >= 0 and not fire_drag and fire_time >= WAIT
	var draws := kind == "bow" and fire_finger >= 0 and fire_drag   # an arrow stays ready until the finger is up
	if manual or auto or draws or _tap > 0.0:
		to = _weapon_aim(manual)
		if kind == "rifle":
			c.alt = true
			if _let_go and me.fire_t <= 0.0:
				c.fire = not me.was_fire
				if c.fire:
					_let_go = false
					_tap = 0.0
		else:
			c.fire = true
		if _tap > 0.0 and fire_finger < 0:
			_tap -= dt
			if kind != "rifle" and me.fire_t <= 0.0:   # this step does the shot
				_tap = minf(_tap, 0.05)
			if _tap <= 0.0: _let_go = false
		_look_t = 0.35
	if switches.has("spin"): c.alt = true
	if switches.has("gloves"): c.ability = true
	if switches.has("beam"):
		c.alt = true
		if to == Vector2.ZERO:
			to = _patient()
	for p in _pulses:
		if p.steps == 2 and _was(p.key):   # the rules want to see the button up first
			continue
		match String(p.key):
			"RMB": c.alt = true
			"SPACE": c.ability = true
			"E": c.special = true
		if p.to != Vector2.ZERO:
			to = p.to
			if p.leap: c.move = view.vv(p.to.normalized())
			_look_t = 0.25
		p.steps -= 1
	_pulses = _pulses.filter(func(p: Dictionary) -> bool: return p.steps > 0)
	if to != Vector2.ZERO:
		look = to.normalized()
		dist = clampf(to.length(), 40.0, 1400.0)
	elif _look_t <= 0.0:
		if move != Vector2.ZERO: look = move.normalized()
		dist = 220.0
	c.aim = me.pos + view.vv(look) * dist


func _was(key: String) -> bool:
	return me.was_alt if key == "RMB" else me.was_ability if key == "SPACE" else me.was_special


func _weapon_aim(manual: bool) -> Vector2:
	var reach: float = me.wpn.range
	var kind: String = me.wpn.kind
	var speed: float = me.wpn.get("speed", 0.0)
	if manual:
		var dir := fire.normalized()
		var part := (fire.length() - AIM_FROM) / (1.0 - AIM_FROM)
		if kind == "sticky":
			return dir * maxf(60.0, reach * part)
		return _help(dir, reach, speed, HELP_FAR if kind in ["rifle", "bow", "bolt"] else HELP) * reach * lerpf(0.5, 1.0, part)
	if fire_drag:   # after letting go: the last direction stays
		return look * dist
	_target = closest(reach * 1.05)
	if _target != null:
		return _way_to(_target, speed)
	return (move.normalized() if move != Vector2.ZERO else look) * minf(reach, 400.0)


## Where the aim is on the screen. The camera and the aim lines use it like the mouse of a computer.
func pointer() -> Vector2:
	return view.get_canvas_transform() * (view.smooth(me) + look * dist)
