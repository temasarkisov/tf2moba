class_name NetLink
extends RefCounted
## The connection to one friend.
##
## No single way between two computers always works, so we use all of them at the same time:
## - direct: the computers talk to each other (WebRTC). The fastest way.
## - own server: many networks do not allow a direct way. Then a small server passes the messages on.
## - lines: free public message servers (net_line.gd). They help the computers to find each other,
##   and they carry the match while nothing better works.
## The link always uses the fastest way that works now, and can change it in the middle of a match.
##
## There are two kinds of messages: send() always arrives, in the right order. send_now() is for the match:
## it can get lost, because the next one says the same and more.

signal opened()
signal got(msg: Dictionary)
signal got_now(bytes: PackedByteArray)
signal closed(again: bool)     # again: the host forgot us, but we may come in again

enum { PING = 1, PONG, SURE, HAVE, NOW, BYE }

## They only tell a computer its own internet address.
const STUN: Array[String] = ["stun:stun.l.google.com:19302", "stun:stun.cloudflare.com:3478", "stun:stun.nextcloud.com:443"]
## The same server as in Twin Beacons. How to make one: server/ in github.com/temasarkisov/twin-beacons.
## Everybody can read the password. This is fine: it only lets a computer use the server, and the server has limits.
## With an empty dictionary the game has no own server.
const OWN_SERVER := {"host": "153.51.163.122", "user": "twin", "password": "99f56607c3ce8e780d4fcd48"}


class Way:
	var name := ""
	var direct := false
	var cost := 1.0
	var out: Callable
	var line: NetLine = null
	var rtt := -1.0          # seconds for an answer, -1: no answer yet
	var dev := 0.0           # how uneven it is
	var lost := 0.0          # part of the messages without an answer
	var heard := -1.0
	var pinged := -1.0
	var pings := {}


class Try:
	var n := 0
	var own := false
	var pc: WebRTCPeerConnection
	var channel: WebRTCDataChannel
	var way: Way = null
	var born := 0.0
	var opened := 0.0


## For tests: "" = all ways, or only "direct", "own", "lines"
static var only := ""

var who := PackedByteArray()
var host := false
var open := false
var ways: Array[Way] = []
var cur: Way = null
var spare: Way = null
var log: Callable

var slow: bool:
	get: return cur == null or not cur.direct
var delay: float:            # milliseconds
	get: return 0.0 if cur == null or cur.rtt < 0.0 else (cur.rtt + cur.dev) * 1000.0
var way: String:
	get: return "" if cur == null else cur.name

var _heard := 0.0            # the last message over any way
var _ticked := -1.0
var _sent := 0
var _came := 0
var _queue: Array[Dictionary] = []   # {n, bytes, at, tries}
var _early := {}
var _owe := false
var _over := false
var _tries := {}             # number -> Try
var _dials := 0
var _dial_at := 0.0
var _try_no := 0


func _init(id: PackedByteArray, is_host: bool) -> void:
	who = id
	host = is_host
	_heard = Wire.now()


func add_way(name: String, direct: bool, cost: float, out: Callable) -> Way:
	var w := Way.new()
	w.name = name
	w.direct = direct
	w.cost = cost
	w.out = out
	ways.append(w)
	return w


func way_of(line: NetLine, out: Callable) -> Way:
	for w in ways:
		if w.line == line:
			return w
	var w := add_way(line.name, false, line.cost, out)
	w.line = line
	return w


# --- sending ----------------------------------------------------------------

func send(msg: Dictionary) -> void:
	if _over:
		return
	_sent += 1
	var b := StreamPeerBuffer.new()
	b.put_u8(SURE)
	b.put_u16(_sent & 0xffff)
	b.put_data(JSON.stringify(msg).to_utf8_buffer())
	_queue.append({"n": _sent & 0xffff, "bytes": b.data_array, "at": Wire.now(), "tries": 0})
	_put(b.data_array)


