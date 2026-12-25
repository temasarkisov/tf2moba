class_name Arena
extends RefCounted
## The map. Only the top-left quarter is written by hand; the rest is mirrored,
## so both teams and both lanes are always exactly equal.

const TILE := 80.0
const COLS := 36
const ROWS := 58
const SIZE := Vector2(COLS, ROWS) * TILE
const CELL := 40.0  # path-finding cell

enum { GROUND, WALL, WATER, BUSH }

## # wall   w water (stops feet, not bullets)   b bush   . ground
## Keep columns 6-11 free: that is the lane where robots walk.
## Every passage must be at least 2 tiles wide, or bots cannot use it.
const QUARTER: Array[String] = [
	"#####.............",
	"####..............",
	"###...............",
	"##................",
	"#.................",
	"#.................",
	"#.................",
	"..................",
	"##................",
	"##..........###...",
	"bb..........###...",
	"bb............bb..",
	"bb............bb..",
	"..................",
	"##..............##",
	"##..............##",
	"............##....",
	"....bb......##....",
	"....bb..........bb",
	"###.............bb",
	"###.........##..bb",
	"............##....",
	"..................",
	"bb.............www",
	"bb..........bbww..",
	"............bb....",
	"##................",
	"............##....",
	"............##....",
]

const LANE_X: Array[float] = [720.0, 2160.0]
const TOWER_X: Array[float] = [520.0, 2360.0]
const BOSS_POS := SIZE * 0.5
const BASE_RADIUS := 330.0

var tiles := PackedByteArray()
var bush_ids := PackedInt32Array()
var bush_count := 0
var nav := AStarGrid2D.new()


func _init() -> void:
	tiles.resize(COLS * ROWS)
	bush_ids.resize(COLS * ROWS)
	bush_ids.fill(-1)
	for r in ROWS:
		var line: String = QUARTER[r if r < ROWS / 2 else ROWS - 1 - r]
		for c in COLS:
			var v := GROUND
			match line[c if c < COLS / 2 else COLS - 1 - c]:
				"#": v = WALL
				"w": v = WATER
				"b": v = BUSH
			tiles[r * COLS + c] = v
	_label_bushes()
	_build_nav()


# --- places -----------------------------------------------------------------

## Team 0 lives at the bottom, team 1 at the top.
static func side(team: int, y_from_own_edge: float) -> float:
	return SIZE.y - y_from_own_edge if team == 0 else y_from_own_edge


static func spawn_pos(team: int) -> Vector2:
	return Vector2(SIZE.x * 0.5, side(team, 200))


static func core_pos(team: int) -> Vector2:
	return Vector2(SIZE.x * 0.5, side(team, 580))


static func tower_pos(team: int, lane: int, tier: int) -> Vector2:
	return Vector2(TOWER_X[lane], side(team, 1720 if tier == 0 else 960))


static func pad_pos(team: int) -> Vector2:
	return Vector2(SIZE.x * 0.5 + 210, side(team, 200))


## The two supply points: left and right end of the middle line.
static func point_pos(i: int) -> Vector2:
	return Vector2(240.0 if i == 0 else SIZE.x - 240.0, SIZE.y * 0.5)


## Four robot camps, one in each quarter between the lanes.
static func camp_pos(i: int) -> Vector2:
	return Vector2(1200.0 if i % 2 == 0 else SIZE.x - 1200.0, side(i / 2, 1520))


## Direction "towards the enemy" for a team.
static func forward(team: int) -> Vector2:
	return Vector2(0, -1 if team == 0 else 1)


static func lane_path(team: int, lane: int) -> PackedVector2Array:
	var x := LANE_X[lane]
	return PackedVector2Array([
		Vector2(x, side(team, 640)), Vector2(x, side(1 - team, 640)), core_pos(1 - team)])


# --- tiles ------------------------------------------------------------------

func tile(c: int, r: int) -> int:
	if c < 0 or r < 0 or c >= COLS or r >= ROWS:
		return WALL
	return tiles[r * COLS + c]


func tile_at(p: Vector2) -> int:
	return tile(floori(p.x / TILE), floori(p.y / TILE))


func bush_at(p: Vector2) -> int:
	var c := floori(p.x / TILE)
	var r := floori(p.y / TILE)
	if c < 0 or r < 0 or c >= COLS or r >= ROWS:
		return -1
	return bush_ids[r * COLS + c]


func _label_bushes() -> void:
	for start in tiles.size():
		if tiles[start] != BUSH or bush_ids[start] >= 0:
			continue
		var stack: Array[int] = [start]
		bush_ids[start] = bush_count
		while not stack.is_empty():
			var i: int = stack.pop_back()
			var c := i % COLS
			var r := i / COLS
			for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if tile(c + d.x, r + d.y) == BUSH:
					var j := (r + d.y) * COLS + c + d.x
					if bush_ids[j] < 0:
						bush_ids[j] = bush_count
						stack.append(j)
		bush_count += 1


# --- collision --------------------------------------------------------------

