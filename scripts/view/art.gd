class_name Art
extends RefCounted
## All drawing of characters, robots and buildings. There are no image files: everything is made
## from simple shapes, shaded by one light from the upper left. Characters face right, radius 26.
## Fonts: Barlow Condensed (free, see fonts/OFL.txt).

const INK := Color("17181a")
const TEAM: Array[Color] = [Color("ad3f38"), Color("4a7c9e"), Color("75608f")]
const TEAM_DARK: Array[Color] = [Color("632824"), Color("284860"), Color("41364f")]
const TEAM_LIGHT: Array[Color] = [Color("de8370"), Color("8fbdd8"), Color("b5a2cc")]
const CREAM := Color("e9e2d0")
const MUTED := Color("a39d90")
const GOLD := Color("d9a24a")
const GREEN := Color("8db565")
const DANGER := Color("d8513e")
const PANEL := Color("1b1c1e")
const LINE := Color(1, 1, 1, 0.10)
const SKIN := Color("cf9f7c")
const SKIN_DARK := Color("6b4430")
const STEEL := Color("868c90")
const STEEL_DARK := Color("42474b")
const GUNMETAL := Color("33373b")
const WOOD := Color("70492e")
const LEATHER := Color("4a3527")

const FONT := preload("res://fonts/BarlowCondensed-SemiBold.ttf")
const BOLD := preload("res://fonts/BarlowCondensed-Bold.ttf")
const BODY := preload("res://fonts/BarlowCondensed-Medium.ttf")

const LIGHT := Vector2(-0.55, -0.835)   # where the light comes from, on the screen

static var _light := LIGHT              # the same direction inside the current transform
static var _circles := {}
static var _fans := {}
static var _soft: ImageTexture
static var _spaced: FontVariation


# --- text and panels --------------------------------------------------------

static func font() -> Font:
	return FONT


## Small capital labels with wider letter spacing.
static func spaced() -> Font:
	if _spaced == null:
		_spaced = FontVariation.new()
		_spaced.base_font = FONT
		_spaced.spacing_glyph = 1
	return _spaced


## align: 0 = left, 1 = center, 2 = right. pos is the middle of the text line.
## shade > 0 adds a thin dark edge, for text on top of the map.
static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, align := 0, shade := 0, f: Font = FONT) -> void:
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := pos + Vector2([0.0, -w * 0.5, -w][align], (f.get_ascent(size) - f.get_descent(size)) * 0.5)
	if shade > 0:
		ci.draw_string_outline(f, p + Vector2(0, 1), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, shade, Color(0.05, 0.05, 0.06, 0.7 * col.a))
	ci.draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


static func label(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, align := 0, shade := 0) -> void:
	text(ci, pos, s.to_upper(), size, col, align, shade, spaced())


static func text_width(s: String, size: int, f: Font = FONT) -> float:
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


static func panel(ci: CanvasItem, r: Rect2, col: Color, border := LINE, width := 1, corner := 2) -> void:
	var b := StyleBoxFlat.new()
	b.bg_color = col
	b.border_color = border
	b.set_border_width_all(width)
	b.set_corner_radius_all(corner)
	ci.draw_style_box(b, r)


# --- shaded shapes ----------------------------------------------------------

## Use this instead of draw_set_transform, so that light stays fixed when things turn.
static func turn(ci: CanvasItem, m: Transform2D) -> void:
	ci.draw_set_transform_matrix(m)
	_light = LIGHT.rotated(-m.get_rotation())


static func unturn(ci: CanvasItem) -> void:
	turn(ci, Transform2D.IDENTITY)


static func edge(col: Color) -> Color:
	return Color(col.r * 0.24, col.g * 0.24, col.b * 0.27, col.a)


## A convex shape: brighter on the side of the light, darker on the other side.
static func shape(ci: CanvasItem, pts: PackedVector2Array, col: Color, ink := 1.2) -> void:
	var n := pts.size()
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	var c := (lo + hi) * 0.5
	var half := ((hi - lo) * 0.5).max(Vector2(0.01, 0.01))
	if ink > 0.0:
		var line := pts.duplicate()
		line.append(pts[0])
		line.append(pts[1])
		ci.draw_polyline(line, edge(col), ink * 2.0)
	var cols := PackedColorArray()
	for p in pts:
		var k := ((p - c) / half).normalized().dot(_light)
		var q := col.lerp(Color(1.0, 0.95, 0.84, col.a), k * 0.27) if k > 0.0 else col.lerp(Color(0.05, 0.05, 0.09, col.a), -k * 0.45)
		cols.append(q)
	var all := pts.duplicate()
	all.append(c)
	cols.append(col)
	if not _fans.has(n):
		var idx := PackedInt32Array()
		for i in n:
			idx.append_array([n, i, (i + 1) % n])
		_fans[n] = idx
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), _fans[n], all, cols)


static func ellipse(ci: CanvasItem, c: Vector2, rx: float, ry: float, col: Color, ink := 1.2) -> void:
	shape(ci, Transform2D(Vector2(rx, 0), Vector2(0, ry), c) * _circle(maxf(rx, ry)), col, ink)


## An ellipse with one color and no light: marks on the ground, dark holes.
static func flat(ci: CanvasItem, c: Vector2, rx: float, ry: float, col: Color) -> void:
	ci.draw_colored_polygon(Transform2D(Vector2(rx, 0), Vector2(0, ry), c) * _circle(maxf(rx, ry)), col)


static func _circle(r: float) -> PackedVector2Array:
	var n := clampi(int(r * 0.9), 18, 96)
	if not _circles.has(n):
		var pts := PackedVector2Array()
		for i in n:
			pts.append(Vector2.from_angle(TAU * i / n))
		_circles[n] = pts
	return _circles[n]


static func box(ci: CanvasItem, x: float, y: float, w: float, h: float, col: Color, ink := 1.2) -> void:
	shape(ci, PackedVector2Array([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)]), col, ink)


## A box with cut corners: metal parts.
static func plate(ci: CanvasItem, x: float, y: float, w: float, h: float, cut: float, col: Color, ink := 1.2) -> void:
	shape(ci, PackedVector2Array([Vector2(x + cut, y), Vector2(x + w - cut, y), Vector2(x + w, y + cut), Vector2(x + w, y + h - cut),
		Vector2(x + w - cut, y + h), Vector2(x + cut, y + h), Vector2(x, y + h - cut), Vector2(x, y + cut)]), col, ink)


## Arms and legs: a thick line with round ends.
static func limb(ci: CanvasItem, a: Vector2, b: Vector2, r: float, col: Color, ink := 1.2) -> void:
	var dir := (b - a).angle()
	var pts := PackedVector2Array()
	for i in 6:
		pts.append(b + Vector2.from_angle(dir - PI * 0.5 + PI * i / 5.0) * r)
	for i in 6:
		pts.append(a + Vector2.from_angle(dir + PI * 0.5 + PI * i / 5.0) * r)
	shape(ci, pts, col, ink)


static func ring(ci: CanvasItem, c: Vector2, r: float, col: Color, width: float) -> void:
	ci.draw_arc(c, r, 0.0, TAU, clampi(int(r * 0.4), 32, 160), col, width, true)