func send_now(bytes: PackedByteArray) -> void:
	if open and not _over:
		var b := PackedByteArray([NOW])
		b.append_array(bytes)
		_put(b)


func _put(b: PackedByteArray) -> void:
	if cur != null: cur.out.call(b)
	if spare != null: spare.out.call(b)


func close(quiet := false, again := false) -> void:
	if _over:
		return
	_over = true
	open = false
	if not quiet:
		for w in ways:
			w.out.call(PackedByteArray([BYE, 1 if again else 0]))
	for t: Try in _tries.values():
		_end_try(t)
	_tries.clear()
	ways.clear()
	cur = null
	spare = null


## Seconds since the last message of the friend.
func quiet_for() -> float:
	return Wire.now() - _heard


# --- receiving --------------------------------------------------------------

func take(w: Way, b: PackedByteArray) -> void:
	if _over or b.is_empty():
		return
	var now := Wire.now()
	if now - _heard > 0.6:   # their computer stood still. The late answers now say nothing about the way
		for x in ways: x.pings.clear()
	w.heard = now
	_heard = now
	match b[0]:
		PING:
			var back := b.duplicate()
			back[0] = PONG
			w.out.call(back)
			_open()
		PONG:
			if b.size() < 5:
				return
			var id := b.decode_u32(1)
			if w.pings.has(id):
				_answer(w, now - w.pings[id])
				w.pings.erase(id)
			_open()
		SURE:
			if b.size() < 3:
				return
			_owe = true
			var ahead := (b.decode_u16(1) - _came) & 0xffff
			if ahead > 0 and ahead < 1000:
				_early[ahead + _came] = b.slice(3)
			while _early.has(_came + 1):
				_came += 1
				var body: PackedByteArray = _early[_came]
				_early.erase(_came)
				var msg: Variant = JSON.parse_string(body.get_string_from_utf8())
				if msg is Dictionary:
					if msg.has("rtc"): _signal(msg.rtc)
					else: got.emit(msg)
				if _over:
					return
		HAVE:
			if b.size() < 3:
				return
			var n := b.decode_u16(1)
			while not _queue.is_empty() and (n - int(_queue[0].n)) & 0xffff < 32768:
				_queue.pop_front()
		NOW:
			if open:
				got_now.emit(b.slice(1))
		BYE:
			close(true)
			closed.emit(b.size() > 1 and b[1] == 1)


func _answer(w: Way, secs: float) -> void:
	if w.rtt < 0.0:
		w.rtt = secs
		w.dev = secs * 0.25
	else:
		secs = minf(secs, w.rtt * 1.5 + 0.06)   # one late answer does not count for much, many do
		w.dev = lerpf(w.dev, absf(secs - w.rtt), 0.2)
		w.rtt = lerpf(w.rtt, secs, 0.2)
	w.lost *= 0.85


func _open() -> void:
	if open:
		return
	open = true
	_choose()
	opened.emit()


# --- choosing the way -------------------------------------------------------

## Only this way is silent. When the friend's computer stands still for a moment, all ways are silent,
## and there is no reason to leave a good one.
func _silent(w: Way) -> bool:
	return _heard - w.heard > (2.0 if w.direct else 3.6)


func _speed(w: Way) -> float:
	return 9.0 if w.rtt < 0.0 else (w.rtt + 2.0 * w.dev) * w.cost * (1.0 + 4.0 * w.lost)


func _choose() -> void:
	var good: Array[Way] = []
	for w in ways:
		if w.heard >= 0.0 and not _silent(w) and (w.rtt >= 0.0 or not w.direct):
			good.append(w)
	if good.is_empty():
		return
	good.sort_custom(func(a: Way, b: Way) -> bool: return _speed(a) < _speed(b))
	var best := good[0]
	if cur in good and _speed(best) > _speed(cur) * 0.7:
		best = cur   # do not jump between two ways that are almost the same
	if best != cur:
		cur = best
		log.call("%s: now over %s" % ["friend " + who.hex_encode().left(4) if host else "host", best.name])
		for m in _queue:   # what was on its way over the old one is probably lost
			cur.out.call(m.bytes)
	# An uneven way: send everything over a second one too. The first copy counts.
	spare = null
	if cur.rtt + 2.0 * cur.dev > 0.13 or cur.lost > 0.1:
		for w in good:
			if w != cur and w.rtt >= 0.0 and w.cost <= 1.0 and (w.direct or not cur.direct):
				spare = w
				break


