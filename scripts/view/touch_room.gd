class_name TouchRoom
extends Room
## "Play with friends" for a phone. The text fields are high on the screen, because the keyboard covers the lower part.

const W := 1280.0
const H := 720.0

var keys_high := 0.0    # height of the keyboard on the screen, in our units
var _up := 0.0          # the screen moves up by this much, so the text field stays above the keyboard


func _ready() -> void:
	super()
	name_box.size = Vector2(420, 60)
	code_box.size = Vector2(360, 64)
	for box: LineEdit in [name_box, code_box]:
		box.add_theme_font_size_override("font_size", 28)


func _process(dt: float) -> void:
	super(dt)
	mouse = Vector2(-9999, -9999)   # a finger does not hover
	if OS.has_feature("mobile"):
		keys_high = DisplayServer.virtual_keyboard_get_height() * size.y / maxf(1.0, DisplayServer.window_get_size().y)
	var want := 0.0
	var o := _corner() + Vector2(0, _up)
	for box: LineEdit in [name_box, code_box]:
		box.position = o + (Vector2(130, 88) if box == name_box else Vector2(676, 228))
		if box.visible and box.has_focus() and keys_high > 0.0:
			want = maxf(0.0, box.position.y + box.size.y + 14.0 - (size.y - keys_high))
	_up = move_toward(_up, want, dt * 1200.0)
	name_box.position.y -= _up
	code_box.position.y -= _up


func _corner() -> Vector2:
	return (size - Vector2(W, H)) * 0.5 - Vector2(0, _up)


func _press(id: String) -> void:
	if id == "paste":
		var code := Wire.clean_code(DisplayServer.clipboard_get())
		if code == "":
			problem = "There is no room code to paste. Copy the code from your friend's message first."
		else:
			problem = ""
			code_box.text = Wire.show_code(code)
		return
	super(id)


func _button(r: Rect2, title: String, id: String, main := false) -> void:
	super(r, "", id, main)
	if _copied == id and _copied_t > 0.0:
		return   # the desktop button already writes "Copied"
	Art.label(self, r.get_center(), title, 23, Art.INK if main else Art.CREAM, 1)


func _draw() -> void:
	buttons.clear()
	var o := _corner()
	var team := Online.team_of(online.mine) if online.mine >= 0 else 0
	draw_rect(Rect2(Vector2.ZERO, size), Color("1d1e20"))
	Art.glow(self, o + Vector2(860, 160), 760, 520, Color(Art.TEAM[team], 0.18))
	draw_rect(Rect2(0, 0, size.x, 5), Art.TEAM[team])
	Art.text(self, o + Vector2(40, 44), "PLAY WITH FRIENDS", 48, Art.CREAM, 0, 0, Art.BOLD)
	if online.role == "":
		_draw_door(o)
	else:
		_draw_room(o)


func _draw_door(o: Vector2) -> void:
	Art.text(self, o + Vector2(1240, 48), "Phones and computers play together", 22, Art.MUTED, 2, 0, Art.BODY)
	Art.label(self, o + Vector2(41, 118), "Name", 19, Art.MUTED)
	for i in 2:
		var r := Rect2(o + Vector2(40 + i * 608, 172), Vector2(592, 234))
		Art.panel(self, r, Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.09))
		Art.text(self, r.position + Vector2(28, 30), ["Make a room", "Join a friend"][i], 32, Art.CREAM, 0, 0, Art.BOLD)
	Art.text(self, o + Vector2(68, 244), "You get a code. Send it to your friends.", 22, Art.MUTED, 0, 0, Art.BODY)
	draw_multiline_string(Art.BODY, o + Vector2(68, 280), "The match runs on this phone. Do not open other apps: the match stops for everybody then.",
		HORIZONTAL_ALIGNMENT_LEFT, 536, 20, 2, Art.MUTED)
	_button(Rect2(o + Vector2(68, 316), Vector2(536, 72)), "Make a room", "create", true)
	_button(Rect2(o + Vector2(1048, 228), Vector2(164, 64)), "Paste", "paste")
	_button(Rect2(o + Vector2(676, 316), Vector2(536, 72)), "Join", "join", code_box.text != "")
	if problem != "":
		draw_multiline_string(Art.BODY, o + Vector2(40, 448), problem, HORIZONTAL_ALIGNMENT_LEFT, 1200, 23, 2, Art.DANGER.lightened(0.25))
	var tips := ["Everybody needs this game in the same version. You do not need an account.",
		"The devices talk to each other directly when they can. Then your friends' devices know your internet address (IP)."]
	for i in tips.size():
		Art.text(self, o + Vector2(40, 536 + i * 28), tips[i], 20, Art.MUTED, 0, 0, Art.BODY)
	_button(Rect2(o + Vector2(40, 612), Vector2(260, 76)), "Back", "back")


func _draw_room(o: Vector2) -> void:
	var host := online.role == "host"
	var box := Rect2(o + Vector2(40, 82), Vector2(1200, 84))
	Art.panel(self, box, Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.09))
	Art.label(self, box.position + Vector2(24, 42), "Room code", 18, Art.MUTED)
	Art.text(self, box.position + Vector2(150, 43), Wire.show_code(online.code), 46, Art.CREAM, 0, 0, Art.BOLD)
	_button(Rect2(box.position + Vector2(940, 8), Vector2(252, 68)), "Copy code", "copy", host and online.spots.all(func(s: Online.Spot) -> bool: return s.link == null))
	for t in 2:
		var x := o.x + 40 + t * 608
		Art.label(self, Vector2(x + 1, o.y + 190), World.TEAM_NAMES[t], 20, Art.TEAM_LIGHT[t])
		for i in 3:
			_draw_spot(Rect2(x, o.y + 208 + i * 104, 592, 96), t * 3 + i, t)
	var bad := not online.wire.ready or online.in_trouble()
	draw_circle(o + Vector2(48, 548), 5, Art.GOLD if bad else Color("8aa86a"))
	draw_multiline_string(Art.BODY, o + Vector2(64, 555), online.status().replace("Your computer", "Your phone"), HORIZONTAL_ALIGNMENT_LEFT, 1176, 22, 2, Art.CREAM)
	var y := o.y + 612
	_button(Rect2(o.x + 40, y, 150, 76), "Leave", "leave")
	_button(Rect2(o.x + 200, y, 190, 76), "Copy report", "report")
	if online.mine >= 0:
		_button(Rect2(o.x + 400, y, 190, 76), "Switch team", "team")
		_button(Rect2(o.x + 600, y, 210, 76), "Change class", "class")
	if host:
		_button(Rect2(o.x + 820, y, 420, 76), "Start the match", "start", true)
	elif online.mine >= 0:
		Art.label(self, Vector2(o.x + 1030, y + 38), "Waiting for the host", 22, Art.MUTED, 1)
