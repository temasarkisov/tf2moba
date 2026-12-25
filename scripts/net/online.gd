class_name Online
extends RefCounted
## Play with friends: up to 6 people in one room, in one team or against each other. Bots play the other heroes.
##
## One computer is the host and runs the real match. The others are guests: they send their commands and get
## pictures of the match. How messages travel is in wire.gd and net_link.gd, how the delay is hidden is in lag.gd
## and net_guest.gd.
##
## host to guest:  room, start, stop, old, full    guest to host:  hello, pick, team
## Pictures and commands go with send_now(). Their first byte is the number of the match.

signal started()                # world and me are ready
signal stopped()                # the match is over, back to the room
signal ended(why: String)       # there is no room any more. "" = we left

const LOST_AFTER := 12.0        # seconds without any message: a bot takes the hero
const GIVE_UP := 40.0           # the guest does not wait longer for the host
const SLOW_JOIN := 12.0         # then we show advice


## One of the six heroes of the room. 0-2 are RED, 3-5 are BLU.
class Spot:
	var who := ""               # "" = bot, "host", or the id of the friend's link
	var nick := ""
	var cls := ""
	var items: Array[String] = []
	var tab := ""               # the running game of the friend who sits or sat here
	var delay := 0
	var way := ""
	var link: NetLink = null
	var guest: NetHost.Guest = null


var role := ""                  # "", "host" or "guest"
var code := ""
var spots: Array[Spot] = []
var mine := -1                  # my spot
var nick := ""
var cls := "soldier"
var items: Array[String] = []
var playing := false            # the room has a match now
var world: World = null
var me: Hero = null
var wire: Wire = null
var link: NetLink = null        # guest: the connection to the host
var version := Pack.VERSION     # tests change it

var _tab := Crypto.new().generate_random_bytes(6).hex_encode()   # one number for one running game
var _host: NetHost = null
var _guest: NetGuest = null
var _match_no := 0
var _shown := false             # guest: started() was sent for this match
var _since := 0.0
var _told_at := 0.0
var _dirty := false
var _old: Array[Dictionary] = []   # {link, at}: friends that cannot play here


func active() -> bool:
	return role != ""


static func team_of(i: int) -> int:
	return i / 3


# --- open and close ---------------------------------------------------------

func create(team: int) -> void:
	leave()
	role = "host"
	code = Wire.new_code()
	_empty_spots()
	mine = team * 3
	var s := spots[mine]
	s.who = "host"
	_open_wire()
	pick(cls, items)


func join(room_code: String) -> void:
	leave()
	role = "guest"
	code = room_code
	_empty_spots()
	mine = -1
	_open_wire()


func leave() -> void:
	if role == "":
		return
	_drop_match()
	_close_wire()
	role = ""
	spots.clear()
	_old.clear()
	mine = -1


func _end(why: String) -> void:
	leave()
	ended.emit(why)


func _empty_spots() -> void:
	spots.clear()
	for i in 6:
		spots.append(Spot.new())


func _open_wire() -> void:
	_since = Wire.now()
	wire = Wire.new(code, role == "host")
	wire.linked.connect(_on_linked)
	wire.start()


func _close_wire() -> void:
	if wire != null:
		wire.stop()
	wire = null
	link = null


func _on_linked(l: NetLink) -> void:
	l.closed.connect(func(again: bool) -> void: _on_closed.call_deferred(l, again))
	if role == "host":
		l.got.connect(func(m: Dictionary) -> void: _from_guest(l, m))
		l.got_now.connect(func(b: PackedByteArray) -> void: _commands(l, b))
	else:
		link = l
		l.got.connect(_from_host)
		l.got_now.connect(_picture)
		l.opened.connect(func() -> void:
			l.send({"t": "hello", "v": version, "tab": _tab, "nick": nick, "cls": cls, "items": items}))


func _on_closed(l: NetLink, again: bool) -> void:
	if role == "host":
		_lose(l)
	elif role == "guest" and l == link:
		if again:       # we were away for too long. Come in again, the hero waits for us
			_close_wire()
			_open_wire()
		else:
			_end("The host closed the room.")


