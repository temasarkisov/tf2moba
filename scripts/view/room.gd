class_name Room
extends Control
## Play with friends: make a room or join one with a code, see who is there, start the match.

signal action(id: String)      # start, class, back

var online: Online
var sfx: Sfx
var problem := ""
var buttons: Array[Dictionary] = []
var mouse := Vector2.ZERO
var time := 0.0
var name_box := LineEdit.new()
var code_box := LineEdit.new()
var _copied := ""              # the button that was just used to copy something
var _copied_t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	for box: LineEdit in [name_box, code_box]:
		add_child(box)
		box.size = Vector2(380, 54)
		box.add_theme_font_override("font", Art.BODY)
		box.add_theme_font_size_override("font_size", 24)
		box.add_theme_color_override("font_color", Art.CREAM)
		box.add_theme_color_override("font_placeholder_color", Color(Art.MUTED, 0.6))
		for look: String in ["normal", "focus"]:
			var s := StyleBoxFlat.new()
			s.bg_color = Color(0, 0, 0, 0.35)
			s.border_color = Color(1, 1, 1, 0.45 if look == "focus" else 0.16)
			s.set_border_width_all(1)
			s.set_corner_radius_all(2)
			s.content_margin_left = 16
			s.content_margin_right = 16
			box.add_theme_stylebox_override(look, s)
	name_box.max_length = 14
	name_box.placeholder_text = "Your name"
	name_box.text = load_name()
	name_box.text_changed.connect(func(_s: String) -> void: _save_name())
	code_box.max_length = 24
	code_box.placeholder_text = "ABCD-EFGH-JKMN"
	code_box.text_submitted.connect(func(_s: String) -> void: _press("join"))


func load_name() -> String:
	var f := ConfigFile.new()
	f.load("user://settings.cfg")
	return Pack.clean_nick(str(f.get_value("player", "name", "")))


func _save_name() -> void:
	online.nick = Pack.clean_nick(name_box.text)
	var f := ConfigFile.new()
	f.load("user://settings.cfg")
	f.set_value("player", "name", online.nick)
	f.save("user://settings.cfg")


func _process(dt: float) -> void:
	time += dt
	_copied_t -= dt
	var outside := online.role == ""
	name_box.visible = outside
	code_box.visible = outside
	if visible:
		var o := _corner()
		name_box.position = o + Vector2(60, 206)
		code_box.position = o + Vector2(544, 424)
		queue_redraw()


func _corner() -> Vector2:
	return (size - Vector2(1600, 900)) * 0.5   # keeps the 1600 x 900 layout in the center


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		mouse = ev.position
	if not (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT):
		return
	name_box.release_focus()
	code_box.release_focus()
	for b in buttons:
		if b.r.has_point(ev.position):
			sfx.play("click")
			_press(b.id)
			return


func _press(id: String) -> void:
	match id:
		"create":
			problem = ""
			online.nick = Pack.clean_nick(name_box.text)
			online.create(0)
		"join":
			var code := Wire.clean_code(code_box.text)
			if code == "":
				problem = "This is not a room code. It has 12 letters and numbers, for example ABCD-EFGH-JKMN."
				return
			problem = ""
			online.nick = Pack.clean_nick(name_box.text)
			online.join(code)
		"copy": copy("copy", Wire.show_code(online.code))
		"report": copy("report", online.report())
		"team": online.switch_team()
		"leave":
			online.leave()
			problem = ""
		_: action.emit(id)


func copy(id: String, text: String) -> void:
	DisplayServer.clipboard_set(text)
	_copied = id
	_copied_t = 2.0


func _button(r: Rect2, title: String, id: String, main := false) -> void:
	var hover := r.has_point(mouse)
	if main:
		Art.panel(self, r, Art.GOLD.lightened(0.15) if hover else Art.GOLD, Color(0, 0, 0, 0), 0)
	else:
		Art.panel(self, r, Color(1, 1, 1, 0.14 if hover else 0.06), Color(1, 1, 1, 0.3 if hover else 0.14))
	if _copied == id and _copied_t > 0.0:
		title = "Copied"
	Art.label(self, r.get_center(), title, 20, Art.INK if main else Art.CREAM, 1)
	buttons.append({"r": r, "id": id})


func _draw() -> void:
	buttons.clear()
	var o := _corner()
	var team := Online.team_of(online.mine) if online.mine >= 0 else 0
	draw_rect(Rect2(Vector2.ZERO, size), Color("1d1e20"))
	Art.glow(self, o + Vector2(1010, 200), 900, 620, Color(Art.TEAM[team], 0.18))
	draw_rect(Rect2(0, 0, size.x, 5), Art.TEAM[team])
	Art.text(self, o + Vector2(60, 66), "PLAY WITH FRIENDS", 60, Art.CREAM, 0, 0, Art.BOLD)
	Art.text(self, o + Vector2(62, 110), "Up to 6 people in one match, together or against each other. Bots play the other heroes.", 21, Art.MUTED, 0, 0, Art.BODY)
	if online.role == "":
		_draw_door(o)
	else:
		_draw_room(o)


