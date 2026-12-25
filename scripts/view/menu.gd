class_name Menu
extends Control
## Choose class, loadout and team. Also used in a match to change class.

signal play(cls: String, items: Array[String], team: int)
signal back()

var cls := "soldier"
var loadouts := {}          # class -> chosen items, remembered while the game runs
var team := 0
var in_match := false       # true: opened from a running match
var sfx: Sfx
var time := 0.0
var buttons: Array[Dictionary] = []
var mouse := Vector2.ZERO
var sample := Hero.new()    # used to list the abilities of the chosen class


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	for c in Defs.CLASS_ORDER:
		loadouts[c] = Defs.default_items(c)


func _process(dt: float) -> void:
	time += dt
	if visible:
		queue_redraw()


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		mouse = ev.position
	if not (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT):
		return
	for b in buttons:
		if b.r.has_point(ev.position):
			sfx.play("click")
			_press(b.id)
			return


func _press(id: String) -> void:
	var parts := id.split(":")
	match parts[0]:
		"class": cls = parts[1]
		"item": loadouts[cls][int(parts[1])] = parts[2]
		"team": team = int(parts[1])
		"play":
			var items: Array[String] = []
			items.assign(loadouts[cls])
			play.emit(cls, items, team)
		"back": back.emit()


func _hot(r: Rect2) -> bool:
	return r.has_point(mouse)


func _draw() -> void:
	buttons.clear()
	var o := (size - Vector2(1600, 900)) * 0.5   # keeps the 1600 x 900 layout in the center
	draw_rect(Rect2(Vector2.ZERO, size), Color("2b211d"))
	draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(size.x * 0.46, 0), Vector2(size.x * 0.34, size.y), Vector2(0, size.y)]), Art.TEAM_DARK[team].darkened(0.15))
	draw_line(Vector2(size.x * 0.46, 0), Vector2(size.x * 0.34, size.y), Art.GOLD, 6.0)

	Art.text(self, o + Vector2(60, 66), "Change class" if in_match else "TF2 MOBA", 64, Art.CREAM, 0, 10)
	Art.text(self, o + Vector2(62, 116), "You change at your next respawn" if in_match else "3 against 3.  Two lanes.  Count your bullets.", 23, Art.GOLD, 0, 6)

	for i in 9:
		var id := Defs.CLASS_ORDER[i]
		var r := Rect2(o + Vector2(60 + (i % 3) * 170, 158 + (i / 3) * 190), Vector2(158, 178))
		var on := id == cls
		var hot := _hot(r)
		Art.panel(self, r, Art.TEAM[team] if on else (Color("5d4a41") if hot else Color("463730")), Art.GOLD if on else Art.INK, 5 if on else 4, 10)
		Art.hero(self, r.position + Vector2(76, 96), -PI * 0.5 + sin(time * 1.4 + i) * 0.1, 1.2, {"cls": id, "items": loadouts[id], "team": team})
		Art.text(self, r.position + Vector2(79, 156), Defs.CLASSES[id].name, 24, Art.CREAM, 1, 6)
		buttons.append({"r": r, "id": "class:" + id})

	var tips := ["Robots walk down both lanes. Help yours break the towers.", "Lose both towers in one lane and your core is open.",
		"Bullets run out. Walk home to get more.", "Kill the boss in the middle: giant robots join you."]
	for i in tips.size():
		Art.text(self, o + Vector2(62, 756 + i * 31), tips[i], 18, Color(Art.CREAM, 0.9))
	_draw_detail(o)


