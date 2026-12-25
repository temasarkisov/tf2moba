extends SceneTree
## Runs the real game in a window, sends real key and mouse events, and saves pictures to shots/.
##   godot --path . --script tests/capture.gd -- <scene name>

var main: Node
var out := "res://shots"
var problems := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	FileAccess.open(out + "/.gdignore", FileAccess.WRITE)  # Godot should not import the pictures
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1600, 900)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	_run.call_deferred(OS.get_cmdline_user_args())


func _run(args: PackedStringArray) -> void:
	await wait(0.4)
	main.sfx.muted = true
	var what := args[0] if args.size() > 0 else "menu"
	match what:
		"menu": await _menu()
		"input": await _input()
		"end": await _end()
		"boss": await _boss()
		"tricks": await _tricks()
		"perf": await _perf()
		"base": await _base()
		_: await _match(what, args)
	main.end_match()
	await process_frame
	quit(problems)


func wait(secs: float) -> void:
	await create_timer(secs).timeout


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])


func check(ok: bool, what: String) -> void:
	print("ok    " if ok else "FAIL  ", what)
	if not ok:
		problems += 1


func key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func mouse(at: Vector2, button := MOUSE_BUTTON_NONE, down := false) -> void:
	var p := root.get_final_transform() * at
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	Input.parse_input_event(m)
	if button != MOUSE_BUTTON_NONE:
		var e := InputEventMouseButton.new()
		e.position = p
		e.global_position = p
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)


func click(at: Vector2) -> void:
	mouse(at, MOUSE_BUTTON_LEFT, true)
	await wait(0.06)
	mouse(at, MOUSE_BUTTON_LEFT, false)
	await wait(0.06)


func button(owner: Control, id: String) -> void:
	for b: Dictionary in owner.buttons:
		if b.id == id:
			await click(b.r.get_center())
			return
	check(false, "button %s exists" % id)


func _menu() -> void:
	await shot("menu_soldier")
	await button(main.menu, "class:demoman")
	await button(main.menu, "item:0:eyelander")
	await button(main.menu, "item:1:targe")
	await button(main.menu, "team:1")
	await wait(0.1)
	check(main.menu.cls == "demoman" and main.menu.loadouts.demoman == ["eyelander", "targe"], "menu clicks choose class and items")
	await shot("menu_knight")


## The whole path with real input: menu, move, shoot, jump, pause, change class.
func _input() -> void:
	await button(main.menu, "team:%d" % (1 if OS.get_cmdline_user_args().has("blu") else 0))
	await button(main.menu, "play")
	await wait(0.3)
	check(main.world != null, "play starts a match")
	var me: Hero = main.me
	var y0: float = main.view.vp(me.pos).y
	key(KEY_W, true)
	await wait(1.0)
	key(KEY_W, false)
	var y1: float = main.view.vp(me.pos).y
	check(y1 < y0 - 150.0, "W moves up on the screen for team %d (%.0f -> %.0f)" % [me.team, y0, y1])
	me.pos = Vector2(1600, 4700 if me.team == 0 else 900)  # outside the base, which refills ammo
	await wait(0.4)
	var clip := me.clip
	mouse(Vector2(1100, 250), MOUSE_BUTTON_LEFT, true)
	await wait(0.3)
	var aim_view: float = main.view.va(me.aim)
	check(absf(angle_difference(aim_view, -0.8)) < 0.6, "hero looks at the mouse (%.2f)" % aim_view)
	check(me.clip < clip, "left mouse shoots")
	mouse(Vector2(1100, 250), MOUSE_BUTTON_LEFT, false)
	var hp := me.hp
	me.pos = Vector2(800, 4300 if me.team == 0 else 1300)
	key(KEY_SPACE, true)
	await wait(0.2)
	key(KEY_SPACE, false)
	check(me.hp < hp and me.air_t > 0.0, "space makes a rocket jump")
	await shot("input_jump_team%d" % me.team)
	await wait(0.6)
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	await wait(0.2)
	check(main.paused, "escape pauses")
	await shot("pause")
	await button(main.hud, "class")
	await wait(0.2)
	await button(main.menu, "class:pyro")
	await wait(0.1)
	await shot("change_class")
	await button(main.menu, "play")
	await wait(0.2)
	check(not main.paused and me.next_cls == "pyro", "class change is saved")
	main.world.damage(me, 9999.0, main.world.towers[0], "tower")
	await wait(0.3)
	await shot("respawn")
	me.respawn_t = 0.1
	await wait(0.4)
	check(me.cls == "pyro" and me.alive, "respawn as the new class")


func _boss() -> void:
	main.start_match("heavy", ["minigun", "sandwich"] as Array[String], 0, 8)
	var w: World = main.world
	w.boss_timer = 0.05
	main.me.pos = Vector2(1560, 3010)
	w.heroes[1].pos = Vector2(1700, 3040)
	await wait(0.4)
	check(w.boss != null, "boss wakes up")
	mouse(Vector2(820, 200), MOUSE_BUTTON_LEFT, true)
	for i in 60:
		await wait(0.1)
		if w.boss != null and w.boss.windup > 0.0 and w.boss.windup < 0.4:
			break
	await shot("boss")
	mouse(Vector2(820, 200), MOUSE_BUTTON_LEFT, false)
	main.me.clip = 3
	var before := w.giants[0]
	w.damage(w.boss, 99999.0, main.me, "minigun")
	check(w.giants[0] == before + 1 and main.me.clip == 300, "boss gives giant robots and full ammo")
	w.wave_timer = 0.0
	await wait(0.5)
	var n := 0
	for u in w.units:
		if u.sub == "giant" and u.team == 0: n += 1
	check(n == 2, "one giant robot in each lane")