func _draw_door(o: Vector2) -> void:
	Art.label(self, o + Vector2(61, 184), "Name", 15, Art.MUTED)
	for i in 2:
		var r := Rect2(o + Vector2(60 + i * 456, 300), Vector2(436, 270))
		Art.panel(self, r, Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.09))
		var at := r.position + Vector2(28, 40)
		Art.text(self, at, ["Make a room", "Join a friend"][i], 32, Art.CREAM, 0, 0, Art.BOLD)
		Art.text(self, at + Vector2(0, 40), ["You get a code. Send it to your friends.", "Ask your friend for the code of the room."][i], 19, Art.MUTED, 0, 0, Art.BODY)
		_button(Rect2(r.position + Vector2(28, 192), Vector2(380, 54)), ["Make a room", "Join"][i], ["create", "join"][i], i == 0 or code_box.text != "")
	if problem != "":
		draw_multiline_string(Art.BODY, o + Vector2(60, 618), problem, HORIZONTAL_ALIGNMENT_LEFT, 900, 21, 3, Art.DANGER.lightened(0.25))
	var tips := ["Everybody needs this game in the same version. You do not need an account.",
		"The computers talk to each other directly when they can. Then your friends' computers know your internet address (IP)."]
	for i in tips.size():
		Art.text(self, o + Vector2(62, 716 + i * 28), tips[i], 18, Art.MUTED, 0, 0, Art.BODY)
	_button(Rect2(o + Vector2(60, 780), Vector2(248, 60)), "Back", "back")


func _draw_room(o: Vector2) -> void:
	var host := online.role == "host"
	# code
	var box := Rect2(o + Vector2(60, 150), Vector2(1480, 92))
	Art.panel(self, box, Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.09))
	Art.label(self, box.position + Vector2(28, 46), "Room code", 15, Art.MUTED)
	Art.text(self, box.position + Vector2(150, 47), Wire.show_code(online.code), 46, Art.CREAM, 0, 0, Art.BOLD)
	_button(Rect2(box.position + Vector2(1220, 20), Vector2(232, 52)), "Copy code", "copy", host and online.spots.all(func(s: Online.Spot) -> bool: return s.link == null))
	# the two teams
	for t in 2:
		var x := o.x + 60 + t * 750
		Art.label(self, Vector2(x + 1, o.y + 282), World.TEAM_NAMES[t], 18, Art.TEAM_LIGHT[t])
		for i in 3:
			_draw_spot(Rect2(x, o.y + 300 + i * 112, 730, 102), t * 3 + i, t)
	# what happens now
	var y := o.y + 676
	var bad := not online.wire.ready or online.in_trouble()
	draw_circle(Vector2(o.x + 68, y), 5, Art.GOLD if bad else Color("8aa86a"))
	Art.text(self, Vector2(o.x + 86, y), online.status(), 21, Art.CREAM, 0, 0, Art.BODY)
	var by := o.y + 780
	_button(Rect2(o.x + 60, by, 200, 60), "Leave", "leave")
	_button(Rect2(o.x + 272, by, 250, 60), "Copy report", "report")
	if online.mine >= 0:
		_button(Rect2(o.x + 534, by, 220, 60), "Switch team", "team")
		_button(Rect2(o.x + 766, by, 220, 60), "Change class", "class")
	if host:
		_button(Rect2(o.x + 998, by, 542, 60), "Start the match", "start", true)
	elif online.mine >= 0:
		Art.label(self, Vector2(o.x + 1269, by + 30), "Waiting for the host", 20, Art.MUTED, 1)


func _draw_spot(r: Rect2, i: int, t: int) -> void:
	var s := online.spots[i]
	var here := s.who != ""
	var me := i == online.mine
	Art.panel(self, r, Color(Art.TEAM_DARK[t], 0.75) if me else Color(1, 1, 1, 0.06 if here else 0.025), Color(Art.CREAM, 0.5) if me else Color(1, 1, 1, 0.09))
	draw_rect(Rect2(r.position, Vector2(4, r.size.y)), Color(Art.TEAM[t], 1.0 if here else 0.4))
	var mid := r.position.y + r.size.y * 0.5
	if not here:
		Art.text(self, Vector2(r.position.x + 112, mid), "Bot", 24, Color(Art.MUTED, 0.7))
		return
	if s.cls != "":
		Art.hero(self, Vector2(r.position.x + 58, mid + 4), -PI * 0.5 + sin(time * 0.7 + i) * 0.1, 1.05, {"cls": s.cls, "items": s.items, "team": t})
		Art.text(self, Vector2(r.position.x + 112, mid + 17), "%s:  %s, %s" % [Defs.CLASSES[s.cls].name, Defs.ITEMS[s.items[0]].name, Defs.ITEMS[s.items[1]].name], 18, Art.MUTED, 0, 0, Art.BODY)
	Art.text(self, Vector2(r.position.x + 112, mid - 14), s.nick + ("  (you)" if me else ""), 28, Art.CREAM)
	if s.way != "":
		Art.text(self, Vector2(r.end.x - 20, mid - 14), "%d ms" % s.delay, 22, Art.CREAM if s.delay < 120 else Art.GOLD, 2)
		Art.text(self, Vector2(r.end.x - 20, mid + 15), s.way if s.way in ["direct", "own server"] else "helper server", 16, Art.MUTED, 2, 0, Art.BODY)
