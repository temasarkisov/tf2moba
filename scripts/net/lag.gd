class_name Lag
extends RefCounted
## Host: hides the delay of the guests.
##
## A guest sees the match a little later than the host, and the host gets their commands later still.
## This cannot be made shorter here, but the players should not feel it:
##
## - The guest does not wait. Their own hero, shots and abilities start on their screen at once.
##   This is only a guess (see guest.gd). Damage always comes from the host.
## - The host looks back. Every command says which moment the guest saw. For this command the host puts all
##   others back to that moment, and then the shot flies through the missed time at once.
##   So a shot that hits on the screen of the guest really hits.
## - A guest gets the time to dodge. The host learns late where the guest walked. So a shot or an explosion hits
##   their hero only when the host knows where the hero was at that moment on the guest's own screen.

const MAX := 0.5          # seconds. An older picture does not count
const SMALL := 0.03       # not worth the work
const STEP := 1.0 / 60.0

var w: World
var guests: Array[Hero] = []
var now := -1.0           # the moment that the world shows during a look back, or -1
var places: Array[Dictionary] = []   # {t, at}: where everybody was
var shots: Array[Proj] = []          # shots that can still hit a guest
var late: Array[Dictionary] = []     # things that wait: {at, act, p, turn}


func _init(world: World) -> void:
	w = world


func dispose() -> void:
	for h in guests:
		h.seat = null
		h.lag = 0.0
	guests.clear()
	places.clear()
	shots.clear()
	late.clear()
	w = null


func time() -> float:
	return w.time if now < 0.0 else now


# --- looking back -----------------------------------------------------------

func _remember() -> void:
	var at := {}
	for u in w.units:
		if u.alive and not u.is_fixed():
			at[u.id] = Vector3(u.pos.x, u.pos.y, u.aim)
	places.append({"t": w.time, "at": at})
	while places.size() > 2 and places[1].t < w.time - MAX - 0.1:
		places.pop_front()


## Puts everybody near h, but not h, where they were at the time t. Give the result to _restore().
func _rewind(h: Hero, t: float, reach: float) -> Array[Array]:
	var moved: Array[Array] = []
	if places.is_empty() or t >= places[-1].t:
		return moved
	var i := places.size() - 1
	while i > 0 and places[i].t > t:
		i -= 1
	var a := places[i]
	var b := places[mini(i + 1, places.size() - 1)]
	var k: float = clampf((t - a.t) / (b.t - a.t), 0.0, 1.0) if b.t > a.t else 0.0
	for u in w.units:
		if u == h or not u.alive or absf(u.pos.x - h.pos.x) > reach or absf(u.pos.y - h.pos.y) > reach:
			continue
		if not a.at.has(u.id):
			continue
		var p: Vector3 = a.at[u.id]
		var q: Vector3 = b.at.get(u.id, p)
		var from := Vector2(p.x, p.y)
		var to := Vector2(q.x, q.y)
		var there := to if from.distance_squared_to(to) > 22500.0 else from.lerp(to, k)   # a teleport: do not slide
		moved.append([u, u.pos, there, u.aim])
		u.pos = there
		u.aim = lerp_angle(p.z, q.z, k)
	return moved


func _restore(moved: Array[Array]) -> void:
	for m in moved:
		var u: Unit = m[0]
		u.pos = m[1] + (u.pos - m[2])   # if something moved it meanwhile, keep that
		u.aim = m[3]


## Runs one command of a guest as if everybody still stood where the guest saw them.
func look_back(h: Hero, c: Cmd, ago: float) -> void:
	var reach := 1650.0 if h.wpn.kind == "rifle" else 480.0
	var turned: Array[Array] = []
	if h.cls == "pyro" and c.alt:
		turned = _rewind_shots(h, c.seen)
	var first := w.projs.size()
	var moved := _rewind(h, c.seen, reach)
	w._step_hero(h, c, w.tick)
	_restore(moved)
	var fresh: Array[Proj] = []
	for i in range(first, w.projs.size()):
		fresh.append(w.projs[i])
	for t in turned:
		var p: Proj = t[0]
		if p.turn != t[3]:   # our airblast sent it back
			p.way.clear()
			p.wait_until = 0.0
			fresh.append(p)
		else:
			p.pos = t[1]
			p.dead = t[2]
	var far := 0.0
	for p in fresh:
		p.no = c.no
		p.born = c.seen - w.tick
		far = maxf(far, p.vel.length())
	reach = far * ago + 220.0
	while ago > 0.0005 and not fresh.is_empty():
		var dt := minf(STEP, ago)
		ago -= dt
		now = w.time - ago
		moved = _rewind(h, now, reach)
		var flying := false
		for p in fresh:
			if not p.dead:
				w._fly(p, dt)
				flying = true
		_restore(moved)
		if not flying:
			break
	now = -1.0
	# For the others the shot starts far from the hero, or it is over already. A thin line shows where it came from.
	for p in fresh:
		if p.lob_total == 1.0 and p.kind not in ["flame", "sticky"] and p.from.distance_squared_to(p.pos) > 900.0:
			w.event("tracer", {"a": p.from, "b": p.pos, "team": p.team, "big": false})


