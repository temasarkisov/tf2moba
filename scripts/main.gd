extends Node
## Joins everything: menu -> match -> result. Reads keyboard and mouse for the player.
## With friends: menu -> room -> match -> result -> room. See scripts/net/online.gd.

var touch := Touch.on()      # the phone version, see scripts/view/touch.gd
var menu: Menu = TouchMenu.new() if touch else Menu.new()
var room: Room = TouchRoom.new() if touch else Room.new()
var online := Online.new()
var sfx := Sfx.new()
var ui := CanvasLayer.new()
var world: World
var view: GameView
var hud: Hud
var me: Hero
var paused := false
var pick := 0                # upgrade that the player chose (1 or 2), sent with the next step
var hold_fire := false       # after a click on a card: no shot until the button is up
var autopilot: Bot = null    # tests/capture.gd lets a bot play for the human


func _ready() -> void:
	if touch:
		Touch.prepare(get_tree())
	add_child(sfx)
	add_child(ui)
	menu.sfx = sfx
	ui.add_child(menu)
	room.sfx = sfx
	room.online = online
	room.visible = false
	ui.add_child(room)
	menu.play.connect(_on_menu_play)
	menu.back.connect(_close_class_menu)
	menu.friends.connect(func() -> void:
		menu.visible = false
		room.visible = true
		_keep_class())
	room.action.connect(_on_room)
	online.started.connect(_on_online_start)
	online.stopped.connect(_to_room)
	online.ended.connect(func(why: String) -> void:
		room.problem = why
		_to_room())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		online.leave()   # the friends see at once that we are gone
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()
	elif what == NOTIFICATION_APPLICATION_PAUSED and world != null and world.winner < 0:   # another app is open now
		_pause(true)


## The back button of a phone.
func _go_back() -> void:
	if menu.visible and (menu.in_match or menu.in_room):
		_close_class_menu()
	elif world != null:
		if world.winner < 0: _pause(not paused)
	elif room.visible:
		if not online.active(): _on_room("back")   # in a room only the button "Leave" leaves
	else:
		get_tree().quit()


func _on_menu_play(cls: String, items: Array[String], team: int) -> void:
	if online.active():
		online.pick(cls, items)
		_close_class_menu()
	elif menu.in_match:
		me.next_cls = cls
		me.next_items = items
		_close_class_menu()
	else:
		start_match(cls, items, team)


func start_match(cls: String, items: Array[String], team: int, match_seed := 0) -> void:
	end_match()
	var rng := RandomNumberGenerator.new()
	if match_seed == 0: rng.randomize()
	else: rng.seed = match_seed
	var roster: Array[Dictionary] = [{"team": team, "cls": cls, "items": items, "human": true}]
	for t in 2:
		var pool := Defs.CLASS_ORDER.duplicate()
		if t == team:
			pool.erase(cls)
		for n in (2 if t == team else 3):
			var c: String = pool.pop_at(rng.randi() % pool.size())
			roster.append({"team": t, "cls": c, "items": Defs.random_items(c, rng)})
	var w := World.new()
	w.setup(roster, match_seed)
	_show_match(w, w.heroes[0])


func _show_match(w: World, player: Hero) -> void:
	world = w
	me = player
	view = GameView.new()
	add_child(view)
	if touch: view.zoom = Touch.ZOOM
	view.setup(world, me, sfx)
	view.mouse_screen = get_viewport().get_visible_rect().size * Vector2(0.5, 0.3)
	hud = TouchHud.new(menu) if touch else Hud.new()
	hud.net = online if online.active() else null
	ui.add_child(hud)
	hud.setup(world, me, view)
	hud.action.connect(_on_hud)
	menu.visible = false
	room.visible = false
	pick = 0
	_pause(false)


func end_match() -> void:
	autopilot = null
	if world == null:
		return
	for n: CanvasItem in [view, hud]:   # hidden first: nothing may draw a match that is gone
		n.hide()
		n.set_process(false)
		n.queue_free()
	if hud.net == null:   # online.gd cleans up its own matches
		world.dispose()
	world = null
	me = null


