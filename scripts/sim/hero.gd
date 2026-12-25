class_name Hero
extends Unit

var cls := "scout"
var items: Array[String] = ["", ""]
var next_cls := ""         # class change waits for the next respawn
var next_items: Array[String] = []
var def: Dictionary
var wpn: Dictionary
var gear: Dictionary
var title := ""
var bot: Bot = null        # null = human
var seat: Seat = null      # online host: a guest plays this hero
var nick := ""             # name of the person who plays, "" for bots
var shots := 0             # counts shots, see World._dice()

# levels, see levels.gd
var level := 1
var xp := 0.0
var picks: Array[int] = []  # chosen upgrades: 0 or 1 for every step
var mods := {}              # factors of these upgrades
var intel := false          # carries the briefcase

var clip := 0
var reserve := 0
var gear_ammo := 0
var metal := 0.0

var fire_t := 0.0
var reload_t := 0.0
var cd_alt := 0.0
var cd_ability := 0.0
var cd_special := 0.0
var was_fire := false
var was_alt := false
var was_ability := false
var was_special := false
var aim_dist := 0.0
var swing_t := 0.0

var spin := 0.0            # Heavy 0..1
var charge := 0.0          # Sniper 0..1
var scoped := false
var uber := 0.0            # Medic 0..1
var beam: Hero = null
var rage := 0.0            # Soldier banner 0..1
var bonk_t := 0.0
var eat_t := 0.0
var sprint := false
var dash_t := 0.0
var dash_vel := Vector2.ZERO
var shield_t := 0.0        # Demoman charge
var shield_crit_t := 0.0
var heads := 0
var crit_shots := 0
var cloak_t := 0.0
var ringer := false
var disguise := ""
var disguise_items: Array[String] = []
var disguise_title := ""
var disguise_t := 0.0      # > 0 while putting the disguise on
var razor_cd := 0.0
var jet := false
var stickies: Array[Proj] = []
var sentry: Unit = null
var dispenser: Unit = null
var teleporter: Unit = null
var pad_t := 0.0

var respawn_t := 0.0
var kills := 0
var deaths := 0
var assists := 0
var damage_done := 0.0
var healing_done := 0.0
var last_hurt := 99.0
var killer_text := ""


func equip(c: String, i: Array[String]) -> void:
	if c != cls:
		picks.clear()   # another class has other upgrades: choose again
	cls = c
	items = i.duplicate()
	def = Defs.CLASSES[cls]
	radius = def.radius
	title = nick if nick != "" else String(def.name)
	tune()


## Puts the chosen upgrades into the numbers of the weapon and the gear.
func tune() -> void:
	mods = Levels.factors(cls, picks)
	wpn = Defs.ITEMS[items[0]].duplicate()
	gear = Defs.ITEMS[items[1]].duplicate()
	for key: String in mods:
		var part := key.split(".")
		if part.size() < 2:
			continue
		var item := wpn if part[0] == "wpn" else gear
		if item.has(part[1]):
			var was: Variant = item[part[1]]
			item[part[1]] = roundi(was * mods[key]) if was is int else was * mods[key]
	grow()


## Health for the current level. New health is added at once, lost health stays lost.
func grow() -> void:
	var full: float = roundf((def.hp + gear.get("hp", 0.0)) * (1.0 + Levels.HEALTH * (level - 1)) * mods.get("hp", 1.0)) + 15.0 * heads
	if alive:
		hp += maxf(0.0, full - max_hp)
	max_hp = full


## Damage and healing for the current level.
func strength() -> float:
	return 1.0 + Levels.POWER * (level - 1)


func reset_for_spawn() -> void:
	heads = 0
	grow()
	hp = max_hp
	refill()
	alive = true
	knock = Vector2.ZERO
	vel = Vector2.ZERO
	burn_src = null
	beam = null
	disguise = ""
	scoped = false
	sprint = false
	ringer = false
	jet = false
	crit_shots = 0
	attackers.clear()
	air_t = 0.0; slow_t = 0.0; stun_t = 0.0; burn_t = 0.0; uber_t = 0.0; crit_t = 0.0
	buff_t = 0.0; jar_t = 0.0; milk_t = 0.0; reveal_t = 0.0
	fire_t = 0.0; reload_t = 0.0; cd_alt = 0.0; cd_ability = 0.0; cd_special = 0.0
	spin = 0.0; charge = 0.0; bonk_t = 0.0; eat_t = 0.0; dash_t = 0.0; shield_t = 0.0
	shield_crit_t = 0.0; cloak_t = 0.0; disguise_t = 0.0; razor_cd = 0.0; pad_t = 0.0
	last_hurt = 99.0


func refill() -> void:
	clip = wpn.clip
	reserve = wpn.reserve
	gear_ammo = gear.get("ammo", 0)
	metal = Defs.METAL_MAX if cls == "engineer" else 0.0


## Adds a part (0..1) of the full ammo. Returns true if something was added.
func add_ammo(part: float) -> bool:
	var before := ammo_frac()
	var metal_before := metal
	if wpn.reserve > 0:
		reserve = mini(wpn.reserve, reserve + ceili(wpn.reserve * part))
	else:
		clip = mini(wpn.clip, clip + ceili(wpn.clip * part))
	if gear.has("ammo"):
		gear_ammo = mini(gear.ammo, gear_ammo + ceili(gear.ammo * part))
	if cls == "engineer":
		metal = minf(Defs.METAL_MAX, metal + Defs.METAL_MAX * part)
	return ammo_frac() > before or metal > metal_before