## Puts enemy shots back too, so a guest can airblast the rocket that they see.
func _rewind_shots(h: Hero, t: float) -> Array[Array]:
	for q in late:   # shots that wait, because they may still hit a guest on their screen
		if q.has("p") and q.turn == q.p.turn and q.p not in w.projs:
			w.projs.append(q.p)
	var out: Array[Array] = []
	for p in w.projs:
		if p.team == h.team or p.stuck or (p.dead and p.wait_until <= w.time):
			continue
		out.append([p, p.pos, p.dead, p.turn])
		if p.home_on != null:
			p.pos += p.vel * (t - (w.time - w.tick))
		else:
			p.pos = p.from + p.vel * maxf(0.0, t - p.born)
		p.dead = false
	return out


# --- the guest gets the time to dodge ---------------------------------------

## Runs act when the player of this hero sees this moment.
func when_seen(u: Unit, act: Callable) -> void:
	late.append({"at": time() + u.lag, "act": act})


## The shot p is over, but maybe it hits a guest first. Then act does not happen.
func wait(p: Proj, act: Callable) -> void:
	late.append({"at": p.wait_until, "act": act, "p": p, "turn": p.turn})


## Remembers the way of a shot near guests of the other team.
func note(p: Proj, to: Vector2) -> void:
	if p.home_on != null:
		return
	for h in guests:
		if h.lag > 0.0 and h.team != p.team and h.alive and h.pos.distance_squared_to(p.pos) < 810000.0:
			if p.way.is_empty():
				shots.append(p)
			p.way.append([time(), p.pos, to, p.turn])
			return


## Does this shot fly past this guest for now? after_step() looks at it later.
func passes(p: Proj, u: Unit, to: Vector2) -> bool:
	var h: Hero = u
	var t := time()
	if t <= h.seat.saw_to:
		return false   # this moment is over on their screen: what the shooter saw counts
	var near := Geometry2D.get_closest_point_to_segment(h.pos, p.pos, to)
	if near.distance_to(h.pos) < h.radius + p.radius + 45.0:
		p.wait_until = maxf(p.wait_until, t + h.lag + w.tick * 2.0)
	return true


## After every step of the match.
func after_step() -> void:
	_remember()
	for h in guests:
		var from: float = maxf(h.seat.saw_to, w.time - MAX - 0.1)
		var to: float = clampf(h.seat.seen, w.time - MAX, w.time)
		h.seat.saw_to = maxf(from, to)
		if h.lag <= 0.0 or not h.alive or to <= from:
			continue
		for p in shots.duplicate():
			if p.team != h.team and not p.hit.has(h.id):
				_meet(p, h, from, to)
	var keep: Array[Proj] = []
	for p in shots:
		while not p.way.is_empty() and p.way[0][0] < w.time - MAX - 0.1:
			p.way.pop_front()
		if not p.way.is_empty():
			keep.append(p)
	shots = keep
	if late.is_empty():
		return
	var due := late.filter(func(q: Dictionary) -> bool: return q.at <= w.time)
	late = late.filter(func(q: Dictionary) -> bool: return q.at > w.time)
	for q: Dictionary in due:
		if w.winner < 0 and (not q.has("p") or q.turn == q.p.turn):
			q.act.call()


## Did the shot touch h between these two moments of the guest's screen?
func _meet(p: Proj, h: Hero, from: float, to: float) -> void:
	for s: Array in p.way:
		if s[0] <= from or s[0] > to or s[3] != p.turn:
			continue
		var near := Geometry2D.get_closest_point_to_segment(h.pos, s[1], s[2])
		if near.distance_to(h.pos) > h.radius + p.radius:
			continue
		p.hit[h.id] = true
		if p.pierce:
			w._proj_touch(p, h)
			return
		p.left = minf(p.total, p.left + near.distance_to(p.pos))
		p.pos = near
		p.dead = true
		p.turn += 1
		p.way.clear()
		w._proj_touch(p, h)
		return
