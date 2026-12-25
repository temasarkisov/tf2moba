extends Node
## Joins everything: menu -> match -> result. Reads keyboard and mouse for the player.

var menu := Menu.new()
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
	add_child(sfx)
	add_child(ui)
	menu.sfx = sfx
	ui.add_child(menu)
	menu.play.connect(_on_menu_play)
	menu.back.connect(_close_class_menu)


func _on_menu_play(cls: String, items: Array[String], team: int) -> void:
	if menu.in_match:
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
	world = World.new()
	world.setup(roster, match_seed)
	me = world.heroes[0]
	view = GameView.new()
	add_child(view)
	view.setup(world, me, sfx)
	view.mouse_screen = get_viewport().get_visible_rect().size * Vector2(0.5, 0.3)
	hud = Hud.new()
	ui.add_child(hud)
	hud.setup(world, me, view)
	hud.action.connect(_on_hud)
	menu.visible = false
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
	world.dispose()
	world = null
	me = null


func _on_hud(id: String) -> void:
	if id.begins_with("pick:"):
		pick = int(id.get_slice(":", 1))
		hold_fire = true
		return
	match id:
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
	_pause(false)


func _pause(on: bool) -> void:
	paused = on
	hud.paused = on
	view.frozen = on


func _input(ev: InputEvent) -> void:
	if ev is InputEventMouse and view != null and is_instance_valid(view):
		view.mouse_screen = ev.position


func _unhandled_key_input(ev: InputEvent) -> void:
	if world == null or not ev.is_pressed() or ev.is_echo():
		return
	if ev.keycode == KEY_ESCAPE and world.winner < 0:
		if menu.visible: _close_class_menu()
		else: _pause(not paused)
	if ev.physical_keycode in [KEY_1, KEY_KP_1]: pick = 1
	elif ev.physical_keycode in [KEY_2, KEY_KP_2]: pick = 2


func _physics_process(dt: float) -> void:
	if world == null or paused:
		return
	var c := _read_input() if autopilot == null else autopilot.think(dt)
	world.step(dt, {me.id: c})
	view.consume(world.events)
	hud.consume(world.events)
	world.events.clear()


func _read_input() -> Cmd:
	var c := Cmd.new()
	c.aim = view.aim_world
	c.pick = pick
	pick = 0
	if menu.visible:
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
