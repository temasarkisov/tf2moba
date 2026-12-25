class_name NetGuest
extends RefCounted
## The match on the computer of a guest. The host runs the real match and sends pictures of it.
## Here is a copy: a World that never calls step(). The screen code reads it like a normal match.
##
## - Everything of the others is shown a very short time later, so it moves smoothly between two pictures.
## - Our own hero does not wait. We run our commands here at once with the same rules (World.guess = 1).
##   When a picture comes, we take the real hero from it and repeat the commands that the host did not know yet.

const DT := 1.0 / 60.0
const KEEP := 90           # pictures
const JUMP := 200.0        # farther than this is a teleport or a new life: do not slide
const AHEAD := 0.05        # a picture is late: the others keep their way for this long, then they wait


class Picture:
	var no := 0
	var t := 0.0
	var done := 0          # the newest command of ours that the host ran
	var rows := {}
	var own := PackedByteArray()
	var events: Array[Dictionary] = []


var w := World.new()
var me: Hero = null
var ready := false         # the first picture came
var out: Callable          # sends bytes to the host
var slow := false          # over a message server: send less often
var by_id := {}

var _me_id := 0
var _pictures := {}        # number -> Picture
var _newest := 0
var _queue: Array[Picture] = []
var _shown: Picture = null
var _before: Picture = null    # shown before that
var _news_no := 0          # the last event that we have
var _shots := {}           # id -> Proj
var _land := {}            # hero id -> moment of landing
var _ends := {}            # unit id -> [built, ready again, stomp]
var _boss_at := 0.0

var _late: Array[float] = []   # how long the last pictures needed
var _wait := 0.1               # how far the shown match is behind
var _echo := 0.2               # seconds between our command and the picture that shows it
var _cmds: Array[Cmd] = []     # the host did not confirm these yet
var _cmd_no := 0
var _step := 0
var fixes: Array[float] = []   # for tests: how far our guess of our own place was wrong


func _init(me_id: int, send: Callable) -> void:
	_me_id = me_id
	out = send
	w.setup([] as Array[Dictionary], 1)
	for u in w.units:
		by_id[u.id] = u


func dispose() -> void:
	w.dispose()
	by_id.clear()
	_shots.clear()
	_queue.clear()
	_pictures.clear()


# --- pictures come ----------------------------------------------------------

func take(bytes: PackedByteArray, now: float) -> void:
	if bytes.size() < 30:
		return
	var b := StreamPeerBuffer.new()
	b.data_array = bytes
	var p := Picture.new()
	p.no = b.get_u32()
	if _pictures.has(p.no) or p.no + KEEP <= _newest:
		return
	var base := b.get_u32()
	if base != 0 and not _pictures.has(base):
		return
	p.t = b.get_double()
	p.done = b.get_u32()
	p.own = b.get_data(mini(b.get_u16(), b.get_available_bytes()))[1]
	p.rows = Pack.take_changes(b, _pictures[base].rows if base != 0 else {})
	var first := b.get_u32()
	for i in b.get_u8():
		if b.get_available_bytes() < 1:
			break
		var e := Pack.take_event(b)
		if first + i > _news_no:
			_news_no = first + i
			p.events.append(e)
	_pictures[p.no] = p
	if p.no < _newest:   # too late to show, but it can still be a base
		if not p.events.is_empty() and not _queue.is_empty():
			_queue[0].events.append_array(p.events)
		return
	var before: Picture = _pictures.get(_newest)
	_newest = p.no
	for k: int in _pictures.keys():
		if k + KEEP <= _newest:
			_pictures.erase(k)
	_queue.append(p)
	if before != null:
		# To move smoothly, we may show a picture only when the next one is here.
		_late.append(now - before.t)
		if _late.size() > 120:   # 4 seconds: one bad moment does not count for long
			_late.pop_front()
		var sorted := _late.duplicate()
		sorted.sort()
		var need: float = sorted[int((sorted.size() - 1) * 0.97)] + 0.004
		if _late.size() < 30:
			_wait = need
		else:   # change it slowly: more delay soon, less delay only when it stays good
			_wait += clampf(need - _wait, -0.0005, 0.004)
	if not ready:
		_start(p)
	else:
		_correct(p)


