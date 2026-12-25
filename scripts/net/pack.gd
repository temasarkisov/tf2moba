class_name Pack
extends RefCounted
## Turns the match into small messages and back.
##
## A "picture" of the match is a Dictionary: key -> row of bytes. A key is the type of the row and the id of the thing.
## Only rows that changed since a picture that the guest already has are sent. So a lost message does no harm.

const VERSION := 1        # change it when anything here or in the rules changes: different versions do not play together

enum Row { THING, PLACE, STATE, HERO, INFO, SCORE, SHOT, MATCH, GOALS }

const SUBS: Array[String] = ["", "melee", "ranged", "giant", "full", "mini", "guard", "brute"]
const SHOTS: Array[String] = ["pellet", "bullet", "syringe", "bolt", "arrow", "rocket", "flame", "flare", "shell",
	"sticky", "grenade", "jarate", "milk", "bossrocket"]

## Everything that the guest needs to repeat their own commands exactly.
const OWN_NUMBERS: Array[StringName] = [&"hp", &"max_hp", &"aim", &"aim_dist", &"fire_t", &"reload_t", &"cd_alt", &"cd_ability",
	&"cd_special", &"swing_t", &"spin", &"charge", &"uber", &"rage", &"bonk_t", &"eat_t", &"dash_t", &"shield_t",
	&"shield_crit_t", &"cloak_t", &"disguise_t", &"razor_cd", &"pad_t", &"respawn_t", &"metal", &"last_hurt", &"air_t",
	&"air_total", &"slow_t", &"slow_mul", &"stun_t", &"burn_t", &"uber_t", &"crit_t", &"buff_t", &"jar_t", &"milk_t", &"reveal_t", &"xp"]
const OWN_COUNTS: Array[StringName] = [&"clip", &"reserve", &"gear_ammo", &"heads", &"crit_shots", &"shots"]
const OWN_FLAGS: Array[StringName] = [&"alive", &"was_fire", &"was_alt", &"was_ability", &"was_special", &"scoped", &"sprint",
	&"ringer", &"jet", &"intel"]
const OWN_PLACES: Array[StringName] = [&"pos", &"knock", &"air_vel", &"dash_vel"]

## What the parts of an event are: v place, a angle, w word, b small number, n id, h length, d amount
const EVENTS := {
	"shot": {"pos": "v", "kind": "w", "id": "n", "angle": "a"},
	"tracer": {"a": "v", "b": "v", "team": "b", "big": "b"},
	"boom": {"pos": "v", "r": "h", "team": "b"},
	"hit": {"pos": "v", "amt": "d", "crit": "b", "src": "n", "id": "n", "team": "b"},
	"death": {"pos": "v", "kind": "b", "team": "b", "radius": "b", "id": "n"},
	"swing": {"pos": "v", "angle": "a", "range": "h", "arc": "a", "team": "b"},
	"airblast": {"pos": "v", "angle": "a"},
	"ring": {"pos": "v", "r": "h"},
	"splash": {"pos": "v", "r": "h", "kind": "w"},
	"healed": {"pos": "v", "amt": "d"},
	"resupply": {"pos": "v", "id": "n"},
	"backstab": {"pos": "v"}, "block": {"pos": "v"}, "immune": {"pos": "v"}, "spark": {"pos": "v"},
	"dash": {"pos": "v"}, "land": {"pos": "v"}, "build": {"pos": "v"}, "teleport": {"pos": "v"},
	"kill": {"killer": "w", "killer_team": "b", "victim": "w", "victim_team": "b", "weapon": "w", "pos": "v",
		"victim_id": "n", "killer_id": "n"},
	"level": {"pos": "v", "id": "n", "level": "b", "team": "b"},
	"upgrade": {"pos": "v", "id": "n", "name": "w"},
	"strike": {"pos": "v", "id": "n"},
	"point": {"pos": "v", "team": "b"},
	"salvage": {"pos": "v", "id": "n"},
	"intel": {"pos": "v", "team": "n", "what": "w"},
	"notice": {"text": "w", "team": "n"},
	"win": {"team": "b"},
}
## Still important when the guest was away for a moment.
const NEWS: Array[String] = ["kill", "notice", "win", "point", "intel"]