func tick(now: float) -> void:
	if _over:
		return
	if _ticked >= 0.0 and now - _ticked > 0.4:   # our own app stood still
		var gap := now - _ticked
		_heard += gap
		for w in ways:
			w.pings.clear()
			if w.heard >= 0.0: w.heard += gap
	_ticked = now
	_poll_tries(now)
	for w: Way in ways.duplicate():
		if w.line != null and not w.line.ready:
			ways.erase(w)
			continue
		if now - w.pinged > (0.5 if w.direct else 1.0):
			w.pinged = now
			for id: int in w.pings.keys():
				if now - w.pings[id] > maxf(1.5, w.rtt * 3.0):
					w.pings.erase(id)
					if not _silent(w) and _heard > now - 1.0:
						w.lost = minf(1.0, w.lost + 0.15)
			var p := PackedByteArray([PING, 0, 0, 0, 0])
			var id := int(now * 1000.0) & 0xffffffff
			p.encode_u32(1, id)
			w.pings[id] = now
			w.out.call(p)
	if cur != null and cur not in ways:
		cur = null
	if not open:
		return
	_choose()
	if _owe and cur != null:
		_owe = false
		var a := PackedByteArray([HAVE, 0, 0])
		a.encode_u16(1, _came & 0xffff)
		_put(a)
	# No answer for too long: send the oldest messages again, over all ways.
	for i in mini(3, _queue.size()):
		var m := _queue[i]
		if now - m.at > maxf(0.5, 3.0 * (cur.rtt if cur != null else 0.3)) * minf(4.0, pow(2.0, m.tries)):
			m.at = now
			m.tries += 1
			for w in ways:
				w.out.call(m.bytes)
	if not host:
		_dial(now)


# --- the direct way ---------------------------------------------------------
# The guest starts it, and starts it again when it breaks.

static func can_dial() -> bool:
	return ClassDB.class_exists("WebRTCLibPeerConnection") and only != "lines"


func _dial(now: float) -> void:
	if now < _dial_at or not can_dial():
		return
	for t: Try in _tries.values():
		if t.way != null and (not _silent(t.way) or now - t.opened < 5.0):
			return
	# First a really direct way. If it does not open soon, also with our own server. Many tries are needed:
	# from some networks half of the new connections to our server never get an answer.
	var own := _dials % 2 == 1 and not OWN_SERVER.is_empty()
	if only == "own": own = true
	elif only == "direct": own = false
	_dials += 1
	_dial_at = now + (3.0 if _dials < 6 else 10.0 if _dials < 10 else 60.0)
	_try_no += 1
	var t := _make_try(_try_no, own, now)
	if t != null:
		t.pc.create_offer()


func _make_try(n: int, own: bool, now: float) -> Try:
	var ice: Array = [{"urls": STUN}]
	if own and not OWN_SERVER.is_empty():
		ice.append({"urls": ["turn:%s:3478?transport=udp" % OWN_SERVER.host], "username": OWN_SERVER.user, "credential": OWN_SERVER.password})
	var t := Try.new()
	t.n = n
	t.own = own
	t.born = now
	t.pc = WebRTCPeerConnection.new()
	if t.pc.initialize({"iceServers": ice}) != OK:
		log.call("direct: cannot start")
		return null
	t.channel = t.pc.create_data_channel("game", {"negotiated": true, "id": 1, "ordered": false, "maxRetransmits": 0})
	if t.channel == null:
		log.call("direct: cannot make a channel")
		return null
	t.pc.session_description_created.connect(_on_description.bind(n))
	t.pc.ice_candidate_created.connect(_on_candidate.bind(n))
	_tries[n] = t
	return t