func _start(p: Picture) -> void:
	_show(p)
	_queue.clear()
	me = by_id.get(_me_id) as Hero
	if me == null:
		_shown = null
		return
	w.time = p.t
	Pack.take_own(me, p.own, by_id)
	me.prev_pos = me.pos
	ready = true


# --- our own hero -----------------------------------------------------------

## The real hero comes from the host. Then we repeat what the host did not know yet.
func _correct(p: Picture) -> void:
	var info: Variant = p.rows.get(Pack.key(Pack.Row.INFO, me.id))
	if info != null and _shown.rows.get(Pack.key(Pack.Row.INFO, me.id)) != info:
		Pack.take_info(me, info)
	while not _cmds.is_empty() and _cmds[0].no <= p.done:
		w.jumps.erase(_cmds[0].no)
		_cmds.pop_front()
	var was := me.pos
	Pack.take_own(me, p.own, by_id)
	w.guess = 2
	for c in _cmds:
		_run(c)
	w.guess = 0
	var wrong := me.pos - was
	fixes.append(wrong.length())
	if wrong.length() > JUMP:
		me.prev_pos = me.pos
		me.off = Vector2.ZERO
	else:
		me.prev_pos += wrong
		me.off -= wrong


func _run(c: Cmd) -> void:
	w.cmd_no = c.no
	w._step_hero(me, c, DT)
	w.separate_one(me)


## One step of the match, 60 times per second. now: seconds of this computer.
func step(c: Cmd, now: float) -> void:
	if not ready:
		return
	_step += 1
	for u in w.units:   # before new pictures move anything
		u.prev_pos = u.pos
	_move_time(now)
	_move_others()
	_refresh_lists()
	me.off *= exp(-9.0 * DT)
	if w.winner < 0:
		_cmd_no += 1
		c.no = _cmd_no
		c.seen = w.time
		Pack.round_cmd(c)
		if _cmds.size() < 60:
			_cmds.append(c)
		w.tick = DT
		w.guess = 1
		_run(c)
		w.guess = 0
	_move_shots()
	me.bush = w.arena.bush_at(me.pos) if me.air_t <= 0.0 else -1
	if _step % (4 if slow else 2) == 0:
		_send()


func _send() -> void:
	var b := StreamPeerBuffer.new()
	b.put_u32(_newest)
	var n := mini(_cmds.size(), 40)
	b.put_u32(_cmds[-n].no if n > 0 else 0)
	b.put_u8(n)
	for i in n:
		Pack.put_cmd(b, _cmds[_cmds.size() - n + i])
	out.call(b.data_array)


# --- everything else --------------------------------------------------------

func _move_time(now: float) -> void:
	var want := now - _wait
	var from := w.time
	if absf(want - w.time) > 0.6:
		w.time = want
	else:
		w.time += DT * clampf(1.0 + (want - w.time) * 3.0, 0.7, 1.4)
	while not _queue.is_empty() and _queue[0].t <= w.time:
		_show(_queue.pop_front())
	if _queue.is_empty() and w.time > _shown.t:   # the next picture is not here yet
		w.time = maxf(from, minf(w.time, _shown.t + AHEAD))


func _show(p: Picture) -> void:
	var old: Dictionary = _shown.rows if _shown != null else {}
	for k: int in p.rows:
		var row: PackedByteArray = p.rows[k]
		if old.get(k) != row:
			_take_row(k >> 16, k & 0xffff, row)
	for k: int in old:
		if not p.rows.has(k):
			_lose_row(k >> 16, k & 0xffff)
	_before = _shown
	_shown = p
	var goals: PackedByteArray = p.rows.get(Pack.key(Pack.Row.GOALS, 0), PackedByteArray())
	if not goals.is_empty():   # after the units, because it talks about them
		Pack.take_goals(w, goals, by_id, p.t)
	# All commands up to p.done are in this picture. So the guesses for them are not needed any more.
	var keep: Array[Proj] = []
	for s in w.projs:
		if s.guess == 0 or s.guess > p.done:
			keep.append(s)
	w.projs = keep
	for c in _cmds:
		if c.no >= p.done:
			_echo = lerpf(_echo, clampf(p.t - c.seen, 0.05, 1.0), 0.1)
			break
	var old_news := not _queue.is_empty() and _queue[-1].t - p.t > 1.5
	for e in p.events:
		if not old_news or e.t in Pack.NEWS:
			w.events.append(e)


