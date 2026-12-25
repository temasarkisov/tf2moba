class_name NetLine
extends RefCounted
## One free public message server (MQTT over a secure WebSocket). It connects again after a problem.
## Everybody can listen there, so wire.gd encrypts every message.

var name := ""
var url := ""
var login := ""
var cost := 1.0            # a bigger number: use it only when nothing else works
var ready := false
var drops := 0
var on_body: Callable      # (line, bytes)
var log: Callable          # (text)

var _inbox := ""
var _ws: WebSocketPeer = null
var _buf := PackedByteArray()
var _said_hello := false
var _heard := 0.0
var _pinged := 0.0
var _next := 0.0
var _fails := 0


func _init(server: Dictionary, inbox: String) -> void:
	name = server.name
	url = server.url
	login = server.get("login", "")
	cost = server.get("cost", 1.0)
	_inbox = inbox


func send(to: String, body: PackedByteArray) -> void:
	if ready and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send(_packet(0x30, _text(to), body))


func tick(now: float) -> void:
	if _ws == null:
		if now >= _next:
			_start(now)
		return
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _said_hello:
			_said_hello = true
			var id := "tm" + Crypto.new().generate_random_bytes(8).hex_encode()
			var head := _text("MQTT")
			head.append_array([4, 0xC2 if login != "" else 2, 0, 60])
			head.append_array(_text(id))
			if login != "":
				head.append_array(_text(login))
				head.append_array(_text(login))
			_ws.send(_packet(0x10, head))
		while _ws != null and _ws.get_available_packet_count() > 0:
			_heard = now
			_buf.append_array(_ws.get_packet())
			_read()
	elif state == WebSocketPeer.STATE_CLOSED:
		_drop(now, "closed")
	if _ws == null:
		return
	if now - _heard > 8.0:   # some filters freeze a connection after a few kilobytes. A new one works again
		_drop(now, "no answer")
	elif ready and now - _heard > 1.9 and now - _pinged > 1.9:
		_pinged = now
		_ws.send(_packet(0xC0, PackedByteArray()))


## The app stood still for a moment. That is not the fault of the server.
func forgive(secs: float) -> void:
	_heard += secs


func stop() -> void:
	_next = INF
	ready = false
	if _ws != null:
		_ws.close()
		_ws = null


func _start(now: float) -> void:
	_heard = now
	_pinged = now
	_said_hello = false
	_buf.clear()
	_ws = WebSocketPeer.new()
	_ws.supported_protocols = PackedStringArray(["mqtt"])
	_ws.inbound_buffer_size = 1 << 18
	_ws.outbound_buffer_size = 1 << 18
	if _ws.connect_to_url(url) != OK:
		_drop(now, "cannot connect")


func _drop(now: float, why: String) -> void:
	log.call("%s: %s" % [name, why])
	drops += 1
	ready = false
	_ws.close()
	_ws = null
	_next = now + minf(15.0, pow(2.0, _fails))
	_fails += 1


func _read() -> void:
	while _buf.size() > 1:
		var i := 1
		var size := 0
		var m := 1
		while true:
			if i >= _buf.size():
				return
			var b := _buf[i]
			i += 1
			size += (b & 127) * m
			m *= 128
			if b & 128 == 0 or i >= 5:
				break
		if _buf.size() < i + size:
			return
		var type := _buf[0] >> 4
		var p := _buf.slice(i, i + size)
		_buf = _buf.slice(i + size)
		if type == 2:
			if p.size() < 2 or p[1] != 0:
				_drop(Wire.now(), "refused")
				return
			var ask := PackedByteArray([0, 1])
			ask.append_array(_text(_inbox))
			ask.append(0)
			_ws.send(_packet(0x82, ask))
		elif type == 9:
			if p.size() < 3 or p[2] > 2:
				_drop(Wire.now(), "refused")
				return
			ready = true
			_fails = 0
			log.call(name + ": ready")
		elif type == 3 and p.size() > 2:
			on_body.call(self, p.slice(2 + (p[0] << 8 | p[1])))
			if _ws == null:
				return


static func _text(s: String) -> PackedByteArray:
	var raw := s.to_utf8_buffer()
	var out := PackedByteArray([raw.size() >> 8, raw.size() & 255])
	out.append_array(raw)
	return out


static func _packet(type: int, head: PackedByteArray, body := PackedByteArray()) -> PackedByteArray:
	var n := head.size() + body.size()
	var out := PackedByteArray([type])
	while true:
		out.append(n & 127 | (128 if n > 127 else 0))
		n >>= 7
		if n == 0:
			break
	out.append_array(head)
	out.append_array(body)
	return out
