class_name Seat
extends RefCounted
## Host: the place of one guest in the match. Commands come in groups and not evenly.
## This keeps a short queue, so the hero still moves evenly, one command per step.

const LONG_QUIET := 0.3    # seconds without commands: then the hero stands still, but time goes on for them
const TOO_MANY := 12       # commands that wait: catch up quickly

var h: Hero
var w: World
var queue: Array[Cmd] = []
var last := 0              # the newest command that came
var done := 0              # the newest command that ran
var seen := 0.0            # match time on the guest's screen in this command
var saw_to := 0.0          # shots were checked up to this moment, see Lag
var smooth := -1.0

var _bank := 30.0          # a hero gets one command per step, and may use at most 30 missed ones later
var _quiet := 0.0
var _low := 99
var _window := 0
var _extra := 0


func _init(hero: Hero, world: World) -> void:
	h = hero
	w = world
	seen = w.time
	saw_to = w.time


## New commands from the network. Every message repeats the last ones, so lost messages do no harm.
func take(list: Array[Cmd]) -> void:
	for c in list:
		if c.no > last:
			last = c.no
			queue.append(c)
	while queue.size() > 60:
		done = queue.pop_front().no


func run(dt: float) -> void:
	_bank = minf(_bank + 1.0, 30.0)
	if not h.alive:
		var c := _still()
		if not queue.is_empty():
			done = queue[-1].no
			seen = queue[-1].seen
			for q in queue:   # dead heroes can still choose an upgrade
				if q.pick > 0: c.pick = q.pick
			queue.clear()
		w._step_hero(h, c, dt)
		return
	# If some commands always wait, the queue is longer than it must be.
	_low = mini(_low, queue.size())
	_window += 1
	if _window >= 90:
		_extra = maxi(0, _low - 1)
		_low = 99
		_window = 0
	if queue.is_empty():
		_quiet += dt
		if _quiet > LONG_QUIET:
			_bank = maxf(0.0, _bank - 1.0)
			w._step_hero(h, _still(), dt)
		return
	_quiet = 0.0
	var n := 1
	if _extra > 0:
		_extra -= 1
		n += 1
	if queue.size() > TOO_MANY:
		n += 2
	while n > 0 and _bank >= 1.0 and h.alive and not queue.is_empty():
		n -= 1
		_bank -= 1.0
		_run(queue.pop_front())


func _run(c: Cmd) -> void:
	done = c.no
	c.seen = clampf(c.seen, w.time - Lag.MAX, w.time)
	seen = c.seen
	var ago := w.time - c.seen
	smooth = ago if smooth < 0.0 else lerpf(smooth, ago, 0.12 if ago > smooth else 0.03)
	h.lag = smooth if smooth > Lag.SMALL else 0.0
	w.acting = h
	if ago > Lag.SMALL and (c.fire or c.alt or c.ability or c.special or h.was_fire):
		w.lag.look_back(h, c, ago)
	else:
		var first := w.projs.size()
		w._step_hero(h, c, w.tick)
		for i in range(first, w.projs.size()):
			w.projs[i].no = c.no
	w.acting = null


func _still() -> Cmd:
	var c := Cmd.new()
	c.aim = h.pos + Vector2.from_angle(h.aim) * 100.0
	return c
