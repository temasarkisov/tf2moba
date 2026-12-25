class_name Wire
extends RefCounted
## Finds the friends of one room and makes a NetLink to each of them.
##
## Everybody can listen to a public message server. So every message there is encrypted and signed with keys made
## from the room code. Only people with the code can read or write them. The servers never see the code itself.

const LINES: Array[Dictionary] = [
	{"name": "HiveMQ", "url": "wss://broker.hivemq.com:8884/mqtt"},
	{"name": "shiftr", "url": "wss://public.cloud.shiftr.io:443/mqtt", "login": "public"},
	{"name": "EMQX", "url": "wss://broker.emqx.io:8084/mqtt", "cost": 20.0},   # it loses many messages
]
const CODE := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"   # no letters that look the same

## Tests of the screens switch the internet off.
static var offline := false

signal linked(link: NetLink)      # host: somebody came. guest: at the start

var host := false
var id := Crypto.new().generate_random_bytes(8)
var lines: Array[NetLine] = []
var links := {}                   # hex of who -> NetLink
var ready: bool:
	get: return lines.any(func(l: NetLine) -> bool: return l.ready)

var _crypto := Crypto.new()
var _topic := ""
var _key := PackedByteArray()
var _sign := PackedByteArray()
var _ended := {}
var _news: Array[String] = []
var _born := Wire.now()
var _ticked := -1.0


static func now() -> float:
	return Time.get_ticks_usec() / 1000000.0


## 12 letters: enough that nobody can guess the room.
static func new_code() -> String:
	var out := ""
	for b in Crypto.new().generate_random_bytes(48):
		if b < CODE.length() * 8 and out.length() < 12:
			out += CODE[b % CODE.length()]
	return out if out.length() == 12 else new_code()


## Finds the code in what somebody typed or copied. "" if there is none.
static func clean_code(s: String) -> String:
	var out := ""
	for ch in s.to_upper():
		if ch in CODE: out += ch
		elif ch not in "- \n\r\t": return ""
	return out if out.length() == 12 else ""


static func show_code(code: String) -> String:
	return "%s-%s-%s" % [code.substr(0, 4), code.substr(4, 4), code.substr(8, 4)]


func _init(code: String, is_host: bool) -> void:
	host = is_host
	_topic = ("tf2moba topic " + code).sha256_text().left(32)
	_key = ("tf2moba key " + code).sha256_buffer()
	_sign = ("tf2moba sign " + code).sha256_buffer()


func start() -> void:
	for s in LINES if not offline else []:
		var l := NetLine.new(s, _inbox("host" if host else id.hex_encode()))
		l.on_body = _on_body
		l.log = note
		lines.append(l)
	if not host:
		linked.emit(_make_link(id))


func note(s: String) -> void:
	_news.append("%.1fs %s" % [now() - _born, s])
	if _news.size() > 60:
		_news.remove_at(5)


func tick() -> void:
	var t := now()
	if _ticked >= 0.0 and t - _ticked > 0.4:
		for l in lines: l.forgive(t - _ticked)
	_ticked = t
	for l in lines:
		l.tick(t)
	for l: NetLink in links.values():
		if not host:
			_add_lines(l)
		l.tick(t)
		if host and l.quiet_for() > 40.0:
			_forget(l)


func stop() -> void:
	for l: NetLink in links.values():
		l.close()
	for l in lines:   # time for the last message
		l.tick(now())
		l.stop()
	links.clear()


func _forget(l: NetLink) -> void:
	l.close(true)
	_ended[l.who.hex_encode()] = true
	links.erase(l.who.hex_encode())


## The friend left, or was away for too long.
func drop(l: NetLink, again := false) -> void:
	l.close(false, again)
	_ended[l.who.hex_encode()] = true
	links.erase(l.who.hex_encode())


func _make_link(who: PackedByteArray) -> NetLink:
	var l := NetLink.new(who, host)
	l.log = note
	links[who.hex_encode()] = l
	return l


## A guest speaks first, over all servers.
func _add_lines(l: NetLink) -> void:
	for line in lines:
		if line.ready:
			l.way_of(line, _post.bind(line, _inbox("host")))


func _inbox(who: String) -> String:
	return _topic + "/" + who


# --- encryption -------------------------------------------------------------
# A message on a line: 16 bytes start value, the encrypted text (AES-256-CBC), 16 bytes signature (HMAC-SHA256).
# The name of the inbox is signed too, so nobody can send a message back to its writer.

func _post(b: PackedByteArray, line: NetLine, to: String) -> void:
	var plain := id.duplicate() if not host else PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])
	plain.append_array(b)
	line.send(to, _seal(to, plain))


func _seal(to: String, plain: PackedByteArray) -> PackedByteArray:
	var pad := 16 - plain.size() % 16
	for i in pad:
		plain.append(pad)
	var iv := _crypto.generate_random_bytes(16)
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_ENCRYPT, _key, iv)
	var out := iv.duplicate()
	out.append_array(aes.update(plain))
	aes.finish()
	out.append_array(_signature(to, out))
	return out


func _signature(to: String, body: PackedByteArray) -> PackedByteArray:
	var all := to.to_utf8_buffer()
	all.append_array(body)
	return _crypto.hmac_digest(HashingContext.HASH_SHA256, _sign, all).slice(0, 16)


## Empty when the message is not from this room.
func _unseal(to: String, sealed: PackedByteArray) -> PackedByteArray:
	if sealed.size() < 48 or sealed.size() % 16 != 0:
		return PackedByteArray()
	var body := sealed.slice(0, -16)
	if not _crypto.constant_time_compare(_signature(to, body), sealed.slice(-16)):
		return PackedByteArray()
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_DECRYPT, _key, body.slice(0, 16))
	var plain := aes.update(body.slice(16))
	aes.finish()
	var pad := plain[-1]
	return plain.slice(0, -pad) if pad >= 1 and pad <= 16 else PackedByteArray()


func _on_body(line: NetLine, sealed: PackedByteArray) -> void:
	var plain := _unseal(_inbox("host" if host else id.hex_encode()), sealed)
	if plain.size() < 9:
		return
	var who := plain.slice(0, 8).hex_encode() if host else id.hex_encode()
	var b := plain.slice(8)
	var link: NetLink = links.get(who)
	if link == null:
		if not host or b[0] != NetLink.PING or links.size() > 20:
			return
		if _ended.has(who):   # this friend was gone for too long: they must come in again
			_post(PackedByteArray([NetLink.BYE, 1]), line, _inbox(who))
			return
		link = _make_link(plain.slice(0, 8))
		linked.emit(link)
	link.take(link.way_of(line, _post.bind(line, _inbox(who if host else "host"))), b)


## The connection report for the friends' chat. No internet addresses and no room code in it.
func about() -> String:
	var out: Array[String] = ["Servers:"]
	for l in lines:
		out.append("  %s: %s%s" % [l.name, "connected" if l.ready else "NOT connected", ", problems: %d" % l.drops if l.drops else ""])
	out.append("Direct connections: " + ("possible" if NetLink.can_dial() else "NOT possible, a file of the game is missing"))
	out.append("Friends: %d" % links.size())
	for l: NetLink in links.values():
		out.append("  %s: %s" % [l.who.hex_encode().left(4), l.about()])
	out.append("What happened:")
	for s in _news:
		out.append("  " + s)
	return "\n".join(out)