## Call this often: it reads and sends messages.
func tick() -> void:
	if role == "":
		return
	var w := wire   # a message can close the room, and w must live until its tick() ends
	w.tick()
	if role == "host":
		for s in spots:
			if s.link != null and s.link.quiet_for() > LOST_AFTER:
				_lose(s.link, true)
		for o: Dictionary in _old.duplicate():
			if Wire.now() - o.at > 4.0:
				_old.erase(o)
				wire.drop(o.link)
		if _dirty or Wire.now() - _told_at > 2.0:
			_tell_room()
	elif role == "guest":
		if link != null and link.quiet_for() > GIVE_UP and mine >= 0:
			_end("The host does not answer any more.")
		elif _guest != null and _guest.ready and not _shown:
			_shown = true
			world = _guest.w
			me = _guest.me
			started.emit()


# --- the room, host ---------------------------------------------------------

func _spot_of(l: NetLink) -> int:
	for i in spots.size():
		if spots[i].link == l and l != null:
			return i
	return -1


## Friends normally want to play together, so the team of the host comes first.
func _free_spot(tab: String) -> int:
	for i in 6:
		if playing and spots[i].who == "" and spots[i].tab == tab:
			return i   # they come back
	for only_new: bool in [true, false]:   # keep the hero of somebody who can come back
		for t: int in [team_of(mine), 1 - team_of(mine)]:
			for i in range(t * 3, t * 3 + 3):
				if spots[i].who == "" and not (only_new and playing and spots[i].tab != ""):
					return i
	return -1


func _from_guest(l: NetLink, m: Dictionary) -> void:
	var i := _spot_of(l)
	match m.get("t"):
		"hello":
			if i >= 0:
				return
			var tab := str(m.get("tab", "")).left(16)
			if _num(m.get("v")) != version:
				l.send({"t": "old", "v": version})
				_old.append({"link": l, "at": Wire.now()})
				return
			for k in 6:   # the same friend over a new connection
				if spots[k].link != null and spots[k].tab == tab:
					_lose(spots[k].link)
			i = _free_spot(tab)
			if i < 0:
				l.send({"t": "full"})
				_old.append({"link": l, "at": Wire.now()})
				return
			var s := spots[i]
			s.who = l.who.hex_encode()
			s.link = l
			s.tab = tab
			s.nick = Pack.clean_nick(str(m.get("nick", "")))
			if s.nick == "": s.nick = "Friend %d" % (i + 1)
			_take_pick(i, m)
			_tell_room()
			if playing:
				_seat_guest(i)
				_news("%s joined the match" % s.nick, team_of(i))
		"pick":
			if i >= 0: _take_pick(i, m)
		"team":
			if i >= 0: _move(i)


func _take_pick(i: int, m: Dictionary) -> void:
	var s := spots[i]
	var c := known_class(m.get("cls"))
	var it := known_items(c, m.get("items"))
	s.cls = c
	s.items = it
	_dirty = true
	if playing and world != null:
		var h := world.heroes[i]
		if h.cls != c or h.items != it:
			h.next_cls = c
			h.next_items = it
		else:
			h.next_cls = ""


## Messages come from other computers, so never trust what is in them.
static func _num(v: Variant) -> int:
	return int(v) if v is float or v is int else 0


static func known_class(v: Variant) -> String:
	return v if v is String and Defs.CLASSES.has(v) else "soldier"


static func known_items(c: String, v: Variant) -> Array[String]:
	var out := Defs.default_items(c)
	if v is Array and v.size() == 2:
		for slot in 2:
			if v[slot] is String and v[slot] in Defs.CLASSES[c].slots[slot]:
				out[slot] = v[slot]
	return out


## To the other team, if there is a free place.
func _move(i: int) -> void:
	if playing:
		return
	var t := 1 - team_of(i)
	for k in range(t * 3, t * 3 + 3):
		if spots[k].who == "":
			var s := spots[i]
			spots[i] = Spot.new()
			spots[k] = s
			if i == mine: mine = k
			_dirty = true
			return


