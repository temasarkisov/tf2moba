class_name Cmd
extends RefCounted
## What one hero wants to do this tick. Keyboard, bots, touch or network can all fill this in.

var move := Vector2.ZERO
var aim := Vector2.ZERO    # world position
var fire := false          # left mouse
var alt := false           # right mouse
var ability := false       # space
var special := false       # E
var pick := 0              # 1 or 2 = choose this upgrade

# online play
var no := 0                # number of this command
var seen := 0.0            # match time that the guest saw when they gave it
