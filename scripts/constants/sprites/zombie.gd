class_name Zombie

const SPRITE := "res://art/sprites/zombie.png"
const SIZE := 0.75  # how big it is drawn; 1 is the width of a hex
const ATTACK_RANGE := 1.05  # hexes: close enough to hit from the hex next door
const INITIAL_SPAWN := 5  # zombies per settlement the moment night falls
const SPAWN_RATE := 1  # extra zombies per second per settlement (0.1 = one every 10 s)
const SPAWN_MIN_DISTANCE := 5  # hexes from the settlement
const SPAWN_MAX_DISTANCE := 20
const MAX_ALIVE := 40  # on the whole map; no more spawn past this
const HP := 20.0
const DAMAGE := 1.0
const SPEED := 0.3