## A friend left, or does not answer.
func _lose(l: NetLink, again := false) -> void:
	var i := _spot_of(l)
	if wire != null:
		wire.drop(l, again)
	if i < 0:
		return
	var s := spots[i]
	if s.guest != null:
		if _host != null: _host.remove(s.guest)
		_news("%s left. A bot plays now" % s.nick, team_of(i))
	s.link = null
	s.guest = null
	s.who = ""
	s.nick = ""
	if not playing:
		spots[i] = Spot.new()
	_dirty = true


func _news(text: String, team: int) -> void:
	if world != null:
		world.events.append({"t": "notice", "text": text, "team": team})


func _tell_room() -> void:
	_dirty = false
	_told_at = Wire.now()
	var list: Array = []
	for s in spots:
		if s.link != null:
			s.delay = roundi(s.link.delay)
			s.way = s.link.way
		list.append([1 if s.who != "" else 0, s.nick, s.cls, s.items, s.delay, s.way])
	for i in 6:
		if spots[i].link != null:
			spots[i].link.send({"t": "room", "spots": list, "mine": i, "playing": int(playing)})


# --- the match, host --------------------------------------------------------

func start(match_seed := 0) -> void:
	if role != "host":
		return
	_drop_match()
	_match_no = (_match_no + 1) & 255
	var rng := RandomNumberGenerator.new()
	if match_seed == 0: rng.randomize()
	else: rng.seed = match_seed
	var roster: Array[Dictionary] = []
	for t in 2:
		var pool := Defs.CLASS_ORDER.duplicate()
		for i in range(t * 3, t * 3 + 3):
			if spots[i].who != "": pool.erase(spots[i].cls)
		for i in range(t * 3, t * 3 + 3):
			var s := spots[i]
			if s.who != "":
				roster.append({"team": t, "cls": s.cls, "items": s.items, "human": true, "nick": s.nick})
			else:
				spots[i] = Spot.new()
				var c: String = pool.pop_at(rng.randi() % pool.size())
				roster.append({"team": t, "cls": c, "items": Defs.random_items(c, rng)})
	world = World.new()
	world.setup(roster, match_seed)
	_host = NetHost.new(world)
	me = world.heroes[mine]
	playing = true
	_tell_room()
	for i in 6:
		if spots[i].link != null:
			_seat_guest(i)
	started.emit()


func _seat_guest(i: int) -> void:
	var s := spots[i]
	var h := world.heroes[i]
	var no := PackedByteArray([_match_no])
	var l := s.link
	s.guest = _host.add(h, func(b: PackedByteArray) -> void: l.send_now(no + b), l)
	h.nick = s.nick
	h.title = s.nick
	l.send({"t": "start", "no": _match_no, "me": h.id})


func _commands(l: NetLink, b: PackedByteArray) -> void:
	var i := _spot_of(l)
	if i >= 0 and spots[i].guest != null and b.size() > 1 and b[0] == _match_no:
		_host.take(spots[i].guest, b.slice(1))


## Back to the room with everybody.
func stop() -> void:
	if role != "host" or not playing:
		return
	_drop_match()
	for i in 6:
		if spots[i].link != null: spots[i].link.send({"t": "stop"})
		elif spots[i].who == "": spots[i] = Spot.new()
	_dirty = true
	stopped.emit()


func _drop_match() -> void:
	playing = false
	for s in spots:
		s.guest = null
	_host = null
	if _guest != null:
		_guest.dispose()
	elif world != null:
		world.dispose()
	_guest = null
	world = null
	me = null
	_shown = false


## One step of the match. Read and clear world.events after it.
func step(c: Cmd) -> void:
	if _host != null:
		world.step(1.0 / 60.0, {me.id: c})
		_host.after_step()
	elif _guest != null and _shown and link != null:
		_guest.slow = link.slow
		_guest.step(c, Wire.now())


# --- guest ------------------------------------------------------------------

