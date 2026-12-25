extends SceneTree
## Online play without internet and without a window: a host and guests in one program, with a made-up delay.
##   python3 tests/run_all.py                                    everything, in parallel
##   godot --headless --script tests/net_test.gd -- hits dodge   only these

const DT := 1.0 / 60.0
var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok: passed += 1
	else:
		failed += 1
	print("ok    " if ok else "FAIL  ", what)


## Messages that need some time, come unevenly, and get lost.
class Pipe:
	var delay := 0.05
	var uneven := 0.01
	var loss := 0.0
	var rng := RandomNumberGenerator.new()
	var on_way: Array[Array] = []
	var got: Callable
	var bytes := 0
	func put(b: PackedByteArray, now: float) -> void:
		bytes += b.size()
		if rng.randf() >= loss:
			on_way.append([now + delay + rng.randf() * uneven, b])
	func run(now: float) -> void:
		var due := on_way.filter(func(m: Array) -> bool: return m[0] <= now)
		on_way = on_way.filter(func(m: Array) -> bool: return m[0] > now)
		for m: Array in due:
			got.call(m[1])


## A host with one or more guests. think: Callable(world, hero, step) -> Cmd for the people.
class Game:
	var w := World.new()
	var host: NetHost
	var guests: Array[NetGuest] = []
	var seats: Array[NetHost.Guest] = []
	var pipes: Array[Pipe] = []
	var now := 100.0
	var steps := 0
	var think := {}      # hero id -> Callable(world, hero, step) -> Cmd
	var seen: Array = [] # events that each guest saw
	var each: Callable

	func _init(roster: Array[Dictionary], people: Array[int], delay := 0.05, uneven := 0.01, loss := 0.0) -> void:
		w.setup(roster, 7)
		host = NetHost.new(w)
		for i in people:
			var h := w.heroes[i]
			var up := Pipe.new()
			var down := Pipe.new()
			for p: Pipe in [up, down]:
				p.delay = delay; p.uneven = uneven; p.loss = loss
				p.rng.seed = 5 + pipes.size()
				pipes.append(p)
			var g := NetGuest.new(h.id, func(b: PackedByteArray) -> void: up.put(b, now))
			var s := host.add(h, func(b: PackedByteArray) -> void: down.put(b, now))
			up.got = func(b: PackedByteArray) -> void: host.take(s, b)
			down.got = func(b: PackedByteArray) -> void: g.take(b, now)
			guests.append(g)
			seats.append(s)
			seen.append([])

	func step() -> void:
		now += DT
		steps += 1
		for p in pipes: p.run(now)
		var cmds := {}
		for h in w.heroes:
			if h.bot == null and h.seat == null:
				cmds[h.id] = think[h.id].call(w, h, steps) if think.has(h.id) else idle(h)
		w.step(DT, cmds)
		host.after_step()
		w.events.clear()
		for i in guests.size():
			var g := guests[i]
			var c := idle(g.me) if g.me != null else Cmd.new()
			if g.ready and think.has(g.me.id): c = think[g.me.id].call(g.w, g.me, steps)
			g.step(c, now)
			seen[i].append_array(g.w.events)
			g.w.events.clear()
		if each.is_valid(): each.call()

	func run(secs: float) -> void:
		for i in roundi(secs / DT): step()

	func idle(h: Hero) -> Cmd:
		var c := Cmd.new()
		c.aim = h.pos + Vector2.from_angle(h.aim) * 100.0
		return c

	func stop() -> void:
		for g in guests: g.dispose()
		w.dispose()


