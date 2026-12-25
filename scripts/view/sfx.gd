class_name Sfx
extends Node
## Small sounds made in code at start-up. No sound files needed.

const RATE := 22050
const GAP_MS := 45   # the same sound does not repeat faster than this

var muted := false
var _bank := {}
var _last := {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	for i in 14:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	# length, start pitch, end pitch, noise 0..1, volume
	_bank = {
		"gun": _make(0.10, 190, 70, 0.75, 0.5),
		"light": _make(0.05, 420, 200, 0.6, 0.3),
		"rocket": _make(0.30, 160, 60, 0.8, 0.45),
		"boom": _make(0.50, 90, 32, 0.8, 0.8),
		"rifle": _make(0.28, 300, 50, 0.7, 0.7),
		"swing": _make(0.12, 500, 250, 0.9, 0.22),
		"hit": _make(0.07, 1250, 1050, 0.0, 0.22),
		"crit": _make(0.16, 1500, 900, 0.05, 0.35),
		"hurt": _make(0.12, 180, 110, 0.35, 0.4),
		"kill": _make(0.32, 700, 1400, 0.0, 0.32),
		"die": _make(0.45, 320, 60, 0.3, 0.45),
		"heal": _make(0.16, 600, 900, 0.0, 0.2),
		"ammo": _make(0.09, 900, 1250, 0.1, 0.25),
		"dash": _make(0.18, 300, 700, 0.85, 0.28),
		"build": _make(0.12, 240, 420, 0.3, 0.35),
		"warp": _make(0.40, 300, 1300, 0.05, 0.28),
		"empty": _make(0.04, 900, 700, 0.3, 0.2),
		"horn": _make(0.80, 220, 262, 0.02, 0.4),
		"level": _make(0.55, 440, 990, 0.0, 0.32),
		"pick": _make(0.22, 660, 1100, 0.0, 0.28),
		"clank": _make(0.09, 260, 120, 0.5, 0.2),
		"click": _make(0.04, 700, 900, 0.0, 0.2),
	}


func _make(secs: float, f0: float, f1: float, noise: float, vol: float) -> AudioStreamWAV:
	var n := int(secs * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f0 * 13 + f1)
	var phase := 0.0
	var soft := 0.0
	for i in n:
		var k := float(i) / n
		phase += lerpf(f0, f1, k) / RATE
		soft = lerpf(soft, rng.randf_range(-1.0, 1.0), 0.35)
		var tone := sin(phase * TAU) * 0.8 + sin(phase * TAU * 2.0) * 0.2
		var env := minf(1.0, i / 60.0) * pow(1.0 - k, 2.2)
		var v := clampf((tone * (1.0 - noise) + soft * 1.6 * noise) * env * vol, -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	return s


## distance: how far from the screen center it happened, in map pixels.
func play(sound: String, distance := 0.0, pitch := 1.0) -> void:
	if muted or distance > 1500.0:
		return
	var now := Time.get_ticks_msec()
	if now - _last.get(sound, -1000) < GAP_MS:
		return
	_last[sound] = now
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = _bank[sound]
	p.volume_db = -7.0 - distance / 65.0
	p.pitch_scale = pitch * randf_range(0.95, 1.05)
	p.play()
