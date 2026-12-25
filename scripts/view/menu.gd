class_name Menu
extends Control
## Choose class, loadout and team. Also used in a match to change class.

signal play(cls: String, items: Array[String], team: int)
signal back()
signal friends()

var cls := "soldier"
var loadouts := {}          # class -> chosen items, remembered while the game runs
var team := 0
var in_match := false       # true: opened from a running match
var in_room := false        # true: opened from the room with friends
var sfx: Sfx
var time := 0.0
var buttons: Array[Dictionary] = []
var mouse := Vector2.ZERO
var rig := Rig.new()        # the characters breathe
var sample := Hero.new()    # used to list the abilities of the chosen class


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	for c in Defs.CLASS_ORDER:
		loadouts[c] = Defs.default_items(c)


func _process(dt: float) -> void:
	time += dt
	rig.clock = time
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
		"friends": friends.emit()


func _hot(r: Rect2) -> bool:
	return r.has_point(mouse)


## A tile that can be clicked. The chosen one has a team-colored background and a bright line.
func _tile(r: Rect2, on: bool, id: String) -> void:
	var hot := _hot(r)
	if on:
		Art.panel(self, r, Art.TEAM_DARK[team].lerp(Art.PANEL, 0.25), Color(Art.CREAM, 0.55))
		draw_rect(Rect2(r.position.x, r.end.y - 4, r.size.x, 4), Art.TEAM_LIGHT[team])
	else:
		Art.panel(self, r, Color(1, 1, 1, 0.10 if hot else 0.045), Color(1, 1, 1, 0.28 if hot else 0.09))
	buttons.append({"r": r, "id": id})


func _draw() -> void:
	buttons.clear()
	var o := (size - Vector2(1600, 900)) * 0.5   # keeps the 1600 x 900 layout in the center
	draw_rect(Rect2(Vector2.ZERO, size), Color("1d1e20"))
	Art.glow(self, Vector2(o.x + 1010, o.y + 200), 900, 620, Color(Art.TEAM[team], 0.22))
	draw_rect(Rect2(0, 0, o.x + 620, size.y), Color(0, 0, 0, 0.26))
	draw_rect(Rect2(0, 0, size.x, 5), Art.TEAM[team])

	Art.text(self, o + Vector2(60, 66), "CHANGE CLASS" if in_match or in_room else "TF2 MOBA", 60, Art.CREAM, 0, 0, Art.BOLD)
	Art.text(self, o + Vector2(62, 110), "You change at your next respawn" if in_match else "For the next match with your friends" if in_room else "3 against 3. Two lanes. Limited ammo.", 21, Art.MUTED, 0, 0, Art.BODY)

	var rows := ["Offense", "Defense", "Support"]
	for i in 9:
		var id := Defs.CLASS_ORDER[i]
		if i % 3 == 0:
			Art.label(self, o + Vector2(61, 154 + (i / 3) * 204), rows[i / 3], 15, Art.MUTED)
		var r := Rect2(o + Vector2(60 + (i % 3) * 168, 168 + (i / 3) * 204), Vector2(160, 166))
		var on := id == cls
		_tile(r, on, "class:" + id)
		var at := r.position + Vector2(80, 76)
		Art.glow(self, at + Vector2(9, 12), 62, 56, Color(0, 0, 0, 0.6))
		Art.hero(self, at, -PI * 0.5, 1.4, {"cls": id, "items": loadouts[id], "team": team, "rig": rig})
		Art.label(self, r.position + Vector2(80, 144), Defs.CLASSES[id].name, 19, Art.CREAM if on or _hot(r) else Art.MUTED, 1)

	var tips := ["Robots walk down both lanes. Help yours break the towers, then the core.",
		"Fights and robots give XP. Choose an upgrade at levels 3, 6 and 9.",
		"Hold the supply points for ammo, health and XP.",
		"Clear camps for supplies. Bring the briefcase home to break towers faster."]
	for i in tips.size():
		Art.text(self, o + Vector2(62, 800 + i * 25), tips[i], 18, Art.MUTED, 0, 0, Art.BODY)
	_draw_detail(o)