## A soft round spot: smoke, light, shadow.
static func glow(ci: CanvasItem, c: Vector2, rx: float, ry: float, col: Color) -> void:
	if _soft == null:
		var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var k := clampf(1.0 - Vector2(x - 31.5, y - 31.5).length() / 31.5, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, k * k * (3.0 - 2.0 * k)))
		_soft = ImageTexture.create_from_image(img)
	ci.draw_texture_rect(_soft, Rect2(c.x - rx, c.y - ry, rx * 2.0, ry * 2.0), false, col)


# --- heroes -----------------------------------------------------------------

const COATS := {"heavy": Vector2(16, 27), "scout": Vector2(10, 18), "medic": Vector2(12, 20), "pyro": Vector2(13, 22),
	"spy": Vector2(10.5, 19), "engineer": Vector2(12.5, 20), "soldier": Vector2(13, 23), "demoman": Vector2(12.5, 22), "sniper": Vector2(11, 19.5)}

static var _rest := Rig.new()      # for pictures that do not move


## look: {cls, items, team, flash, rig, spin_angle, swing, charge, crit, dead}
## dead: 0..1, the body falls to the ground.
static func hero(ci: CanvasItem, pos: Vector2, angle: float, scale: float, look: Dictionary) -> void:
	var cls: String = look.cls
	var team: int = look.team
	var gear: String = look.items[1]
	var coat := TEAM[team]
	var dark := TEAM_DARK[team]
	var skin := SKIN if cls != "demoman" else SKIN_DARK
	var hit: bool = look.get("flash", 0.0) > 0.0
	if hit:
		coat = coat.lerp(Color.WHITE, 0.6)
		skin = skin.lerp(Color.WHITE, 0.7)
	var r: Rig = look.get("rig", _rest)
	var dead: float = look.get("dead", 0.0)
	var size := Vector2.ONE * scale * (1.0 + r.squash)
	var base := Transform2D(angle, size, 0.0, pos)
	var lean := r.lean.rotated(-angle)
	var drag := r.drag.rotated(-angle)
	var sway := r.sway()
	var breath := r.breath()
	var s: Vector2 = COATS[cls]
	# a sword or knife swing turns the whole body
	var swing: float = look.get("swing", 0.0)
	var twist := r.twist + (lerpf(0.45, -0.35, ease(swing, 2.2)) if swing > 0.0 else 0.0)
	var torso := base * Transform2D(twist * 0.8 + sway * 0.17, lean * 0.55 + Vector2(-absf(sway) - r.kick * 0.3, sway * 1.8))
	var arms := base * Transform2D(twist * 0.3 + sway * 0.05 + breath * 0.012 + r.reload * 0.32,
		lean * 0.75 + Vector2(-r.kick + breath * 0.5 - r.reload * 3.0, sway * 1.3))
	var face := base * Transform2D(-sway * 0.03 + sin(r.clock * 0.6) * 0.03, lean + Vector2(9.0 * dead + breath * 0.3 - r.kick * 0.2, sway * 1.1))

	# legs and boots
	var pants := Color("5b5346") if cls in ["scout", "soldier", "sniper", "engineer"] else GUNMETAL
	turn(ci, base * Transform2D(r.legs, Vector2.ZERO))
	for side: float in [-1.0, 1.0]:
		var f := r.foot(side > 0.0)
		var y := side * s.y * 0.50 * (1.0 - 0.15 * f.y)
		var at := Vector2(lerpf(f.x * 19.0, -14.0 + 7.0 * side, r.air), y)
		if dead > 0.0:
			at = at.lerp(Vector2(-25.0 - 3.0 * side, side * s.y * 0.55), dead)
		limb(ci, Vector2(-3, y * 0.9), at + Vector2(-2, 0), 5.0, pants)
		limb(ci, at, at + Vector2(7.0 - 11.0 * dead, 0), 4.8 * (1.0 + 0.22 * f.y), LEATHER.lightened(0.05 + 0.12 * f.y))

	# things on the back: they hang loose
	turn(ci, torso * Transform2D(drag.y * 0.012, drag * 0.32))
	match gear:
		"gunboats", "jetpack":
			for y: float in [-12.0, 2.0]:
				plate(ci, -24, y, 14, 10, 2.5, STEEL)
				box(ci, -26, y + 2.5, 3, 5, GUNMETAL, 0.8)
		"banner":
			plate(ci, -23, -10, 12, 20, 2, WOOD)
			box(ci, -23, -3.5, 12, 7, coat, 0.6)
			limb(ci, Vector2(-17, 8), Vector2(-17, 20), 1.5, STEEL)
		"razorback":
			plate(ci, -21, -13, 8, 26, 2, WOOD)
			for y: float in [-8.0, 0.0, 8.0]:
				ci.draw_line(Vector2(-20, y), Vector2(-14, y), STEEL, 1.4)
		"medigun", "kritzkrieg":
			var metal := STEEL if gear == "medigun" else Color("b08a4a")
			plate(ci, -24, -12, 14, 24, 4, metal)
			ellipse(ci, Vector2(-17, 0), 4.5, 6, coat, 0.9)

	# body
	turn(ci, torso)
	match cls:
		"heavy":
			ellipse(ci, Vector2(-3, 0), s.x, s.y, coat)
			ellipse(ci, Vector2(-4, 0), 12, 17, GUNMETAL.lightened(0.07), 0.9)       # vest
			var belt := PackedVector2Array()
			for i in 9:
				belt.append(Vector2(-13 + i * 2.6, -19 + i * 4.8))
			ci.draw_polyline(belt, edge(LEATHER), 6.0)
			for i in 8:
				var q := belt[i].lerp(belt[i + 1], 0.5)
				ci.draw_line(q + Vector2(-1.8, 1.0), q + Vector2(1.8, -1.0), Color("b98d4e"), 2.2)
		"scout":
			ellipse(ci, Vector2(-2, 0), s.x, s.y, coat)
			limb(ci, Vector2(-9, -10) + drag * 0.5, Vector2(-6, 9) + drag * 0.6, 4.2, LEATHER)   # bag
			ci.draw_line(Vector2(-8, -9), Vector2(6, 11), edge(LEATHER), 2.4)
		"medic":
			shape(ci, PackedVector2Array([Vector2(-8, -17), Vector2(-19, -13) + drag, Vector2(-20, 13) + drag, Vector2(-8, 17)]), CREAM.darkened(0.12))
			ellipse(ci, Vector2(-3, 0), s.x, s.y, CREAM if not hit else Color.WHITE)
			ci.draw_line(Vector2(-11, -11), Vector2(-11, 11), Color(INK, 0.35), 1.2)
			for y: float in [-16.0, 16.0]:
				ellipse(ci, Vector2(-2, y), 4, 2.6, coat, 0.7)
		"pyro":
			ellipse(ci, Vector2(-3, 0), s.x, s.y, coat.darkened(0.15))
			ci.draw_line(Vector2(-13, -9), Vector2(7, -13), edge(coat), 2.6)
			ci.draw_line(Vector2(-13, 9), Vector2(7, 13), edge(coat), 2.6)
			if gear != "jetpack":
				limb(ci, Vector2(-17, -8), Vector2(-17, 8), 6, STEEL)
				ci.draw_line(Vector2(-22, 0), Vector2(-12, 0), GUNMETAL, 2.0)
		"spy":
			ellipse(ci, Vector2(-2, 0), s.x, s.y, coat.darkened(0.3))
			for i in 7:
				ci.draw_line(Vector2(-9, -12 + i * 4), Vector2(5, -12 + i * 4), Color(CREAM, 0.13), 0.8)
			shape(ci, PackedVector2Array([Vector2(1, -5), Vector2(9, -2), Vector2(9, 2), Vector2(1, 5)]), CREAM, 0.6)
			ci.draw_line(Vector2(3, 0), Vector2(9, 0), dark, 2.0)
		"engineer":
			ellipse(ci, Vector2(-2, 0), s.x, s.y, coat)
			for y: float in [-9.0, 9.0]:
				limb(ci, Vector2(-11, y), Vector2(6, y), 2.2, WOOD, 0.8)
			plate(ci, -15, -7, 7, 14, 1.5, WOOD)
		"sniper":
			ellipse(ci, Vector2(-2, 0), s.x, s.y, coat)
			ellipse(ci, Vector2(-3, 0), 9.5, 13, LEATHER.lightened(0.12), 0.8)
		"demoman":
			ellipse(ci, Vector2(-2, 0), s.x, s.y, coat)
			plate(ci, -13, -13, 20, 26, 5, GUNMETAL.lightened(0.05), 0.9)
			for i in 3:
				ellipse(ci, Vector2(-7, -8 + i * 8), 2.6, 2.6, STEEL, 0.7)
		_:
			ellipse(ci, Vector2(-2, 0), s.x, s.y, coat)
			ci.draw_line(Vector2(-10, -15), Vector2(7, -9), edge(LEATHER), 4.6)
			ci.draw_line(Vector2(-10, 15), Vector2(7, 9), edge(LEATHER), 4.6)
			for y: float in [-14.0, 14.0]:
				ellipse(ci, Vector2(6, y), 3.0, 3.6, Color("5e6443"), 0.8)

	if dead > 0.0:   # the arms fall open and the weapon slides away
		var sleeve := coat if cls != "medic" else CREAM
		for side: float in [-1.0, 1.0]:
			var elbow := Vector2(4, side * (s.y + 4.0))
			limb(ci, elbow, Vector2(13.0 + 4.0 * side, side * (s.y + 8.0 + 5.0 * dead)), 4.0, sleeve.darkened(0.1))
			limb(ci, Vector2(-1, side * (s.y - 4.0)), elbow, 5.4, sleeve)
		arms = base * Transform2D(0.9 * dead, Vector2(16, 20) * dead)
	_weapon(ci, arms, look, team, skin, coat if cls != "medic" else CREAM)
	turn(ci, face)

	# head
	match cls:
		"scout":
			ellipse(ci, Vector2(3, 0), 8.5, 8, skin)
			shape(ci, PackedVector2Array([Vector2(7, -7), Vector2(14, -5), Vector2(15.5, 0), Vector2(14, 5), Vector2(7, 7)]), dark)
			ellipse(ci, Vector2(2, 0), 8.6, 8.6, coat.darkened(0.1))
			ci.draw_arc(Vector2(1.5, 0), 9.4, -PI * 0.5 - 0.1, PI * 0.5 + 0.1, 14, GUNMETAL, 1.8, true)
			ellipse(ci, Vector2(1.5, -9), 3.6, 2.2, GUNMETAL, 0.8)
			ci.draw_line(Vector2(3, -10), Vector2(11, -8), GUNMETAL, 1.4)
		"soldier":
			ellipse(ci, Vector2(5, 0), 8.5, 8, skin)
			ellipse(ci, Vector2(2.5, 0), 11.6, 11.2, Color("5c6044"))
			ci.draw_arc(Vector2(2.5, 0), 9.2, -1.2, 1.2, 14, Color(edge(Color("5c6044")), 0.6), 1.2, true)
			ci.draw_line(Vector2(-7, 0), Vector2(8, 0), Color(0, 0, 0, 0.22), 1.2)
		"pyro":
			ellipse(ci, Vector2(2, 0), 10.4, 10, Color("3c3d40"))
			for y: float in [-4.6, 4.6]:
				ellipse(ci, Vector2(8, y), 2.8, 3.3, Color("a8c0c2"), 1.0)
			ellipse(ci, Vector2(13.4, 0), 3.6, 3.6, STEEL)
			ellipse(ci, Vector2(14, 0), 1.7, 1.7, GUNMETAL, 0.0)
		"demoman":
			ellipse(ci, Vector2(4, 0), 8.8, 8.6, skin)
			ellipse(ci, Vector2(0.5, 0), 9.0, 9.2, Color("2c2d31"))
			ci.draw_line(Vector2(3, -8.5), Vector2(11.5, 2), INK, 1.6)
			ellipse(ci, Vector2(10.6, -3.6), 2.2, 2.7, INK, 0.0)
		"heavy":
			ellipse(ci, Vector2(4, 0), 9.6, 9.6, skin)
			ci.draw_arc(Vector2(4, 0), 8.2, -0.9, 0.9, 10, Color(skin.darkened(0.45), 0.8), 2.6, true)
			ci.draw_arc(Vector2(3, 0), 6.6, PI * 0.62, PI * 1.38, 10, Color(skin.darkened(0.3), 0.35), 3.0, true)
		"engineer":
			ellipse(ci, Vector2(5, 0), 8.4, 8, skin)
			ellipse(ci, Vector2(2, 0), 10.4, 10, Color("c79a3e"))
			for y: float in [-3.4, 0.0, 3.4]:
				ci.draw_line(Vector2(-6.5, y), Vector2(10, y * 0.9), Color(0.25, 0.17, 0.04, 0.4), 1.2)
			shape(ci, PackedVector2Array([Vector2(10.4, -6), Vector2(13.4, -4), Vector2(13.4, 4), Vector2(10.4, 6)]), GUNMETAL, 0.9)
		"medic":
			ellipse(ci, Vector2(4, 0), 8.6, 8.4, skin)
			ellipse(ci, Vector2(0.5, 0), 8.2, 8.8, Color("40342c"), 0.8)
			for y: float in [-3.8, 3.8]:
				ellipse(ci, Vector2(11, y), 1.6, 2.6, Color("cdd8da"), 0.9)
		"sniper":
			ellipse(ci, Vector2(6, 0), 7.6, 7.4, skin)
			ellipse(ci, Vector2(1.5, 0) + drag * 0.12, 13, 14.5, Color("775637"))
			ellipse(ci, Vector2(0, 0), 7.6, 8.2, Color("8a6643"), 0.9)
			ci.draw_arc(Vector2(0, 0), 8.2, -1.2, 1.2, 12, edge(LEATHER), 2.2, true)
		"spy":
			ellipse(ci, Vector2(3, 0), 8.8, 8.4, dark)
			ellipse(ci, Vector2(9, 0), 2.4, 5.2, skin, 0.0)
			ci.draw_line(Vector2(-4, 0), Vector2(6, 0), Color(0, 0, 0, 0.3), 1.0)
			ci.draw_line(Vector2(11, 2.5), Vector2(18, 4.5), CREAM, 1.7)
			ci.draw_circle(Vector2(18.4, 4.6), 1.3, Color("f08a3c"))
	unturn(ci)