func _take_row(type: int, id: int, row: PackedByteArray) -> void:
	var u: Unit = by_id.get(id)
	match type:
		Pack.Row.THING:
			var fresh := u == null
			if fresh:
				u = Hero.new() if row[0] == Unit.Kind.HERO else Unit.new()
				u.id = id
				by_id[id] = u
				w.units.append(u)
				if u is Hero:
					u.alive = false
					w.heroes.append(u)
			if u.id == _me_id and ready:
				return
			var owner := Pack.take_thing(u, row)
			if fresh and u.is_building():
				u.owner = by_id.get(owner) as Hero
				if u.owner != null:
					u.owner.set({Unit.Kind.SENTRY: "sentry", Unit.Kind.DISPENSER: "dispenser", Unit.Kind.TELEPORTER: "teleporter"}[u.kind], u)
		Pack.Row.INFO:
			if u is Hero and (id != _me_id or not ready):
				Pack.take_info(u, row)
		Pack.Row.SCORE:
			if u is Hero:
				u.damage_done = row.decode_u32(0)
				u.healing_done = row.decode_u32(4)
		Pack.Row.PLACE:
			if u != null and not (id == _me_id and ready):
				_take_place(u, row)
		Pack.Row.HERO:
			if u is Hero and id != _me_id:
				_land[id] = Pack.take_hero(u, row, by_id)
		Pack.Row.STATE:
			if u != null:
				var b := StreamPeerBuffer.new()
				b.data_array = row
				u.target = by_id.get(b.get_u16()) as Unit
				_ends[id] = [Pack.get_moment(b), Pack.get_moment(b), Pack.get_moment(b)]
				u.ammo = b.get_u8()
		Pack.Row.SHOT:
			var p: Proj = _shots.get(id)
			if p == null:
				p = Proj.new()
				p.id = id
				_shots[id] = p
			p.gone = 0.0
			Pack.take_shot(p, row, by_id)
			p.pos = p.from
			p.prev_pos = p.from
			if p.vel != Vector2.ZERO and p.home_on == null and p.lob_t < 0.0 and w.arena.tile_at(p.from) != Arena.WALL:
				p.reach = minf(p.reach, p.from.distance_to(w.arena.raycast(p.from, p.from + p.vel.normalized() * p.reach)))
		Pack.Row.MATCH:
			var b := StreamPeerBuffer.new()
			b.data_array = row
			w.winner = b.get_8()
			w.kills = [b.get_u16(), b.get_u16()] as Array[int]
			w.boss = by_id.get(b.get_u16()) as Unit
			_boss_at = Pack.get_moment(b)
			w.next_is_boss = b.get_u8()


func _take_place(u: Unit, row: PackedByteArray) -> void:
	var f := row[7]
	var to := Pack.place_of(row)
	var foe := 1 if _shown_team() == 0 else 0
	if u.hidden[1 - foe] or not u.alive or u.pos.distance_to(to) > JUMP:
		u.prev_pos = to
	u.pos = to
	u.aim = row[4] * TAU / 256.0
	u.hp = row.decode_u16(5)
	u.alive = f & 1
	u.hit_flash = 0.1 if f & 2 else 0.0
	u.burn_t = 1.0 if f & 4 else 0.0
	u.cover = f >> 3 & 1
	u.reveal_t = 1.0 if f & 32 else 0.0
	u.hidden[1 - foe] = false
	u.seen[1 - foe] = bool(f & 16)
	if u.kind == Unit.Kind.BOSS:
		w.boss = u


func _shown_team() -> int:
	return (by_id[_me_id] as Hero).team if by_id.has(_me_id) else 0


func _lose_row(type: int, id: int) -> void:
	var u: Unit = by_id.get(id)
	match type:
		Pack.Row.THING:
			if u == null or u is Hero:
				return
			u.alive = false
			u.hp = 0.0
			w.units.erase(u)
			if u == w.boss: w.boss = null
			if u.kind == Unit.Kind.TOWER:
				w.arena.set_blocked(u.pos, u.radius + 30.0, false)
			else:
				by_id.erase(id)
				_ends.erase(id)
			if u.owner != null:
				if u.owner.sentry == u: u.owner.sentry = null
				if u.owner.dispenser == u: u.owner.dispenser = null
				if u.owner.teleporter == u: u.owner.teleporter = null
				u.owner = null
		Pack.Row.PLACE:
			if u is Hero and u != me:   # they hide now
				u.hidden[_shown_team()] = true
				u.seen[_shown_team()] = false
		Pack.Row.SHOT:
			_shots.erase(id)


