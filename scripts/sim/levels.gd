class_name Levels
extends RefCounted
## Experience, levels and upgrades during one match. All numbers of the level system are here.
##
## Every level gives a little health and damage. At levels 3, 6 and 9 the player chooses
## one of two upgrades. An upgrade is a list of factors: "wpn.x" and "gear.x" multiply a number
## of the weapon or gear in Defs.ITEMS, all other names are read by the rules directly.

const MAX := 10
const STEPS: Array[int] = [3, 6, 9]
const HEALTH := 0.035      # +3.5% health per level
const POWER := 0.03        # +3% damage and healing per level, not against towers
const NEAR := 750.0        # so close you must be to get XP for a robot
const SHARE: Array[float] = [1.0, 0.7, 0.55]     # each hero's part when 1, 2 or 3 stand close
const REGEN_AFTER := 5.0

const XP_TIME := 1.0       # per second, for everybody
const XP_ROBOT := {"melee": 12.0, "ranged": 15.0, "giant": 60.0, "guard": 16.0, "brute": 40.0}
const XP_TOWER := 110.0    # for the whole team
const XP_BOSS := 160.0
const XP_INTEL := 140.0
const XP_POINT := 40.0     # for the heroes who captured it
const XP_POINT_TIME := 0.6 # per second and point, for the whole team

const ARMOR := ["Extra Armor", "20% more health.", {"hp": 1.2}]
const BOOTS := ["Light Boots", "Walk 10% faster.", {"speed": 1.1}]
const VEST := ["Flak Vest", "Take 12% less damage.", {"hurt": 0.88}]
const HANDS := ["Fast Hands", "Reload 30% faster.", {"wpn.reload": 0.7}]
const LEECH := ["Blood Pact", "15% of your damage to heroes heals you.", {"leech": 0.15}]
const REST := ["Field Kit", "Heal 4% per second when nobody hurts you.", {"regen": 0.04}]

## Class -> three steps -> two choices: name, text, factors. They work with every loadout of the class.
const UPGRADES := {
	"scout": [
		[["Quick Feet", "Dash is ready after 2 s, not 3 s.", {"dash": 0.67}],
			["Big Magazine", "Load and carry 40% more ammo.", {"wpn.clip": 1.4, "wpn.reserve": 1.4}]],
		[BOOTS, ["Tight Shots", "Shots spread 30% less and fly 15% further.", {"wpn.spread": 0.7, "wpn.range": 1.15}]],
		[LEECH, ["Cold Drinks", "Your drink or milk is ready 35% sooner.", {"gear.cd": 0.65}]]],
	"soldier": [
		[HANDS, ["Wide Blast", "Explosions are 25% wider.", {"wpn.splash": 1.25}]],
		[ARMOR, BOOTS],
		[LEECH, ["Heavy Rockets", "Rockets deal 15% more damage.", {"wpn.dmg": 1.15}]]],
	"pyro": [
		[["High Pressure", "Flames reach 15% further.", {"wpn.range": 1.15, "wpn.speed": 1.15}],
			["Small Nozzle", "Airblast costs half the ammo.", {"wpn.blast_cost": 0.5}]],
		[VEST, BOOTS],
		[["Hot Fuel", "Flames deal 15% more damage.", {"wpn.dmg": 1.15}],
			["Spare Tank", "Carry 40% more ammo. Gear is ready 30% sooner.", {"wpn.clip": 1.4, "gear.ammo": 1.4, "gear.cd": 0.7}]]],
	"demoman": [
		[["Strong Arm", "Gear is ready 30% sooner.", {"gear.cd": 0.7}], ARMOR],
		[BOOTS, ["Heavy Hits", "The main weapon deals 12% more damage.", {"wpn.dmg": 1.12}]],
		[LEECH, ["Long Reach", "The main weapon reaches 20% further.", {"wpn.range": 1.2, "wpn.splash": 1.15}]]],
	"heavy": [
		[["Oiled Motor", "Spins up 40% faster.", {"wpn.spin": 0.6}],
			["Big Belt", "Carry 40% more bullets.", {"wpn.clip": 1.4}]],
		[VEST, BOOTS],
		[["Steady Aim", "Bullets spread 35% less and fly 10% further.", {"wpn.spread": 0.65, "wpn.range": 1.1}], REST]],
	"engineer": [
		[["Steel Frame", "The sentry has 40% more health.", {"gear.sentry_hp": 1.4}],
			["Cheap Parts", "The sentry costs 30% less and is ready sooner.", {"gear.cost": 0.7, "gear.build": 0.6}]],
		[HANDS, ARMOR],
		[["Better Sensors", "The sentry shoots 15% further.", {"gear.sentry_range": 1.15}],
			["Big Bullets", "The sentry deals 20% more damage.", {"gear.sentry_dmg": 1.2}]]],
	"medic": [
		[["Fast Charge", "The Ubercharge fills 25% faster.", {"gear.fill": 0.8}],
			["Strong Medicine", "The heal beam is 20% stronger.", {"heal": 1.2}]],
		[ARMOR, BOOTS],
		[["Sharp Needles", "The main weapon deals 20% more damage.", {"wpn.dmg": 1.2}], REST]],
	"sniper": [
		[["Steady Hands", "Shots charge 25% faster.", {"wpn.charge": 0.8}],
			["Full Pockets", "Carry 50% more ammo.", {"wpn.clip": 1.5}]],
		[BOOTS, ARMOR],
		[["Hollow Point", "Shots deal 12% more damage.", {"wpn.dmg": 1.12, "wpn.dmg_full": 1.12}],
			["Quick Bolt", "Time between shots is 25% shorter.", {"wpn.rate": 0.75}]]],
	"spy": [
		[["Good Battery", "The watch is ready 30% sooner.", {"gear.cd": 0.7}],
			["Heavy Caliber", "The gun deals 12% more damage.", {"wpn.dmg": 1.12}]],
		[BOOTS, ARMOR],
		[LEECH, HANDS]],
}