## Two arms from the shoulders to the hands. Hands are drawn later, on top of the weapon.
static func _arms(ci: CanvasItem, look: Dictionary, right: Vector2, left: Vector2, sleeve: Color, skin: Color) -> void:
	var y: float = COATS[look.cls].y - 4.0
	var w := 5.6 if look.cls != "heavy" else 7.0
	var bare: bool = look.cls in ["scout", "heavy", "sniper", "engineer"]
	for q: Array in [[Vector2(-1, y), right, 5.0], [Vector2(-1, -y), left, -3.0]]:
		var a: Vector2 = q[0]
		var b: Vector2 = q[1]
		var elbow := a.lerp(b, 0.48) + Vector2(0, q[2])
		limb(ci, elbow, b, w * 0.74, skin if bare else sleeve.darkened(0.08))
		limb(ci, a, elbow, w, sleeve)


static func _hand(ci: CanvasItem, p: Vector2, col: Color) -> void:
	ellipse(ci, p, 4.0, 3.7, col, 1.0)


static func _weapon(ci: CanvasItem, base: Transform2D, look: Dictionary, team: int, skin: Color, sleeve: Color) -> void:
	var id: String = look.items[0]
	var glove := skin
	match look.cls:
		"pyro", "spy": glove = Color("26272a")
		"medic": glove = Color("8d3a33")
		"engineer": glove = Color("a9843c")
		"soldier": glove = LEATHER
	var r: Rig = look.get("rig", _rest)
	var dead: bool = look.get("dead", 0.0) > 0.0
	var swing: float = ease(look.get("swing", 0.0), 2.2)   # 1 -> 0 during a hit, fast at first
	if look.cls == "spy" and swing > 0.0:
		turn(ci, base * Transform2D(lerpf(0.7, -0.5, swing), Vector2(6, 6)))
		limb(ci, Vector2(-6, 6), Vector2(12, 0), 4.2, sleeve.darkened(0.3))
		shape(ci, PackedVector2Array([Vector2(16, -1.8), Vector2(30, -1.6), Vector2(36, 0), Vector2(30, 1.6), Vector2(16, 1.8)]), Color("c9cfd2"), 0.9)
		_hand(ci, Vector2(14, 0), glove)
		return
	if id == "eyelander":
		turn(ci, base)
		if look.items[1] == "targe":
			if not dead: limb(ci, Vector2(-1, -18), Vector2(12, -14), 5.4, sleeve)
			ellipse(ci, Vector2(14, -14), 5.5, 14, WOOD)
			ci.draw_arc(Vector2(14, -14), 9, -1.0, 1.0, 10, Color("a88a4e"), 1.4, true)
			ellipse(ci, Vector2(16, -14), 2.6, 3.4, Color("a88a4e"), 0.8)
		elif not dead:
			limb(ci, Vector2(-1, -18), Vector2(8, -19), 5.4, sleeve)
			_hand(ci, Vector2(13, -18), glove)
		turn(ci, base * Transform2D(lerpf(1.1, -1.0, swing) if swing > 0.0 else 0.55, Vector2(6, 8)))
		if not dead: limb(ci, Vector2(-7, 6), Vector2(8, 0), 5.0, sleeve)
		shape(ci, PackedVector2Array([Vector2(18, -3.2), Vector2(58, -2.8), Vector2(66, 0), Vector2(58, 2.8), Vector2(18, 3.2)]), Color("b7bec2"))
		ci.draw_line(Vector2(19, 0), Vector2(58, 0), Color(1, 1, 1, 0.5), 1.0)
		limb(ci, Vector2(6, 0), Vector2(16, 0), 2.0, LEATHER, 0.9)
		plate(ci, 15, -8, 4, 16, 1.2, Color("a88a4e"))
		if not dead: _hand(ci, Vector2(10, 0), glove)
		return
	var right := Vector2(12, 9)
	var left := Vector2(24, 5)
	match id:
		"revolver", "ambassador": right = Vector2(15, 7); left = Vector2(8, -15)
		"huntsman": right = Vector2(21 - look.get("charge", 0.0) * 12.0, 4); left = Vector2(34, 3)
		"minigun", "tomislav": right = Vector2(8, 17); left = Vector2(26, 3)
		"rifle": left = Vector2(28, 6)
		"rocket", "directhit": left = Vector2(23, 7)
	left = left.lerp(Vector2(3, -13), r.hand)   # takes a new shell from the belt
	turn(ci, base)
	if not dead:
		_arms(ci, look, right, left, sleeve if look.cls != "spy" else sleeve.darkened(0.3), skin)
	match id:
		"scattergun":
			box(ci, 14, 3.5, 24, 3, GUNMETAL)
			box(ci, 14, 7.0, 24, 3, GUNMETAL)
			plate(ci, 17, 3, 9, 8, 1.5, WOOD)
			shape(ci, PackedVector2Array([Vector2(2, 6), Vector2(14, 3.5), Vector2(14, 10), Vector2(2, 11)]), WOOD)
		"fan":
			box(ci, 12, 1.5, 21, 3.6, STEEL_DARK)
			box(ci, 12, 7.5, 21, 3.6, STEEL_DARK)
			plate(ci, 8, 2, 8, 9, 1.5, TEAM_LIGHT[team].darkened(0.2))
		"rocket":
			box(ci, -14, 9, 52, 8, Color("4f5640"))
			shape(ci, PackedVector2Array([Vector2(-20, 7), Vector2(-13, 9), Vector2(-13, 17), Vector2(-20, 19)]), GUNMETAL)
			plate(ci, 32, 7, 10, 12, 2, GUNMETAL)
			box(ci, 4, 8.4, 4, 9.2, STEEL_DARK, 0.7)
			plate(ci, 14, 5.4, 9, 4, 1, GUNMETAL, 0.8)
		"directhit":
			box(ci, -14, 10, 60, 6, Color("8d8878"))
			box(ci, 6, 9.4, 12, 7.2, TEAM_DARK[team], 0.7)
			plate(ci, 40, 8, 9, 10, 2, GUNMETAL)
			plate(ci, 12, 5.6, 16, 3.6, 1, GUNMETAL, 0.8)
		"flamethrower", "backburner":
			var tube := STEEL if id == "flamethrower" else TEAM[team].darkened(0.1)
			limb(ci, Vector2(6, 11), Vector2(20, 11), 3.2, tube)
			box(ci, 8, 5, 32, 4, STEEL_DARK)
			shape(ci, PackedVector2Array([Vector2(37, 4.5), Vector2(45, 2.5), Vector2(45, 11.5), Vector2(37, 9.5)]), GUNMETAL)
			ci.draw_circle(Vector2(47, 7), 1.8, Color("6fb0e6"))
		"sticky":
			box(ci, 14, 4, 24, 6, GUNMETAL)
			ellipse(ci, Vector2(18, 7), 7, 7, Color("5a6047"))
			for i in 6:
				ci.draw_circle(Vector2(18, 7) + Vector2.from_angle(TAU * i / 6.0) * 4.4, 1.2, edge(Color("5a6047")))
			box(ci, 35, 3, 4, 8, STEEL_DARK)
		"minigun", "tomislav":
			var c := STEEL_DARK if id == "minigun" else Color("6d5d40")
			var turn_angle: float = look.get("spin_angle", 0.0)
			var long := 27.0 if id == "minigun" else 34.0
			var order: Array[Vector2] = []
			for i in 6:
				var a := turn_angle + TAU * i / 6.0
				order.append(Vector2(sin(a), cos(a)))
			order.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.y < q.y)
			for q in order:
				box(ci, 24, 11 + q.x * 6.0 - 1.4, long, 2.8, STEEL.darkened(0.25 - q.y * 0.2), 0.7)
			plate(ci, 6, 2, 19, 18, 4, c)
			ellipse(ci, Vector2(14, 11), 5, 6, GUNMETAL, 0.8)
			plate(ci, 40, 3, 5, 16, 1.5, c)
			limb(ci, Vector2(10, 18), Vector2(10, 25), 4.5, Color("4f5640"))
		"shotgun", "frontier":
			box(ci, 14, 4.5, 28, 3, GUNMETAL)
			box(ci, 14, 8, 22, 2.6, STEEL_DARK)
			plate(ci, 21, 4, 9, 7.6, 1.5, WOOD if id == "shotgun" else Color("b08a4a"))
			shape(ci, PackedVector2Array([Vector2(1, 6), Vector2(14, 4.5), Vector2(14, 10.5), Vector2(1, 12)]), WOOD)
		"syringe":
			plate(ci, 8, 4, 16, 7, 2, STEEL)
			box(ci, 24, 6, 11, 2.6, STEEL_DARK)
			ellipse(ci, Vector2(16, 7), 4.2, 7, Color("7f9f68"))
		"crossbow":
			box(ci, 4, 5, 32, 4.4, WOOD)
			ci.draw_arc(Vector2(17, 7), 16, -1.1, 1.1, 14, edge(STEEL), 4.4, true)
			ci.draw_arc(Vector2(17, 7), 16, -1.1, 1.1, 14, STEEL, 2.4, true)
			var tip := Vector2.from_angle(1.1) * 16.0
			ci.draw_line(Vector2(17 + tip.x, 7 - tip.y), Vector2(14, 7), CREAM, 0.8)
			ci.draw_line(Vector2(17 + tip.x, 7 + tip.y), Vector2(14, 7), CREAM, 0.8)
		"rifle":
			box(ci, 20, 5.6, 42, 2.4, GUNMETAL, 1.0)
			shape(ci, PackedVector2Array([Vector2(-4, 4), Vector2(10, 5), Vector2(32, 5), Vector2(32, 9), Vector2(10, 9.5), Vector2(-4, 11)]), WOOD)
			limb(ci, Vector2(10, 3.4), Vector2(23, 3.4), 1.9, GUNMETAL, 0.8)
			ci.draw_circle(Vector2(24.4, 3.4), 1.2, TEAM_LIGHT[team])
		"huntsman":
			var pull: float = look.get("charge", 0.0) * 12.0
			ci.draw_arc(Vector2(12, 4), 24, -1.05, 1.05, 20, edge(WOOD), 5.2, true)
			ci.draw_arc(Vector2(12, 4), 24, -1.05, 1.05, 20, WOOD.lightened(0.12), 3.0, true)
			ci.draw_polyline(PackedVector2Array([Vector2(24, -17), Vector2(21 - pull, 4), Vector2(24, 25)]), Color(CREAM, 0.8), 1.0)
			ci.draw_line(Vector2(20 - pull, 4), Vector2(46 - pull, 4), CREAM.darkened(0.15), 1.8)
			shape(ci, PackedVector2Array([Vector2(45 - pull, 1.6), Vector2(51 - pull, 4), Vector2(45 - pull, 6.4)]), STEEL, 0.7)
		"revolver", "ambassador":
			var metal := STEEL if id == "revolver" else Color("b59a63")
			box(ci, 18, 5, 15 if id == "revolver" else 22, 3, metal, 1.0)
			ellipse(ci, Vector2(20, 6.5), 3.6, 3.4, STEEL_DARK, 0.9)
	if look.get("crit", false):
		glow(ci, Vector2(36, 8), 26, 18, Color(TEAM_LIGHT[team], 0.75))
	if not dead:
		_hand(ci, right, glove)
		_hand(ci, left, glove)