## Pushes a circle out of walls and water. Returns the corrected position.
func resolve(p: Vector2, radius: float) -> Vector2:
	p.x = clampf(p.x, radius, SIZE.x - radius)
	p.y = clampf(p.y, radius, SIZE.y - radius)
	for _pass in 3:
		var best_depth := 0.0
		var best_push := Vector2.ZERO
		for r in range(floori((p.y - radius) / TILE), floori((p.y + radius) / TILE) + 1):
			for c in range(floori((p.x - radius) / TILE), floori((p.x + radius) / TILE) + 1):
				var t := tile(c, r)
				if t != WALL and t != WATER:
					continue
				var lo := Vector2(c, r) * TILE
				var near := p.clamp(lo, lo + Vector2(TILE, TILE))
				var d := p - near
				var push: Vector2
				if d == Vector2.ZERO:
					# Center is inside the tile: leave by the closest side.
					var l := p.x - lo.x
					var u := p.y - lo.y
					var m := minf(minf(l, TILE - l), minf(u, TILE - u))
					if m == l: push = Vector2(-l - radius, 0)
					elif m == TILE - l: push = Vector2(TILE - l + radius, 0)
					elif m == u: push = Vector2(0, -u - radius)
					else: push = Vector2(0, TILE - u + radius)
				else:
					var depth := radius - d.length()
					if depth <= 0.0:
						continue
					push = d.normalized() * depth
				if push.length() > best_depth:
					best_depth = push.length()
					best_push = push
		if best_depth <= 0.0:
			break
		p += best_push
	return p


## First wall point on the way from a to b (or b if nothing is in the way).
func raycast(a: Vector2, b: Vector2) -> Vector2:
	var d := b - a
	var c := floori(a.x / TILE)
	var r := floori(a.y / TILE)
	var end_c := floori(b.x / TILE)
	var end_r := floori(b.y / TILE)
	var sc := 1 if d.x > 0 else -1
	var sr := 1 if d.y > 0 else -1
	var tdx := absf(TILE / d.x) if d.x != 0.0 else INF
	var tdy := absf(TILE / d.y) if d.y != 0.0 else INF
	var tx := (((c + (1 if sc > 0 else 0)) * TILE - a.x) / d.x) if d.x != 0.0 else INF
	var ty := (((r + (1 if sr > 0 else 0)) * TILE - a.y) / d.y) if d.y != 0.0 else INF
	var t := 0.0
	for _i in 200:
		if tile(c, r) == WALL:
			return a + d * t
		if c == end_c and r == end_r:
			return b
		if tx < ty:
			t = tx
			tx += tdx
			c += sc
		else:
			t = ty
			ty += tdy
			r += sr
		if t > 1.0:
			return b
	return b


func clear_shot(a: Vector2, b: Vector2) -> bool:
	return raycast(a, b) == b


# --- path finding -----------------------------------------------------------

func _build_nav() -> void:
	nav.region = Rect2i(0, 0, int(SIZE.x / CELL), int(SIZE.y / CELL))
	nav.cell_size = Vector2(CELL, CELL)
	nav.offset = Vector2(CELL, CELL) * 0.5
	nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	nav.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	nav.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	nav.update()
	for y in nav.region.size.y:
		for x in nav.region.size.x:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) * CELL
			if not resolve(p, 28.0).is_equal_approx(p):
				nav.set_point_solid(Vector2i(x, y), true)


## Towers and cores block paths while they stand.
func set_blocked(p: Vector2, radius: float, blocked: bool) -> void:
	var n := ceili(radius / CELL)
	var center := cell_of(p)
	for y in range(-n, n + 1):
		for x in range(-n, n + 1):
			var id := center + Vector2i(x, y)
			if nav.region.has_point(id) and nav.get_point_position(id).distance_to(p) < radius:
				nav.set_point_solid(id, blocked)


func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(
		clampi(floori(p.x / CELL), 0, nav.region.size.x - 1),
		clampi(floori(p.y / CELL), 0, nav.region.size.y - 1))


func free_cell(p: Vector2) -> Vector2i:
	var start := cell_of(p)
	if not nav.is_point_solid(start):
		return start
	var best := start
	var best_d := INF
	for ring in range(1, 14):
		for y in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring:
					continue
				var id := start + Vector2i(x, y)
				if not nav.region.has_point(id) or nav.is_point_solid(id):
					continue
				var d := nav.get_point_position(id).distance_squared_to(p)
				if d < best_d:
					best_d = d
					best = id
		if best_d < INF:
			break
	return best


## A place near p where a hero can stand. Used for jumps and teleports.
func free_point(p: Vector2) -> Vector2:
	p = p.clamp(Vector2(30, 30), SIZE - Vector2(30, 30))
	if not nav.is_point_solid(cell_of(p)):
		return resolve(p, 28.0)
	return nav.get_point_position(free_cell(p))


func walkable_line(a: Vector2, b: Vector2) -> bool:
	var n := ceili(a.distance_to(b) / 24.0)
	for i in range(1, n + 1):
		if nav.is_point_solid(cell_of(a.lerp(b, float(i) / n))):
			return false
	return true


func find_path(a: Vector2, b: Vector2) -> PackedVector2Array:
	return nav.get_point_path(free_cell(a), free_cell(b), true)