func _init() -> void:
	var tests := {"messages": _test_messages, "own": _test_own_hero, "smooth": _test_smooth, "hits": _test_hits, "dodge": _test_dodge,
		"classes": _test_classes, "goals": _test_goals, "match": _test_six_people, "long": _test_long_match}
	var chosen := OS.get_cmdline_user_args()
	for name: String in tests:
		if chosen.is_empty() or name in chosen:
			tests[name].call()
	print("%d checks passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func duel(cls: String, items: Array[String], foe := "heavy", foe_items: Array[String] = ["minigun", "sandwich"], gap := 300.0,
		delay := 0.06, uneven := 0.012, loss := 0.0, people: Array[int] = [0], walls := false) -> Game:
	var g := Game.new([
		{"team": 0, "cls": cls, "items": items, "human": true, "nick": "Guest"},
		{"team": 1, "cls": foe, "items": foe_items, "human": true, "nick": "Host"},
	] as Array[Dictionary], people, delay, uneven, loss)
	g.w.wave_timer = 9999.0
	g.w.boss_timer = 9999.0
	for c in g.w.goals.camps: c.wait = 9999.0
	g.w.heroes[0].pos = Vector2(720, 2560) if walls else Vector2(1440, 2900)
	g.w.heroes[1].pos = g.w.heroes[0].pos - Vector2(0, gap)
	if not walls:   # an open field
		for w: World in [g.w, g.guests[0].w]:
			w.arena.tiles.fill(Arena.GROUND)
			w.arena.bush_ids.fill(-1)
	g.w.heroes[1].aim = PI * 0.5
	return g


func _test_messages() -> void:
	var c := Cmd.new()
	c.move = Vector2(0.70710678, -0.3); c.aim = Vector2(1234.56, 5011.1); c.alt = true; c.special = true; c.pick = 2; c.seen = 71.2345
	Pack.round_cmd(c)
	var b := StreamPeerBuffer.new()
	Pack.put_cmd(b, c)
	check(b.data_array.size() == Pack.CMD_SIZE, "a command has %d bytes" % Pack.CMD_SIZE)
	b.seek(0)
	var d := Pack.get_cmd(b)
	check(d.move == c.move and d.aim == c.aim and d.alt and d.special and d.pick == 2 and not d.fire and absf(d.seen - c.seen) < 0.0001, "a command stays the same on the way")
	var old := {1: PackedByteArray([1, 2]), 2: PackedByteArray([3]), 3: PackedByteArray([4])}
	var new := {1: PackedByteArray([1, 2]), 2: PackedByteArray([9, 9]), 70000: PackedByteArray([7])}
	b = StreamPeerBuffer.new()
	Pack.put_changes(b, old, new)
	b.seek(0)
	check(Pack.take_changes(b, old) == new, "changes between two pictures")
	b = StreamPeerBuffer.new()
	b.data_array = PackedByteArray([255, 255, 3, 0, 1, 200, 1])
	check(Pack.take_changes(b, {}).size() <= 1, "a broken message does not break the game")
	var e := {"t": "kill", "killer": "Тёма", "killer_team": 1, "victim": "Spy", "victim_team": 0, "weapon": "rocket", "pos": Vector2(10, 20), "victim_id": 12, "killer_id": 13}
	b = StreamPeerBuffer.new()
	b.data_array = Pack.event(e)
	check(Pack.take_event(b) == e, "an event stays the same on the way")


## Our own hero moves at once and at the end stands exactly where the host has it.
func _test_own_hero() -> void:
	for loss: float in [0.0, 0.15]:
		var g := duel("scout", ["scattergun", "bonk"], "heavy", ["minigun", "sandwich"], 900.0, 0.08, 0.03, loss)
		g.run(1.0)
		var me := g.guests[0].me
		check(g.guests[0].ready and me != null and me.nick == "Guest", "the guest gets the match")
		var y := me.pos.y
		g.think[me.id] = func(_w: World, h: Hero, _s: int) -> Cmd:
			var c := g.idle(h)
			c.move = Vector2.UP
			return c
		g.run(0.05)
		check(y - me.pos.y > 10.0, "own hero walks at once (%.0f px after 0.05 s)" % (y - me.pos.y))
		var worst := 0.0
		g.guests[0].fixes.clear()
		g.think[me.id] = func(_w: World, h: Hero, s: int) -> Cmd:
			var c := g.idle(h)
			c.move = Vector2.from_angle(s * 0.05)
			c.ability = s % 200 < 3
			return c
		g.run(6.0)
		for f in g.guests[0].fixes: worst = maxf(worst, f)
		check(worst < 0.5, "walking and dashing is guessed right, %d%% lost messages (worst %.3f px)" % [loss * 100, worst])
		g.think.clear()
		g.run(1.0)
		check(me.pos.distance_to(g.w.heroes[0].pos) < 0.01, "same place at the end")
		g.stop()