# --- robots, boss, buildings ------------------------------------------------

static func _white(col: Color, u: Unit) -> Color:
	return col if u.hit_flash <= 0.0 else col.lerp(Color.WHITE, 0.55)


const RUST := Color("80654c")

## Walking machines. sub: melee, ranged, giant (lanes); guard, brute (camps).
static func robot(ci: CanvasItem, pos: Vector2, angle: float, u: Unit, r: Rig) -> void:
	var camp := u.team == 2
	var coat := _white(TEAM[u.team] if not camp else Color("a07a35"), u)
	var metal := _white(STEEL if not camp else RUST, u)
	var joint := STEEL_DARK if not camp else Color("4c4036")
	var big := u.sub in ["giant", "brute"]
	var gun := u.sub in ["ranged", "guard"]
	var scale := u.radius / (19.0 if not big else 21.0) * (1.0 + r.squash)
	var base := Transform2D(angle, Vector2(scale, scale), 0.0, pos)
	var lean := r.lean.rotated(-angle) / maxf(1.0, scale)
	var drag := r.drag.rotated(-angle)
	var sway := r.sway()
	var wide := 9.5 if gun else 12.0

	# legs: the foot lifts, swings forward and stamps
	turn(ci, base * Transform2D(r.legs, Vector2.ZERO))
	for side: float in [-1.0, 1.0]:
		var f := r.foot(side > 0.0)
		var at := Vector2(signf(f.x) * pow(absf(f.x), 0.75) * 14.0, side * wide * 0.92)
		limb(ci, Vector2(-3, side * wide * 0.55), at, 2.6, joint, 0.9)
		var g := 1.0 + 0.22 * f.y
		plate(ci, at.x - 5.0 * g, at.y - 3.6 * g, 13.0 * g, 7.2 * g, 2.0, GUNMETAL.lightened(0.10 * f.y), 1.0)

	# a hit: wind up, strike through, come back
	var t := 1.0 - r.strike
	var punch := 0.0
	var turn_in := 0.0
	if r.strike > 0.0:
		punch = -5.0 * sin(t / 0.3 * PI * 0.5) if t < 0.3 else lerpf(-5.0, 13.0, ease((t - 0.3) / 0.25, 0.4)) if t < 0.55 else lerpf(13.0, 0.0, ease((t - 0.55) / 0.45, 0.6))
		turn_in = -punch * 0.032
	var torso := base * Transform2D(turn_in + sway * 0.20 + r.twist * 0.6, lean * 0.6 + Vector2(-absf(sway) * 1.0 + maxf(0.0, punch) * 0.25, sway * 2.3))

	# arms
	turn(ci, torso)
	if gun:
		var x := -r.kick * 0.8
		limb(ci, Vector2(0, -wide), Vector2(13 + x, -2), 2.4, joint, 0.9)
		limb(ci, Vector2(0, wide), Vector2(9 + x, 7), 2.4, joint, 0.9)
		plate(ci, 5 + x, 1.5, 12, 7, 1.5, joint, 0.9)
		box(ci, 16 + x, 3.4, 13, 3.2, GUNMETAL, 0.9)
		box(ci, 27 + x, 2.6, 3, 4.8, STEEL_DARK, 0.8)
	else:
		for side: float in [-1.0, 1.0]:
			var f := r.foot(side < 0.0)      # arms swing against the legs
			var hit := punch if side > 0.0 or big else -punch * 0.35
			var elbow := Vector2(4.0 + f.x * 3.0 + hit * 0.4, side * (wide + 5.0))
			var fist := Vector2(13.0 + f.x * 5.0 + hit, side * (wide + 1.0 - maxf(0.0, hit) * 0.45))
			limb(ci, Vector2(0, side * wide), elbow, 2.8, joint, 0.9)
			limb(ci, elbow, fist, 2.8, metal.darkened(0.15), 0.9)
			if big:
				plate(ci, fist.x - 4, fist.y - 5, 10, 10, 2.5, coat, 1.0)
				ci.draw_line(fist + Vector2(3, -3), fist + Vector2(3, 3), edge(coat), 1.2)
			else:
				for q: float in [-2.2, 2.2]:
					limb(ci, fist, fist + Vector2(5, q * 1.2), 1.4, STEEL_DARK, 0.7)

	# body: boiler on the back, round chest, shoulder plates
	turn(ci, torso * Transform2D(0.0, drag * 0.12))
	limb(ci, Vector2(-11, -4), Vector2(-11, 4), 5.0, joint)
	ellipse(ci, Vector2(-14, -4), 2.0, 2.0, Color("1c1d1f"), 0.8)
	turn(ci, torso)
	ellipse(ci, Vector2(-1.5, 0), 9.5 if gun else 11.0, wide + 0.5, metal)
	plate(ci, -8, -wide * 0.62, 12, wide * 1.24, 3.0, coat, 0.9)
	ci.draw_line(Vector2(-5, -wide * 0.45), Vector2(-5, wide * 0.45), Color(0, 0, 0, 0.3), 1.2)
	for side: float in [-1.0, 1.0]:
		ellipse(ci, Vector2(-0.5 + r.foot(side < 0.0).x * 1.2, side * wide), 5.6 if big else 4.6, 4.2 if big else 3.4, coat.lightened(0.06), 1.0)
		if big:
			ci.draw_circle(Vector2(-0.5, side * wide), 1.4, Color("c39a50"))

	# head: looks around while there is nothing to hit
	var look := 0.0 if u.target != null else sin(r.clock * 1.1) * 0.45 * (1.0 - 0.6 * r.gait)
	turn(ci, base * Transform2D(look, lean * 1.1 + Vector2(1.0 + maxf(0.0, punch) * 0.3, sway * 0.9)))
	limb(ci, Vector2(-4, 4), Vector2(-9, 6) + drag * 0.7, 0.6, joint, 0.5)       # antenna
	ci.draw_circle(Vector2(-9, 6) + drag * 0.7, 1.2, Color("d8674a"))
	if gun:
		ellipse(ci, Vector2(2, 0), 6.0, 5.4, metal.lightened(0.08), 1.0)
	else:
		plate(ci, -4, -5.6, 12, 11.2, 3.0, metal.lightened(0.08), 1.0)
	ci.draw_line(Vector2(6.2, -3.4), Vector2(6.2, 3.4), Color("f3cf7a") if not camp else Color("e88a4a"), 2.0)
	glow(ci, Vector2(8, 0), 7, 8, Color(1.0, 0.8, 0.4, 0.45))
	unturn(ci)