static func key(type: Row, id: int) -> int:
	return type << 16 | (id & 0xffff)


static func _buf(bytes := PackedByteArray()) -> StreamPeerBuffer:
	var b := StreamPeerBuffer.new()
	b.data_array = bytes
	return b


# --- small parts ------------------------------------------------------------

static func put_place(b: StreamPeerBuffer, p: Vector2) -> void:
	b.put_16(clampi(roundi(p.x * 4.0), -32768, 32767))
	b.put_16(clampi(roundi(p.y * 4.0), -32768, 32767))


static func get_place(b: StreamPeerBuffer) -> Vector2:
	var x := b.get_16() * 0.25
	return Vector2(x, b.get_16() * 0.25)


static func put_word(b: StreamPeerBuffer, s: String) -> void:
	var raw := s.left(200).to_utf8_buffer()
	if raw.size() > 255:
		raw = s.left(60).to_utf8_buffer()
	b.put_u8(raw.size())
	b.put_data(raw)


static func get_word(b: StreamPeerBuffer) -> String:
	var n := mini(b.get_u8(), b.get_available_bytes())
	return "" if n == 0 else (b.get_data(n)[1] as PackedByteArray).get_string_from_utf8()


## A moment of the match, 0.02 seconds exact. Moments do not change all the time, "seconds left" would.
static func put_moment(b: StreamPeerBuffer, t: float) -> void:
	b.put_u16(clampi(roundi(t * 50.0), 0, 65535))


static func get_moment(b: StreamPeerBuffer) -> float:
	return b.get_u16() / 50.0


# --- commands of a guest ----------------------------------------------------

const CMD_SIZE := 11

## The guest plays with exactly the numbers that the host will read.
static func round_cmd(c: Cmd) -> void:
	c.move = Vector2(roundi(clampf(c.move.x, -1.0, 1.0) * 100.0), roundi(clampf(c.move.y, -1.0, 1.0) * 100.0)) / 100.0
	c.aim = (c.aim.clamp(Vector2(-8000, -8000), Vector2(8000, 8000)) * 4.0).round() / 4.0
	c.seen = roundf(c.seen * 1000.0) / 1000.0


static func put_cmd(b: StreamPeerBuffer, c: Cmd) -> void:
	b.put_8(roundi(c.move.x * 100.0))
	b.put_8(roundi(c.move.y * 100.0))
	put_place(b, c.aim)
	b.put_u8(int(c.fire) | int(c.alt) << 1 | int(c.ability) << 2 | int(c.special) << 3 | clampi(c.pick, 0, 2) << 4)
	b.put_u32(maxi(0, roundi(c.seen * 1000.0)))


static func get_cmd(b: StreamPeerBuffer) -> Cmd:
	var c := Cmd.new()
	var x := b.get_8()
	c.move = Vector2(x, b.get_8()) / 100.0
	c.aim = get_place(b)
	var keys := b.get_u8()
	c.fire = keys & 1
	c.alt = keys & 2
	c.ability = keys & 4
	c.special = keys & 8
	c.pick = mini(keys >> 4 & 3, 2)
	c.seen = b.get_u32() / 1000.0
	return c


# --- rows: host -------------------------------------------------------------

## Things that almost never change.
static func thing(u: Unit) -> PackedByteArray:
	var b := _buf()
	b.put_u8(u.kind)
	b.put_u8(maxi(0, SUBS.find(u.sub)))
	b.put_u8(u.team | u.lane << 2 | u.tier << 3)
	b.put_u8(int(u.radius))
	b.put_u16(ceili(u.max_hp))
	b.put_u16(u.owner.id if u.owner != null else 0)
	b.put_u8(roundi(u.build_total * 20.0))
	return b.data_array


static func place(u: Unit, seen: bool) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_u16(0, clampi(roundi(u.pos.x * 8.0), 0, 65535))
	b.encode_u16(2, clampi(roundi(u.pos.y * 8.0), 0, 65535))
	b.encode_u8(4, roundi(u.aim * 256.0 / TAU) & 255)
	b.encode_u16(5, ceili(u.hp))
	b.encode_u8(7, int(u.alive) | int(u.hit_flash > 0.0) << 1 | int(u.burn_t > 0.0) << 2 | int(u.cover > 0) << 3
		| int(seen) << 4 | int(u.reveal_t > 0.0) << 5)
	return b