## Another hero runs straight. On the guest's screen they must move evenly too.
func _test_smooth() -> void:
	for t: Array in [[0.05, 0.0, 0.0], [0.05, 0.02, 0.0], [0.05, 0.02, 0.05]]:
		var g := duel("scout", ["scattergun", "bonk"], "scout", ["scattergun", "bonk"], 400.0, t[0], t[1], t[2])
		g.run(4.0)
		g.w.heroes[1].pos = Vector2(700, 2500)
		g.think[g.w.heroes[1].id] = func(_w: World, h: Hero, _s: int) -> Cmd:
			var c := g.idle(h)
			c.move = Vector2.RIGHT
			return c
		g.run(1.0)
		var bad := 0
		for i in 180:
			g.step()
			var v := g.guests[0].w.heroes[1].vel.x
			if absf(v - 359.0) > 40.0: bad += 1
		check(bad <= 180 * 0.06, "a running hero moves evenly: uneven messages %d ms, lost %d%% (%d of 180 steps are off, %d ms behind)" % [t[1] * 1000, t[2] * 100, bad, (g.w.time - g.guests[0].w.time) * 1000])
		g.stop()


## The guest aims at what they see. The target runs sideways.
func _test_hits() -> void:
	for t: Array in [["soldier", "directhit", "banner"], ["sniper", "rifle", "jarate"], ["spy", "ambassador", "inviswatch"], ["medic", "crossbow", "medigun"], ["scout", "scattergun", "bonk"]]:
		for delay: float in [0.03, 0.15]:
			var g := duel(t[0], [t[1], t[2]] as Array[String], "scout", ["scattergun", "bonk"], 330.0, delay, 0.01)
			g.w.heroes[1].max_hp = 5000.0
			g.w.heroes[1].hp = 5000.0
			var foe := g.w.heroes[1]
			g.think[foe.id] = func(_w: World, h: Hero, s: int) -> Cmd:
				var c := g.idle(h)
				c.move = Vector2.RIGHT if s / 50 % 2 == 0 else Vector2.LEFT
				return c
			g.run(1.0)
			var speed: float = Defs.ITEMS[t[1]].speed
			g.think[g.guests[0].me.id] = func(w: World, h: Hero, s: int) -> Cmd:
				var c := g.idle(h)
				var e := w.heroes[1]
				# Shoot only when the target does not turn during the flight.
				c.aim = e.pos
				for k in 4:
					c.aim = e.pos + e.vel * ((c.aim.distance_to(h.pos) - 40.0) / speed if speed > 0.0 else 0.0)
				c.fire = s % 50 == 12 + int(delay * 60) % 20
				if h.clip <= 0: c.fire = false
				return c
			# One shot can hurt more than once (pellets), so count shots that hurt.
			var hits := {}
			g.each = func() -> void:
				var me: Hero = g.w.heroes[0]
				if foe.hp < foe.max_hp - 0.5:
					hits[me.shots] = true
				foe.hp = foe.max_hp
			g.run(8.0)
			var shots: int = g.w.heroes[0].shots
			check(shots >= 4 and hits.size() >= shots - 1 and hits.size() <= shots, "%s with %d ms delay: %d of %d shots hit a running target" % [t[1], delay * 2000, hits.size(), shots])
			g.stop()