## XP from this level to the next one.
static func need(level: int) -> float:
	return 140.0 + 65.0 * (level - 1)


## How many upgrades a hero may have chosen by now.
static func allowed(level: int) -> int:
	var n := 0
	for s in STEPS:
		if level >= s:
			n += 1
	return n


## The two choices that wait for the player, or an empty list.
static func offer(h: Hero) -> Array:
	return UPGRADES[h.cls][h.picks.size()] if h.picks.size() < allowed(h.level) else []


static func pick(w: World, h: Hero, n: int) -> void:
	if offer(h).is_empty() or n < 0 or n > 1:
		return
	var chosen: String = offer(h)[n][0]
	h.picks.append(n)
	h.tune()
	w.event("upgrade", {"id": h.id, "pos": h.pos, "name": chosen})


## All factors of the chosen upgrades together.
static func factors(cls: String, picks: Array[int]) -> Dictionary:
	var out := {}
	for i in picks.size():
		var add: Dictionary = UPGRADES[cls][i][picks[i]][2]
		for key: String in add:
			out[key] = out.get(key, 1.0) * float(add[key])
	return out


static func give(w: World, h: Hero, amount: float) -> void:
	if h.level >= MAX:
		return
	# Heroes who are behind learn faster, so a bad start is not the end.
	var top := 1
	for o in w.heroes:
		top = maxi(top, o.level)
	h.xp += amount * (1.0 + 0.12 * mini(top - h.level, 4))
	while h.level < MAX and h.xp >= need(h.level):
		h.xp -= need(h.level)
		h.level += 1
		h.grow()
		w.event("level", {"id": h.id, "pos": h.pos, "level": h.level, "team": h.team})
	if h.level >= MAX:
		h.xp = 0.0


static func give_team(w: World, team: int, amount: float) -> void:
	for h in w.heroes:
		if h.team == team:
			give(w, h, amount)


static func step(w: World, dt: float) -> void:
	for h in w.heroes:
		give(w, h, XP_TIME * dt)
		if h.alive and h.last_hurt > REGEN_AFTER and h.mods.has("regen"):
			w.heal(h, h.max_hp * float(h.mods.regen) * dt, null)


## Something died that is not a hero.
static func unit_died(w: World, t: Unit, by: Hero) -> void:
	match t.kind:
		Unit.Kind.TOWER:
			give_team(w, 1 - t.team, XP_TOWER)
		Unit.Kind.BOSS:
			if by != null:
				give_team(w, by.team, XP_BOSS)
		Unit.Kind.MINION:
			if t.team == World.NEUTRAL and by == null:
				return
			var team := by.team if t.team == World.NEUTRAL else 1 - t.team
			var near: Array[Hero] = []
			for h in w.heroes:
				if h.alive and h.team == team and h.pos.distance_to(t.pos) < NEAR:
					near.append(h)
			for h in near:
				give(w, h, float(XP_ROBOT.get(t.sub, 10.0)) * SHARE[mini(near.size(), 3) - 1])


## The killer gets the most, everybody who helped gets a good part.
static func hero_died(w: World, victim: Hero, by: Hero) -> void:
	var worth := 50.0 + 12.0 * victim.level
	for h in w.heroes:
		if h.team != by.team:
			continue
		if h == by:
			give(w, h, worth)
		elif victim.attackers.get(h.id, -99.0) > w.time - 8.0 or h.beam == by:
			give(w, h, worth * 0.65)
