extends SceneTree
## Rule checks without graphics:  godot --headless --script tests/sim_test.gd

const DT := 1.0 / 60.0
var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL  ", what)


func _init() -> void:
	_test_map()
	_test_rules()
	print("%d checks passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


## Godot returns a partial path when the goal is closed off, so check where the path ends.
func reaches(a: Arena, from: Vector2, to: Vector2) -> bool:
	var path := a.find_path(from, to)
	return not path.is_empty() and path[-1].distance_to(to) < 60.0


func _test_map() -> void:
	var a := Arena.new()
	check(Arena.QUARTER.size() == 35, "map quarter has 35 rows")
	for i in Arena.QUARTER.size():
		check(Arena.QUARTER[i].length() == 20, "map row %d has 20 tiles (has %d)" % [i, Arena.QUARTER[i].length()])
	for r in Arena.ROWS:
		for c in Arena.COLS:
			if a.tile(c, r) != a.tile(39 - c, r) or a.tile(c, r) != a.tile(c, 69 - r):
				check(false, "map is mirrored at %d,%d" % [c, r])
	for team in 2:
		var from := Arena.spawn_pos(team)
		check(reaches(a, from, Arena.spawn_pos(1 - team)), "base to base path")
		check(reaches(a, from, Arena.BOSS_POS), "base to boss path")
		check(a.resolve(Arena.pad_pos(team), 26.0) == Arena.pad_pos(team), "teleporter pad is free")
		for lane in 2:
			var path := Arena.lane_path(team, lane)
			var prev := Arena.core_pos(team)
			for p in path:
				check(a.walkable_line(prev, p), "lane is free from %s to %s" % [prev, p])
				prev = p
			for tier in 2:
				var t := Arena.tower_pos(team, lane, tier)
				check(a.resolve(t, 50.0) == t, "tower place is free")
				check(reaches(a, from, t), "base to tower path")
	# every open tile can be reached
	var stranded := 0
	for r in Arena.ROWS:
		for c in Arena.COLS:
			var t := a.tile(c, r)
			var p := (Vector2(c, r) + Vector2(0.5, 0.5)) * Arena.TILE
			if (t == Arena.GROUND or t == Arena.BUSH) and not a.nav.is_point_solid(a.cell_of(p + Vector2(1, 1))):
				if not reaches(a, Arena.spawn_pos(0), p):
					stranded += 1
	check(stranded == 0, "no closed areas (%d tiles)" % stranded)


## Two humans standing still, so that only the test acts.
func duel(cls_a: String, items_a: Array[String], cls_b := "heavy", items_b: Array[String] = ["minigun", "sandwich"], gap := 200.0) -> World:
	var w := World.new()
	w.setup([
		{"team": 0, "cls": cls_a, "items": items_a, "human": true},
		{"team": 1, "cls": cls_b, "items": items_b, "human": true},
	] as Array[Dictionary], 7)
	w.wave_timer = 9999.0
	w.heroes[0].pos = Vector2(1500, 3700)
	w.heroes[1].pos = Vector2(1500, 3700 - gap)
	w.heroes[1].aim = PI * 0.5
	w._refresh_lists()
	return w


func run(w: World, secs: float, fill: Callable) -> void:
	var a := w.heroes[0]
	var b := w.heroes[1]
	for i in roundi(secs / DT):
		var c := Cmd.new()
		c.aim = b.pos
		fill.call(c, i)
		var cb := Cmd.new()
		cb.aim = b.pos + Vector2.from_angle(b.aim) * 100.0
		w.step(DT, {a.id: c, b.id: cb})


func _test_rules() -> void:
	var idle := func(_c: Cmd, _i: int) -> void: pass
	var shoot := func(c: Cmd, _i: int) -> void: c.fire = true
	var tap := func(key: String) -> Callable:
		return func(c: Cmd, i: int) -> void: c.set(key, i == 0)

	# every weapon hurts an enemy in front of it
	for cls in Defs.CLASS_ORDER:
		for weapon: String in Defs.CLASSES[cls].slots[0]:
			for gear: String in Defs.CLASSES[cls].slots[1]:
				var w := duel(cls, [weapon, gear], "heavy", ["minigun", "sandwich"], 85.0 if weapon == "eyelander" else 230.0)
				run(w, 4.0, func(c: Cmd, i: int) -> void:
					c.fire = i % 70 < 66
					if weapon == "sticky": c.alt = i % 70 == 69)
				check(w.heroes[1].hp < 300.0 or w.heroes[1].deaths > 0, "%s + %s deals damage" % [weapon, gear])
				check(w.heroes[0].team != w.heroes[1].team, "teams")
				w.dispose()

	# ammo is finite, then fists; the base refills it
	var w := duel("heavy", ["minigun", "sandwich"], "heavy", ["minigun", "sandwich"], 1500.0)
	run(w, 24.0, shoot)
	check(w.heroes[0].clip == 0, "minigun runs out of ammo")
	w.heroes[0].pos = Arena.spawn_pos(0)
	run(w, 2.0, idle)
	check(w.heroes[0].ammo_frac() == 1.0, "base refills ammo")

	# rocket jump: flies over a wall, costs health and a rocket
	for gear in ["banner", "gunboats"]:
		w = duel("soldier", ["rocket", gear])
		w.heroes[0].pos = Vector2(1120, 4350)
		run(w, 0.8, func(c: Cmd, i: int) -> void:
			c.move = Vector2.UP
			c.ability = i == 0
			if i > 5: c.move = Vector2.ZERO)
		var lost := 200.0 - w.heroes[0].hp
		check(absf(lost - (16.0 if gear == "gunboats" else 40.0)) < 0.5, "rocket jump costs health with %s (%.1f)" % [gear, lost])
		check(w.heroes[0].pos.y < 3960.0, "rocket jump distance (%.0f)" % w.heroes[0].pos.y)
		check(w.arena.resolve(w.heroes[0].pos, 26.0).distance_to(w.heroes[0].pos) < 0.5, "lands outside walls")

	# backstab kills, front stab does not, razorback blocks once
	w = duel("spy", ["revolver", "inviswatch"], "soldier", ["rocket", "banner"], 70.0)
	run(w, 0.3, tap.call("alt"))
	check(w.heroes[1].alive and w.heroes[1].hp < 200.0, "front stab is weak")
	w = duel("spy", ["revolver", "inviswatch"], "soldier", ["rocket", "banner"], 70.0)
	w.heroes[1].aim = -PI * 0.5
	run(w, 0.3, tap.call("alt"))
	check(not w.heroes[1].alive, "backstab kills a Soldier")
	w = duel("spy", ["revolver", "inviswatch"], "sniper", ["rifle", "razorback"], 70.0)
	w.heroes[1].aim = -PI * 0.5
	run(w, 0.3, tap.call("alt"))
	check(w.heroes[1].hp == 125.0 and w.heroes[0].stun_t > 0.0, "razorback blocks a backstab")

	# cloak and bushes hide, being close reveals
	w = duel("spy", ["revolver", "inviswatch"], "heavy", ["minigun", "sandwich"], 400.0)
	run(w, 0.2, tap.call("ability"))
	check(w.heroes[0].hidden[1], "cloak hides the Spy")
	w = duel("scout", ["scattergun", "bonk"], "heavy", ["minigun", "sandwich"], 400.0)
	w.heroes[0].pos = Vector2(1600, 4040)
	w.heroes[1].pos = Vector2(1600, 3500)
	run(w, 0.1, idle)
	check(w.heroes[0].hidden[1], "bush hides")
	w.heroes[1].pos = w.heroes[0].pos + Vector2(0, -120)
	run(w, 0.1, idle)
	check(not w.heroes[0].hidden[1], "bush does not hide from close enemies")

	# dead ringer
	w = duel("spy", ["revolver", "deadringer"], "heavy", ["minigun", "sandwich"], 300.0)
	run(w, 0.1, tap.call("ability"))
	w.damage(w.heroes[0], 80.0, w.heroes[1], "test")
	run(w, 0.1, idle)
	check(w.heroes[0].alive and w.heroes[0].hp == 105.0 and w.heroes[0].hidden[1], "dead ringer")

	# stickies throw allies without damage
	w = World.new()
	w.setup([
		{"team": 0, "cls": "demoman", "items": ["sticky", "grenade"] as Array[String], "human": true},
		{"team": 1, "cls": "heavy", "items": ["minigun", "sandwich"] as Array[String], "human": true},
		{"team": 0, "cls": "heavy", "items": ["minigun", "sandwich"] as Array[String], "human": true},
	] as Array[Dictionary], 7)
	w.wave_timer = 9999.0
	w.heroes[0].pos = Vector2(1600, 3900)
	w.heroes[1].pos = Vector2(600, 600)
	w.heroes[2].pos = Vector2(1600, 3560)
	run(w, 2.5, func(c: Cmd, i: int) -> void:
		c.aim = Vector2(1600, 3620)
		c.fire = i < 5
		c.alt = i == 100)
	check(w.heroes[2].hp == 300.0 and w.heroes[2].pos.y < 3300.0, "sticky throws an ally (%.0f)" % w.heroes[2].pos.y)

	# uber
	w = duel("medic", ["syringe", "medigun"])
	w.heroes[0].uber = 1.0
	run(w, 0.1, tap.call("ability"))
	w.damage(w.heroes[0], 50.0, w.heroes[1], "test")
	check(w.heroes[0].hp == 150.0, "ubercharge blocks damage")

	# sniper charge
	w = duel("sniper", ["rifle", "jarate"], "heavy", ["minigun", "sandwich"], 900.0)
	run(w, 4.3, func(c: Cmd, i: int) -> void:
		c.alt = true
		c.fire = i == 250)
	check(absf(w.heroes[1].hp - 125.0) < 1.0, "full sniper charge deals 175 (hp %.0f)" % w.heroes[1].hp)

	# airblast sends a rocket back
	w = duel("pyro", ["flamethrower", "flare"], "soldier", ["rocket", "banner"], 420.0)
	w.heroes[1].aim = PI * 0.5
	w._fire(w.heroes[1])
	run(w, 1.4, func(c: Cmd, i: int) -> void: c.alt = i == 18)
	check(w.heroes[0].hp == 175.0 and w.heroes[1].hp < 200.0, "airblast returns a rocket (%.0f / %.0f)" % [w.heroes[0].hp, w.heroes[1].hp])

	# engineer: sentry, dispenser, teleporter
	w = duel("engineer", ["shotgun", "gunslinger"], "heavy", ["minigun", "sandwich"], 330.0)
	run(w, 5.0, tap.call("alt"))
	check(w.heroes[0].sentry != null and (w.heroes[1].hp < 250.0 or not w.heroes[1].alive), "mini-sentry shoots")
	run(w, 3.0, tap.call("special"))
	var exit_pos := w.heroes[0].teleporter.pos
	w.heroes[0].pos = Arena.pad_pos(0)
	run(w, 1.2, idle)
	check(w.heroes[0].pos.distance_to(exit_pos) < 60.0, "teleporter moves the hero")

	# structures: inner tower and core are locked, armor without robots
	w = duel("soldier", ["rocket", "banner"])
	for t in w.towers:
		if t.team == 1:
			check(w.structure_open(t) == (t.tier == 0), "only outer towers are open")
	check(w.damage(w.cores[1], 100.0, w.heroes[0], "test") == 0.0, "core is locked")
	for t in w.towers:
		if t.team == 1 and t.lane == 0:
			w.damage(t, 99999.0, w.heroes[0], "test")
			check(not t.alive, "tower dies")
	w.damage(w.cores[1], 99999.0, w.heroes[0], "test")
	check(w.winner == 0, "destroying the core wins")
