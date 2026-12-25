class_name Rig
extends RefCounted
## How one body moves on the screen. The rules only know a place and an angle; everything else
## (steps, weight, recoil, loose parts) is made here with small springs. Only for drawing.
## Vectors are in view space, angles are relative to the direction the body aims.

var walk := 0.0            # step phase: one full turn = two steps
var gait := 0.0            # 0 = stands, 1 = walks
var legs := 0.0            # legs go where the body moves, not where it aims
var back := false          # walks backwards
var lean := Vector2.ZERO   # the upper body moves a few pixels ahead of the feet
var drag := Vector2.ZERO   # coats, bags and antennas follow later
var twist := 0.0           # shoulders follow a fast turn a bit later
var kick := 0.0            # recoil, in pixels
var squash := 0.0          # bigger or smaller for a moment: landing, heavy steps
var strike := 0.0          # 1 -> 0 while a robot hits
var reload := 0.0          # 0..1: how much the weapon is tilted for reloading
var hand := 0.0            # 0..1: the left hand is away from the weapon
var air := 0.0
var speed := 0.0
var stepped := false       # a foot touched the ground in this frame
var clock := 0.0
var step_rate := 0.06      # step phase per pixel
var heavy := false
var health := 1.0           # the light part of a health bar, follows slowly

var _lean_v := Vector2.ZERO
var _drag_v := Vector2.ZERO
var _kick_v := 0.0
var _squash_v := 0.0
var _vel := Vector2.ZERO
var _pos := Vector2.INF
var _aim := 0.0


## seed_id: robots of one wave must not walk like one machine.
func _init(seed_id := 0) -> void:
	clock = fmod(seed_id * 1.37, 9.0)
	walk = fmod(seed_id * 2.4, TAU)
	step_rate *= 1.0 + 0.12 * sin(seed_id * 5.1)


func step(dt: float, pos: Vector2, aim: float, flying := false) -> void:
	dt = clampf(dt, 0.001, 0.05)
	clock += dt
	if _pos == Vector2.INF or _pos.distance_to(pos) > 150.0:   # first time, or a teleport
		_pos = pos
		_aim = aim
	_vel = _vel.lerp((pos - _pos) / dt, 1.0 - exp(-16.0 * dt))
	_pos = pos
	speed = _vel.length()
	gait = lerpf(gait, clampf(speed / 100.0, 0.0, 1.0) * (0.0 if flying else 1.0), 1.0 - exp(-10.0 * dt))

	# the body turns first, the legs stay where they are and then follow
	var turned := angle_difference(_aim, aim)
	_aim = aim
	legs -= turned
	twist = clampf(twist - turned * 0.7, -0.5, 0.5) * exp(-9.0 * dt)
	var want := 0.0
	if speed > 25.0:
		want = angle_difference(aim, _vel.angle())
		back = absf(want) > (1.7 if back else 2.1)
		if back:
			want = angle_difference(PI, want)
	legs = clampf(lerp_angle(legs, clampf(want, -1.25, 1.25), 1.0 - exp(-11.0 * dt)), -1.4, 1.4)
	var before := floorf(walk / PI)
	walk += speed * dt * step_rate * (-1.0 if back else 1.0) * (0.0 if flying else 1.0)
	stepped = floorf(walk / PI) != before and gait > 0.4
	if stepped and heavy:
		_squash_v -= 0.35

	# small equal steps, so a slow computer shows the same movement
	var n := ceili(dt * 120.0)
	for i in n:
		_springs(dt / n)
	strike = maxf(0.0, strike - dt / 0.38)
	if air > 0.5 and not flying:
		_squash_v -= 2.4                  # landing
		air = 0.45
	air = lerpf(air, 1.0 if flying else 0.0, 1.0 - exp(-12.0 * dt))


func _springs(dt: float) -> void:
	_lean_v += ((_vel * 0.015).limit_length(6.0) - lean) * (90.0 if heavy else 170.0) * dt - _lean_v * (9.0 if heavy else 15.0) * dt
	lean = (lean + _lean_v * dt).limit_length(11.0)
	_drag_v += ((_vel * -0.026).limit_length(8.0) - drag) * 75.0 * dt - _drag_v * 7.0 * dt
	drag = (drag + _drag_v * dt).limit_length(12.0)
	_kick_v += -kick * 190.0 * dt - _kick_v * 20.0 * dt
	kick = clampf(kick + _kick_v * dt, -5.0, 14.0)
	_squash_v += -squash * 260.0 * dt - _squash_v * 14.0 * dt
	squash = clampf(squash + _squash_v * dt, -0.14, 0.14)


## Nobody looks at this body: do not make a jump out of the missing time.
func forget() -> void:
	_pos = Vector2.INF


## The weapon pushes back.
func recoil(strength: float) -> void:
	_kick_v += strength


## Something hit the body from this direction.
func shove(v: Vector2) -> void:
	_lean_v = (_lean_v + v).limit_length(260.0)
	_drag_v -= v * 0.5


func thump(v: float) -> void:
	_squash_v += v


## -1..1, goes left and right with the steps.
func sway() -> float:
	return sin(walk) * gait


## Slow breathing, mostly while standing.
func breath() -> float:
	return sin(clock * 2.1) * (1.0 - 0.7 * gait)


## Where a foot is: x = forward (-1..1), y = how high it is lifted (0..1).
func foot(right: bool) -> Vector2:
	var a := walk + (PI if right else 0.0)
	return Vector2(sin(a), maxf(0.0, cos(a) * (-1.0 if back else 1.0))) * gait