## One piece of a broken robot: 0 body, 1 head, 2 and 3 arms, 4 leg.
static func scrap(ci: CanvasItem, m: Transform2D, piece: int, team: int) -> void:
	var coat := (TEAM[team] if team < 2 else Color("a07a35")).darkened(0.25)
	var metal := (STEEL if team < 2 else RUST).darkened(0.25)
	turn(ci, m)
	match piece:
		0:
			ellipse(ci, Vector2.ZERO, 10.5, 11.5, metal)
			plate(ci, -7, -7, 11, 14, 3, coat, 0.9)
			ci.draw_line(Vector2(4, -4), Vector2(9, -7), GUNMETAL, 1.6)
			ci.draw_line(Vector2(4, 3), Vector2(10, 5), GUNMETAL, 1.6)
		1:
			plate(ci, -5, -5.4, 11, 10.8, 3, metal, 1.0)
			ci.draw_line(Vector2(4.4, -3), Vector2(4.4, 3), Color("4a4235"), 2.0)
		2, 3:
			limb(ci, Vector2(-7, 0), Vector2(1, 2), 2.5, STEEL_DARK, 0.9)
			limb(ci, Vector2(1, 2), Vector2(8, -1), 2.2, metal, 0.9)
		_:
			plate(ci, -6, -3.5, 13, 7, 2, GUNMETAL, 1.0)
	unturn(ci)