# --- with friends -----------------------------------------------------------

func _keep_class() -> void:
	online.cls = menu.cls
	online.items.assign(menu.loadouts[menu.cls])


func _on_room(id: String) -> void:
	match id:
		"start": online.start()
		"back":
			room.visible = false
			menu.visible = true
		"class":
			menu.in_room = true
			menu.team = Online.team_of(online.mine)
			menu.visible = true
			menu.move_to_front()


func _on_online_start() -> void:
	end_match()
	_close_class_menu()
	_show_match(online.world, online.me)


## The match with friends is over, or the room is gone.
func _to_room() -> void:
	end_match()
	menu.visible = false
	menu.in_match = false
	menu.in_room = false
	room.visible = true


func _on_hud(id: String) -> void:
	if id.begins_with("pick:"):
		pick = int(id.get_slice(":", 1))
		hold_fire = true
		return
	if online.active():
		match id:
			"again":
				end_match()
				online.start()
				return
			"room":
				online.stop()
				return
			"code":
				room.copy("code", Wire.show_code(online.code))
				hud.show_banner("The code is copied. Send it to a friend.", Art.CREAM)
				_pause(false)
				return
			"menu":
				online.leave()
				_to_room()
				return
	match id:
		"pause": _pause(true)
		"resume": _pause(false)
		"mute": sfx.muted = not sfx.muted
		"class":
			menu.in_match = true
			menu.cls = me.cls if me.next_cls == "" else me.next_cls
			menu.visible = true
			menu.move_to_front()
		"again":
			var items: Array[String] = me.items.duplicate()
			start_match(me.cls, items, me.team)
		"menu":
			end_match()
			menu.in_match = false
			menu.visible = true


func _close_class_menu() -> void:
	menu.visible = false
	menu.in_match = false
	menu.in_room = false
	if world != null:
		_pause(false)


func _pause(on: bool) -> void:
	paused = on
	hud.paused = on
	view.frozen = on and not online.active()   # nobody can stop a match with friends


func _input(ev: InputEvent) -> void:
	if not touch and ev is InputEventMouse and view != null and is_instance_valid(view):
		view.mouse_screen = ev.position


func _unhandled_key_input(ev: InputEvent) -> void:
	if not ev.is_pressed() or ev.is_echo():
		return
	if world == null:
		if ev.keycode == KEY_ESCAPE and menu.in_room:
			_close_class_menu()
		return
	if ev.keycode == KEY_ESCAPE and world.winner < 0:
		if menu.visible: _close_class_menu()
		else: _pause(not paused)
	if ev.physical_keycode in [KEY_1, KEY_KP_1]: pick = 1
	elif ev.physical_keycode in [KEY_2, KEY_KP_2]: pick = 2


func _process(_dt: float) -> void:
	online.tick()


func _physics_process(dt: float) -> void:
	online.tick()
	if world == null or (paused and not online.active()):
		return
	var c := _read_input()
	if autopilot != null:
		c = autopilot.think(dt) if me.alive else Cmd.new()
	if online.active():
		online.step(c)
	else:
		world.step(dt, {me.id: c})
	view.consume(world.events)
	hud.consume(world.events)
	world.events.clear()


func _read_input() -> Cmd:
	var c := Cmd.new()
	c.aim = view.aim_world
	c.pick = pick
	pick = 0
	if menu.visible or paused:
		return c
	if touch:
		(hud as TouchHud).pad.fill(c, 1.0 / 60.0)
		return c
	var v := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))
			- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))
			- float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	c.move = v if me.team == 0 else -v   # BLU sees the map turned around
	var down := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	hold_fire = hold_fire and down
	c.fire = down and not hold_fire and not hud.on_card()
	c.alt = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	c.ability = Input.is_physical_key_pressed(KEY_SPACE)
	c.special = Input.is_physical_key_pressed(KEY_E)
	return c
