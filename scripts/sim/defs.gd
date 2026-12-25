class_name Defs
extends RefCounted
## All class and item numbers live here. Change balance in this file only.
## Speeds are pixels per second, times are seconds, 1 map tile = 80 px.

const BASE_SPEED := 270.0
const CRIT := 2.0
const MINICRIT := 1.35

const CLASS_ORDER: Array[String] = [
	"scout", "soldier", "pyro", "demoman", "heavy", "engineer", "medic", "sniper", "spy",
]

## slots[0] = main weapon (left mouse), slots[1] = gear.
## pref = distance a bot likes to keep from its target.
const CLASSES := {
	"scout": {
		"name": "Scout", "hp": 125.0, "speed": 1.33, "radius": 23.0, "pref": 210.0,
		"role": "Very fast. Hits hard up close, dies fast.",
		"slots": [["scattergun", "fan"], ["bonk", "milk"]],
	},
	"soldier": {
		"name": "Soldier", "hp": 200.0, "speed": 0.82, "radius": 26.0, "pref": 430.0,
		"role": "Area damage. Rocket jump goes over walls but costs health.",
		"slots": [["rocket", "directhit"], ["banner", "gunboats"]],
	},
	"pyro": {
		"name": "Pyro", "hp": 175.0, "speed": 1.0, "radius": 25.0, "pref": 150.0,
		"role": "Burns groups up close. Airblast sends rockets back.",
		"slots": [["flamethrower", "backburner"], ["flare", "jetpack"]],
	},
	"demoman": {
		"name": "Demoman", "hp": 175.0, "speed": 0.93, "radius": 26.0, "pref": 400.0,
		"role": "Sets sticky traps, or becomes a knight with sword and shield.",
		"slots": [["sticky", "eyelander"], ["grenade", "targe"]],
	},
	"heavy": {
		"name": "Heavy", "hp": 300.0, "speed": 0.77, "radius": 31.0, "pref": 330.0,
		"role": "Huge health and constant fire. Slow, needs time to spin up.",
		"slots": [["minigun", "tomislav"], ["sandwich", "gloves"]],
	},
	"engineer": {
		"name": "Engineer", "hp": 125.0, "speed": 1.0, "radius": 25.0, "pref": 300.0,
		"role": "Builds a sentry, a dispenser and a teleporter for the team.",
		"slots": [["shotgun", "frontier"], ["wrench", "gunslinger"]],
	},
	"medic": {
		"name": "Medic", "hp": 150.0, "speed": 1.07, "radius": 25.0, "pref": 330.0,
		"role": "Heals allies and builds an Ubercharge.",
		"slots": [["syringe", "crossbow"], ["medigun", "kritzkrieg"]],
	},
	"sniper": {
		"name": "Sniper", "hp": 125.0, "speed": 1.0, "radius": 24.0, "pref": 800.0,
		"role": "Longest range in the game. A full charge is slow but deadly.",
		"slots": [["rifle", "huntsman"], ["jarate", "razorback"]],
	},
	"spy": {
		"name": "Spy", "hp": 125.0, "speed": 1.07, "radius": 24.0, "pref": 320.0,
		"role": "Hides, disguises, and kills with one stab in the back.",
		"slots": [["revolver", "ambassador"], ["inviswatch", "deadringer"]],
	},
}