## wind: 0..1 while the stomp is coming.
static func boss(ci: CanvasItem, pos: Vector2, angle: float, u: Unit, r: Rig, wind: float) -> void:
	var shell := _white(Color("55525c"), u)
	var trim := _white(TEAM[2], u)
	var awake := u.target != null
	var time := r.clock
	var rise := 1.0 + r.squash + 0.09 * ease(wind, 0.5) + 0.006 * sin(time * 1.6)
	var jitter := Vector2(sin(time * 71.0), cos(time * 83.0)) * 2.2 * wind
	var lean := r.lean.rotated(-angle)
	# tracks stay on the ground
	turn(ci, Transform2D(angle + clampf(r.legs, -0.35, 0.35), pos))
	for y: float in [-1.0, 1.0]:
		plate(ci, -36, 58 * y - 13, 60, 26, 6, GUNMETAL, 1.8)
		var roll := fposmod(-r.walk * 16.7, 8.0)
		for i in 7:
			ci.draw_line(Vector2(-33 + i * 8 + roll, 58 * y - 11), Vector2(-33 + i * 8 + roll, 58 * y + 11), Color(0, 0, 0, 0.4), 2.2)
	var hull := Transform2D(angle, Vector2(rise, rise), 0.0, pos) * Transform2D(r.twist * 0.4, lean * 0.6 + jitter)
	for y: float in [-1.0, 1.0]:
		turn(ci, hull * Transform2D(0.0, Vector2(-r.kick * 1.3, 0)))
		box(ci, 6, 58 * y - 6, 46, 12, STEEL_DARK, 1.5)
		plate(ci, 44, 58 * y - 8, 11, 16, 3, GUNMETAL, 1.5)
		turn(ci, hull)
		plate(ci, -14, 58 * y - 10, 26, 20, 5, trim, 1.5)
	ellipse(ci, Vector2(-4, 0), 44, 51, shell, 1.8)
	ci.draw_arc(Vector2(-4, 0), 40, 0, TAU, 48, Color(0, 0, 0, 0.25), 2.0, true)
	for i in 12:
		ci.draw_circle(Vector2(-4, 0) + Vector2.from_angle(TAU * i / 12.0) * Vector2(39, 46), 1.9, edge(shell))
	plate(ci, -36, -22, 28, 44, 7, trim, 1.4)
	for i in 4:
		ci.draw_line(Vector2(-31, -13 + i * 9), Vector2(-14, -13 + i * 9), Color(1.0, 0.45, 0.2, 0.9) if wind > 0.0 else edge(trim), 2.6)
	# the eye moves on its own
	var eye := hull * Transform2D(0.0 if awake else sin(time * 0.5) * 0.25, lean * 0.5)
	turn(ci, eye)
	ellipse(ci, Vector2(14, 0), 25, 25, GUNMETAL, 1.8)
	ellipse(ci, Vector2(18, 0), 18, 19, STEEL, 1.2)
	ellipse(ci, Vector2(22, 0), 12, 14, Color("e0a640").lerp(Color("ff5a2e"), wind) if awake else Color("4a4030"), 1.4)
	if awake:
		var shut := 1.0 - 0.85 * maxf(0.0, sin(time * 1.3) - 0.97) / 0.03     # blinks
		flat(ci, Vector2(26, r.twist * -8.0), 3.4, 8.0 * shut, INK)
		glow(ci, Vector2(24, 0), 34 + 22 * wind, 34 + 22 * wind, Color(1.0, 0.72 - 0.35 * wind, 0.3, 0.35 + 0.1 * sin(time * 5.0) + 0.3 * wind))
	unturn(ci)


