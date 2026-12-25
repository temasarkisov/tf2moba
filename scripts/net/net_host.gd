class_name NetHost
extends RefCounted
## The match on the computer of the host: takes the commands of the guests and sends them pictures of the match.
## It does not know how messages travel. See lag.gd for hiding the delay.

const EVERY := 2           # steps between two pictures: 30 per second
const FAR := 1500.0        # farther things are only on the small map, so they are sent less often
const SHOT_FAR := 1900.0


class Guest:
	var h: Hero
	var seat: Seat
	var out: Callable               # sends bytes to this guest
	var link: NetLink = null        # null in tests
	var no := 0                     # number of the last picture
	var acked := 0                  # the newest picture that the guest has
	var sent := {}                  # number -> {rows, news, at}
	var rows := {}
	var news: Array[Array] = []     # events that the guest did not confirm yet: [number, bytes]
	var news_no := 0
	var score_t := 0.0
	var last_at := 0.0
	var bytes := 0                  # for tests


var w: World
var guests: Array[Guest] = []
var _step := 0
var _names := Pack.EVENTS.keys()


func _init(world: World) -> void:
	w = world
	w.lag = Lag.new(w)


## This hero is played by a guest from now on.
func add(h: Hero, out: Callable, link: NetLink = null) -> Guest:
	var g := Guest.new()
	g.h = h
	g.out = out
	g.link = link
	g.seat = Seat.new(h, w)
	h.bot = null
	h.seat = g.seat
	w.lag.guests.append(h)
	guests.append(g)
	return g


## The guest left. A bot plays the hero from now on.
func remove(g: Guest) -> void:
	guests.erase(g)
	w.lag.guests.erase(g.h)
	g.h.seat = null
	g.h.lag = 0.0
	g.h.nick = ""
	g.h.title = g.h.def.name
	g.h.bot = Bot.new(g.h, w)
	g.h.bot.on_spawn()


## A message of a guest: what they have, and their commands.
func take(g: Guest, bytes: PackedByteArray) -> void:
	if bytes.size() < 9:
		return
	var b := StreamPeerBuffer.new()
	b.data_array = bytes
	var acked := b.get_u32()
	var first := b.get_u32()
	var n := b.get_u8()
	if g.sent.has(acked) and acked > g.acked:
		g.acked = acked
		var upto: int = g.sent[acked].news
		while not g.news.is_empty() and g.news[0][0] <= upto:
			g.news.pop_front()
		for k: int in g.sent.keys():
			if k < acked:
				g.sent.erase(k)
	if b.get_available_bytes() < n * Pack.CMD_SIZE:
		return
	var list: Array[Cmd] = []
	for i in n:
		var c := Pack.get_cmd(b)
		c.no = first + i
		list.append(c)
	g.seat.take(list)


## Call this after every step of the match, before the events are cleared.
func after_step() -> void:
	_step += 1
	if guests.is_empty():
		return
	for e in w.events:
		if not Pack.EVENTS.has(e.t):
			continue
		var bytes := PackedByteArray()
		for g in guests:
			if _wants(g, e):
				if bytes.is_empty():
					bytes = Pack.event(e)
				g.news_no += 1
				g.news.append([g.news_no, bytes])
	if _step % EVERY == 0:
		send()


func _wants(g: Guest, e: Dictionary) -> bool:
	if e.get("skip", -1) == g.h.id:
		return false
	if e.t in Pack.NEWS:
		return true
	match e.t:
		"resupply": return e.id == g.h.id
		"hit":
			if e.src != g.h.id and e.id != g.h.id and e.amt < 3.0:
				return false
	var at: Vector2 = e.pos if e.has("pos") else e.a
	return at.distance_squared_to(g.h.pos) < SHOT_FAR * SHOT_FAR or not g.h.alive


func send() -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	var shared: Array = [null, null]
	for g in guests:
		if not _may_send(g, now):
			continue
		var team := g.h.team
		if shared[team] == null:
			shared[team] = _picture(team)
		_send_one(g, shared[team], now)