static func place_of(row: PackedByteArray) -> Vector2:
	return Vector2(row.decode_u16(0), row.decode_u16(2)) / 8.0


## Towers, the boss and buildings.
static func state(u: Unit, time: float) -> PackedByteArray:
	var b := _buf()
	b.put_u16(u.target.id if u.target != null else 0)
	put_moment(b, time + u.build_t if u.build_t > 0.0 else 0.0)
	put_moment(b, time + u.atk_t if u.kind == Unit.Kind.TELEPORTER and u.atk_t > 0.0 else 0.0)
	put_moment(b, time + u.windup if u.windup > 0.0 else 0.0)
	b.put_u8(int(u.ammo >= 1.0))
	return b.data_array


static func hero(h: Hero, time: float) -> PackedByteArray:
	var b := _buf()
	b.put_u16(int(h.uber_t > 0.0) | int(h.crit_t > 0.0) << 1 | int(h.buff_t > 0.0) << 2 | int(h.jar_t > 0.0) << 3
		| int(h.milk_t > 0.0) << 4 | int(h.stun_t > 0.0) << 5 | int(h.eat_t > 0.0) << 6 | int(h.cloak_t > 0.0) << 7
		| int(h.scoped) << 8 | int(h.crit_shots > 0) << 9 | int(h.shield_crit_t > 0.0) << 10 | int(h.swing_t > 0.0) << 11
		| int(h.intel) << 12)
	b.put_u8(roundi(h.charge * 200.0))
	b.put_u8(roundi(h.spin * 200.0))
	b.put_u8(roundi(h.uber * 200.0))
	b.put_u16(h.beam.id if h.beam != null else 0)
	put_moment(b, time + h.air_t if h.air_t > 0.0 else 0.0)
	b.put_u8(roundi(h.air_total * 200.0))
	return b.data_array


static func info(h: Hero) -> PackedByteArray:
	var b := _buf()
	b.put_u8(h.team)
	b.put_u8(Defs.CLASS_ORDER.find(h.cls))
	b.put_u8(_items(h.cls, h.items))
	b.put_u8(0 if h.disguise == "" else Defs.CLASS_ORDER.find(h.disguise) + 1)
	b.put_u8(0 if h.disguise == "" else _items(h.disguise, h.disguise_items))
	b.put_u8(h.level)
	b.put_u8(_picks(h.picks))
	b.put_u16(h.kills)
	b.put_u16(h.deaths)
	b.put_u16(h.assists)
	put_word(b, h.nick)
	put_word(b, h.disguise_title if h.disguise != "" else "")
	put_word(b, h.killer_text)
	return b.data_array


static func _items(cls: String, items: Array[String]) -> int:
	var s: Array = Defs.CLASSES[cls].slots
	return maxi(0, s[0].find(items[0])) | maxi(0, s[1].find(items[1])) << 1


static func _items_of(cls: String, n: int) -> Array[String]:
	var s: Array = Defs.CLASSES[cls].slots
	return [s[0][n & 1], s[1][n >> 1 & 1]] as Array[String]


static func score(h: Hero) -> PackedByteArray:
	var b := _buf()
	b.put_u32(roundi(h.damage_done))
	b.put_u32(roundi(h.healing_done))
	return b.data_array


static func shot(p: Proj, time: float) -> PackedByteArray:
	var b := _buf()
	var homing := p.home_on != null
	var lob := p.lob_t >= 0.0
	b.put_u8(SHOTS.find(p.kind))
	b.put_u8(p.team | int(p.stuck) << 2 | int(p.crit) << 3 | int(homing) << 4 | int(lob) << 5)
	b.put_u16(p.owner.id if p.owner != null else 0)
	put_place(b, p.pos if homing or p.stuck else p.from)
	b.put_u16(roundi(fposmod(p.vel.angle(), TAU) * 10000.0))
	b.put_u16(0 if p.stuck else roundi(p.vel.length() * 16.0))
	b.put_u16(roundi((p.left if homing else p.reach) * 16.0))
	b.put_u32(maxi(0, roundi((time if homing else time - p.age if p.stuck else p.born) * 1000.0)))
	b.put_u8(int(p.splash))
	b.put_u16(roundi(p.lob_total * 1000.0))
	b.put_u16(p.no & 0xffff)
	return b.data_array