static func _octagon(ci: CanvasItem, c: Vector2, r: float, col: Color, ink := 1.6) -> void:
	var pts := PackedVector2Array()
	for i in 8:
		pts.append(c + Vector2.from_angle(TAU * (i + 0.5) / 8.0) * r)
	shape(ci, pts, col, ink)


static func tower(ci: CanvasItem, pos: Vector2, angle: float, u: Unit, open: bool, r: Rig) -> void:
	var time := r.clock
	if u.target == null:
		angle += sin(time * 0.45) * 0.55      # looks around
	var c := _white(TEAM[u.team], u)
	glow(ci, pos + Vector2(20, 26), 88, 78, Color(0, 0, 0, 0.55))
	_octagon(ci, pos + Vector2(0, 7), 56, Color("4b4a48"))
	_octagon(ci, pos, 54, Color("77756f"), 0.0)
	_octagon(ci, pos, 43, Color("5f5e5a"), 0.8)
	for i in 8:
		ci.draw_circle(pos + Vector2.from_angle(TAU * (i + 0.5) / 8.0) * 48, 2.2, Color("2e2e2e"))
	_octagon(ci, pos + Vector2(0, -4), 34, TEAM_DARK[u.team])
	turn(ci, Transform2D(angle, pos + Vector2(0, -12)))
	for y: float in [-11.0, 11.0]:
		var x := -r.kick * 1.5
		box(ci, 10 + x, y - 3.6, 44, 7.2, GUNMETAL, 1.3)
		plate(ci, 44 + x, y - 5.4, 12, 10.8, 2.5, STEEL_DARK, 1.2)
		ci.draw_line(Vector2(14 + x, y - 1.4), Vector2(42 + x, y - 1.4), Color(1, 1, 1, 0.12), 1.2)
	turn(ci, Transform2D(angle, pos + Vector2(0, -12)) * Transform2D(0.0, Vector2(-r.kick * 0.35, 0)))
	plate(ci, -25, -22, 44, 44, 11, c, 1.6)
	plate(ci, -20, -11, 18, 22, 4, STEEL_DARK, 1.0)
	for i in 3:
		ci.draw_line(Vector2(-17, -5 + i * 5), Vector2(-5, -5 + i * 5), INK, 1.8)
	ellipse(ci, Vector2(8, 0), 5.5, 6, Color("20262a"), 1.2)
	ci.draw_circle(Vector2(8.5, 0), 2.4, TEAM_LIGHT[u.team])
	unturn(ci)
	_armor(ci, pos, 68.0, u, open, time)


static func core(ci: CanvasItem, pos: Vector2, u: Unit, open: bool, time: float) -> void:
	var c := _white(TEAM[u.team], u)
	glow(ci, pos + Vector2(26, 34), 150, 136, Color(0, 0, 0, 0.55))
	_octagon(ci, pos + Vector2(0, 10), 98, Color("454543"), 2.0)
	_octagon(ci, pos, 96, Color("73716b"), 0.0)
	_octagon(ci, pos, 80, Color("55544f"), 1.0)
	for i in 8:
		var a := TAU * i / 8.0
		turn(ci, Transform2D(a, pos))
		plate(ci, 62, -11, 22, 22, 4, c if i % 2 == 0 else STEEL_DARK, 1.2)
		ci.draw_line(Vector2(66, -5), Vector2(66, 5), Color(0, 0, 0, 0.4), 2.0)
		limb(ci, Vector2(44, 0), Vector2(62, 0), 4.0, STEEL, 1.0)
	unturn(ci)
	ellipse(ci, pos + Vector2(0, -6), 52, 50, GUNMETAL, 1.8)
	ellipse(ci, pos + Vector2(0, -9), 42, 40, STEEL, 1.2)
	ellipse(ci, pos + Vector2(0, -10), 32, 30, TEAM_DARK[u.team], 1.4)
	var pulse := 0.5 + 0.5 * sin(time * 2.2)
	flat(ci, pos + Vector2(0, -10), 19, 18, c.lerp(TEAM_LIGHT[u.team], 0.3 + 0.5 * pulse))
	glow(ci, pos + Vector2(0, -10), 78, 74, Color(TEAM_LIGHT[u.team], 0.3 + 0.18 * pulse))
	for i in 3:
		var a := TAU * i / 3.0 + time * 0.5
		ci.draw_arc(pos + Vector2(0, -10), 26, a, a + 1.3, 12, Color(TEAM_LIGHT[u.team], 0.75), 2.0, true)
	_armor(ci, pos, 112.0, u, open, time)


## Lock = cannot be hurt yet. Broken ring = strong armor until friendly robots are close.
static func _armor(ci: CanvasItem, pos: Vector2, r: float, u: Unit, open: bool, time: float) -> void:
	if not open:
		var p := pos + Vector2(0, -8)
		_octagon(ci, p, 19, Color("1f2022"), 1.0)
		ci.draw_arc(p + Vector2(0, -3), 5, PI, TAU, 14, CREAM, 2.2, true)
		ci.draw_rect(Rect2(p.x - 7, p.y - 3, 14, 10), CREAM)
		ci.draw_rect(Rect2(p.x - 1, p.y, 2, 4), INK)
	elif u.cover == 0:
		for i in 4:
			var a := TAU * i / 4.0 + time * 0.25
			ci.draw_arc(pos, r, a, a + 1.1, 20, Color(CREAM, 0.4), 1.8, true)


