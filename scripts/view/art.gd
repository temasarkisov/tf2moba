class_name Art
extends RefCounted
## All drawing of characters, robots and buildings. Everything is made from simple shapes;
## there are no image files. The font is Lilita One (free, see fonts/OFL.txt). Characters are designed facing right with a radius of 26.

const INK := Color("241a18")
const TEAM: Array[Color] = [Color("c8423a"), Color("4c8dc4"), Color("8d5bc0")]
const TEAM_DARK: Array[Color] = [Color("8a2826"), Color("2b5a88"), Color("5a3585")]
const TEAM_LIGHT: Array[Color] = [Color("f0826c"), Color("93c9ee"), Color("c39ae8")]
const CREAM := Color("f6ead0")
const GOLD := Color("f4b63f")
const GREEN := Color("6ec14b")
const SKIN := Color("eab98f")
const STEEL := Color("7f8a91")
const STEEL_DARK := Color("4b545b")
const WOOD := Color("8a5a34")

const FONT := preload("res://fonts/LilitaOne-Regular.ttf")


static func font() -> Font:
	return FONT


## align: 0 = left, 1 = center, 2 = right. pos is the middle of the text line.
static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, align := 0, outline := 0) -> void:
	var f := font()
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := pos + Vector2([0.0, -w * 0.5, -w][align], (f.get_ascent(size) - f.get_descent(size)) * 0.5)
	if outline > 0:
		ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline, Color(INK, col.a))
	ci.draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


static func text_width(s: String, size: int) -> float:
	return font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


static func panel(ci: CanvasItem, r: Rect2, col: Color, border := INK, width := 3, corner := 8) -> void:
	var b := StyleBoxFlat.new()
	b.bg_color = col
	b.border_color = border
	b.set_border_width_all(width)
	b.set_corner_radius_all(corner)
	ci.draw_style_box(b, r)


static func ellipse(ci: CanvasItem, c: Vector2, rx: float, ry: float, col: Color, ink := 2.5) -> void:
	if ink > 0.0:
		_ell(ci, c, rx + ink, ry + ink, Color(INK, col.a))
	_ell(ci, c, rx, ry, col)