## A rocket flies at the guest. They step aside in the last moment on their own screen.
func _test_dodge() -> void:
	for dodge: bool in [true, false]:
		var g := duel("scout", ["scattergun", "bonk"], "soldier", ["directhit", "gunboats"], 600.0, 0.1, 0.01)
		g.run(1.0)
		var me := g.guests[0].me
		var real := g.w.heroes[0]
		g.think[g.w.heroes[1].id] = func(w: World, h: Hero, s: int) -> Cmd:
			var c := g.idle(h)
			c.aim = w.heroes[0].pos
			c.fire = s < 70
			return c
		var nearest := [9999.0]
		g.think[me.id] = func(w: World, h: Hero, _s: int) -> Cmd:
			var c := g.idle(h)
			for p in w.projs:
				if p.team != h.team and p.kind == "rocket":
					nearest[0] = minf(nearest[0], p.pos.distance_to(h.pos))
			# the rocket needs 0.1 s for these 125 px. The host already sees it hit.
			if dodge and nearest[0] < 190.0: c.move = Vector2.RIGHT; c.ability = true
			return c
		g.run(2.5)
		check(nearest[0] < 190.0, "the guest saw the rocket come")
		check((real.hp >= 125.0) == dodge, "a rocket %s (health %.0f)" % ["misses a guest who dodged on their screen" if dodge else "hits a guest who stands still", real.hp])
		g.stop()
	# airblast: the guest sends a rocket back
	var g := duel("pyro", ["flamethrower", "flare"], "soldier", ["rocket", "gunboats"], 600.0, 0.1, 0.01)
	g.run(1.0)
	g.think[g.w.heroes[1].id] = func(w: World, h: Hero, s: int) -> Cmd:
		var c := g.idle(h)
		c.aim = w.heroes[0].pos
		c.fire = s < 70
		return c
	g.think[g.guests[0].me.id] = func(w: World, h: Hero, _s: int) -> Cmd:
		var c := g.idle(h)
		c.aim = w.heroes[1].pos
		for p in w.projs:
			if p.team != h.team and p.kind == "rocket" and p.pos.distance_to(h.pos) < 150.0: c.alt = true
		return c
	g.run(3.0)
	check(g.w.heroes[0].hp == 175.0 and g.w.heroes[1].hp < 200.0, "a guest sends a rocket back with 200 ms delay (%.0f / %.0f)" % [g.w.heroes[0].hp, g.w.heroes[1].hp])
	g.stop()


## Every class: a bot plays the guest on the guest's own copy. The copy must stay equal to the match.
func _test_classes() -> void:
	for cls in Defs.CLASS_ORDER:
		for n in 2:
			var items: Array[String] = [Defs.CLASSES[cls].slots[0][n], Defs.CLASSES[cls].slots[1][n]]
			var g := duel(cls, items, "soldier", ["rocket", "banner"], 500.0, 0.05, 0.015, 0.03, [0], true)
			g.w.heroes[1].bot = Bot.new(g.w.heroes[1], g.w)
			g.w.heroes[1].bot.on_spawn()
			g.run(0.5)
			var me := g.guests[0].me
			var bot := [Bot.new(me, g.guests[0].w)]
			g.think[me.id] = func(_w: World, _h: Hero, _s: int) -> Cmd: return bot[0].think(DT)
			g.guests[0].fixes.clear()
			g.run(25.0)
			var real := g.w.heroes[0]
			var fixes := g.guests[0].fixes
			fixes.sort()
			var guess_shots := me.shots - real.shots
			var good := fixes[int(fixes.size() * 0.9)] < 1.0 and guess_shots >= 0 and guess_shots < 25
			check(good, "%s %s: 90%% of guesses are right (%.2f px), worst %.0f px, damage %.0f" % [cls, items, fixes[int(fixes.size() * 0.9)], fixes[-1], real.damage_done])
			bot[0].h = null
			g.think.clear()
			g.run(1.0)
			check(me.clip == real.clip and me.reserve == real.reserve and absf(me.hp - real.hp) < 1.5 and me.stickies.size() == real.stickies.size(), "%s: same ammo and health at the end" % cls)
			g.stop()


