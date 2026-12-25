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
	_test_levels()
	_test_goals()
	_test_rig()
	print("%d checks passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


## Godot returns a partial path when the goal is closed off, so check where the path ends.
func reaches(a: Arena, from: Vector2, to: Vector2) -> bool:
	var path := a.find_path(from, to)
	return not path.is_empty() and path[-1].distance_to(to) < 60.0


func _test_map() -> void:
	var a := Arena.new()
	check(Arena.QUARTER.size() == Arena.ROWS / 2, "map quarter has the right number of rows")
	for i in Arena.QUARTER.size():
		check(Arena.QUARTER[i].length() == Arena.COLS / 2, "map row %d has the right length (has %d)" % [i, Arena.QUARTER[i].length()])
	for r in Arena.ROWS:
		for c in Arena.COLS:
			if a.tile(c, r) != a.tile(Arena.COLS - 1 - c, r) or a.tile(c, r) != a.tile(c, Arena.ROWS - 1 - r):
				check(false, "map is mirrored at %d,%d" % [c, r])
	for team in 2:
		var from := Arena.spawn_pos(team)
		check(reaches(a, from, Arena.spawn_pos(1 - team)), "base to base path")
		check(reaches(a, from, Arena.BOSS_POS), "base to boss path")
		for i in 2:
			check(a.resolve(Arena.point_pos(i), 60.0) == Arena.point_pos(i) and reaches(a, from, Arena.point_pos(i)), "supply point %d is free" % i)
		for i in 4:
			check(a.resolve(Arena.camp_pos(i), 80.0) == Arena.camp_pos(i) and reaches(a, from, Arena.camp_pos(i)), "robot camp %d is free" % i)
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
					print("closed tile: column %d, row %d" % [c, r])
	check(stranded == 0, "no closed areas (%d tiles)" % stranded)


## Two humans standing still, so that only the test acts.
func duel(cls_a: String, items_a: Array[String], cls_b := "heavy", items_b: Array[String] = ["minigun", "sandwich"], gap := 200.0) -> World:
	var w := World.new()
	w.setup([
		{"team": 0, "cls": cls_a, "items": items_a, "human": true},
		{"team": 1, "cls": cls_b, "items": items_b, "human": true},
	] as Array[Dictionary], 7)
	w.wave_timer = 9999.0
	w.heroes[0].pos = Vector2(1400, 2680)
	w.heroes[1].pos = Vector2(1400, 2680 - gap)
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
	var w := duel("heavy", ["minigun", "sandwich"], "heavy", ["minigun", "sandwich"], 1000.0)
	run(w, 24.0, shoot)
	check(w.heroes[0].clip == 0, "minigun runs out of ammo")
	w.heroes[0].pos = Arena.spawn_pos(0)
	run(w, 2.0, idle)
	check(w.heroes[0].ammo_frac() == 1.0, "base refills ammo")

	# rocket jump: flies over a wall, costs health and a rocket
	for gear in ["banner", "gunboats"]:
		w = duel("soldier", ["rocket", gear])
		w.heroes[0].pos = Vector2(1080, 3970)
		run(w, 0.8, func(c: Cmd, i: int) -> void:
			c.move = Vector2.UP
			c.ability = i == 0
			if i > 5: c.move = Vector2.ZERO)
		var lost := 200.0 - w.heroes[0].hp
		check(absf(lost - (16.0 if gear == "gunboats" else 40.0)) < 0.5, "rocket jump costs health with %s (%.1f)" % [gear, lost])
		check(w.heroes[0].pos.y < 3740.0, "rocket jump distance (%.0f)" % w.heroes[0].pos.y)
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
	w.heroes[0].pos = Vector2(1440, 3080)
	w.heroes[1].pos = Vector2(1440, 2600)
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
	w.heroes[0].pos = Vector2(1440, 2700)
	w.heroes[1].pos = Vector2(600, 600)
	w.heroes[2].pos = Vector2(1440, 2360)
	run(w, 2.5, func(c: Cmd, i: int) -> void:
		c.aim = Vector2(1440, 2420)
		c.fire = i < 5
		c.alt = i == 100)
	check(w.heroes[2].hp == 300.0 and w.heroes[2].pos.y < 2100.0, "sticky throws an ally (%.0f)" % w.heroes[2].pos.y)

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


func _test_levels() -> void:
	# every upgrade exists, changes something, and works with both items of the class
	for cls in Defs.CLASS_ORDER:
		check(Levels.UPGRADES[cls].size() == Levels.STEPS.size(), "%s has all steps" % cls)
		for i in Levels.STEPS.size():
			check(Levels.UPGRADES[cls][i].size() == 2, "%s step %d has two choices" % [cls, i])
			for n in 2:
				var up: Array = Levels.UPGRADES[cls][i][n]
				for a: String in Defs.CLASSES[cls].slots[0]:
					for b: String in Defs.CLASSES[cls].slots[1]:
						var h := Hero.new()
						h.equip(cls, [a, b] as Array[String])
						var before := [h.wpn.duplicate(), h.gear.duplicate(), h.max_hp]
						h.picks = [n] as Array[int]
						for k in i: h.picks.push_front(0)
						var old := Levels.factors(cls, h.picks.slice(0, i))
						h.tune()
						var useful := false
						for key: String in up[2]:
							var part := key.split(".")
							if part.size() < 2: useful = true
							elif (before[0] if part[0] == "wpn" else before[1]).has(part[1]): useful = true
						check(useful, "%s: '%s' does something with %s + %s" % [cls, up[0], a, b])
						check(h.mods.size() >= old.size(), "upgrades add up")
	check(Defs.ITEMS["minigun"].clip == 300, "upgrades do not change the original numbers")

	var w := duel("soldier", ["rocket", "banner"])
	var h := w.heroes[0]
	check(h.level == 1 and h.max_hp == 200.0 and Levels.offer(h).is_empty(), "start at level 1")
	Levels.give(w, h, Levels.need(1) + Levels.need(2))
	check(h.level == 3 and h.max_hp == 214.0 and h.hp == 214.0, "level 3 has more health (%.0f)" % h.max_hp)
	check(Levels.offer(h).size() == 2, "level 3 offers an upgrade")
	var reload: float = h.wpn.reload
	run(w, 0.1, func(c: Cmd, i: int) -> void: c.pick = 1 if i == 0 else 0)
	check(h.picks == [0] and h.wpn.reload < reload and Levels.offer(h).is_empty(), "key 1 takes the first upgrade")
	h.hp = 100.0
	Levels.give(w, h, Levels.need(3))
	check(h.level == 4 and h.hp < 120.0, "a new level does not heal fully (%.0f)" % h.hp)
	w.heroes[1].hp = 300.0
	w.damage(w.heroes[1], 100.0, h, "test")
	check(absf(w.heroes[1].hp - 191.0) < 0.01, "level 4 deals 9%% more damage (%.1f)" % w.heroes[1].hp)
	h.next_cls = "scout"
	h.next_items = ["scattergun", "bonk"] as Array[String]
	w.damage(h, 9999.0, w.heroes[1], "test")
	check(w.heroes[1].xp > 90.0, "a kill gives XP")
	h.respawn_t = 0.0
	run(w, 0.1, func(_c: Cmd, _i: int) -> void: pass)
	check(h.cls == "scout" and h.level == 4 and h.picks.is_empty() and Levels.offer(h).size() == 2, "a new class keeps the level and chooses again")
	Levels.give(w, h, 99999.0)
	check(h.level == Levels.MAX, "level has a limit")

	# robots: XP is shared by heroes who are close, far heroes get nothing
	w = duel("heavy", ["minigun", "sandwich"])
	w._add_minion(1, 0, "ranged", 0)
	var robot: Unit = w.units[-1]
	robot.pos = w.heroes[0].pos + Vector2(100, 0)
	w.damage(robot, 9999.0, w.heroes[0], "test")
	check(absf(w.heroes[0].xp - 15.0) < 0.5 and w.heroes[1].xp < 0.5, "a robot gives XP to the enemy team")


func _test_goals() -> void:
	var idle := func(_c: Cmd, _i: int) -> void: pass
	# supply point: capture, contest, ammo
	var w := duel("soldier", ["rocket", "banner"])
	var p := w.goals.points[0]
	w.heroes[0].pos = p.pos
	run(w, 3.0, idle)
	check(p.owner == -1 and p.part > 0.5, "capturing takes time (%.2f)" % p.part)
	w.heroes[1].pos = p.pos + Vector2(80, 0)
	var part := p.part
	run(w, 2.0, idle)
	check(p.fight and p.part == part, "an enemy on the point stops the capture")
	w.heroes[1].pos = Vector2(1400, 1900)
	w.heroes[0].reserve = 2
	run(w, 5.0, idle)
	check(p.owner == 0 and w.heroes[0].reserve > 2, "captured point gives ammo")
	w.heroes[0].pos = Vector2(1400, 2700)
	w.heroes[1].pos = p.pos
	run(w, 6.0, idle)
	check(p.owner == 1, "the enemy can take it back")

	# robot camp: peaceful, fights back, drops supplies, comes back
	w = duel("heavy", ["minigun", "sandwich"])
	w.heroes[0].pos = Arena.camp_pos(0) + Vector2(0, 200)
	run(w, Goals.CAMP_FIRST + 3.0, idle)
	var c := w.goals.camps[0]
	check(c.guards.size() == 3 and w.heroes[0].hp == 300.0, "camp robots do not attack first")
	for g in c.guards:
		check(w.arena.resolve(g.home, g.radius) == g.home, "camp robot stands on free ground")
	w.damage(c.guards[1], 10.0, w.heroes[0], "test")
	run(w, 3.0, idle)
	check(w.heroes[0].hp < 300.0, "camp robots fight back")
	w.heroes[0].clip = 10
	for g: Unit in c.guards.duplicate():
		w.damage(g, 9999.0, w.heroes[0], "test")
	check(c.guards.is_empty() and w.heroes[0].clip > 100, "the camp drops supplies")
	run(w, 1.0, idle)
	c.wait = 0.1
	run(w, 0.5, idle)
	check(c.guards.size() == 3, "the camp comes back")
	check(w.towers[0].cover == 0 and w.towers[2].cover == 0, "camp robots are not robots of a lane")

	# briefcase: take, lose, take, deliver
	w = duel("scout", ["scattergun", "bonk"])
	w.goals.drop_intel()
	w.heroes[0].pos = Arena.BOSS_POS
	run(w, 0.1, idle)
	check(w.heroes[0].intel and w.goals.carrier == w.heroes[0], "touching the briefcase takes it")
	w.heroes[0].pos = Vector2(1440, 2600)
	run(w, 0.1, idle)
	w.damage(w.heroes[0], 9999.0, w.heroes[1], "test")
	run(w, 0.1, idle)
	check(w.goals.intel == Goals.Intel.LYING and not w.heroes[0].intel and w.goals.intel_pos.distance_to(Vector2(1440, 2600)) < 60.0, "death drops the briefcase")
	w.heroes[1].pos = w.goals.intel_pos
	run(w, 0.1, idle)
	w.heroes[1].pos = Arena.spawn_pos(1)
	run(w, 0.1, idle)
	check(w.goals.intel == Goals.Intel.NONE and w.goals.has_plans(1) and not w.goals.has_plans(0) and w.heroes[1].level > 1, "delivery gives plans and XP")
	w.goals.drop_intel()
	w.goals.intel_pos = Vector2(1440, 2700)
	w.heroes[1].pos = Arena.spawn_pos(1)
	run(w, Goals.INTEL_HOME + 0.5, idle)
	check(w.goals.intel_pos == Arena.BOSS_POS, "a lost briefcase returns to the middle")

	# boss and briefcase take turns
	w = duel("scout", ["scattergun", "bonk"])
	w.boss_timer = 0.05
	run(w, 0.2, idle)
	check(w.boss != null and w.goals.intel == Goals.Intel.NONE, "first the boss")
	w.damage(w.boss, 99999.0, w.heroes[0], "test")
	w.boss_timer = 0.05
	run(w, 0.2, idle)
	check(w.boss == null and w.goals.intel == Goals.Intel.LYING, "then the briefcase")


## Body movement must look the same on slow and fast screens and must always calm down.
func _test_rig() -> void:
	var peaks: Array[float] = []
	for fps: float in [30.0, 60.0, 120.0]:
		var r := Rig.new(3)
		r.recoil(330.0)
		r.shove(Vector2(200, 0))
		var top := 0.0
		for i in int(fps * 2.0):
			r.step(1.0 / fps, Vector2.ZERO, 0.0)
			top = maxf(top, r.kick)
		peaks.append(top)
		check(absf(r.kick) < 0.1 and r.lean.length() < 0.1 and absf(r.squash) < 0.01, "a body comes to rest at %d fps" % fps)
	check(peaks[0] > 6.0 and absf(peaks[0] - peaks[2]) < 1.5, "recoil does not depend on the frame rate (%s)" % str(peaks))
	var w := Rig.new(4)
	var pos := Vector2.ZERO
	var steps := 0
	for i in 120:
		pos.x -= 300.0 / 60.0
		w.step(1.0 / 60.0, pos, 0.0)
		steps += int(w.stepped)
	check(w.back and w.gait > 0.9 and absf(w.legs) < 0.2, "walks backwards when it aims the other way")
	check(steps >= 6 and steps <= 16, "a hero makes some steps in 2 seconds (%d)" % steps)
	w.step(1.0 / 60.0, pos + Vector2(3000, 0), 0.0)
	check(w.lean.length() < 12.0 and w.speed < 400.0, "a teleport is not a movement")