static func _ell(ci: CanvasItem, c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	var n := clampi(int(maxf(rx, ry) * 0.7), 24, 96)
	for i in n:
		var a := TAU * i / n
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	ci.draw_colored_polygon(pts, col)


static func box(ci: CanvasItem, x: float, y: float, w: float, h: float, col: Color, ink := 2.5) -> void:
	ci.draw_rect(Rect2(x - ink, y - ink, w + ink * 2.0, h + ink * 2.0), INK)
	ci.draw_rect(Rect2(x, y, w, h), col)


static func ring(ci: CanvasItem, c: Vector2, r: float, col: Color, width: float) -> void:
	ci.draw_arc(c, r, 0.0, TAU, clampi(int(r * 0.4), 32, 160), col, width, true)


# --- heroes -----------------------------------------------------------------

## look: {cls, items, team, flash, walk, spin, swing, charge, heads, crit}
static func hero(ci: CanvasItem, pos: Vector2, angle: float, scale: float, look: Dictionary) -> void:
	var cls: String = look.cls
	var team: int = look.team
	var coat := TEAM[team]
	var dark := TEAM_DARK[team]
	var skin := SKIN
	if look.get("flash", 0.0) > 0.0:
		coat = coat.lerp(Color.WHITE, 0.65)
		skin = Color.WHITE
	var base := Transform2D(angle, Vector2(scale, scale), 0.0, pos)
	ci.draw_set_transform_matrix(base)
	var step: float = sin(look.get("walk", 0.0)) * 5.0

	# feet
	ellipse(ci, Vector2(step, -10), 9, 6, INK, 0.0)
	ellipse(ci, Vector2(-step, 10), 9, 6, INK, 0.0)

	# back items
	match look.items[1]:
		"gunboats", "jetpack":
			box(ci, -24, -11, 12, 9, STEEL)
			box(ci, -24, 2, 12, 9, STEEL)
		"banner":
			box(ci, -22, -9, 10, 18, WOOD)
			ci.draw_rect(Rect2(-22, -3, 10, 6), CREAM)
		"razorback":
			box(ci, -22, -12, 8, 24, WOOD)
		"medigun", "kritzkrieg":
			box(ci, -25, -11, 13, 22, STEEL if look.items[1] == "medigun" else GOLD)
			ci.draw_rect(Rect2(-22, -5, 7, 10), GREEN if look.items[1] == "medigun" else TEAM_LIGHT[team])

	# body
	match cls:
		"heavy":
			ellipse(ci, Vector2(-3, 0), 19, 30, coat)
			for i in 6:
				ci.draw_circle(Vector2(-9 + i * 3.6, -18 + i * 7.2), 2.6, GOLD)
		"scout":
			ellipse(ci, Vector2(-2, 0), 13, 20, coat)
			ellipse(ci, Vector2(-9, 0), 5, 11, WOOD, 1.5)
		"medic":
			ellipse(ci, Vector2(-3, 0), 15, 23, CREAM if look.get("flash", 0.0) <= 0.0 else Color.WHITE)
			ci.draw_rect(Rect2(-8, -22, 10, 5), coat)
			ci.draw_rect(Rect2(-8, 17, 10, 5), coat)
		"pyro":
			ellipse(ci, Vector2(-3, 0), 16, 24, coat.darkened(0.12))
			ellipse(ci, Vector2(-17, 0), 7, 9, STEEL)
		"spy":
			ellipse(ci, Vector2(-2, 0), 13, 21, coat.darkened(0.25))
			for i in 5:
				ci.draw_line(Vector2(-10, -14 + i * 7), Vector2(6, -14 + i * 7), Color(coat.lightened(0.25), 0.6), 1.2)
		"engineer":
			ellipse(ci, Vector2(-2, 0), 15, 22, coat)
			ci.draw_rect(Rect2(-12, -13, 16, 4), WOOD)
			ci.draw_rect(Rect2(-12, 9, 16, 4), WOOD)
		_:
			ellipse(ci, Vector2(-2, 0), 15, 23, coat)
			if cls == "soldier":
				ci.draw_circle(Vector2(6, -15), 3.4, STEEL_DARK)
				ci.draw_circle(Vector2(6, 15), 3.4, STEEL_DARK)
			if cls == "demoman":
				ci.draw_rect(Rect2(-9, -20, 15, 5), INK)

	_weapon(ci, base, look, team, skin)
	ci.draw_set_transform_matrix(base)

	# head
	match cls:
		"scout":
			ellipse(ci, Vector2(3, 0), 11, 11, skin)
			ellipse(ci, Vector2(12, 0), 7, 8, dark, 2.0)
			ellipse(ci, Vector2(1, 0), 11, 11, coat.lightened(0.1), 2.0)
			ci.draw_circle(Vector2(1, -11), 4.0, INK)
			ci.draw_line(Vector2(1, -11), Vector2(12, -9), INK, 2.0)
		"soldier":
			ellipse(ci, Vector2(6, 0), 11, 11, skin)
			ellipse(ci, Vector2(2, 0), 14.5, 14.5, Color("767345"))
			ellipse(ci, Vector2(-1, -3), 7, 6, Color("9b9860"), 0.0)
		"pyro":
			ellipse(ci, Vector2(2, 0), 13, 13, Color("4c4a4e"))
			ellipse(ci, Vector2(9, -6), 4, 4.5, CREAM, 1.5)
			ellipse(ci, Vector2(9, 6), 4, 4.5, CREAM, 1.5)
			ellipse(ci, Vector2(16, 0), 4.5, 4.5, STEEL, 2.0)
		"demoman":
			ellipse(ci, Vector2(3, 0), 12, 12, Color("7a4a30") if skin != Color.WHITE else skin)
			ellipse(ci, Vector2(-2, 0), 11, 12, INK, 1.0)
			ci.draw_line(Vector2(0, -12), Vector2(12, 0), INK, 2.5)
			ci.draw_circle(Vector2(11, -5), 4.0, INK)
			ci.draw_circle(Vector2(11, 5), 2.2, CREAM)
		"heavy":
			ellipse(ci, Vector2(4, 0), 13, 13, skin)
			ellipse(ci, Vector2(10, 0), 5, 9, skin.darkened(0.22), 0.0)
			ci.draw_line(Vector2(8, -6), Vector2(8, 6), INK, 2.5)
		"engineer":
			ellipse(ci, Vector2(5, 0), 11, 11, skin)
			ellipse(ci, Vector2(1, 0), 13, 13, GOLD)
			ci.draw_line(Vector2(-11, 0), Vector2(13, 0), GOLD.darkened(0.25), 4.0)
			ci.draw_line(Vector2(12, -7), Vector2(12, 7), INK, 5.0)
		"medic":
			ellipse(ci, Vector2(4, 0), 11, 11, skin)
			ellipse(ci, Vector2(-1, 0), 10.5, 11.5, Color("5b4636"), 1.0)
			ring(ci, Vector2(12, -5), 3.4, INK, 1.8)
			ring(ci, Vector2(12, 5), 3.4, INK, 1.8)
		"sniper":
			ellipse(ci, Vector2(8, 0), 9, 9, skin)
			ellipse(ci, Vector2(1, 0), 16, 18, Color("8f6a3d"))
			ellipse(ci, Vector2(-1, 0), 9, 10, Color("a87f4c"), 2.0)
			ci.draw_line(Vector2(7, -8), Vector2(7, 8), dark, 3.0)
		"spy":
			ellipse(ci, Vector2(3, 0), 11.5, 11.5, dark)
			ellipse(ci, Vector2(10, 0), 3.5, 7, skin, 0.0)
			ci.draw_line(Vector2(14, 3), Vector2(23, 6), CREAM, 2.5)
			ci.draw_circle(Vector2(23, 6), 2.2, Color("ff8a2b"))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


static func _hand(ci: CanvasItem, p: Vector2, col: Color) -> void:
	ellipse(ci, p, 5.2, 5.2, col, 2.2)


static func _weapon(ci: CanvasItem, base: Transform2D, look: Dictionary, team: int, skin: Color) -> void:
	var id: String = look.items[0]
	var glove := skin
	match look.cls:
		"pyro", "demoman": glove = INK.lightened(0.15) if look.cls == "pyro" else Color("7a4a30")
		"medic": glove = Color("a83a32")
		"engineer": glove = GOLD.darkened(0.1)
		"spy": glove = INK
	var swing: float = look.get("swing", 0.0)   # 1 -> 0 during a hit
	if look.cls == "spy" and swing > 0.0:
		ci.draw_set_transform_matrix(base * Transform2D(lerpf(0.7, -0.5, swing), Vector2(6, 6)))
		box(ci, 16, -2, 20, 4, CREAM, 2.0)
		_hand(ci, Vector2(14, 0), glove)
		return
	if id == "eyelander":
		if look.items[1] == "targe":
			ellipse(ci, Vector2(14, -14), 8, 14, WOOD)
			ellipse(ci, Vector2(16, -14), 3.5, 4, GOLD, 1.5)
		ci.draw_set_transform_matrix(base * Transform2D(lerpf(1.1, -1.0, swing) if swing > 0.0 else 0.55, Vector2(6, 8)))
		box(ci, 18, -3.5, 48, 7, Color("cfd8dc"))
		ci.draw_line(Vector2(20, 0), Vector2(64, 0), STEEL, 1.5)
		box(ci, 14, -9, 5, 18, GOLD, 2.0)
		_hand(ci, Vector2(10, 0), glove)
		return
	match id:
		"scattergun":
			box(ci, 10, 2, 26, 9, STEEL_DARK)
			box(ci, 14, 1, 9, 11, WOOD, 1.5)
		"fan":
			box(ci, 10, 0, 20, 5, STEEL_DARK)
			box(ci, 10, 7, 20, 5, STEEL_DARK)
			box(ci, 8, 1, 7, 10, TEAM_LIGHT[team], 1.5)
		"rocket":
			box(ci, -10, 8, 50, 11, Color("6d7355"))
			box(ci, 34, 6, 9, 15, STEEL_DARK)
		"directhit":
			box(ci, -10, 9, 56, 8, CREAM.darkened(0.15))
			box(ci, 38, 7, 10, 12, TEAM_DARK[team])
		"flamethrower", "backburner":
			box(ci, 6, 4, 34, 7, STEEL if id == "flamethrower" else TEAM_LIGHT[team])
			box(ci, 36, 2, 7, 11, STEEL_DARK)
			ci.draw_circle(Vector2(47, 7.5), 4.0, Color("ffb23e"))
		"sticky":
			box(ci, 8, 3, 28, 9, STEEL_DARK)
			ellipse(ci, Vector2(18, 7), 8, 8, Color("77804f"))
		"minigun", "tomislav":
			var c := STEEL_DARK if id == "minigun" else Color("7c6a44")
			box(ci, 6, 3, 16, 18, c)
			var turn: float = look.get("spin_angle", 0.0)
			for i in 3:
				var y := 12.0 + sin(turn + TAU * i / 3.0) * 6.0
				box(ci, 22, y - 2, 28 if id == "minigun" else 34, 4, STEEL, 1.8)
			box(ci, 44, 3, 5, 18, c, 2.0)
		"shotgun", "frontier":
			box(ci, 8, 3, 32, 7, STEEL_DARK)
			box(ci, 18, 2, 10, 9, WOOD if id == "shotgun" else GOLD, 1.5)
		"syringe":
			box(ci, 8, 3, 24, 8, CREAM)
			ellipse(ci, Vector2(15, 7), 5.5, 8, GREEN, 2.0)
		"crossbow":
			box(ci, 8, 4, 28, 6, WOOD)
			ci.draw_arc(Vector2(20, 7), 15, -1.1, 1.1, 12, INK, 6.0)
			ci.draw_arc(Vector2(20, 7), 15, -1.1, 1.1, 12, CREAM, 2.5)
		"rifle":
			box(ci, 2, 4, 58, 5, STEEL_DARK)
			box(ci, 2, 3, 20, 7, WOOD, 1.5)
			box(ci, 20, 1, 14, 4, INK, 1.0)
		"huntsman":
			var pull: float = look.get("charge", 0.0) * 12.0
			ci.draw_arc(Vector2(12, 4), 24, -1.05, 1.05, 16, INK, 7.0)
			ci.draw_arc(Vector2(12, 4), 24, -1.05, 1.05, 16, WOOD.lightened(0.15), 3.5)
			ci.draw_polyline(PackedVector2Array([Vector2(24, -17), Vector2(22 - pull, 4), Vector2(24, 25)]), CREAM, 1.5)
			ci.draw_line(Vector2(20 - pull, 4), Vector2(46 - pull, 4), CREAM, 3.0)
		"revolver":
			box(ci, 14, 4, 18, 5, STEEL)
			ellipse(ci, Vector2(17, 7), 4.5, 4.5, STEEL_DARK, 1.5)
		"ambassador":
			box(ci, 14, 4, 25, 5, GOLD)
			ellipse(ci, Vector2(17, 7), 4.5, 4.5, STEEL_DARK, 1.5)
	if look.get("crit", false):
		ci.draw_circle(Vector2(38, 8), 13, Color(TEAM_LIGHT[team], 0.45))
	_hand(ci, Vector2(12, 10), glove)
	if id not in ["revolver", "ambassador"]:
		_hand(ci, Vector2(24, 3 if id not in ["rocket", "directhit", "minigun", "tomislav"] else 5), glove)


# --- robots, boss, buildings ------------------------------------------------

static func robot(ci: CanvasItem, pos: Vector2, angle: float, u: Unit, walk: float) -> void:
	var s := u.radius / 19.0
	var coat := TEAM[u.team] if u.hit_flash <= 0.0 else Color.WHITE
	ci.draw_set_transform(pos, angle, Vector2(s, s))
	var step := sin(walk) * 4.0
	box(ci, -6 + step, -15, 12, 6, STEEL_DARK, 2.0)
	box(ci, -6 - step, 9, 12, 6, STEEL_DARK, 2.0)
	box(ci, -12, -12, 22, 24, STEEL if u.hit_flash <= 0.0 else Color.WHITE)
	ci.draw_rect(Rect2(-12, -12, 7, 24), coat)
	if u.sub == "ranged":
		box(ci, 8, 4, 18, 5, STEEL_DARK, 2.0)
	else:
		box(ci, 8, -14, 9, 5, STEEL_DARK, 2.0)
		box(ci, 8, 9, 9, 5, STEEL_DARK, 2.0)
	if u.sub == "giant":
		box(ci, -9, -6, 6, 12, GOLD, 1.5)
	ellipse(ci, Vector2(1, 0), 8, 8, coat, 2.0)
	ci.draw_line(Vector2(6, -4), Vector2(6, 4), Color("ffe27a"), 3.5)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


static func boss(ci: CanvasItem, pos: Vector2, angle: float, u: Unit, time: float) -> void:
	var c := TEAM[2] if u.hit_flash <= 0.0 else TEAM_LIGHT[2]
	var awake := u.target != null
	ci.draw_set_transform(pos, angle, Vector2.ONE * (1.0 + sin(time * 2.0) * 0.015))
	box(ci, -30, -72, 46, 26, STEEL_DARK, 4.0)
	box(ci, -30, 46, 46, 26, STEEL_DARK, 4.0)
	for y: float in [-59.0, 59.0]:
		box(ci, 10, y - 8, 42, 16, STEEL, 4.0)
		ellipse(ci, Vector2(52, y), 5, 9, INK, 0.0)
	ellipse(ci, Vector2(-4, 0), 46, 54, c, 4.0)
	ellipse(ci, Vector2(-14, 0), 26, 36, TEAM_DARK[2], 0.0)
	for i in 8:
		var a := TAU * i / 8.0
		ci.draw_circle(Vector2(-4 + cos(a) * 38, sin(a) * 45), 3.5, INK)
	ellipse(ci, Vector2(14, 0), 26, 26, STEEL, 4.0)
	ellipse(ci, Vector2(22, 0), 14, 16, Color("ffd34d") if awake else Color("6d5a2b"), 3.0)
	ellipse(ci, Vector2(27, 0), 5, 9, INK if awake else Color("4a3d1e"), 0.0)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


static func tower(ci: CanvasItem, pos: Vector2, angle: float, u: Unit, open: bool, time: float) -> void:
	var c := TEAM[u.team] if u.hit_flash <= 0.0 else TEAM_LIGHT[u.team]
	ellipse(ci, pos + Vector2(0, 8), 54, 50, STEEL_DARK, 4.0)
	ellipse(ci, pos, 52, 48, STEEL, 0.0)
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		ci.draw_circle(pos + Vector2(cos(a) * 44, sin(a) * 40), 3.5, STEEL_DARK)
	ellipse(ci, pos + Vector2(0, -6), 36, 34, TEAM_DARK[u.team], 3.0)
	ci.draw_set_transform(pos + Vector2(0, -14), angle, Vector2.ONE)
	box(ci, 8, -16, 44, 10, STEEL_DARK, 3.0)
	box(ci, 8, 6, 44, 10, STEEL_DARK, 3.0)
	ellipse(ci, Vector2.ZERO, 25, 25, c, 3.5)
	ellipse(ci, Vector2(-5, 0), 12, 14, TEAM_LIGHT[u.team], 0.0)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	_armor(ci, pos, 68.0, u, open, time)


static func core(ci: CanvasItem, pos: Vector2, u: Unit, open: bool, time: float) -> void:
	ellipse(ci, pos + Vector2(0, 12), 96, 88, STEEL_DARK, 5.0)
	ellipse(ci, pos, 94, 86, STEEL, 0.0)
	for i in 6:
		var a := TAU * i / 6.0 + time * 0.25
		var p := pos + Vector2(cos(a) * 74, sin(a) * 66)
		ellipse(ci, p, 11, 11, TEAM_DARK[u.team], 3.0)
	ellipse(ci, pos + Vector2(0, -8), 58, 54, TEAM_DARK[u.team], 4.0)
	var pulse := 0.5 + 0.5 * sin(time * 3.0)
	ellipse(ci, pos + Vector2(0, -12), 40, 38, TEAM[u.team] if u.hit_flash <= 0.0 else TEAM_LIGHT[u.team], 3.0)
	ellipse(ci, pos + Vector2(0, -14), 20 + pulse * 5, 19 + pulse * 5, TEAM_LIGHT[u.team], 0.0)
	_armor(ci, pos, 112.0, u, open, time)


## Lock = cannot be hurt yet. Shield ring = strong armor until friendly robots are close.
static func _armor(ci: CanvasItem, pos: Vector2, r: float, u: Unit, open: bool, time: float) -> void:
	if not open:
		var p := pos + Vector2(0, -8)
		ci.draw_arc(p + Vector2(0, -9), 9, PI, TAU, 16, INK, 9.0)
		ci.draw_arc(p + Vector2(0, -9), 9, PI, TAU, 16, CREAM, 4.0)
		box(ci, p.x - 13, p.y - 8, 26, 20, CREAM, 3.0)
		ci.draw_circle(p + Vector2(0, 2), 3.5, INK)
	elif u.cover == 0:
		for i in 6:
			var a := TAU * i / 6.0 + time * 0.4
			ci.draw_arc(pos, r, a, a + 0.7, 10, Color(CREAM, 0.55), 4.0, true)


static func building(ci: CanvasItem, pos: Vector2, angle: float, u: Unit, time: float) -> void:
	var c := TEAM[u.team] if u.hit_flash <= 0.0 else TEAM_LIGHT[u.team]
	if u.build_t > 0.0:
		var part := 1.0 - u.build_t / u.build_total
		box(ci, pos.x - 20, pos.y - 16, 40, 32, WOOD, 3.0)
		ci.draw_rect(Rect2(pos.x - 20, pos.y - 16, 40, 8), TEAM[u.team])
		ci.draw_arc(pos, 32, -PI * 0.5, -PI * 0.5 + TAU * part, 24, GOLD, 5.0)
		return
	match u.kind:
		Unit.Kind.SENTRY:
			var s := 0.8 if u.sub == "mini" else 1.1
			for i in 3:
				var a := TAU * i / 3.0 + 0.5
				ci.draw_line(pos, pos + Vector2.from_angle(a) * 28 * s, INK, 9.0)
				ci.draw_line(pos, pos + Vector2.from_angle(a) * 27 * s, STEEL, 4.5)
			ci.draw_set_transform(pos + Vector2(0, -5), angle, Vector2(s, s))
			box(ci, 6, -11, 26, 6, STEEL_DARK)
			box(ci, 6, 5, 26, 6, STEEL_DARK)
			box(ci, -14, -12, 24, 24, c)
			if u.sub == "mini":
				ellipse(ci, Vector2(-3, 0), 6, 6, GOLD if fmod(time, 0.5) < 0.25 else CREAM, 2.0)
			else:
				box(ci, -8, -7, 10, 14, STEEL, 1.5)
			ci.draw_set_transform_matrix(Transform2D.IDENTITY)
			if u.ammo < 1.0:
				text(ci, pos + Vector2(0, -46), "NO AMMO", 16, GOLD, 1, 5)
		Unit.Kind.DISPENSER:
			box(ci, pos.x - 17, pos.y - 26, 34, 42, c, 3.0)
			box(ci, pos.x - 11, pos.y - 20, 22, 14, Color("1f3327"), 2.0)
			ci.draw_rect(Rect2(pos.x - 8, pos.y - 15, 16 * (0.6 + 0.4 * sin(time * 2.0)), 4), GREEN)
			ci.draw_rect(Rect2(pos.x - 3, pos.y - 1, 6, 14), CREAM)
			ci.draw_rect(Rect2(pos.x - 7, pos.y + 3, 14, 6), CREAM)
		Unit.Kind.TELEPORTER:
			pad(ci, pos, u.team, time, u.atk_t <= 0.0)


static func pad(ci: CanvasItem, pos: Vector2, team: int, time: float, ready: bool) -> void:
	ellipse(ci, pos, 32, 27, STEEL_DARK, 3.0)
	ellipse(ci, pos, 23, 19, TEAM_DARK[team], 0.0)
	if ready:
		for i in 3:
			var a := time * 5.0 + TAU * i / 3.0
			ci.draw_circle(pos + Vector2(cos(a) * 17, sin(a) * 14), 4.5, TEAM_LIGHT[team])