## Levels, upgrades, supply points, camps and the briefcase look the same for the guest.
func _test_goals() -> void:
	var g := duel("medic", ["syringe", "medigun"], "heavy", ["minigun", "sandwich"], 900.0, 0.07, 0.02, 0.05)
	g.run(1.0)
	var q := g.guests[0]
	var me := q.me
	var real := g.w.heroes[0]
	Levels.give(g.w, real, 140.0 + 205.0 + 20.0)
	g.run(0.5)
	check(real.level == 3 and me.level == 3 and me.max_hp == real.max_hp and absf(me.xp - real.xp) < 1.0, "the guest has level 3 too (%d, %.0f health)" % [me.level, me.max_hp])
	check(g.seen[0].filter(func(e: Dictionary) -> bool: return e.t == "level" and e.level == 3).size() == 1, "the guest sees the new level once")
	check(Levels.offer(me).size() == 2, "the guest can choose an upgrade")
	var once := [2]
	g.think[me.id] = func(_w: World, h: Hero, _s: int) -> Cmd:
		var c := g.idle(h)
		c.pick = once[0]
		once[0] = 0
		return c
	g.step()
	check(me.picks == [1] and real.picks.is_empty() and me.mods.has("heal"), "the upgrade works at once for the guest")
	g.run(0.5)
	check(real.picks == [1] and me.picks == [1] and real.mods == me.mods, "the host has the same upgrade")
	Levels.give(g.w, real, 270.0 + 335.0 + 400.0 + 20.0)
	g.w.damage(real, 99999.0, g.w.heroes[1], "minigun")
	g.run(0.4)
	check(not me.alive and me.level == 6, "the guest is dead, level 6")
	once[0] = 1
	g.run(0.5)
	check(real.picks == [1, 0] and me.picks == [1, 0], "dead people can choose an upgrade")
	real.respawn_t = 0.05
	g.run(0.5)
	check(me.alive and me.hp == real.hp and me.max_hp == real.max_hp, "alive again with the better health (%.0f)" % me.max_hp)
	# supply point
	real.pos = Arena.point_pos(0)
	g.run(2.5)
	var a := g.w.goals.points[0]
	var b := q.w.goals.points[0]
	check(b.taker == 0 and absf(a.part - b.part) < 0.06, "the guest sees how far the supply point is (%.2f, %.2f)" % [a.part, b.part])
	g.run(4.0)
	check(b.owner == 0 and b.part == 0.0 and g.seen[0].any(func(e: Dictionary) -> bool: return e.t == "point"), "the guest sees who has the supply point")
	# camps
	for c in g.w.goals.camps: c.wait = 0.0
	g.run(0.5)
	check(q.w.goals.camps.all(func(c: Goals.Camp) -> bool: return c.guards.size() == 3 and c.guards[0].sub == "brute"), "the guest sees the robot camps")
	for u: Unit in g.w.goals.camps[1].guards.duplicate(): g.w.damage(u, 99999.0, real, "syringe")
	g.run(0.5)
	check(q.w.goals.camps[1].guards.is_empty() and absf(q.w.goals.camps[1].wait - g.w.goals.camps[1].wait) < 0.5, "an empty camp comes back at the same time (%.1f, %.1f)" % [q.w.goals.camps[1].wait, g.w.goals.camps[1].wait])
	# briefcase
	real.pos = Vector2(1440, 2700)
	g.w.goals.drop_intel()
	g.w.next_is_boss = true
	g.run(0.4)
	check(q.w.goals.intel == Goals.Intel.LYING and q.w.goals.intel_pos == Arena.BOSS_POS, "the briefcase lies in the middle")
	real.pos = Arena.BOSS_POS
	g.think[me.id] = func(_w: World, h: Hero, _s: int) -> Cmd:
		var c := g.idle(h)
		c.move = Vector2.DOWN
		return c
	g.run(0.4)
	q.fixes.clear()
	g.run(1.0)
	q.fixes.sort()
	check(me.intel and q.w.goals.carrier == me and q.fixes[-1] < 0.01, "the guest carries it, and walks slower on both computers (%.3f px)" % q.fixes[-1])
	real.pos = Arena.spawn_pos(0)
	g.run(0.5)
	check(not me.intel and q.w.goals.intel == Goals.Intel.NONE and q.w.goals.has_plans(0) and not q.w.goals.has_plans(1), "the briefcase is home")
	g.stop()


