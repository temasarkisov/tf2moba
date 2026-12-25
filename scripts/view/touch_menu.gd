class_name TouchMenu
extends Menu
## The class menu for a phone: the same choices, bigger letters and buttons.

const W := 1280.0
const H := 720.0


func _process(dt: float) -> void:
	super(dt)
	mouse = Vector2(-9999, -9999)   # a finger does not hover


func _draw() -> void:
	buttons.clear()
	var o := (size - Vector2(W, H)) * 0.5
	draw_rect(Rect2(Vector2.ZERO, size), Color("1d1e20"))
	Art.glow(self, Vector2(o.x + 860, o.y + 160), 760, 520, Color(Art.TEAM[team], 0.22))
	draw_rect(Rect2(0, 0, o.x + 526, size.y), Color(0, 0, 0, 0.26))
	draw_rect(Rect2(0, 0, size.x, 5), Art.TEAM[team])
	Art.text(self, o + Vector2(40, 46), "CHANGE CLASS" if in_match or in_room else "TF2 MOBA", 48, Art.CREAM, 0, 0, Art.BOLD)
	if in_match:
		Art.text(self, o + Vector2(506, 50), "at your next respawn", 21, Art.MUTED, 2, 0, Art.BODY)
	for i in 9:
		var id := Defs.CLASS_ORDER[i]
		var r := Rect2(o + Vector2(40 + (i % 3) * 158, 84 + (i / 3) * 204), Vector2(150, 196))
		var on := id == cls
		_tile(r, on, "class:" + id)
		var at := r.position + Vector2(75, 88)
		Art.glow(self, at + Vector2(9, 12), 62, 56, Color(0, 0, 0, 0.6))
		Art.hero(self, at, -PI * 0.5, 1.4, {"cls": id, "items": loadouts[id], "team": team, "rig": rig})
		Art.label(self, r.position + Vector2(75, 170), Defs.CLASSES[id].name, 22, Art.CREAM if on else Art.MUTED, 1)
	_draw_detail(o)


func _draw_detail(o: Vector2) -> void:
	var d: Dictionary = Defs.CLASSES[cls]
	var items: Array[String] = []
	items.assign(loadouts[cls])
	sample.equip(cls, items)
	sample.max_hp = d.hp + sample.gear.get("hp", 0.0)
	var x := o.x + 552
	Art.glow(self, Vector2(x + 76, o.y + 92), 104, 96, Color(0, 0, 0, 0.7))
	Art.hero(self, Vector2(x + 64, o.y + 78), -PI * 0.5 + sin(time * 0.7) * 0.10, 1.7, {"cls": cls, "items": items, "team": team, "rig": rig})
	Art.text(self, Vector2(x + 150, o.y + 40), d.name.to_upper(), 46, Art.CREAM, 0, 0, Art.BOLD)
	Art.text(self, Vector2(x + 151, o.y + 78), d.role, 22, Art.MUTED, 0, 0, Art.BODY)
	var stats := [["Health", str(int(sample.max_hp))], ["Speed", "%d%%" % roundi(d.speed * 100)], ["Range", "%d m" % roundi(sample.wpn.range / 40.0)]]
	for i in 3:
		Art.label(self, Vector2(x + 151 + i * 172, o.y + 112), stats[i][0], 17, Art.MUTED)
		Art.text(self, Vector2(x + 215 + i * 172, o.y + 112), stats[i][1], 24, Art.CREAM)

	for slot in 2:
		var y := o.y + 148 + slot * 160
		Art.label(self, Vector2(x, y + 8), "Main weapon" if slot == 0 else "Gear", 17, Art.MUTED)
		for k in d.slots[slot].size():
			var id: String = d.slots[slot][k]
			var it: Dictionary = Defs.ITEMS[id]
			var r := Rect2(x + k * 348, y + 24, 340, 116)
			_tile(r, items[slot] == id, "item:%d:%s" % [slot, id])
			Art.text(self, r.position + Vector2(18, 26), it.name, 26, Art.CREAM)
			draw_multiline_string(Art.BODY, r.position + Vector2(18, 60), _for_touch(id, it.desc), HORIZONTAL_ALIGNMENT_LEFT, 306, 20, 2, Art.MUTED.lightened(0.15))

	Art.label(self, Vector2(x, o.y + 482), "Buttons", 17, Art.MUTED)
	var names: Array[String] = []
	for a in sample.ability_info():
		if a.key != "" and a.label != "Scope":
			names.append(a.label)
	Art.text(self, Vector2(x + 84, o.y + 482), "   ".join(names), 23, Art.CREAM.darkened(0.08))

	var y := o.y + 512
	if not in_match and not in_room:
		var f := Rect2(x, y, 688, 76)
		Art.panel(self, f, Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.18))
		Art.label(self, f.get_center(), "Play with friends", 25, Art.CREAM, 1)
		buttons.append({"r": f, "id": "friends"})
		for t in 2:
			var r := Rect2(x + t * 124, y + 88, 116, 84)
			var on := team == t
			Art.panel(self, r, Art.TEAM[t] if on else Color(Art.TEAM_DARK[t], 0.45), Color(Art.CREAM, 0.7) if on else Art.LINE)
			Art.text(self, r.get_center(), World.TEAM_NAMES[t], 30, Art.CREAM if on else Art.MUTED, 1, 0, Art.BOLD)
			buttons.append({"r": r, "id": "team:%d" % t})
	else:
		var r := Rect2(x, y + 88, 240, 84)
		Art.panel(self, r, Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.18))
		Art.label(self, r.get_center(), "Back", 25, Art.CREAM, 1)
		buttons.append({"r": r, "id": "back"})
	var go := Rect2(x + 252, y + 88, 436, 84)
	Art.panel(self, go, Art.GOLD, Color(0, 0, 0, 0), 0)
	Art.label(self, go.get_center(), "Use after respawn" if in_match else "Use this class" if in_room else "Play", 30, Art.INK, 1)
	buttons.append({"r": go, "id": "play"})


## Two texts talk about the mouse or about holding a key.
func _for_touch(id: String, desc: String) -> String:
	match id:
		"rifle": return "Hold the aim stick to charge: 4 s for a huge shot. Let go to shoot."
		"gloves": return "Switch on to run 50% faster. You cannot shoot and take more damage."
	return desc
