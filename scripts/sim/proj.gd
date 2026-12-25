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

# online play, see scripts/net/
var id := 0
var from := Vector2.ZERO   # where and when it started to fly straight, and how far it can go
var born := 0.0
var reach := 0.0
var no := 0                # number of the guest's command that made it
var guess := 0             # guest: shown before the host answers. The number of the command
var turn := 0              # grows when an airblast changes its way
var way: Array[Array] = [] # host: [time, from, to] of the last moments, for guests who see it later
var wait_until := 0.0      # host: until then a guest can still be hit by it
var gone := 0.0            # guest: when we made it explode
var row := PackedByteArray()   # host: this shot as a message, see NetHost
var row_turn := -1