static func building(ci: CanvasItem, pos: Vector2, angle: float, u: Unit, time: float, r: Rig) -> void:
	var c := _white(TEAM[u.team], u)
	glow(ci, pos + Vector2(8, 12), 42, 34, Color(0, 0, 0, 0.5))
	if u.build_t > 0.0:
		var part := 1.0 - u.build_t / u.build_total
		plate(ci, pos.x - 20, pos.y - 16, 40, 32, 3, c)
		plate(ci, pos.x - 15, pos.y - 11, 30, 22, 2, c.darkened(0.2), 0.8)
		ci.draw_rect(Rect2(pos.x - 5, pos.y - 15, 10, 3), STEEL)
		ci.draw_arc(pos, 32, 0, TAU, 32, Color(0, 0, 0, 0.45), 4.0, true)
		ci.draw_arc(pos, 32, -PI * 0.5, -PI * 0.5 + TAU * part, 32, CREAM, 2.4, true)
		return
	match u.kind:
		Unit.Kind.SENTRY:
			var s := 0.8 if u.sub == "mini" else 1.1
			for i in 3:
				var a := TAU * i / 3.0 + 0.5
				limb(ci, pos, pos + Vector2.from_angle(a) * 25 * s, 2.6 * s, STEEL_DARK)
				ellipse(ci, pos + Vector2.from_angle(a) * 26 * s, 4.6 * s, 4 * s, GUNMETAL, 1.0)
			if u.target == null:
				angle += sin(r.clock * 1.4) * 0.7      # looks for enemies
			turn(ci, Transform2D(angle, Vector2(s, s), 0.0, pos + Vector2(0, -5)))
			for y: float in [-8.0, 8.0]:
				var x := -r.kick * (1.0 if (sin(r.clock * 48.0) > 0.0) == (y > 0.0) else 0.3)
				box(ci, 6 + x, y - 2.2, 27, 4.4, GUNMETAL, 1.0)
				box(ci, 28 + x, y - 3, 6, 6, STEEL_DARK, 0.9)
			plate(ci, -15, -12, 25, 24, 4, c)
			if u.sub == "mini":
				ellipse(ci, Vector2(-4, 0), 4.4, 4.4, GOLD if fmod(time, 0.8) < 0.4 else GOLD.darkened(0.5), 1.0)
			else:
				plate(ci, -12, -7, 12, 14, 2, STEEL, 0.9)
			ci.draw_circle(Vector2(6, 0), 2.4, Color("f3cf7a"))
			unturn(ci)
			if u.ammo < 1.0:
				label(ci, pos + Vector2(0, -60), "No ammo", 15, GOLD, 1, 4)
		Unit.Kind.DISPENSER:
			plate(ci, pos.x - 18, pos.y - 27, 36, 44, 4, c)
			plate(ci, pos.x - 14, pos.y - 23, 28, 16, 2, STEEL_DARK, 0.9)
			ci.draw_rect(Rect2(pos.x - 11, pos.y - 20, 22, 10), Color("172019"))
			ci.draw_rect(Rect2(pos.x - 9, pos.y - 16, 18 * (0.6 + 0.4 * sin(time * 2.0)), 2.5), GREEN)
			ci.draw_rect(Rect2(pos.x - 2, pos.y - 2, 4, 14), CREAM)
			ci.draw_rect(Rect2(pos.x - 7, pos.y + 3, 14, 4), CREAM)
		Unit.Kind.TELEPORTER:
			pad(ci, pos, u.team, time, u.atk_t <= 0.0)


static func pad(ci: CanvasItem, pos: Vector2, team: int, time: float, ready: bool) -> void:
	_octagon(ci, pos, 31, GUNMETAL, 1.4)
	_octagon(ci, pos, 24, STEEL_DARK, 0.8)
	ellipse(ci, pos, 16, 15, TEAM_DARK[team], 1.0)
	if ready:
		glow(ci, pos, 40, 38, Color(TEAM_LIGHT[team], 0.4))
		for i in 3:
			var a := time * 4.0 + TAU * i / 3.0
			ci.draw_arc(pos, 19, a, a + 1.2, 10, TEAM_LIGHT[team], 2.2, true)


# --- objectives -------------------------------------------------------------

## The intelligence briefcase.
static func intel(ci: CanvasItem, pos: Vector2, angle: float, scale: float) -> void:
	turn(ci, Transform2D(angle, Vector2(scale, scale), 0.0, pos))
	limb(ci, Vector2(-4, -11), Vector2(4, -11), 1.5, LEATHER, 0.8)
	plate(ci, -15, -10, 30, 20, 2.5, Color("8d5f38"))
	ci.draw_line(Vector2(-15, -2), Vector2(15, -2), Color(0, 0, 0, 0.35), 1.2)
	for x: float in [-9.0, 7.0]:
		box(ci, x, -4, 3, 4, Color("c9a55c"), 0.6)
	shape(ci, PackedVector2Array([Vector2(3, 10), Vector2(12, 8), Vector2(14, 14), Vector2(5, 16)]), CREAM, 0.6)
	unturn(ci)


## Floor plate of a supply point with ammo boxes in the middle.
static func supply(ci: CanvasItem, pos: Vector2, team: int, taker: int, part: float, fight: bool, r: float, time: float) -> void:
	var light := TEAM_LIGHT[team] if team >= 0 else CREAM.darkened(0.15)
	flat(ci, pos, r, r, Color(TEAM_DARK[team] if team >= 0 else Color("2a2a2a"), 0.42))
	ring(ci, pos, r, Color(light, 0.75), 3.0)
	ring(ci, pos, r - 9, Color(light, 0.3), 1.2)
	for i in 8:
		var d := Vector2.from_angle(TAU * i / 8.0)
		ci.draw_line(pos + d * (r - 16), pos + d * (r - 28), Color(light, 0.45), 3.0)
	if part > 0.0:
		ci.draw_arc(pos, r + 8, -PI * 0.5, -PI * 0.5 + TAU * part, 64, TEAM_LIGHT[taker], 7.0, true)
	if fight:
		ring(ci, pos, r + 8, Color(GOLD, 0.45 + 0.35 * sin(time * 9.0)), 4.0)
	_octagon(ci, pos, 44, Color("55544f"))
	_octagon(ci, pos, 37, Color("6d6b65"), 0.8)
	for i in 8:
		ci.draw_circle(pos + Vector2.from_angle(TAU * (i + 0.5) / 8.0) * 38.0, 1.6, Color("3a3936"))
	for x: float in [-13.0, 0.0, 13.0]:      # three painted bullets
		ci.draw_rect(Rect2(pos.x + x - 4, pos.y - 5, 8, 19), light)
		ci.draw_circle(pos + Vector2(x, -7), 4.0, light)
		ci.draw_rect(Rect2(pos.x + x - 4, pos.y + 9, 8, 1.6), Color("55544f"))
	if team >= 0:
		glow(ci, pos, 70, 70, Color(light, 0.22 + 0.08 * sin(time * 2.0)))


## Oil, tyres and a barrel where camp robots live.
static func camp_floor(ci: CanvasItem, pos: Vector2, side: float) -> void:
	glow(ci, pos, 150, 130, Color(0.07, 0.06, 0.05, 0.62))
	glow(ci, pos + Vector2(40 * side, -20), 60, 44, Color(0.03, 0.03, 0.04, 0.6))
	for q: Vector2 in [Vector2(-84 * side, -44), Vector2(-70 * side, -66)]:
		ellipse(ci, pos + q, 14, 14, Color("2b2c2e"))
		ellipse(ci, pos + q, 6, 6, Color("55544f"), 0.8)
	plate(ci, pos.x + 62 * side - 14, pos.y - 66, 28, 18, 3, Color("4d4a44"), 0.8)
