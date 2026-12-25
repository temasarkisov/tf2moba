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
		"friends": await _friends()
		"goals": await _goals()
		"motion": await _motion()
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
	me.pos = Vector2(1440, 3860 if me.team == 0 else 780)  # outside the base, which refills ammo
	await wait(0.4)
	var clip := me.clip
	mouse(Vector2(1100, 250), MOUSE_BUTTON_LEFT, true)
	await wait(0.3)
	var aim_view: float = main.view.va(me.aim)
	check(absf(angle_difference(aim_view, -0.8)) < 0.6, "hero looks at the mouse (%.2f)" % aim_view)
	check(me.clip < clip, "left mouse shoots")
	mouse(Vector2(1100, 250), MOUSE_BUTTON_LEFT, false)
	var hp := me.hp
	me.pos = Vector2(720, 3500 if me.team == 0 else 1140)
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
	main.me.pos = Vector2(1400, 2720)
	w.heroes[1].pos = Vector2(1540, 2750)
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
	main.me.pos = Vector2(720, 2820)
	set_up.call(w.heroes[1], "medic", it.call("syringe", "medigun"), Vector2(920, 2900))
	set_up.call(w.heroes[2], "heavy", it.call("minigun", "sandwich"), Vector2(970, 2720))
	set_up.call(w.heroes[3], "spy", it.call("revolver", "inviswatch"), Vector2(540, 2880))
	set_up.call(w.heroes[4], "pyro", it.call("backburner", "jetpack"), Vector2(680, 2510))
	set_up.call(w.heroes[5], "engineer", it.call("shotgun", "wrench"), Vector2(930, 2420))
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
	main.hud.banner_t = 0.0
	main.hud._last_xp = main.hud._total_xp()
	for i in n:
		for k in 60:  # wait for a fight, so the picture shows something
			await wait(0.1)
			if main.me.alive and main.autopilot.target != null and k > 8:
				break
		await shot("%s_%d" % [cls, i + 1])


## The screens for playing with friends. Nothing is sent over the internet here.
func _friends() -> void:
	await button(main.menu, "friends")
	check(main.room.visible and not main.menu.visible, "the button opens the friends screen")
	main.room.name_box.text = "Host"
	main.room.code_box.text = "ABCD"
	await button(main.room, "join")
	check(main.room.problem != "", "a wrong code is explained")
	await shot("friends_door")
	var o: Online = main.online
	o.nick = "Host"
	Wire.offline = true
	o.create(0)
	var who := [[1, "Анна", "medic", "direct", 38], [3, "Maximilian_007", "spy", "own server", 74], [5, "Kim", "engineer", "HiveMQ", 212]]
	for w: Array in who:
		var s := o.spots[w[0]]
		s.who = "friend"; s.nick = w[1]; s.cls = w[2]; s.items = Defs.default_items(w[2]); s.way = w[3]; s.delay = w[4]
	mouse(Vector2(1300, 810))
	await wait(0.2)
	await shot("friends_room")
	await button(main.room, "class")
	await wait(0.1)
	await shot("friends_class")
	await button(main.menu, "class:heavy")
	await button(main.menu, "play")
	check(o.spots[0].cls == "heavy" and main.room.visible and not main.menu.visible, "the class is chosen for the room")
	await button(main.room, "start")
	check(main.world != null and main.world.heroes[1].title == "Анна", "start opens the match")
	for i in 4: main.world.heroes[i].pos = Vector2(1300 + i * 130, 3700 - (i % 2) * 170)
	main.world.heroes[3].hidden = [false, false] as Array[bool]
	await wait(0.6)
	await shot("friends_match")
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	await wait(0.2)
	var t: float = main.world.time
	await wait(0.3)
	check(main.paused and main.world.time > t, "the match goes on behind the menu")
	await shot("friends_pause")
	await button(main.hud, "resume")
	main.world.damage(main.world.cores[1], 99999.0, main.me, "test")
	for u: Unit in main.world.towers:
		if u.team == 1: main.world.damage(u, 99999.0, main.me, "test")
	main.world.damage(main.world.cores[1], 99999.0, main.me, "test")
	await wait(0.4)
	await shot("friends_result")
	await button(main.hud, "room")
	check(main.world == null and main.room.visible and o.active(), "back to the room")
	o.role = "guest"
	await wait(0.1)
	await shot("friends_guest")
	await button(main.room, "leave")
	check(o.role == "" and main.room.visible, "leave closes the room")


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


func _place(h: Hero, cls: String, items: Array[String], pos: Vector2) -> void:
	h.equip(cls, items)
	h.title = h.def.name
	h.reset_for_spawn()
	h.pos = pos
	h.prev_pos = pos