func _draw_detail(o: Vector2) -> void:
	var d: Dictionary = Defs.CLASSES[cls]
	var items: Array[String] = []
	items.assign(loadouts[cls])
	sample.equip(cls, items)
	sample.max_hp = d.hp + sample.gear.get("hp", 0.0)
	var x := o.x + 690
	var hero_at := o + Vector2(792, 168)
	Art.glow(self, hero_at + Vector2(16, 24), 140, 128, Color(0, 0, 0, 0.7))
	Art.hero(self, hero_at, -PI * 0.5 + sin(time * 0.7) * 0.10, 2.3, {"cls": cls, "items": items, "team": team, "rig": rig})
	Art.text(self, Vector2(x + 235, o.y + 70), d.name.to_upper(), 58, Art.CREAM, 0, 0, Art.BOLD)
	Art.text(self, Vector2(x + 237, o.y + 114), d.role, 21, Art.MUTED, 0, 0, Art.BODY)
	_stat(Vector2(x + 237, o.y + 156), "Health", sample.max_hp / 325.0, str(int(sample.max_hp)))
	_stat(Vector2(x + 237, o.y + 184), "Speed", d.speed / 1.33, "%d%%" % roundi(d.speed * 100))
	_stat(Vector2(x + 237, o.y + 212), "Range", sample.wpn.range / 1500.0, "%d m" % roundi(sample.wpn.range / 40.0))

	for slot in 2:
		var y := o.y + 276 + slot * 166
		Art.label(self, Vector2(x, y + 8), "Main weapon" if slot == 0 else "Gear", 15, Art.MUTED)
		for k in d.slots[slot].size():
			var id: String = d.slots[slot][k]
			var it: Dictionary = Defs.ITEMS[id]
			var r := Rect2(x + k * 422, y + 26, 414, 112)
			_tile(r, items[slot] == id, "item:%d:%s" % [slot, id])
			Art.text(self, r.position + Vector2(20, 27), it.name, 25, Art.CREAM)
			draw_multiline_string(Art.BODY, r.position + Vector2(20, 60), it.desc, HORIZONTAL_ALIGNMENT_LEFT, 382, 17, 3, Art.MUTED.lightened(0.15))

	# keys
	var y := o.y + 622
	Art.label(self, Vector2(x, y), "Controls", 15, Art.MUTED)
	var keys: Array = [["WASD", "Move"], ["LMB", _fire_text()]]
	for a in sample.ability_info():
		if a.key != "":
			keys.append([a.key, a.label])
	var kx := x
	for k: Array in keys:
		var w := maxf(Art.text_width(k[0], 16) + 20, 34.0)
		var full := w + 10 + Art.text_width(k[1], 19) + 28
		if kx + full > x + 860:
			kx = x
			y += 38
		Art.panel(self, Rect2(kx, y + 20, w, 26), Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.3))
		Art.text(self, Vector2(kx + w * 0.5, y + 33), k[0], 16, Art.CREAM, 1)
		Art.text(self, Vector2(kx + w + 10, y + 33), k[1], 19, Art.CREAM.darkened(0.1), 0, 0, Art.BODY)
		kx += full

	# team and start
	var by := o.y + 780
	if not in_match and not in_room:
		var f := Rect2(x + 272, by - 64, 564, 52)
		Art.panel(self, f, Color(1, 1, 1, 0.14 if _hot(f) else 0.06), Color(1, 1, 1, 0.3 if _hot(f) else 0.14))
		Art.label(self, f.get_center(), "Play with friends", 22, Art.CREAM, 1)
		buttons.append({"r": f, "id": "friends"})
		for t in 2:
			var r := Rect2(x + t * 128, by, 120, 60)
			var on := team == t
			Art.panel(self, r, Art.TEAM[t] if on else Color(Art.TEAM_DARK[t], 0.9 if _hot(r) else 0.45), Color(Art.CREAM, 0.7) if on else Art.LINE)
			Art.text(self, r.get_center(), World.TEAM_NAMES[t], 26, Art.CREAM if on or _hot(r) else Art.MUTED, 1, 0, Art.BOLD)
			buttons.append({"r": r, "id": "team:%d" % t})
	else:
		var r := Rect2(x, by, 248, 60)
		Art.panel(self, r, Color(1, 1, 1, 0.14 if _hot(r) else 0.06), Color(1, 1, 1, 0.3 if _hot(r) else 0.14))
		Art.label(self, r.get_center(), "Back", 22, Art.CREAM, 1)
		buttons.append({"r": r, "id": "back"})
	var go := Rect2(x + 272, by, 564, 60)
	Art.panel(self, go, Art.GOLD.lightened(0.15) if _hot(go) else Art.GOLD, Color(0, 0, 0, 0), 0)
	Art.label(self, go.get_center(), "Use after respawn" if in_match else "Use this class" if in_room else "Play", 26, Art.INK, 1)
	buttons.append({"r": go, "id": "play"})


func _fire_text() -> String:
	match String(sample.wpn.kind):
		"melee": return "Swing"
		"bow": return "Hold, then release"
		"sticky": return "Place a sticky"
	return "Shoot"


func _stat(at: Vector2, title: String, part: float, value: String) -> void:
	Art.label(self, at, title, 15, Art.MUTED)
	draw_rect(Rect2(at.x + 78, at.y - 3, 320, 6), Color(1, 1, 1, 0.10))
	draw_rect(Rect2(at.x + 78, at.y - 3, 320 * clampf(part, 0.03, 1.0), 6), Art.TEAM_LIGHT[team])
	Art.text(self, Vector2(at.x + 414, at.y), value, 19, Art.CREAM)