func uses_ammo() -> bool:
	return wpn.clip > 0


func ammo_frac() -> float:
	if not uses_ammo():
		return 1.0
	return float(clip + reserve) / float(wpn.clip + wpn.reserve)


func speed() -> float:
	var s: float = Defs.BASE_SPEED * def.speed
	if slow_t > 0.0:
		s *= slow_mul
	if spin > 0.05:
		s *= 0.45
	if sprint:
		s *= 1.5
	if scoped:
		s *= 0.35
	elif charge > 0.0 and wpn.kind == "bow":
		s *= 0.65
	if cloak_t > 0.0:
		s *= 1.2
	if eat_t > 0.0:
		s = 0.0
	if intel:
		s *= Goals.INTEL_SLOW
	return s * (1.0 + 0.06 * heads) * float(mods.get("speed", 1.0))


## Is an enemy hero close enough to shoot at? (Bots use this for the Kritzkrieg.)
func target_in_range(w: World) -> bool:
	for e: Unit in w.foes[team]:
		if e.kind == Unit.Kind.HERO and not e.hidden[team] and e.pos.distance_to(pos) < 520.0:
			return true
	return false


func can_attack() -> bool:
	return stun_t <= 0.0 and bonk_t <= 0.0 and eat_t <= 0.0 and not sprint


## Ability boxes for the HUD: key, label, ready 0..1, active, note.
func ability_info() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match cls:
		"scout":
			out.append(_info("RMB", gear.name, cd_alt, gear.cd, bonk_t > 0.0))
			out.append(_info("SPACE", "Dash", cd_ability, 3.0 * float(mods.get("dash", 1.0)), dash_t > 0.0))
		"soldier":
			if items[1] == "banner":
				out.append({"key": "RMB", "label": gear.name, "ready": rage, "active": buff_t > 0.0, "note": ""})
			else:
				out.append(_passive(gear.name))
			out.append(_info("SPACE", "Rocket Jump", cd_ability, 1.2, air_t > 0.0))
		"pyro":
			var blast := _info("RMB", "Airblast", cd_alt, 0.75, false)
			blast.note = "-%d ammo" % wpn.blast_cost
			out.append(blast)
			out.append(_info("SPACE", gear.name, cd_ability, gear.cd, air_t > 0.0, gear_ammo if gear.has("ammo") else -1))
		"demoman":
			if wpn.kind == "sticky":
				out.append({"key": "RMB", "label": "Detonate", "ready": 1.0 if not stickies.is_empty() else 0.0,
					"active": false, "note": "%d / 8" % stickies.size()})
			else:
				out.append({"key": "", "label": "Heads", "ready": 1.0, "active": heads > 0, "note": "%d / 4" % heads})
			out.append(_info("SPACE", gear.name, cd_ability, gear.cd, shield_t > 0.0, gear_ammo if gear.has("ammo") else -1))
		"heavy":
			out.append({"key": "RMB", "label": "Spin Up", "ready": 1.0, "active": spin >= 1.0, "note": ""})
			if items[1] == "sandwich":
				out.append(_info("SPACE", gear.name, cd_ability, gear.cd, eat_t > 0.0))
			else:
				out.append({"key": "SPACE", "label": gear.name, "ready": 1.0, "active": sprint, "note": "hold"})
		"engineer":
			out.append(_build_info("RMB", "Mini-Sentry" if items[1] == "gunslinger" else "Sentry", gear.cost, sentry, cd_alt))
			out.append(_build_info("SPACE", "Dispenser", Defs.DISPENSER_COST, dispenser, cd_ability))
			out.append(_build_info("E", "Teleporter", Defs.TELEPORTER_COST, teleporter, cd_special))
		"medic":
			out.append({"key": "RMB", "label": "Heal Beam", "ready": 1.0, "active": beam != null, "note": "hold"})
			out.append({"key": "SPACE", "label": "Ubercharge", "ready": uber, "active": uber_t > 0.0 or crit_t > 0.0,
				"note": "%d%%" % int(uber * 100)})
		"sniper":
			if wpn.kind == "rifle":
				out.append({"key": "RMB", "label": "Scope", "ready": 1.0, "active": scoped, "note": "%d%%" % int(charge * 100)})
			if items[1] == "jarate":
				out.append(_info("SPACE", gear.name, cd_ability, gear.cd, false))
			else:
				var r := _info("", gear.name, razor_cd, 30.0, false)
				r.note = "always on"
				out.append(r)
		"spy":
			out.append(_info("RMB", "Knife", cd_alt, 0.8, false))
			out.append(_info("SPACE", gear.name, cd_ability, gear.cd, cloak_t > 0.0 or ringer))
			out.append(_info("E", "Disguise", cd_special, 6.0, disguise != ""))
	return out


func _info(key: String, label: String, cd: float, total: float, active: bool, count := -1) -> Dictionary:
	return {"key": key, "label": label, "ready": 1.0 - clampf(cd / total, 0.0, 1.0), "active": active,
		"note": "" if count < 0 else "x%d" % count, "cd": cd, "empty": count == 0}


func _passive(label: String) -> Dictionary:
	return {"key": "", "label": label, "ready": 1.0, "active": false, "note": "always on"}


func _build_info(key: String, label: String, cost: int, b: Unit, cd: float) -> Dictionary:
	return {"key": key, "label": label, "ready": 1.0 - clampf(cd, 0.0, 1.0) if metal >= cost else 0.0,
		"active": b != null, "note": "%d metal" % cost, "empty": metal < cost}