## Supply point, camp, briefcase, levels and the two upgrade cards, with real keys and clicks.
func _goals() -> void:
	var team := 1 if OS.get_cmdline_user_args().has("blu") else 0
	main.start_match("soldier", ["rocket", "gunboats"] as Array[String], team, 8)
	var w: World = main.world
	var me: Hero = main.me
	for i in 5:
		w.heroes[i + 1].bot = null
	w.boss_timer = 999.0
	var name := "goals%d_" % team
	# supply point
	me.pos = Arena.point_pos(0) + Vector2(70, 40)
	await wait(2.5)
	await shot(name + "point")
	check(w.goals.points[0].part > 0.3, "the point fills while I stand on it")
	await wait(3.0)
	check(w.goals.points[0].owner == team, "the point is ours")
	# levels and upgrades
	Levels.give(w, me, 520.0)
	await wait(0.3)
	check(me.level >= 3 and main.hud.buttons.size() == 2, "two upgrade cards at level %d" % me.level)
	await shot(name + "offer")
	var clip := me.clip
	await button(main.hud, "pick:2")
	await wait(0.1)
	check(me.picks == ([1] as Array[int]) and me.clip == clip, "a click chooses the second card and does not shoot")
	Levels.give(w, me, 1200.0)
	await wait(0.2)
	key(KEY_1, true)
	await wait(0.05)
	key(KEY_1, false)
	await wait(0.1)
	check(me.picks == ([1, 0] as Array[int]), "key 1 chooses the first card (%s)" % str(me.picks))
	# camp
	var camp: Goals.Camp = w.goals.camps[0]
	for c in w.goals.camps:
		c.wait = 0.0
	me.pos = camp.pos + (Arena.BOSS_POS - camp.pos).normalized() * 250.0
	await wait(1.0)
	await shot(name + "camp")
	check(camp.guards.size() == 3, "three robots live in the camp")
	w.damage(camp.guards[0], 30.0, me, "rocket")
	await wait(1.2)
	await shot(name + "camp_fight")
	me.uber_t = 5.0
	me.pos = camp.pos + Vector2(0, 100)
	for g in camp.guards.duplicate():
		w.damage(g, 9999.0, me, "rocket")
	await wait(0.25)
	await shot(name + "camp_clear")
	# briefcase
	w.goals.drop_intel()
	await wait(0.2)
	await shot(name + "intel_far")
	me.pos = Arena.BOSS_POS - Arena.forward(team) * 160.0
	await wait(0.5)
	await shot(name + "intel_free")
	var up := KEY_W
	key(up, true)
	await wait(0.6)
	key(up, false)
	check(me.intel, "walking over the briefcase takes it")
	await wait(0.5)
	await shot(name + "intel_mine")
	me.pos = Arena.spawn_pos(team)
	await wait(0.3)
	check(not me.intel and w.goals.has_plans(team), "the briefcase is home")
	await shot(name + "intel_home")
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	await wait(0.2)
	await shot(name + "pause")


## Several moments of one movement side by side, to check motion in still pictures.
func _strip(name: String, u: Unit, n: int, gap: float, half := 100) -> void:
	var out_img := Image.create_empty(half * 2 * n, half * 2, false, Image.FORMAT_RGB8)
	for i in n:
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		var at: Vector2 = main.view.get_canvas_transform() * main.view.smooth(u)
		out_img.blit_rect(img, Rect2i(Vector2i(at) - Vector2i(half, half), Vector2i(half, half) * 2), Vector2i(half * 2 * i, 0))
		await wait(gap)
	out_img.save_png("%s/motion_%s.png" % [out, name])


func _motion() -> void:
	main.start_match("soldier", ["rocket", "banner"] as Array[String], 0, 8)
	var w: World = main.world
	var me: Hero = main.me
	for i in 5:
		w.heroes[i + 1].bot = null
	w.boss_timer = 999.0
	main.view.camera.zoom = Vector2(2.0, 2.0)
	var start := Vector2(720, 3000)
	for h in w.heroes:
		if h != me:
			h.pos = Arena.spawn_pos(h.team)
	me.pos = start
	mouse(Vector2(1300, 450))
	await wait(1.0)
	key(KEY_D, true)
	await wait(0.25)
	await _strip("walk", me, 10, 0.03)
	key(KEY_D, false)
	me.pos = start
	key(KEY_W, true)      # walks up, aims right
	await wait(0.25)
	await _strip("side", me, 10, 0.03)
	key(KEY_W, false)
	me.pos = start
	key(KEY_A, true)      # walks back
	await wait(0.25)
	await _strip("back", me, 10, 0.03)
	key(KEY_A, false)
	await wait(0.6)
	me.clip = 4
	mouse(Vector2(1300, 450), MOUSE_BUTTON_LEFT, true)
	await _strip("shoot", me, 10, 0.03)
	mouse(Vector2(1300, 450), MOUSE_BUTTON_LEFT, false)
	await wait(0.9)
	await _strip("reload", me, 10, 0.06)
	# robots
	w.wave_timer = 0.0
	await wait(0.1)
	w.wave_timer = 99.0
	var robots: Array[Unit] = []
	for u in w.units:
		if u.kind == Unit.Kind.MINION and u.team == 0 and u.lane == 0:
			robots.append(u)
	me.pos = robots[0].pos + Vector2(-150, -100)
	me.uber_t = 99.0
	await wait(0.5)
	me.pos = robots[0].pos + Vector2(-150, -100)
	await _strip("robot_walk", robots[0], 10, 0.05)
	var foe := w.heroes[3]
	_place(foe, "heavy", ["minigun", "sandwich"], robots[0].pos + Vector2(0, -90))
	foe.uber_t = 99.0
	await wait(0.5)
	me.pos = robots[0].pos + Vector2(-190, 0)
	await _strip("robot_hit", robots[0], 10, 0.05)
	w.damage(robots[0], 9999.0, foe, "minigun")
	await _strip("robot_dead", robots[0], 10, 0.05)
	foe.uber_t = 0.0
	foe.vel = Vector2(200, 0)
	await wait(0.3)
	w.damage(foe, 9999.0, me, "rocket")
	var spot := Unit.new()   # the view follows the place, the hero is gone
	spot.pos = foe.pos
	spot.prev_pos = foe.pos
	await _strip("hero_dead", spot, 10, 0.05)