static func match_row(w: World) -> PackedByteArray:
	var b := _buf()
	b.put_8(w.winner)
	b.put_u16(w.kills[0])
	b.put_u16(w.kills[1])
	b.put_u16(w.boss.id if w.boss != null else 0)
	put_moment(b, w.time + w.boss_timer if w.boss == null and w.goals.intel == Goals.Intel.NONE else 0.0)
	b.put_u8(int(w.next_is_boss))
	return b.data_array


## Supply points, robot camps and the briefcase.
static func goals(w: World) -> PackedByteArray:
	var b := _buf()
	var g := w.goals
	for p in g.points:
		b.put_u8(p.owner + 1 | p.taker + 1 << 2 | int(p.fight) << 4)
		b.put_u8(clampi(ceili(p.part * 200.0), 0, 200))
	for c in g.camps:
		put_moment(b, w.time + c.wait if c.guards.is_empty() else 0.0)
		b.put_u8(c.guards.size())
		for u in c.guards:
			b.put_u16(u.id)
	for t in 2:
		put_moment(b, g.plans[t])
	b.put_u8(g.intel)
	if g.intel != Goals.Intel.NONE:
		b.put_u16(g.carrier.id if g.carrier != null else 0)
		put_place(b, (g.intel_pos / 20.0).round() * 20.0 if g.carrier != null else g.intel_pos)   # not a new row for every step
		put_moment(b, w.time - g.intel_t if g.intel_t > 0.0 else 0.0)
	return b.data_array


static func take_goals(w: World, row: PackedByteArray, by_id: Dictionary, now: float) -> void:
	var b := _buf(row)
	var g := w.goals
	for p in g.points:
		var f := b.get_u8()
		p.owner = mini(f & 3, 2) - 1
		p.taker = mini(f >> 2 & 3, 2) - 1
		p.fight = f >> 4 & 1
		p.part = b.get_u8() / 200.0
	for c in g.camps:
		c.wait = maxf(0.0, get_moment(b) - now)
		c.guards.clear()
		for i in mini(b.get_u8(), 8):
			var u := by_id.get(b.get_u16()) as Unit
			if u != null: c.guards.append(u)
	for t in 2:
		g.plans[t] = get_moment(b)
	g.intel = mini(b.get_u8(), 2) as Goals.Intel
	g.carrier = null
	if g.intel == Goals.Intel.NONE:
		return
	g.carrier = by_id.get(b.get_u16()) as Hero
	g.intel_pos = get_place(b)
	var since := get_moment(b)
	g.intel_t = maxf(0.0, now - since) if since > 0.0 else 0.0
	if g.intel == Goals.Intel.CARRIED and g.carrier == null:
		g.intel = Goals.Intel.LYING


static func own(h: Hero) -> PackedByteArray:
	var b := _buf()
	var mask := 0
	for i in OWN_NUMBERS.size():
		if h.get(OWN_NUMBERS[i]) != 0.0:
			mask |= 1 << i
	b.put_u64(mask)
	for i in OWN_NUMBERS.size():
		if mask >> i & 1:
			b.put_double(h.get(OWN_NUMBERS[i]))
	for f in OWN_COUNTS:
		b.put_u16(maxi(0, h.get(f)))
	var flags := 0
	for i in OWN_FLAGS.size():
		flags |= int(h.get(OWN_FLAGS[i])) << i
	b.put_u16(flags)
	for f in OWN_PLACES:
		var v: Vector2 = h.get(f)
		b.put_float(v.x)
		b.put_float(v.y)
	b.put_u16(h.beam.id if h.beam != null else 0)
	b.put_u8(h.level)
	b.put_u8(_picks(h.picks))
	return b.data_array


# --- rows: guest ------------------------------------------------------------

