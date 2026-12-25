extends "res://tests/capture.gd"
## The phone version with real finger events. Pictures go to shots/.
##   python3 tests/capture_bg.py touch            controls and screens
##   python3 tests/capture_bg.py touch classes    every button of all 36 builds (or: touch classes scout spy)
##   python3 tests/capture_bg.py touch friends    the online screens
##   python3 tests/capture_bg.py touch perf       speed
##   python3 tests/capture_bg.py touch 1280x960   pictures for another screen shape


func _initialize() -> void:
	super()
	root.size = Vector2i(1600, 720)
	for a in OS.get_cmdline_user_args():
		if a[0].is_valid_int(): root.size = Vector2i(int(a.get_slice("x", 0)), int(a.get_slice("x", 1)))


func _run(args: PackedStringArray) -> void:
	await wait(0.4)
	main.sfx.muted = true
	check(main.touch and main.menu is TouchMenu, "the phone version runs")
	match args[1] if args.size() > 1 else "":
		"classes": await _classes(args.slice(2))
		"friends": await _online()
		"perf": await _perf()
		"", "--touch": await _controls()
		_: await _shape(args[1])
	main.end_match()
	await process_frame
	quit(problems)


func touch(finger: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = finger
	e.position = root.get_final_transform() * at
	e.pressed = down
	Input.parse_input_event(e)


func slide(finger: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = finger
	e.position = root.get_final_transform() * at
	Input.parse_input_event(e)


func click(at: Vector2) -> void:
	await tap(at)


func tap(at: Vector2, finger := 0) -> void:
	touch(finger, at, true)
	await wait(0.06)
	touch(finger, at, false)
	await wait(0.08)


func pad() -> TouchPad:
	return main.hud.pad


## Alone on an open place, with one enemy that does not move.
func _scene(cls: String, items: Array[String], team := 0) -> Hero:
	main.start_match(cls, items, team, 5)
	await wait(0.4)
	var w: World = main.world
	var foe: Hero = null
	for h in w.heroes:
		if h != main.me:
			h.pos = Arena.spawn_pos(h.team)
			h.bot = null
			if h.team != team and foe == null: foe = h
	_put(main.me, team, Vector2(720, 3300))
	_put(foe, team, Vector2(860, 3130))
	foe.max_hp = 5000.0
	foe.hp = 5000.0
	await wait(0.1)
	return foe


func _put(h: Hero, team: int, at: Vector2) -> void:   # at = as the player sees it
	h.pos = at if team == 0 else Arena.SIZE - at
	h.prev_pos = h.pos


func _controls() -> void:
	await shot("touch_menu")
	await button(main.menu, "class:demoman")
	await button(main.menu, "item:0:eyelander")
	check(main.menu.cls == "demoman" and main.menu.loadouts.demoman[0] == "eyelander", "taps choose class and items")
	await button(main.menu, "class:soldier")
	await button(main.menu, "play")
	check(main.world != null, "play starts a match")
	var clip: int = main.me.clip
	await wait(0.4)
	check(main.me.clip == clip, "the tap on play does not shoot")
	await shot("touch_start")
	for team in 2:
		var foe: Hero = await _scene("soldier", ["rocket", "banner"] as Array[String], team)
		var me: Hero = main.me
		var w: World = main.world
		var p0: Vector2 = main.view.vp(me.pos)
		touch(0, Vector2(200, 560), true)
		slide(0, Vector2(200, 470))
		await wait(0.5)
		check(main.view.vp(me.pos).y < p0.y - 40.0, "team %d: the left thumb moves up" % team)
		# second finger at the same time
		var ammo: int = me.clip + me.reserve
		touch(1, Vector2(1440, 570), true)
		slide(1, Vector2(1360, 570))
		await wait(0.35)
		check(absf(angle_difference(main.view.va(me.aim), PI)) < 0.2 and me.clip + me.reserve < ammo, "team %d: the right thumb aims left and shoots" % team)
		check(me.vel.length() > 50.0, "team %d: and the hero still runs" % team)
		if team == 0: await shot("touch_two_thumbs")
		touch(1, Vector2(1360, 570), false)
		touch(0, Vector2(200, 470), false)
		await wait(0.1)
		check(me.vel.length() < 1.0, "team %d: no finger, no movement" % team)
		_put(me, team, Vector2(720, 3300))
		_put(foe, team, Vector2(860, 3130))
		await wait(1.0)
		var hp := foe.hp
		await tap(Vector2(1440, 570))
		await wait(0.6)
		check(foe.hp < hp, "team %d: a tap hits the closest enemy (%.0f -> %.0f)" % [team, hp, foe.hp])
		# jump with a drag to the right
		var b: Dictionary = pad().buttons.filter(func(x: Dictionary) -> bool: return x.id == "jump")[0]
		await wait(1.0)
		touch(1, b.at, true)
		slide(1, b.at + Vector2(70, 0))
		await wait(0.15)
		if team == 0: await shot("touch_jump_aim")
		touch(1, b.at + Vector2(70, 0), false)
		await wait(0.12)
		check(me.air_t > 0.0 and main.view.vv(me.air_vel).x > 300.0, "team %d: dragging the button jumps to the right" % team)
		await wait(0.8)
		me.level = 3
		await wait(0.1)
		if team == 0: await shot("touch_upgrade")
		touch(0, Vector2(200, 560), true)
		for x: Dictionary in main.hud.buttons:
			if x.id == "pick:2": await tap(x.r.get_center(), 1)
		touch(0, Vector2(200, 560), false)
		check(me.picks == ([1] as Array[int]), "team %d: the second finger takes an upgrade" % team)
		await button(main.hud, "pause")
		await wait(0.1)
		check(main.paused, "team %d: the pause button works" % team)
		if team == 0: await shot("touch_pause")
		await button(main.hud, "resume")
		check(not main.paused, "team %d: continue" % team)
		if team == 1: continue
		main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		check(main.paused, "back opens the pause menu")
		await wait(0.1)
		await button(main.hud, "class")
		await wait(0.1)
		check(main.menu.visible, "change class opens")
		await shot("touch_class")
		main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		check(not main.menu.visible and not main.paused, "back closes it")
		me.uber_t = 0.0
		w.damage(me, 9999.0, foe, "rocket")
		await wait(0.3)
		await shot("touch_dead")
		await button(main.hud, "class")
		await button(main.menu, "class:medic")
		await button(main.menu, "play")
		check(me.next_cls == "medic", "a dead player can change the class")
	var w: World = main.world
	for u in w.towers:
		if u.team == 0: w.damage(u, 99999.0, main.me, "test")
	w.damage(w.cores[0], 99999.0, main.me, "test")
	await wait(0.3)
	check(main.world.winner >= 0, "the match ends")
	await shot("touch_result")
	await button(main.hud, "menu")
	check(main.world == null and main.menu.visible, "back to the menu")


func _online() -> void:
	await button(main.menu, "friends")
	check(main.room.visible, "the friends screen opens")
	main.room.name_box.text = "Host"
	main.room.code_box.text = "ABCD"
	await button(main.room, "join")
	await shot("touch_friends_door")
	main.room.code_box.grab_focus()
	main.room.keys_high = 450.0   # like the keyboard of a real phone
	await wait(0.5)
	check(main.room.code_box.get_global_rect().end.y < 720.0 - 450.0, "the code field stays above the keyboard")
	await shot("touch_friends_typing")
	main.room.code_box.release_focus()
	await wait(0.5)
	var o: Online = main.online
	o.nick = "Host"
	Wire.offline = true
	o.create(0)
	var s := o.spots[1]
	s.who = "friend"; s.nick = "Maximilian_007"; s.cls = "spy"; s.items = Defs.default_items("spy"); s.way = "direct"; s.delay = 42
	await wait(0.2)
	await shot("touch_friends_room")
	main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(o.active(), "the back button does not leave a room")
	await button(main.room, "class")
	await button(main.menu, "class:heavy")
	await button(main.menu, "play")
	check(o.spots[0].cls == "heavy" and main.room.visible, "the class is chosen for the room")
	await button(main.room, "start")
	await wait(0.5)
	check(main.world != null and main.hud.net != null, "an online match starts")
	await shot("touch_online")
	await button(main.hud, "pause")
	await wait(0.1)
	await shot("touch_online_menu")
	await button(main.hud, "menu")
	check(not o.active(), "leave")


## All 36 builds: every button does what it says.
func _classes(only: PackedStringArray) -> void:
	for cls in Defs.CLASS_ORDER:
		if only.size() > 0 and only[0] != "--touch" and not only.has(cls): continue
		for a: String in Defs.CLASSES[cls].slots[0]:
			for g: String in Defs.CLASSES[cls].slots[1]:
				await _build(cls, [a, g] as Array[String])


func _build(cls: String, items: Array[String]) -> void:
	var foe: Hero = await _scene(cls, items)
	var me: Hero = main.me
	var name := "%s %s %s: " % [cls, items[0], items[1]]
	var near: bool = me.wpn.kind in ["melee", "flame", "pellets"]
	_put(foe, 0, me.pos + (Vector2(60, -30) if near else Vector2(170, -150)))
	me.hp = me.max_hp * 0.6
	var hp := foe.hp
	touch(1, Vector2(1440, 570), true)   # hold without dragging: the closest enemy
	await wait(1.6)
	if items[1] == "banner" and items[0] == "rocket" or cls == "sniper": await shot("touch_%s_%s" % [cls, items[0]])
	touch(1, Vector2(1440, 570), false)
	await wait(0.6)
	if items[0] == "sticky":
		check(not me.stickies.is_empty(), name + "places stickies")
	else:
		check(foe.hp < hp, name + "holding the stick hurts the closest enemy (%.0f)" % (hp - foe.hp))
	var ids: Array = pad().buttons.map(func(b: Dictionary) -> String: return b.id + "|" + b.info.label)
	for i in ids.size():
		me.metal = 200.0
		me.rage = 1.0
		me.uber = 1.0
		if cls == "medic":
			_put(main.world.heroes[1], 0, me.pos + Vector2(-90, 60))
			main.world.heroes[1].hp = 40.0
		hp = foe.hp
		await wait(0.1)
		var b: Dictionary = pad().buttons[i]
		await tap(b.at, 1)
		if b.id == "gloves":
			touch(0, Vector2(200, 560), true)
			slide(0, Vector2(110, 560))
		await wait(0.15)
		var ok := false
		match ids[i].get_slice("|", 0):
			"dash": ok = me.cd_ability > 2.0
			"bonk": ok = me.bonk_t > 0.0
			"milk", "airblast": ok = me.cd_alt > 0.3
			"jump", "jetpack": ok = me.air_t > 0.0
			"flare", "targe", "grenade", "jarate": ok = me.cd_ability > 0.5
			"spin": ok = me.spin > 0.0
			"sandwich": ok = me.eat_t > 0.0
			"gloves": ok = me.sprint and me.vel.length() > 250.0
			"sentry": ok = me.sentry != null
			"beam": ok = me.beam != null
			"knife": ok = me.cd_alt > 0.3 or me.stun_t > 0.0
			"inviswatch": ok = me.cloak_t > 0.0
			"deadringer": ok = me.ringer
			_:
				match ids[i].get_slice("|", 1):
					"Buff Banner": ok = me.buff_t > 5.0
					"Detonate": ok = me.stickies.is_empty()
					"Dispenser": ok = me.dispenser != null
					"Teleporter": ok = me.teleporter != null
					"Ubercharge": ok = me.uber_t > 1.0 or me.crit_t > 1.0
					"Disguise": ok = me.disguise_t > 0.0 or me.disguise != ""
		check(ok, name + "button %s" % ids[i])
		if b.id == "gloves": touch(0, Vector2(110, 560), false)
		if b.id in TouchPad.SWITCH and b.id != "beam":
			await tap(b.at, 1)
			await wait(0.1)
			check(not pad().switches.has(b.id), name + "a second tap switches %s off" % b.id)
		await wait(0.75)


func _shape(size: String) -> void:
	await shot("shape_%s_menu" % size)
	main.start_match("engineer", ["shotgun", "wrench"] as Array[String], 0, 5)
	main.me.pos = Vector2(1440, 3500)
	await wait(0.8)
	main.me.level = 3
	await wait(0.2)
	await shot("shape_%s_match" % size)
	main._pause(true)
	await wait(0.2)
	await shot("shape_%s_pause" % size)
	check(main.get_viewport().get_visible_rect().size.x >= 1280.0, "the screen is wide enough")


func _perf() -> void:
	await _measure("menu")
	main.start_match("soldier", ["rocket", "banner"] as Array[String], 0, 3)
	main.autopilot = Bot.new(main.me, main.world)
	for i in 1200:
		main.world.step(1.0 / 30.0, {main.me.id: main.autopilot.think(1.0 / 30.0)})
		main.world.events.clear()
	await wait(0.5)
	await _measure("match")


func _measure(what: String) -> void:
	var began := _cpu_secs()
	for i in 300: await process_frame
	print("%s: %.1f ms of processor time for one picture, %d draw calls" % [what, (_cpu_secs() - began) / 0.3,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])


## Processor time of this game until now. The time of a picture says nothing here: it always waits for the screen.
func _cpu_secs() -> float:
	var out: Array = []
	OS.execute("ps", ["-o", "time=", "-p", str(OS.get_process_id())], out)
	var t: PackedStringArray = String(out[0]).strip_edges().split(":")
	return float(t[0]) * 60.0 + float(t[1])
