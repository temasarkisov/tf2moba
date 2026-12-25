class_name Proj
extends RefCounted
## A bullet, rocket, thrown jar or sticky bomb.

var kind := ""             # pellet bullet syringe bolt arrow rocket flame flare shell sticky grenade jarate milk bossrocket
var team := 0
var owner: Unit = null
var weapon := ""
var pos := Vector2.ZERO
var prev_pos := Vector2.ZERO
var vel := Vector2.ZERO
var radius := 5.0
var dmg := 0.0
var splash := 0.0
var left := 0.0            # distance it can still fly
var total := 1.0
var falloff := false
var pierce := false
var burn := 0.0
var push := 0.0
var crit := false
var back_crit := false
var heals := false         # crossbow bolt
var home_on: Unit = null   # tower shells follow their target
var hit := {}
var lob_t := -1.0          # >= 0: flying in an arc over walls
var lob_total := 1.0
var stuck := false         # sticky bomb lying on the ground
var age := 0.0
var dead := false