static func take_thing(u: Unit, row: PackedByteArray) -> int:
	var b := _buf(row)
	u.kind = clampi(b.get_u8(), 0, Unit.Kind.size() - 1) as Unit.Kind
	u.sub = SUBS[mini(b.get_u8(), SUBS.size() - 1)]
	var n := b.get_u8()
	u.team = mini(n & 3, 2)
	u.lane = n >> 2 & 1
	u.tier = n >> 3 & 1
	u.radius = b.get_u8()
	u.max_hp = maxf(1.0, b.get_u16())
	var owner := b.get_u16()
	u.build_total = maxf(0.05, b.get_u8() / 20.0)
	return owner


static func take_hero(h: Hero, row: PackedByteArray, by_id: Dictionary) -> float:
	var b := _buf(row)
	var f := b.get_u16()
	h.uber_t = f & 1
	h.crit_t = f >> 1 & 1
	h.buff_t = f >> 2 & 1
	h.jar_t = f >> 3 & 1
	h.milk_t = f >> 4 & 1
	h.stun_t = f >> 5 & 1
	h.eat_t = f >> 6 & 1
	h.cloak_t = f >> 7 & 1
	h.scoped = f >> 8 & 1
	h.crit_shots = f >> 9 & 1
	h.shield_crit_t = f >> 10 & 1
	if f >> 11 & 1:
		if h.swing_t <= 0.0: h.swing_t = 0.2
	h.intel = f >> 12 & 1
	h.charge = b.get_u8() / 200.0
	h.spin = b.get_u8() / 200.0
	h.uber = b.get_u8() / 200.0
	h.beam = by_id.get(b.get_u16()) as Hero
	var land := get_moment(b)
	h.air_total = maxf(0.05, b.get_u8() / 200.0)
	return land


static func take_info(h: Hero, row: PackedByteArray) -> void:
	var b := _buf(row)
	h.team = b.get_u8() & 1
	var cls := Defs.CLASS_ORDER[mini(b.get_u8(), 8)]
	var items := _items_of(cls, b.get_u8())
	var fake := b.get_u8()
	h.disguise = "" if fake == 0 else Defs.CLASS_ORDER[mini(fake - 1, 8)]
	var fake_items := b.get_u8()
	h.disguise_items = _items_of(h.disguise, fake_items) if fake else ([] as Array[String])
	var level := b.get_u8()
	var picks := b.get_u8()
	h.kills = b.get_u16()
	h.deaths = b.get_u16()
	h.assists = b.get_u16()
	h.nick = clean_nick(get_word(b))
	h.disguise_title = clean_nick(get_word(b))
	h.killer_text = clean_nick(get_word(b))
	var health := [h.hp, h.max_hp]   # these come in other rows
	h.equip(cls, items)
	_grow(h, level, picks)
	h.hp = health[0]
	h.max_hp = health[1]


## The chosen upgrades in one byte: how many, and which one at each step.
static func _picks(picks: Array[int]) -> int:
	var n := picks.size()
	for i in picks.size():
		n |= picks[i] << (2 + i)
	return n


static func _grow(h: Hero, level: int, picks: int) -> void:
	if h.level == level and _picks(h.picks) == picks:
		return
	h.level = clampi(level, 1, Levels.MAX)
	h.picks.clear()
	for i in picks & 3:
		h.picks.append(picks >> (2 + i) & 1)
	h.tune()


static func take_shot(p: Proj, row: PackedByteArray, by_id: Dictionary) -> void:
	var b := _buf(row)
	p.kind = SHOTS[mini(b.get_u8(), SHOTS.size() - 1)]
	var f := b.get_u8()
	p.team = mini(f & 3, 2)
	p.stuck = f >> 2 & 1
	p.crit = f >> 3 & 1
	var homing := f >> 4 & 1
	var lob := f >> 5 & 1
	p.owner = by_id.get(b.get_u16()) as Unit
	p.from = get_place(b)
	var a := b.get_u16() / 10000.0
	p.vel = Vector2.from_angle(a) * (b.get_u16() / 16.0)
	p.reach = b.get_u16() / 16.0
	p.born = b.get_u32() / 1000.0
	p.splash = b.get_u8()
	p.lob_total = maxf(0.05, b.get_u16() / 1000.0)
	p.no = b.get_u16()
	p.lob_t = p.lob_total if lob else -1.0
	p.total = maxf(1.0, p.reach)
	p.home_on = p.owner if homing else null   # only a mark: the host moves it


