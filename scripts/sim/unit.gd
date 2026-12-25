class_name Unit
extends RefCounted
## Anything with health: heroes, robots, towers, cores, the boss, engineer buildings.

enum Kind { HERO, MINION, TOWER, CORE, BOSS, SENTRY, DISPENSER, TELEPORTER }

var id := 0
var kind := Kind.HERO
var sub := ""              # robot type: melee / ranged / giant; sentry type: full / mini
var team := 0              # 0 = RED (bottom), 1 = BLU (top), 2 = neutral boss
var pos := Vector2.ZERO
var prev_pos := Vector2.ZERO
var vel := Vector2.ZERO    # own movement this tick, used for aiming ahead
var aim := 0.0
var radius := 26.0
var hp := 100.0
var max_hp := 100.0
var alive := true

var knock := Vector2.ZERO  # push from explosions, fades quickly
var air_t := 0.0           # > 0 while flying over walls
var air_total := 1.0
var air_vel := Vector2.ZERO

var slow_t := 0.0
var slow_mul := 1.0
var stun_t := 0.0
var burn_t := 0.0
var burn_tick := 0.0
var burn_src: Unit = null
var uber_t := 0.0          # takes no damage
var crit_t := 0.0          # deals double damage
var buff_t := 0.0          # Buff Banner
var jar_t := 0.0           # takes 35% more damage
var milk_t := 0.0          # attackers get healed
var reveal_t := 0.0        # recently fought: bushes do not hide it
var hit_flash := 0.0

var bush := -1
var hidden: Array[bool] = [false, false]  # hidden[t]: team t cannot see this unit
var seen: Array[bool] = [true, true]      # seen[t]: visible and close to a unit of team t

# robots, towers, buildings
var lane := 0
var tier := 0
var wp := 0
var target: Unit = null
var cover := 0             # towers and cores: how many enemy robots stand close
var think_t := 0.0
var atk_t := 0.0
var power := 1.0
var owner: Hero = null
var build_t := 0.0
var build_total := 1.0
var ammo := 0.0
var home := Vector2.ZERO
var windup := 0.0          # boss stomp warning
var windup_pos := Vector2.ZERO
var attackers := {}        # hero id -> time of last hit (assists, tower and boss anger)

# online play
var lag := 0.0             # host: how many seconds later the player of this hero sees things (0 = at once)
var off := Vector2.ZERO    # guest: a small correction of the place that fades away, only for drawing


func hp_frac() -> float:
	return hp / max_hp


func is_structure() -> bool:
	return kind == Kind.TOWER or kind == Kind.CORE


func is_building() -> bool:
	return kind == Kind.SENTRY or kind == Kind.DISPENSER or kind == Kind.TELEPORTER


func is_fixed() -> bool:
	return kind != Kind.HERO and kind != Kind.MINION and kind != Kind.BOSS


func tick_status(dt: float) -> void:
	slow_t = maxf(0.0, slow_t - dt)
	stun_t = maxf(0.0, stun_t - dt)
	uber_t = maxf(0.0, uber_t - dt)
	crit_t = maxf(0.0, crit_t - dt)
	buff_t = maxf(0.0, buff_t - dt)
	jar_t = maxf(0.0, jar_t - dt)
	milk_t = maxf(0.0, milk_t - dt)
	reveal_t = maxf(0.0, reveal_t - dt)
	hit_flash = maxf(0.0, hit_flash - dt)
