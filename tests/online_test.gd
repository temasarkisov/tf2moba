extends SceneTree
## One person in a real match with friends over the internet, without a window. A bot moves the hero.
## tests/online_test.py starts several of these.  args: host | stay | leave | old  <code>

var main: Node
var role := ""
var t0 := Wire.now()


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	role = a[0]
	NetLink.only = OS.get_environment("ONLY")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.online.ended.connect(func(why: String) -> void: say("ended: " + why))
	main.online.started.connect(func() -> void:
		main.autopilot = Bot.new(main.me, main.world)
		say("match starts, I am %s (%s, hero %d)" % [main.me.title, main.me.cls, main.me.id]), CONNECT_DEFERRED)
	main.online.stopped.connect(func() -> void: say("back to the room"))
	_run.call_deferred(a[1] if a.size() > 1 else "")


func say(s: String) -> void:
	print("[%s %.1f] %s" % [role, Wire.now() - t0, s])


func check(ok: bool, what: String) -> void:
	print("%s %s: %s" % ["ok   " if ok else "FAIL ", role, what])


func until(what: String, f: Callable, secs := 25.0) -> bool:
	var began := Wire.now()
	while not f.call():
		if Wire.now() - began > secs:
			check(false, what + " (waited %.0f s, status: %s)" % [secs, main.online.status()])
			return false
		await process_frame
	check(true, "%s (%.1f s)" % [what, Wire.now() - began])
	return true


func wait(secs: float) -> void:
	await create_timer(secs).timeout


func people() -> int:
	return main.online.spots.filter(func(s: Online.Spot) -> bool: return s.who != "").size()


func _run(code: String) -> void:
	await process_frame
	var o: Online = main.online
	main.menu.cls = {"host": "soldier", "stay": "medic", "leave": "scout", "old": "spy"}[role]
	main.menu._press("friends")
	main.room.name_box.text = {"host": "Host", "stay": "Anna", "leave": "Борис", "old": "Old"}[role]
	if role == "host": await _host(o)
	else:
		main.room.code_box.text = Wire.show_code(code).to_lower()
		main.room._press("join")
		match role:
			"stay": await _stay(o)
			"leave": await _leave(o)
			"old":
				o.version = 9999
				await until("a different version is told so", func() -> bool: return "older version" in main.room.problem)
	if o.wire != null and "-v" in OS.get_cmdline_user_args(): print(o.report())
	o.leave()
	await wait(0.3)
	print("DONE ", role)
	quit()


func _host(o: Online) -> void:
	main.room._press("create")
	print("CODE ", o.code)
	if not await until("two friends come", func() -> bool: return people() == 3): return
	await until("a friend changes the team", func() -> bool: return range(3, 6).any(func(i: int) -> bool: return o.spots[i].nick == "Борис"))
	main.room._press("start")
	check(main.world != null and main.world.heroes.filter(func(h: Hero) -> bool: return h.bot == null).size() == 3, "a match with 3 people and 3 bots")
	await until("a bot takes over when a friend leaves", func() -> bool: return main.world.heroes.filter(func(h: Hero) -> bool: return h.bot != null).size() == 4)
	await until("the friend comes back", func() -> bool: return main.world.heroes.filter(func(h: Hero) -> bool: return h.bot != null).size() == 3)
	await until("a friend changes the class", func() -> bool: return main.world.heroes.any(func(h: Hero) -> bool: return h.nick == "Anna" and h.next_cls == "heavy"))
	await wait(5.0)
	say(main.hud.net.note())
	main._pause(true)
	var t: float = main.world.time
	await wait(1.0)
	check(main.world.time > t + 0.8, "the match goes on while the menu is open")
	main._pause(false)
	for u: Unit in main.world.towers:
		if u.team == 1: main.world.damage(u, 99999.0, main.me, "rocket")
	main.world.damage(main.world.cores[1], 99999.0, main.me, "rocket")
	await wait(2.5)
	check(main.world.winner == 0, "RED wins")
	main._on_hud("again")
	check(main.world != null and main.world.winner < 0 and main.world.time < 1.0, "a second match")
	await wait(4.0)
	main._on_hud("room")
	check(main.world == null and main.room.visible and people() == 3, "back in the room")
	await wait(2.0)


func _play(what: String) -> void:
	await until(what, func() -> bool: return main.world != null and main.world.time > 0.5)


func _stay(o: Online) -> void:
	await until("comes into the room", func() -> bool: return o.mine >= 0 and people() >= 2)
	await _play("the match starts")
	check(main.me.nick == "Anna" and main.me.cls == "medic", "own name and class")
	var from: Vector2 = main.me.pos
	await wait(3.0)
	check(main.me.pos.distance_to(from) > 200.0, "own hero moves (%.0f px)" % main.me.pos.distance_to(from))
	await wait(8.0)
	main.menu.loadouts.heavy = ["minigun", "sandwich"]
	main._on_hud("class")
	main.menu._press("class:heavy")
	main.menu._press("play")
	await until("sees the end", func() -> bool: return main.world != null and main.world.winner == 0, 30.0)
	var fixes: Array[float] = o._guess_fixes()
	fixes.sort()
	check(fixes.size() > 100 and fixes[int(fixes.size() * 0.9)] < 1.0, "90%% of %d guesses are right" % fixes.size())
	say(o.note())
	var first: World = main.world
	await until("the second match starts", func() -> bool: return main.world != null and main.world != first)
	check(main.me.cls == "heavy", "plays the new class")
	await until("back in the room", func() -> bool: return main.world == null and main.room.visible and o.active())
	await until("the host closes the room", func() -> bool: return not o.active() and "closed" in main.room.problem)


func _leave(o: Online) -> void:
	await until("comes into the room", func() -> bool: return o.mine >= 0 and people() >= 2)
	main.room._press("team")
	await _play("the match starts")
	var id: int = main.me.id
	check(main.me.team == 1, "plays in BLU")
	await wait(4.0)
	var code := o.code
	main._on_hud("menu")
	check(not o.active() and main.world == null, "leaves the match")
	await wait(2.5)
	main.room.code_box.text = code
	main.room._press("join")
	await _play("comes back into the running match")
	check(main.me.id == id and main.me.nick == "Борис", "gets the same hero again")
	await until("sees the end", func() -> bool: return main.world != null and main.world.winner == 0, 30.0)
	await until("back in the room", func() -> bool: return main.world == null and main.room.visible and o.active())
	await until("the host closes the room", func() -> bool: return not o.active() and "closed" in main.room.problem)