static func take_own(h: Hero, row: PackedByteArray, by_id: Dictionary) -> void:
	if row.size() < 10:
		return
	_grow(h, row[-2], row[-1])   # first, because it changes the health
	var b := _buf(row)
	var mask := b.get_u64()
	for i in OWN_NUMBERS.size():
		h.set(OWN_NUMBERS[i], b.get_double() if mask >> i & 1 else 0.0)
	for f in OWN_COUNTS:
		h.set(f, b.get_u16())
	var flags := b.get_u16()
	for i in OWN_FLAGS.size():
		h.set(OWN_FLAGS[i], bool(flags >> i & 1))
	for f in OWN_PLACES:
		var x := b.get_float()
		h.set(f, Vector2(x, b.get_float()))
	h.beam = by_id.get(b.get_u16()) as Hero


static func clean_nick(s: String) -> String:
	var out := ""
	for ch in s.left(24):
		if ch.unicode_at(0) >= 32 and ch not in "\"\\{}[]":
			out += ch
	return out.strip_edges().left(14)


# --- events -----------------------------------------------------------------

static func event(e: Dictionary) -> PackedByteArray:
	var b := _buf()
	b.put_u8(EVENTS.keys().find(e.t))
	var parts: Dictionary = EVENTS[e.t]
	for name: String in parts:
		match parts[name]:
			"v": put_place(b, e[name])
			"a": b.put_16(roundi(angle_difference(0.0, e[name]) * 10000.0))
			"w": put_word(b, e[name])
			"b": b.put_u8(int(e[name]))
			"n": b.put_16(int(e.get(name, -1)))
			"h": b.put_u16(int(e[name]))
			"d": b.put_u16(clampi(roundi(e[name] * 10.0), 0, 65535))
	return b.data_array


static func take_event(b: StreamPeerBuffer) -> Dictionary:
	var type: String = EVENTS.keys()[mini(b.get_u8(), EVENTS.size() - 1)]
	var e := {"t": type}
	var parts: Dictionary = EVENTS[type]
	for name: String in parts:
		match parts[name]:
			"v": e[name] = get_place(b)
			"a": e[name] = b.get_16() / 10000.0
			"w": e[name] = get_word(b)
			"b": e[name] = b.get_u8()
			"n": e[name] = b.get_16()
			"h": e[name] = float(b.get_u16())
			"d": e[name] = b.get_u16() / 10.0
	if e.has("crit"): e.crit = bool(e.crit)
	if e.has("big"): e.big = bool(e.big)
	return e


# --- pictures ---------------------------------------------------------------

## The message: what changed between the picture `base` and the picture `rows`.
static func put_changes(b: StreamPeerBuffer, base: Dictionary, rows: Dictionary) -> void:
	var at := b.get_position()
	var n := 0
	b.put_u16(0)
	for k: int in rows:
		var row: PackedByteArray = rows[k]
		if base.get(k) == row:
			continue
		n += 1
		b.put_u8(k >> 16)
		b.put_u16(k & 0xffff)
		b.put_u8(row.size())
		b.put_data(row)
	var end := b.get_position()
	b.seek(at)
	b.put_u16(n)
	b.seek(end)
	var gone: Array[int] = []
	for k: int in base:
		if not rows.has(k):
			gone.append(k)
	b.put_u16(gone.size())
	for k in gone:
		b.put_u8(k >> 16)
		b.put_u16(k & 0xffff)


static func take_changes(b: StreamPeerBuffer, base: Dictionary) -> Dictionary:
	var rows := base.duplicate()
	for i in b.get_u16():
		if b.get_available_bytes() < 4:
			break
		var k := b.get_u8() << 16
		k |= b.get_u16()
		var n := mini(b.get_u8(), b.get_available_bytes())
		rows[k] = b.get_data(n)[1]
	for i in b.get_u16():
		if b.get_available_bytes() < 3:
			break
		var k := b.get_u8() << 16
		rows.erase(k | b.get_u16())
	return rows