## Enemy Spy in disguise, sticky bombs, healing with Ubercharge, sentry.
func _tricks() -> void:
	var it := func(a: String, b: String) -> Array[String]: return [a, b]
	main.start_match("demoman", it.call("sticky", "grenade"), 0, 8)
	var w: World = main.world
	w.wave_timer = 99.0
	for i in 5:
		w.heroes[i + 1].bot = null
	var set_up := func(h: Hero, cls: String, items: Array[String], pos: Vector2) -> void:
		h.equip(cls, items); h.title = h.def.name; h.reset_for_spawn(); h.pos = pos; h.prev_pos = pos
	main.me.pos = Vector2(800, 3300)
	set_up.call(w.heroes[1], "medic", it.call("syringe", "medigun"), Vector2(1000, 3380))
	set_up.call(w.heroes[2], "heavy", it.call("minigun", "sandwich"), Vector2(1050, 3200))
	set_up.call(w.heroes[3], "spy", it.call("revolver", "inviswatch"), Vector2(620, 3360))
	set_up.call(w.heroes[4], "pyro", it.call("backburner", "jetpack"), Vector2(760, 2990))
	set_up.call(w.heroes[5], "engineer", it.call("shotgun", "wrench"), Vector2(1010, 2900))
	w.heroes[3].disguise = "sniper"
	w.heroes[3].disguise_items = it.call("rifle", "jarate")
	w.heroes[1].uber_t = 9.0
	main.me.uber_t = 9.0  # the enemy sentry must not end the test
	w._build(w.heroes[5], Unit.Kind.SENTRY)
	w.heroes[5].sentry.build_t = 0.0
	for i in 4:
		mouse(Vector2(700 + i * 60, 170 + (i % 2) * 60))
		await wait(0.05)
		mouse(Vector2(700 + i * 60, 170 + (i % 2) * 60), MOUSE_BUTTON_LEFT, true)
		await wait(0.1)
		mouse(Vector2(700 + i * 60, 170 + (i % 2) * 60), MOUSE_BUTTON_LEFT, false)
		await wait(0.42)
	w.heroes[1].beam = w.heroes[2]
	w.heroes[2].hp = 120.0
	check(main.me.stickies.size() == 4, "four stickies on the ground (%d)" % main.me.stickies.size())
	await shot("tricks")
	await wait(0.4)
	var hp: float = w.heroes[4].hp
	mouse(Vector2(800, 200), MOUSE_BUTTON_RIGHT, true)
	await wait(0.12)
	mouse(Vector2(800, 200), MOUSE_BUTTON_RIGHT, false)
	check(main.me.stickies.is_empty() and w.heroes[4].hp < hp, "right mouse explodes them (Pyro %.0f -> %.0f)" % [hp, w.heroes[4].hp])


func _end() -> void:
	main.start_match("medic", ["syringe", "medigun"] as Array[String], 0, 5)
	main.autopilot = Bot.new(main.me, main.world)
	for i in 3000:
		main.world.step(1.0 / 30.0, {main.me.id: main.autopilot.think(1.0 / 30.0)})
		main.world.events.clear()
	for t: Unit in main.world.towers:
		if t.team == 1: main.world.damage(t, 99999.0, main.me, "test")
	main.world.damage(main.world.cores[1], 99999.0, main.me, "test")
	await wait(0.5)
	await shot("victory")
	await button(main.hud, "again")
	await wait(0.3)
	check(main.world != null and main.world.winner < 0, "play again starts a new match")


## A bot plays the chosen class: capture.gd -- <class> <item> <item> <team> <seed> <skip seconds> <pictures>
func _match(cls: String, args: PackedStringArray) -> void:
	var items := Defs.default_items(cls)
	if args.size() > 2:
		items = [args[1], args[2]]
	var team := int(args[3]) if args.size() > 3 else 0
	var match_seed := int(args[4]) if args.size() > 4 else 3
	var skip := float(args[5]) if args.size() > 5 else 40.0
	var n := int(args[6]) if args.size() > 6 else 3
	main.start_match(cls, items, team, match_seed)
	main.autopilot = Bot.new(main.me, main.world)
	for i in int(skip * 30):
		main.world.step(1.0 / 30.0, {main.me.id: main.autopilot.think(1.0 / 30.0)})
		main.world.events.clear()
	for i in n:
		for k in 60:  # wait for a fight, so the picture shows something
			await wait(0.1)
			if main.me.alive and main.autopilot.target != null and k > 8:
				break
		await shot("%s_%d" % [cls, i + 1])


## Both bases: spawn circle, cabinets, teleporter pad and core.
func _base() -> void:
	for t in 2:
		main.start_match("engineer", ["shotgun", "wrench"] as Array[String], t, 4)
		main.me.pos = Arena.spawn_pos(t) + Arena.forward(t) * 180.0
		await wait(0.5)
		await shot("base_%d" % t)


## Speed of a normal fight. Best possible result = the refresh rate of the screen (8.3 ms at 120 Hz).
func _perf() -> void:
	main.start_match("soldier", ["rocket", "banner"] as Array[String], 0, 3)
	main.autopilot = Bot.new(main.me, main.world)
	for i in 1200:
		main.world.step(1.0 / 30.0, {main.me.id: main.autopilot.think(1.0 / 30.0)})
		main.world.events.clear()
	await wait(0.5)
	var times: Array[int] = []
	var last := Time.get_ticks_usec()
	while times.size() < 600:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append(now - last)
		last = now
	times.sort()
	print("perf: one frame takes %.1f ms (slowest 5%%: %.1f ms), %d draw calls" % [times[300] / 1000.0, times[570] / 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
