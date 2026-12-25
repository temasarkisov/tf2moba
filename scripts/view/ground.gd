class_name Ground
extends RefCounted
## Materials of the map: ground, water, dirt on walls, worn paint.
## Shadows are calculated once from the map and kept in a small picture (the "mask").

const PX := 10.0        # one mask pixel = 10 map units
const SHADOW := Vector2(3.4, 4.6)   # how far a wall throws its shadow, in mask pixels

const GROUND_CODE := "
shader_type canvas_item;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D mask : repeat_disable, filter_linear;   // r shadow, g water, b near a wall
uniform float red_bottom = 1.0;
uniform vec2 size;
uniform vec2 lanes;   // x of both lanes
varying vec2 w;

void vertex() { w = VERTEX; }

float seam(float x, float width) { return 1.0 - smoothstep(0.0, width, abs(x)); }

void fragment() {
	vec2 warp = vec2(texture(noise, w / 900.0).r, texture(noise, w / 900.0 + 0.37).r) - 0.5;
	float big = texture(noise, w / 1500.0 + warp * 0.2).r;
	float mid = texture(noise, w / 420.0 + 0.2).r;
	float fine = texture(noise, w / 130.0).r;
	float grit = texture(noise, w / 47.0).r;
	float lane = min(abs(w.x - lanes.x), abs(w.x - lanes.y));
	float road = 1.0 - smoothstep(205.0, 262.0, lane + (mid - 0.5) * 90.0);

	// RED side: dry earth, with wheel tracks on the lanes
	vec3 dirt = mix(vec3(0.485, 0.37, 0.255), vec3(0.61, 0.485, 0.345), smoothstep(0.25, 0.75, big));
	dirt = mix(dirt, vec3(0.37, 0.335, 0.21), smoothstep(0.54, 0.74, mid) * 0.5 * (1.0 - road));
	dirt = mix(dirt, vec3(0.67, 0.55, 0.41), road * 0.62);
	float track = seam(abs(lane - 88.0) - 6.0, 26.0) * smoothstep(0.3, 0.6, mid);
	dirt *= 1.0 - 0.13 * track * road;
	dirt *= 0.84 + 0.32 * fine;
	dirt *= 0.90 + 0.20 * grit;
	dirt *= 1.0 - 0.28 * smoothstep(0.66, 0.74, texture(noise, w / 210.0 + 0.61).r * 0.5 + grit * 0.5);

	// BLU side: concrete slabs, with asphalt on the lanes
	vec3 slab = mix(vec3(0.47, 0.505, 0.51), vec3(0.58, 0.605, 0.60), smoothstep(0.25, 0.75, big));
	vec2 cell = floor(w / 160.0);
	slab *= 0.95 + 0.10 * fract(sin(dot(cell, vec2(12.7, 78.2))) * 437.5);
	vec2 q = abs(fract(w / 160.0) - 0.5) * 160.0;
	float cut = max(seam(80.0 - q.x, 2.6), seam(80.0 - q.y, 2.6));
	slab *= 1.0 - 0.34 * cut * (1.0 - road);
	vec3 asphalt = vec3(0.40, 0.43, 0.445) * (0.9 + 0.25 * big);
	slab = mix(slab, asphalt, road * 0.8);
	slab *= 1.0 - 0.17 * smoothstep(0.55, 0.85, mid);
	slab *= 0.88 + 0.24 * fine;
	slab *= 0.92 + 0.16 * grit;

	float to_red = (w.y - size.y * 0.5) * (red_bottom * 2.0 - 1.0);
	float red = smoothstep(-34.0, 34.0, to_red + (mid - 0.5) * 260.0 + (fine - 0.5) * 70.0);
	vec3 col = mix(slab, dirt, red);

	vec3 m = texture(mask, w / size).rgb;
	col *= 1.0 - 0.34 * m.b;
	// water in a channel with a stone edge
	float bank = smoothstep(0.10, 0.24, m.g);
	float wet = smoothstep(0.44, 0.52, m.g);
	vec3 stone = mix(vec3(0.33, 0.335, 0.33), vec3(0.36, 0.30, 0.235), red) * (0.8 + 0.4 * fine);
	col = mix(col, stone, bank);
	float deep = smoothstep(0.5, 0.95, m.g);
	vec2 flow = vec2(TIME * 0.012, TIME * 0.007);
	float wave = texture(noise, w / 260.0 + flow).r + texture(noise, w / 190.0 - flow * 1.3).r;
	vec3 water = mix(vec3(0.17, 0.27, 0.27), vec3(0.085, 0.175, 0.20), deep);
	water += vec3(0.20, 0.25, 0.24) * smoothstep(1.12, 1.36, wave) * 0.55;
	water *= 1.0 - 0.45 * (1.0 - smoothstep(0.52, 0.72, m.g));
	col = mix(col, water, wet);
	col = mix(col, col * vec3(0.40, 0.42, 0.52), m.r);

	// outside of the map
	vec2 out_by = max(max(-w, w - size), vec2(0.0));
	col *= mix(1.0, 0.25, smoothstep(0.0, 90.0, max(out_by.x, out_by.y)));
	COLOR = vec4(col, 1.0);
}
"