func _from_host(m: Dictionary) -> void:
	match m.get("t"):
		"room":
			var list: Variant = m.get("spots")
			if not (list is Array) or list.size() != 6:
				return
			for i in 6:
				var v: Variant = list[i]
				if not (v is Array) or v.size() < 6:
					return
				var s := spots[i]
				s.who = "friend" if _num(v[0]) == 1 else ""
				s.nick = Pack.clean_nick(str(v[1]))
				s.cls = known_class(v[2]) if v[2] is String and v[2] != "" else ""
				if s.cls != "": s.items = known_items(s.cls, v[3])
				s.delay = clampi(_num(v[4]), 0, 9999)
				s.way = str(v[5]).left(20)
			mine = clampi(_num(m.get("mine")), 0, 5)
			playing = _num(m.get("playing")) == 1
		"start":
			var was := _shown
			_drop_match()
			if was: stopped.emit()
			playing = true
			_match_no = _num(m.get("no")) & 255
			var l := link
			var no := PackedByteArray([_match_no])
			_guest = NetGuest.new(_num(m.get("me")), func(b: PackedByteArray) -> void: l.send_now(no + b))
		"stop":
			_drop_match()
			stopped.emit()
		"old":
			_end("Your friend has a newer version of the game. Get it here: github.com/temasarkisov/tf2moba/releases"
				if _num(m.get("v")) > version else "Your friend has an older version of the game. They need the newest one: github.com/temasarkisov/tf2moba/releases")
		"full":
			_end("This room is full: 6 people play already.")


func _picture(b: PackedByteArray) -> void:
	if _guest != null and b.size() > 1 and b[0] == _match_no:
		_guest.take(b.slice(1), Wire.now())


# --- for both ---------------------------------------------------------------

## My class for the next match, or for the next respawn.
func pick(c: String, i: Array[String]) -> void:
	cls = c
	items = i.duplicate()
	if role == "host":
		spots[mine].nick = nick if nick != "" else "Host"
		_take_pick(mine, {"cls": c, "items": i})
	elif role == "guest" and link != null and mine >= 0:
		link.send({"t": "pick", "cls": c, "items": i})


func switch_team() -> void:
	if role == "host": _move(mine)
	elif link != null and mine >= 0: link.send({"t": "team"})


## One sentence for the room screen: what happens now, and what can help.
func status() -> String:
	var waited := Wire.now() - _since
	if role == "":
		return ""
	if not wire.ready:
		if waited < 6.0:
			return "Connecting…"
		return "Your computer cannot reach the helper servers. Check the internet, or turn your VPN on or off. Still trying…"
	if role == "host":
		var n := spots.filter(func(s: Spot) -> bool: return s.who != "").size()
		return "The room is open. Send the code to your friends." if n < 2 else "%d people are here. Bots play the other heroes." % n
	if link == null or not link.open:
		return "Looking for your friend…" if waited < SLOW_JOIN \
			else "Your friend does not answer yet. Check the code, and ask them to keep the game open. Still trying…"
	if link.quiet_for() > 3.0:
		return "No answer from the host for %d seconds. Still trying…" % link.quiet_for()
	if mine < 0:
		return "Connected. Waiting for the room…"
	if playing:
		return "Joining the match…"
	if link.slow and waited > SLOW_JOIN:
		return "Connected over a helper server, so the game may answer later. It still looks for a direct way."
	return "Connected. The host starts the match."


## A short note about the connection for the match screen.
func note() -> String:
	if role == "guest" and link != null:
		if link.quiet_for() > 1.5:
			return "No answer from the host…"
		return "%d ms, %s" % [roundi(link.delay), "direct" if link.way == "direct" else "own server" if link.way == "own server" else "helper server"]
	if role == "host":
		var worst := -1.0
		for s in spots:
			if s.link != null: worst = maxf(worst, s.link.delay)
		return "You are the host" if worst < 0.0 else "You are the host. Friends: %d ms" % roundi(worst)
	return ""


func in_trouble() -> bool:
	return role == "guest" and (link == null or link.quiet_for() > 1.5)


## For finding out why a connection does not work. No internet addresses, names or room code in it.
func report() -> String:
	return "TF2 MOBA connection report\nversion %d, %s, %s\n%s" % [Pack.VERSION, OS.get_name(), role, wire.about() if wire != null else ""]


func _guess_fixes() -> Array[float]:   # for tests
	return _guest.fixes if _guest != null else [] as Array[float]
