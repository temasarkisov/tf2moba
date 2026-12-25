extends SceneTree
## One side of a real connection over the internet, without a window. tests/wire_test.py starts two of these.
## args: host|guest <code> <case>

var host := false
var case := ""
var wire: Wire
var link: NetLink = null
var opens := 0
var byes := 0
var t0 := Wire.now()
var opened_at := -1.0
var sent := 0
var texts: Array[int] = []
var trips: Array[float] = []
var asked := 0
var last_ask := 0.0
var way_log: Array = []
var step := 0
var longest := 0.0
var last_answer := 0.0
var bad_order := false
const LENGTH := {"stall": 24.0, "cut": 34.0, "again": 26.0, "own": 40.0}


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	host = a[0] == "host"
	case = a[2]
	NetLink.only = case if case in ["direct", "own", "lines"] else ""
	Engine.max_fps = 60
	_open(a[1])


func _open(code: String) -> void:
	wire = Wire.new(code, host)
	wire.linked.connect(_linked)
	wire.start()


func _linked(l: NetLink) -> void:
	link = l
	texts.clear()
	l.opened.connect(func() -> void:
		opens += 1
		if opened_at < 0.0: opened_at = Wire.now() - t0
		for i in 100: l.send({"n": i, "text": "Привет %d" % i}))
	l.got.connect(func(m: Dictionary) -> void:
		if int(m.n) != texts.size(): bad_order = true
		texts.append(int(m.n)))
	l.got_now.connect(func(b: PackedByteArray) -> void:
		if host: l.send_now(b)
		else:
			trips.append(Wire.now() - b.decode_double(0))
			if last_answer > 0.0: longest = maxf(longest, Wire.now() - last_answer)
			last_answer = Wire.now())
	l.closed.connect(func(_again: bool) -> void:
		byes += 1
		if host: wire.drop(l))


func _process(_dt: float) -> bool:
	wire.tick()
	var t := Wire.now() - t0
	if case == "own" and link != null:   # the public servers can be faster. Here we want to see our own server work
		for w in link.ways:
			if w.line != null: w.cost = 50.0
	if link != null and link.open:
		if way_log.is_empty() or way_log[-1][1] != link.way:
			way_log.append([snappedf(t, 0.1), link.way])
		if not host and Wire.now() - last_ask > 0.033:
			last_ask = Wire.now()
			asked += 1
			var b := PackedByteArray()
			b.resize(600)   # as big as a real picture
			b.encode_double(0, Wire.now())
			link.send_now(b)
	match case:
		"stall":
			if step == 0 and t > 16.0:
				step = 1
				longest = 0.0
				if host: OS.delay_msec(1500)   # this computer stands still
		"cut":
			if step == 0 and t > 14.0:   # the direct way breaks
				step = 1
				longest = 0.0
				NetLink.only = "lines"
				for k: NetLink.Try in link._tries.values(): link._end_try(k)
				link._tries.clear()
			elif step == 1 and t > 22.0:
				step = 2
				NetLink.only = ""
				link._dials = 0
				link._dial_at = 0.0
		"again":
			if not host and step == 0 and t > 10.0:   # the guest leaves and comes back
				step = 1
				wire.stop()
				way_log.append([snappedf(t, 0.1), "left"])
				_open(OS.get_cmdline_user_args()[1])
	if t < LENGTH.get(case, 18.0) + (0.0 if host else -1.0):
		return false
	trips.sort()
	print("RESULT ", JSON.stringify({"open": snappedf(opened_at, 0.1), "opens": opens, "byes": byes, "texts": texts.size(), "order": not bad_order, "ways": way_log,
		"asked": asked, "answers": trips.size(), "median": -1 if trips.is_empty() else roundi(trips[trips.size() / 2] * 1000), "p95": -1 if trips.is_empty() else roundi(trips[int(trips.size() * 0.95)] * 1000),
		"longest": snappedf(longest, 0.01), "delay": roundi(link.delay) if link != null else -1}))
	print(wire.about())
	wire.stop()
	quit()
	return true