## Dirt and rain marks on roofs and walls.
const GRIT_CODE := "
shader_type canvas_item;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
varying vec2 w;
void vertex() { w = VERTEX; }
void fragment() {
	float a = texture(noise, w / 380.0).r;
	float b = texture(noise, w / 90.0).r;
	float c = texture(noise, w / vec2(40.0, 420.0)).r;
	COLOR.rgb *= (0.78 + 0.42 * a) * (0.88 + 0.24 * b) * (0.92 + 0.16 * c);
}
"

## Paint on the ground that is partly gone.
const PAINT_CODE := "
shader_type canvas_item;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
varying vec2 w;
void vertex() { w = VERTEX; }
void fragment() {
	float n = texture(noise, w / 240.0).r * 0.6 + texture(noise, w / 60.0).r * 0.4;
	COLOR.a *= 1.0 - 0.8 * smoothstep(0.44, 0.62, n);
}
"

static var _noise: ImageTexture
static var _mask: ImageTexture


static func material(code: String) -> ShaderMaterial:
	var s := Shader.new()
	s.code = code
	var m := ShaderMaterial.new()
	m.shader = s
	m.set_shader_parameter("noise", noise())
	return m


static func ground_material(arena: Arena, red_at_bottom: bool) -> ShaderMaterial:
	var m := material(GROUND_CODE)
	if _mask == null:
		_mask = _make_mask(arena)
	m.set_shader_parameter("mask", _mask)
	m.set_shader_parameter("size", Arena.SIZE)
	m.set_shader_parameter("lanes", Vector2(Arena.LANE_X[0], Arena.LANE_X[1]))
	m.set_shader_parameter("red_bottom", 1.0 if red_at_bottom else 0.0)
	return m


static func noise() -> ImageTexture:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.seed = 7
		n.frequency = 0.012
		n.fractal_octaves = 5
		var img := n.get_seamless_image(512, 512)
		img.generate_mipmaps()
		_noise = ImageTexture.create_from_image(img)
	return _noise


static func _make_mask(arena: Arena) -> ImageTexture:
	var wide := int(Arena.SIZE.x / PX)
	var high := int(Arena.SIZE.y / PX)
	var t := int(Arena.TILE / PX)
	var shadow := Image.create_empty(wide, high, false, Image.FORMAT_L8)
	var water := Image.create_empty(wide, high, false, Image.FORMAT_L8)
	var near := Image.create_empty(wide, high, false, Image.FORMAT_L8)
	for r in Arena.ROWS:
		for c in Arena.COLS:
			var q := Rect2i(c * t, r * t, t, t)
			match arena.tile(c, r):
				Arena.WALL:
					near.fill_rect(q, Color.WHITE)
					for i in 6:
						shadow.fill_rect(Rect2i(q.position + Vector2i(SHADOW * i / 5.0), q.size), Color.WHITE)
				Arena.WATER:
					water.fill_rect(q, Color.WHITE)
	var a := _blur(shadow.get_data(), wide, high, 1)
	var b := _blur(water.get_data(), wide, high, 2)
	var d := _blur(near.get_data(), wide, high, 5)
	var rgb := PackedByteArray()
	rgb.resize(wide * high * 3)
	for i in wide * high:
		rgb[i * 3] = a[i]
		rgb[i * 3 + 1] = b[i]
		rgb[i * 3 + 2] = d[i]
	return ImageTexture.create_from_image(Image.create_from_data(wide, high, false, Image.FORMAT_RGB8, rgb))


## Box blur in two passes. r is the radius in pixels.
static func _blur(src: PackedByteArray, wide: int, high: int, r: int) -> PackedByteArray:
	var part := r * 2 + 1
	for way in 2:
		var out := PackedByteArray()
		out.resize(src.size())
		var lines := high if way == 0 else wide
		var length := wide if way == 0 else high
		var next := 1 if way == 0 else wide
		for l in lines:
			var start := l * (wide if way == 0 else 1)
			var sum := 0
			for i in range(-r, r + 1):
				sum += src[start + clampi(i, 0, length - 1) * next]
			for i in length:
				out[start + i * next] = sum / part
				sum += src[start + mini(i + r + 1, length - 1) * next] - src[start + maxi(i - r, 0) * next]
		src = out
	return src