func _on_description(type: String, sdp: String, n: int) -> void:
	var t: Try = _tries.get(n)
	if t != null and t.pc.set_local_description(type, sdp) == OK:
		send({"rtc": {"n": n, "own": t.own, "type": type, "sdp": sdp}})


func _on_candidate(media: String, index: int, name: String, n: int) -> void:
	if only == "own" and "typ relay" not in name:
		return
	if _tries.has(n):
		send({"rtc": {"n": n, "ice": [media, index, name]}})


func _signal(m: Variant) -> void:
	if not (m is Dictionary) or not (m.get("n") is float) or not can_dial():
		return
	var n := int(m.n)
	var t: Try = _tries.get(n)
	if host and t == null and m.get("type") == "offer":
		for k: int in _tries.keys():   # old tries that never worked
			if k < n - 2 and _tries[k].way == null:
				_end_try(_tries[k])
				_tries.erase(k)
		t = _make_try(n, m.get("own") == true, Wire.now())
	if t == null:
		return
	if m.get("sdp") is String and m.get("type") is String:
		t.pc.set_remote_description(m.type, m.sdp)
	elif m.get("ice") is Array and m.ice.size() == 3 and m.ice[0] is String and m.ice[2] is String:
		t.pc.add_ice_candidate(m.ice[0], int(m.ice[1]), m.ice[2])


func _poll_tries(now: float) -> void:
	for t: Try in _tries.values():
		t.pc.poll()
		if _over:
			return
		var state := t.channel.get_ready_state()
		if state == WebRTCDataChannel.STATE_OPEN:
			if t.way == null:
				t.opened = now
				t.way = add_way("own server" if t.own else "direct", true, 0.8 if t.own else 0.7, _put_direct.bind(t.channel))
				t.way.heard = now
				log.call("direct try %d: open%s" % [t.n, " with our own server" if t.own else ""])
			while t.channel.get_available_packet_count() > 0:
				take(t.way, t.channel.get_packet())
				if _over:
					return
		elif t.way != null or state == WebRTCDataChannel.STATE_CLOSED or now - t.born > 15.0 or t.pc.get_connection_state() == WebRTCPeerConnection.STATE_FAILED:
			log.call("direct try %d: %s" % [t.n, "closed" if t.way != null else "failed"])
			if t.way != null and t.way.rtt >= 0.0:   # it worked before: try again at once
				_dials = 0
				_dial_at = now + 0.5
			_end_try(t)
			_tries.erase(t.n)
	# A direct way works well: we do not need the place on our own server.
	var best: Try = null
	for t: Try in _tries.values():
		if t.way != null and not t.own and now - t.opened > 10.0 and t.way == cur:
			best = t
	if best != null:
		for t: Try in _tries.values():
			if t != best and now - t.born > 5.0:
				_end_try(t)
				_tries.erase(t.n)


func _put_direct(b: PackedByteArray, channel: WebRTCDataChannel) -> void:
	if channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN and channel.get_buffered_amount() < 60000:
		channel.put_packet(b)


func _end_try(t: Try) -> void:
	if t.way != null:
		ways.erase(t.way)
		if cur == t.way: cur = null
		if spare == t.way: spare = null
	t.channel.close()
	t.pc.close()


## For finding out why a connection does not work. No internet addresses in it.
func about() -> String:
	var out := "%s, now: %s, waiting messages: %d" % ["connected" if open else "no answer yet", way if cur != null else "nothing", _queue.size()]
	for w in ways:
		out += "\n    %s: %s, %d ms, uneven %d ms, lost %d%%" % [w.name, "silent" if w.heard < 0.0 or _silent(w) else "works", w.rtt * 1000, w.dev * 1000, w.lost * 100]
	for t: Try in _tries.values():
		out += "\n    direct try %d%s: state %d" % [t.n, " (own server)" if t.own else "", t.pc.get_connection_state()]
	return out
