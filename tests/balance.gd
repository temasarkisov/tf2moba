extends SceneTree
## Bots play full matches without graphics. Prints one JSON line per match.
##   godot --headless --script tests/balance.gd -- <first seed> <matches> [ticks per second]
## The real game uses 60 ticks per second. 30 is the default here because it takes half the time.

const MAX_MINUTES := 15.0
var DT := 1.0 / 30.0


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var first := int(args[0]) if args.size() > 0 else 1
	var count := int(args[1]) if args.size() > 1 else 4
	if args.size() > 2:
		DT = 1.0 / float(args[2])
	for i in count:
		_play(first + i)
	quit()


func _play(match_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = match_seed * 7919
	var roster: Array[Dictionary] = []
	for team in 2:
		var pool := Defs.CLASS_ORDER.duplicate()
		for n in 3:
			var cls: String = pool.pop_at(rng.randi() % pool.size())
			roster.append({"team": team, "cls": cls, "items": Defs.random_items(cls, rng)})
	var w := World.new()
	w.setup(roster, match_seed)
	var dry := {}       # seconds with an empty gun
	var walking := {}   # seconds spent going home
	var bosses := [0, 0]
	var stuck := {}
	var last := {}
	var places := []
	var started := Time.get_ticks_msec()
	var ticks := 0
	var second := roundi(1.0 / DT)
	var falls := []     # minute of every lost tower
	var standing := 8
	var reached := []   # minute when the first hero reached each level
	var goals := {"point": 0, "salvage": 0, "home": 0}
	var gap := 0        # biggest level difference between the teams (sum of 3 heroes)
	while w.winner < 0 and w.time < MAX_MINUTES * 60.0:
		w.step(DT)
		ticks += 1
		for e in w.events:
			if e.t == "notice" and "killed the boss" in e.text:
				bosses[1 - e.team] += 1
			elif e.t == "level" and e.level > reached.size() + 1:
				reached.append(snappedf(w.time / 60.0, 0.1))
			elif e.t == "point" or e.t == "salvage":
				goals[e.t] += 1
			elif e.t == "intel" and e.what == "home":
				goals.home += 1
		w.events.clear()
		if ticks % second == 0:
			var sum := [0, 0]
			for h in w.heroes:
				sum[h.team] += h.level
			gap = maxi(gap, absi(sum[0] - sum[1]))
			var up := 0
			for t in w.towers:
				if t.alive: up += 1
			while standing > up:
				standing -= 1
				falls.append(snappedf(w.time / 60.0, 0.1))
			for h in w.heroes:
				if not h.alive:
					continue
				if h.uses_ammo() and h.clip + h.reserve == 0:
					dry[h.id] = dry.get(h.id, 0) + 1
				if h.bot.mode == "resupply":
					walking[h.id] = walking.get(h.id, 0) + 1
				if h.pos.distance_to(last.get(h.id, Vector2.INF)) < 2.0 and h.bot.goal.distance_to(h.pos) > 200.0 and h.bot.target == null and h.eat_t <= 0.0:
					stuck[h.id] = stuck.get(h.id, 0) + 1
					if stuck[h.id] == 8:
						places.append("%s %s at %s wants %s" % [h.cls, h.bot.mode, h.pos.round(), h.bot.goal.round()])
				last[h.id] = h.pos
	var towers := [0, 0]
	for t in w.towers:
		if t.alive:
			towers[t.team] += 1
	var out := {"seed": match_seed, "winner": w.winner, "secs": roundi(w.time), "boss": bosses, "towers": towers,
		"kills": w.kills, "reached": reached, "goals": goals, "gap": gap, "falls": falls, "places": places, "ms_per_tick": (Time.get_ticks_msec() - started) / float(ticks), "heroes": []}
	for h in w.heroes:
		out.heroes.append({"team": h.team, "cls": h.cls, "level": h.level, "items": h.items, "k": h.kills, "d": h.deaths, "a": h.assists,
			"dmg": roundi(h.damage_done), "heal": roundi(h.healing_done), "dry": dry.get(h.id, 0),
			"home": walking.get(h.id, 0), "stuck": stuck.get(h.id, 0)})
	print(JSON.stringify(out))
	w.dispose()