## Slow internet: do not make a queue of old pictures.
func _may_send(g: Guest, now: float) -> bool:
	if g.link == null:
		return true
	if not g.link.open:
		return false
	if g.sent.is_empty():
		return true
	var oldest: float = g.sent.values()[0 if g.sent.size() < 2 else 1].at   # the first one is confirmed already
	if g.link.slow:
		return now - g.last_at > 1.0 / 16.0 and (g.sent.size() < 3 or now - oldest < maxf(0.45, g.link.delay * 0.0016))
	return now - oldest < 1.0 or now - g.last_at > 0.2


## The rows of the whole match for one team. Hidden enemies are not in it.
func _picture(team: int) -> Dictionary:
	var rows := {}
	rows[Pack.key(Pack.Row.MATCH, 0)] = Pack.match_row(w)
	rows[Pack.key(Pack.Row.GOALS, 0)] = Pack.goals(w)
	for h in w.heroes:
		rows[Pack.key(Pack.Row.THING, h.id)] = Pack.thing(h)
		rows[Pack.key(Pack.Row.INFO, h.id)] = Pack.info(h)
	for u in w.units:
		var shown: bool = u.team == team or u.team == World.NEUTRAL or not u.hidden[team]
		if u.kind == Unit.Kind.HERO:
			if shown or not u.alive:
				rows[Pack.key(Pack.Row.PLACE, u.id)] = Pack.place(u, u.seen[team])
				rows[Pack.key(Pack.Row.HERO, u.id)] = Pack.hero(u, w.time)
		elif u.alive and shown:
			rows[Pack.key(Pack.Row.THING, u.id)] = Pack.thing(u)
			rows[Pack.key(Pack.Row.PLACE, u.id)] = Pack.place(u, u.seen[team])
			if u.kind != Unit.Kind.MINION:
				rows[Pack.key(Pack.Row.STATE, u.id)] = Pack.state(u, w.time)
	return rows


func _send_one(g: Guest, all: Dictionary, now: float) -> void:
	g.no += 1
	var rows := {}
	var me := g.h.pos
	for k: int in all:
		var row: PackedByteArray = all[k]
		if k >> 16 == Pack.Row.PLACE and (g.no + k) % 6 != 0 and g.rows.has(k):
			var p := Pack.place_of(row)
			if absf(p.x - me.x) > FAR or absf(p.y - me.y) > FAR:
				var old: PackedByteArray = g.rows[k]
				if (old[7] ^ row[7]) & 17 == 0:   # dead or seen: tell at once
					row = old
		rows[k] = row
	for p in w.projs:
		if p.pos.distance_squared_to(me) > SHOT_FAR * SHOT_FAR and g.h.alive:
			continue
		# A shot that flies straight always has the same row, so it is sent only once.
		if p.home_on != null or p.row.is_empty() or p.row_turn != p.turn * 2 + int(p.stuck):
			p.row = Pack.shot(p, w.time)
			p.row_turn = p.turn * 2 + int(p.stuck)
		rows[Pack.key(Pack.Row.SHOT, p.id)] = p.row
	var sums := w.time > g.score_t or w.winner >= 0
	if sums:
		g.score_t = w.time + 1.0
	for h in w.heroes:
		var k := Pack.key(Pack.Row.SCORE, h.id)
		if sums or not g.rows.has(k):
			rows[k] = Pack.score(h)
		else:
			rows[k] = g.rows[k]
	g.rows = rows

	var b := StreamPeerBuffer.new()
	b.put_u32(g.no)
	b.put_u32(g.acked)
	b.put_double(w.time)
	b.put_u32(g.seat.done)
	var mine := Pack.own(g.h)
	b.put_u16(mine.size())
	b.put_data(mine)
	Pack.put_changes(b, g.sent[g.acked].rows if g.sent.has(g.acked) else {}, rows)
	while g.news.size() > 300:
		g.news.pop_front()
	var n := mini(g.news.size(), 160)
	b.put_u32(g.news[0][0] if n > 0 else 0)
	b.put_u8(n)
	for i in n:
		b.put_data(g.news[i][1])
	g.sent[g.no] = {"rows": rows, "news": g.news[n - 1][0] if n > 0 else 0, "at": now}
	if g.sent.size() > 90:   # the guest is silent for long: start again from nothing
		g.sent.clear()
		g.acked = 0
		g.rows = {}
	g.last_at = now
	g.bytes += b.data_array.size()
	g.out.call(b.data_array)