## clip/reserve: bullets loaded / bullets carried. Weapons with reserve 0 use one big pool.
const ITEMS := {
	# Scout
	"scattergun": {"name": "Scattergun", "desc": "6 shots loaded. Strong up close.",
		"kind": "pellets", "dmg": 7.7, "n": 8, "spread": 0.40, "range": 430.0, "speed": 1400.0,
		"rate": 0.62, "clip": 6, "reserve": 30, "reload": 0.45},
	"fan": {"name": "Force-A-Nature", "desc": "Only 2 shots, very fast. Pushes enemies away.",
		"kind": "pellets", "dmg": 7.7, "n": 10, "spread": 0.55, "range": 380.0, "speed": 1400.0,
		"rate": 0.32, "clip": 2, "reserve": 28, "reload": 1.35, "reload_all": true, "push": 60.0},
	"bonk": {"name": "Bonk! Drink", "desc": "Take no damage for 3 s, but you cannot attack.", "cd": 16.0},
	"milk": {"name": "Mad Milk", "desc": "Throw: slows enemies. Hitting them heals your team.", "cd": 12.0},
	# Soldier
	"rocket": {"name": "Rocket Launcher", "desc": "Big explosion, medium speed.",
		"kind": "rocket", "dmg": 56.0, "splash": 125.0, "range": 900.0, "speed": 720.0,
		"rate": 0.8, "clip": 4, "reserve": 18, "reload": 0.8},
	"directhit": {"name": "Direct Hit", "desc": "Fast rocket, more damage, tiny explosion.",
		"kind": "rocket", "dmg": 72.0, "splash": 48.0, "range": 1000.0, "speed": 1250.0,
		"rate": 0.8, "clip": 4, "reserve": 16, "reload": 0.8},
	"banner": {"name": "Buff Banner", "desc": "Deal damage to fill it. Then your team hits 35% harder for 8 s.", "need": 350.0},
	"gunboats": {"name": "Gunboats", "desc": "Always on: rocket jump costs 60% less health.", "passive": true},
	# Pyro
	"flamethrower": {"name": "Flame Thrower", "desc": "Short range. Burns everyone in front of you.",
		"kind": "flame", "dmg": 3.3, "spread": 0.22, "range": 300.0, "speed": 640.0,
		"rate": 0.06, "clip": 220, "reserve": 0, "blast_cost": 20},
	"backburner": {"name": "Backburner", "desc": "Double damage from behind. Airblast costs more ammo.",
		"kind": "flame", "dmg": 3.3, "spread": 0.22, "range": 300.0, "speed": 640.0,
		"rate": 0.06, "clip": 200, "reserve": 0, "blast_cost": 40, "back_crit": true},
	"flare": {"name": "Flare Gun", "desc": "Long shot that burns. Double damage to burning enemies.", "cd": 1.8, "ammo": 12},
	"jetpack": {"name": "Thermal Thruster", "desc": "Fly over walls. Landing pushes enemies away.", "cd": 9.0},
	# Demoman
	"sticky": {"name": "Sticky Launcher", "desc": "Place up to 8 bombs, explode them when you want. Throws allies far.",
		"kind": "sticky", "dmg": 60.0, "splash": 130.0, "range": 640.0, "speed": 900.0,
		"rate": 0.5, "clip": 8, "reserve": 24, "reload": 0.5},
	"eyelander": {"name": "Eyelander Sword", "desc": "No ammo needed. Each kill gives health and speed.",
		"kind": "melee", "dmg": 58.0, "range": 108.0, "arc": 2.0, "rate": 0.68, "clip": 0, "reserve": 0},
	"grenade": {"name": "Grenade Launcher", "desc": "Throw a grenade over walls.", "cd": 1.4, "ammo": 10,
		"dmg": 58.0, "splash": 110.0, "range": 580.0},
	"targe": {"name": "Chargin' Targe", "desc": "Shield charge. Next hit is a crit. 25% less fire and blast damage.", "cd": 8.0},
	# Heavy
	"minigun": {"name": "Minigun", "desc": "Most damage. 0.9 s to spin up.",
		"kind": "minigun", "dmg": 6.8, "spread": 0.11, "range": 570.0, "speed": 1500.0,
		"rate": 0.07, "clip": 300, "reserve": 0, "spin": 0.9},
	"tomislav": {"name": "Tomislav", "desc": "Spins up twice as fast, better aim, less damage.",
		"kind": "minigun", "dmg": 6.4, "spread": 0.06, "range": 600.0, "speed": 1500.0,
		"rate": 0.086, "clip": 260, "reserve": 0, "spin": 0.42},
	"sandwich": {"name": "Sandvich", "desc": "Stop and eat: heal 140 health.", "cd": 18.0},
	"gloves": {"name": "Running Gloves", "desc": "Hold to run 50% faster. You cannot shoot and take more damage."},
	# Engineer
	"shotgun": {"name": "Shotgun", "desc": "Simple and reliable. 6 shots loaded.",
		"kind": "pellets", "dmg": 5.6, "n": 8, "spread": 0.30, "range": 480.0, "speed": 1400.0,
		"rate": 0.65, "clip": 6, "reserve": 30, "reload": 0.5},
	"frontier": {"name": "Frontier Justice", "desc": "3 shots loaded. Sentry kills or a lost sentry give crit shots.",
		"kind": "pellets", "dmg": 5.6, "n": 8, "spread": 0.30, "range": 480.0, "speed": 1400.0,
		"rate": 0.65, "clip": 3, "reserve": 27, "reload": 0.5},
	"wrench": {"name": "Wrench", "desc": "Full sentry: strong and tough, but slow to build.",
		"sentry_hp": 260.0, "sentry_dmg": 9.5, "sentry_range": 500.0, "build": 3.5, "cost": 120},
	"gunslinger": {"name": "Gunslinger", "desc": "Mini-sentry: weak, but cheap and ready in 0.8 s. +25 health.",
		"sentry_hp": 110.0, "sentry_dmg": 6.0, "sentry_range": 420.0, "build": 0.8, "cost": 60, "hp": 25.0},
	# Medic
	"syringe": {"name": "Syringe Gun", "desc": "Fast stream of needles.",
		"kind": "bullet", "dmg": 4.8, "spread": 0.07, "range": 500.0, "speed": 860.0,
		"rate": 0.1, "clip": 40, "reserve": 120, "reload": 1.4, "reload_all": true, "look": "syringe"},
	"crossbow": {"name": "Crusader's Crossbow", "desc": "Hurts enemies or heals allies. Stronger from far away.",
		"kind": "bolt", "dmg": 34.0, "range": 1000.0, "speed": 1250.0,
		"rate": 0.3, "clip": 1, "reserve": 26, "reload": 1.1},
	"medigun": {"name": "Medi Gun", "desc": "Uber: you and your patient take no damage for 5 s.", "fill": 30.0},
	"kritzkrieg": {"name": "Kritzkrieg", "desc": "Uber: you and your patient deal double damage. Fills faster.", "fill": 23.0},
	# Sniper
	"rifle": {"name": "Sniper Rifle", "desc": "Hold right mouse to charge: 4 s for a huge shot.",
		"kind": "rifle", "dmg": 55.0, "dmg_full": 175.0, "range": 1500.0, "speed": 0.0,
		"rate": 1.4, "clip": 22, "reserve": 0, "charge": 4.0},
	"huntsman": {"name": "Huntsman Bow", "desc": "Hold and release. Charges in 1 s, less range.",
		"kind": "bow", "dmg": 34.0, "dmg_full": 92.0, "range": 900.0, "speed": 1100.0,
		"rate": 0.7, "clip": 18, "reserve": 0, "charge": 1.0},
	"jarate": {"name": "Jarate", "desc": "Throw: enemies hit take 35% more damage and cannot hide.", "cd": 13.0},
	"razorback": {"name": "Razorback", "desc": "Always on: blocks one backstab every 30 s.", "passive": true},
	# Spy
	"revolver": {"name": "Revolver", "desc": "Good medium range gun.",
		"kind": "bullet", "dmg": 26.0, "spread": 0.03, "range": 640.0, "speed": 1800.0,
		"rate": 0.5, "clip": 6, "reserve": 24, "reload": 1.1, "reload_all": true, "falloff": true},
	"ambassador": {"name": "Ambassador", "desc": "Slow, but full damage at any distance.",
		"kind": "bullet", "dmg": 42.0, "spread": 0.0, "range": 800.0, "speed": 2000.0,
		"rate": 0.95, "clip": 6, "reserve": 18, "reload": 1.1, "reload_all": true},
	"inviswatch": {"name": "Invis Watch", "desc": "Invisible for 4.5 s.", "cd": 11.0},
	"deadringer": {"name": "Dead Ringer", "desc": "Turn it on: the next hit fakes your death and hides you.", "cd": 14.0},
}

const METAL_MAX := 200.0
const DISPENSER_COST := 90
const TELEPORTER_COST := 50


static func random_items(cls: String, rng: RandomNumberGenerator) -> Array[String]:
	var out: Array[String] = []
	for options: Array in CLASSES[cls].slots:
		out.append(options[rng.randi() % options.size()])
	return out


static func default_items(cls: String) -> Array[String]:
	var out: Array[String] = []
	for options: Array in CLASSES[cls].slots:
		out.append(options[0])
	return out