func _draw_detail(o: Vector2) -> void:
	var d: Dictionary = Defs.CLASSES[cls]
	var items: Array[String] = []
	items.assign(loadouts[cls])
	sample.equip(cls, items)
	sample.max_hp = d.hp + sample.gear.get("hp", 0.0)
	var x := o.x + 690
	var hero_at := o + Vector2(800, 172)
	draw_circle(hero_at + Vector2(0, 4), 80, Color(0, 0, 0, 0.25))
	Art.hero(self, hero_at, -PI * 0.5 + sin(time * 0.9) * 0.16, 2.1, {"cls": cls, "items": items, "team": team, "walk": time * 3.0})
	Art.text(self, Vector2(x + 235, o.y + 78), d.name, 54, Art.CREAM, 0, 10)
	Art.text(self, Vector2(x + 237, o.y + 124), d.role, 20, Art.CREAM)
	_stat(Vector2(x + 237, o.y + 162), "Health", sample.max_hp / 325.0, str(int(sample.max_hp)))
	_stat(Vector2(x + 237, o.y + 192), "Speed", d.speed / 1.33, "%d%%" % roundi(d.speed * 100))
	_stat(Vector2(x + 237, o.y + 222), "Range", sample.wpn.range / 1500.0, "%d m" % roundi(sample.wpn.range / 40.0))

	for slot in 2:
		var y := o.y + 268 + slot * 170
		Art.text(self, Vector2(x, y + 8), "Main weapon" if slot == 0 else "Gear", 21, Art.GOLD)
		for k in d.slots[slot].size():
			var id: String = d.slots[slot][k]
			var it: Dictionary = Defs.ITEMS[id]
			var r := Rect2(x + k * 425, y + 28, 410, 118)
			var on := items[slot] == id
			Art.panel(self, r, Art.TEAM_DARK[team] if on else (Color("54433b") if _hot(r) else Color("3f322c")), Art.GOLD if on else Art.INK, 5 if on else 4, 10)
			Art.text(self, r.position + Vector2(20, 28), it.name, 25, Art.CREAM)
			draw_multiline_string(Art.font(), r.position + Vector2(20, 62), it.desc, HORIZONTAL_ALIGNMENT_LEFT, 372, 18, 3, Color(Art.CREAM, 0.85))
			buttons.append({"r": r, "id": "item:%d:%s" % [slot, id]})

	# keys
	var y := o.y + 628
	Art.text(self, Vector2(x, y), "Controls", 21, Art.GOLD)
	var keys: Array = [["WASD", "Move"], ["LMB", _fire_text()]]
	for a in sample.ability_info():
		if a.key != "":
			keys.append([a.key, a.label])
	var kx := x
	for k: Array in keys:
		var w := maxf(Art.text_width(k[0], 17) + 24, 54.0)
		var full := w + 10 + Art.text_width(k[1], 18) + 26
		if kx + full > x + 850:
			kx = x
			y += 42
		Art.panel(self, Rect2(kx, y + 22, w, 32), Art.CREAM, Art.INK, 3, 6)
		Art.text(self, Vector2(kx + w * 0.5, y + 38), k[0], 17, Art.INK, 1)
		Art.text(self, Vector2(kx + w + 10, y + 38), k[1], 18, Art.CREAM)
		kx += full

	# team and start
	var by := o.y + 792
	if not in_match:
		for t in 2:
			var r := Rect2(x + t * 128, by, 118, 66)
			Art.panel(self, r, Art.TEAM[t] if team == t or _hot(r) else Art.TEAM_DARK[t].darkened(0.3), Art.GOLD if team == t else Art.INK, 5 if team == t else 4, 10)
			Art.text(self, r.get_center(), World.TEAM_NAMES[t], 28, Art.CREAM, 1)
			buttons.append({"r": r, "id": "team:%d" % t})
	else:
		var r := Rect2(x, by, 246, 66)
		Art.panel(self, r, Art.CREAM if _hot(r) else Art.CREAM.darkened(0.12), Art.INK, 4, 10)
		Art.text(self, r.get_center(), "Back", 28, Art.INK, 1)
		buttons.append({"r": r, "id": "back"})
	var go := Rect2(x + 285, by, 550, 66)
	Art.panel(self, go, Art.GOLD.lightened(0.25) if _hot(go) else Art.GOLD, Art.INK, 5, 10)
	Art.text(self, go.get_center(), "Use after respawn" if in_match else "Play", 34, Art.INK, 1)
	buttons.append({"r": go, "id": "play"})


func _fire_text() -> String:
	match String(sample.wpn.kind):
		"melee": return "Swing"
		"bow": return "Hold, then release"
		"sticky": return "Place a sticky"
	return "Shoot"


func _stat(at: Vector2, label: String, part: float, value: String) -> void:
	Art.text(self, at, label, 18, Color(Art.CREAM, 0.8))
	draw_rect(Rect2(at.x + 78, at.y - 7, 320, 14), Art.INK)
	draw_rect(Rect2(at.x + 80, at.y - 5, 316 * clampf(part, 0.03, 1.0), 10), Art.GOLD)
	Art.text(self, Vector2(at.x + 412, at.y), value, 18, Art.CREAM)