## Between two pictures everything moves smoothly.
func _move_others() -> void:
	var last := _shown
	var next: Picture = _queue[0] if not _queue.is_empty() else null
	if next == null and _before != null:   # late: go on in the same direction
		last = _before
		next = _shown
	if next != null and w.time > last.t:
		var k := (w.time - last.t) / maxf(0.001, next.t - last.t)
		k = minf(k, 1.0 + AHEAD / maxf(0.001, next.t - last.t))
		for u in w.units:
			if u == me or u.is_fixed():
				continue
			var key := Pack.key(Pack.Row.PLACE, u.id)
			var a: Variant = last.rows.get(key)
			var b: Variant = next.rows.get(key)
			if a == null or b == null or a == b:
				continue
			var from := Pack.place_of(a)
			var to := Pack.place_of(b)
			if from.distance_squared_to(to) > JUMP * JUMP:
				continue
			u.pos = from.lerp(to, k)
			u.aim = lerp_angle(a[4] * TAU / 256.0, b[4] * TAU / 256.0, minf(k, 1.0))
	for u in w.units:
		if u == me:
			continue
		u.vel = (u.pos - u.prev_pos) / DT
		if u is Hero:
			u.bush = w.arena.bush_at(u.pos) if u.air_t <= 0.0 else -1
			u.air_t = maxf(0.0, _land.get(u.id, 0.0) - w.time)
			u.air_total = maxf(u.air_total, u.air_t)
			u.swing_t = maxf(0.0, u.swing_t - DT)
		elif _ends.has(u.id):
			var e: Array = _ends[u.id]
			u.build_t = maxf(0.0, e[0] - w.time)
			u.atk_t = maxf(0.0, e[1] - w.time)
			u.windup = maxf(0.0, e[2] - w.time)
	w.boss_timer = maxf(0.0, _boss_at - w.time)
	for c in w.goals.camps:
		c.wait = maxf(0.0, c.wait - DT)
	var who := w.goals.carrier
	if who != null and who.alive and not who.hidden[_shown_team()]:
		w.goals.intel_pos = who.pos


func _refresh_lists() -> void:
	w.foes = [[], [], []]
	for u in w.units:
		if not u.alive:
			continue
		for t in 3:
			if u.team != t and not (t == World.NEUTRAL and u.is_fixed()) and not (t < 2 and u.hidden[t]):
				w.foes[t].append(u)


## Real shots follow their straight way, so they need no messages. Our own guesses fly by the rules.
func _move_shots() -> void:
	var list: Array[Proj] = []
	for id: int in _shots:
		var p: Proj = _shots[id]
		if p.dead or p.gone > 0.0:   # our own sticky: we made it explode, the host does not know it yet
			if w.time - p.gone < _echo + 0.4:
				continue
			p.dead = false
			p.gone = 0.0
		var age := w.time - p.born
		if age < 0.0 and p.home_on == null:
			continue
		p.prev_pos = p.pos
		p.age = age
		if p.stuck:
			pass
		elif p.lob_t >= 0.0:
			if age > p.lob_total:
				continue
			p.lob_t = p.lob_total - age
			p.pos = p.from + p.vel * age
		else:
			var gone := p.vel.length() * age
			if gone >= p.reach and p.kind != "sticky":
				continue
			p.pos = p.from + p.vel.normalized() * minf(gone, p.reach)
			p.left = p.reach - gone
			if gone >= p.reach:
				p.stuck = true
				p.born += p.reach / maxf(1.0, p.vel.length())
		if p.prev_pos.distance_squared_to(p.pos) > 40000.0:
			p.prev_pos = p.pos
		list.append(p)
	w.guess = 1
	for p in w.projs:
		if p.guess > 0 and not p.dead:
			w._fly(p, DT)
			if not p.dead and w.time - p.born < _echo + 0.6:
				list.append(p)
	w.guess = 0
	w.projs = list
	me.stickies.clear()
	for p in list:
		if p.kind == "sticky" and p.owner == me and not p.dead:
			me.stickies.append(p)