## Six people on bad internet. The towers are weak, so this match is short.
func _test_six_people() -> void:
	_play_match([1, 2, 3, 4, 5], 0.02)


## Two people play a normal match from the start to the end.
func _test_long_match() -> void:
	_play_match([4], 1.0)


func _play_match(people: Array[int], towers: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var roster: Array[Dictionary] = []
	for i in 6:
		var cls := Defs.CLASS_ORDER[(i * 4 + 1) % 9]
		roster.append({"team": i % 2, "cls": cls, "items": Defs.random_items(cls, rng), "human": true, "nick": "P%d" % i})
	var g := Game.new(roster, people, 0.07, 0.04, 0.05)
	for u: Unit in g.w.towers + g.w.cores: u.hp *= towers
	if towers < 1.0: g.w.boss_timer = 60.0
	for h in g.w.heroes: g.think[h.id] = _bot_mind()
	var t0 := Time.get_ticks_usec()
	var wrong := {}
	g.each = func() -> void:
		if g.steps % 60 == 0 and g.guests[0].ready:
			for q in g.guests:
				if q.w.towers.filter(func(t: Unit) -> bool: return t.alive).size() < g.w.towers.filter(func(t: Unit) -> bool: return t.alive).size(): wrong["towers"] = true
				if absi(q.w.units.size() - g.w.units.size()) > 14: wrong["units"] = [q.w.units.size(), g.w.units.size()]
	while g.w.winner < 0 and g.w.time < 900.0:
		g.run(1.0)
	var secs := g.w.time
	g.run(1.0)
	var real := (Time.get_ticks_usec() - t0) / 1000000.0
	check(g.w.winner >= 0, "the match ends (%d:%02d, %s)" % [secs / 60, int(secs) % 60, g.w.kills])
	check(wrong.is_empty(), "guests have the same towers and units %s" % [wrong])
	for i in g.guests.size():
		var q := g.guests[i]
		check(q.w.winner == g.w.winner and q.w.kills == g.w.kills and q.w.heroes[0].kills == g.w.heroes[0].kills, "%s sees the same result" % q.me.nick)
		var fixes := q.fixes
		fixes.sort()
		var kills: int = g.seen[i].filter(func(e: Dictionary) -> bool: return e.t == "kill").size()
		print("      %s: to the guest %.1f KB/s, from the guest %.1f KB/s, guesses 90%% %.2f px, 99%% %.0f px, kill messages %d" % [q.me.cls, g.pipes[i * 2 + 1].bytes / secs / 1024.0,
			g.pipes[i * 2].bytes / secs / 1024.0, fixes[int(fixes.size() * 0.9)], fixes[int(fixes.size() * 0.99)], kills])
	print("      host and guests (%d) on one computer: %.1f ms per step" % [g.guests.size(), real * 1000.0 / g.steps])
	g.stop()


func _bot_mind() -> Callable:
	var bots := {}
	return func(w: World, h: Hero, _s: int) -> Cmd:
		if not bots.has(h.id):
			bots[h.id] = Bot.new(h, w)
		if not h.alive:
			return Cmd.new()
		return bots[h.id].think(DT)
