class_name Defs
## All the game's numbers live here. Change them to rebalance the game.
## Both players must have the same copy of this file.

# The first four are also the order of the values stored in each hex:
# [desert, forest, mountain, plains]. Water hexes have no values.
enum Terrain { DESERT, FOREST, MOUNTAIN, PLAINS, WATER }

const PORT := 24545
const MAP_SIZE := Vector2i(48, 32)  # in hexes

# Picture used for the ground of each terrain (same order as the Terrain enum).
const GROUND_TEXTURES := ["terrain/desert", "terrain/forest", "terrain/mountain", "terrain/plains", "water"]
# Movement speed multiplier per terrain (same order as the Terrain enum).
const SPEED_ON := [1.0, 0.6, 0.5, 1.0, 0.0]
# What a city earns per second from its own hex and the six around it:
# x = food, y = wood.
const YIELDS := [
	Vector2(0.03, 0.03),  # desert
	Vector2(0.04, 0.2),  # forest
	Vector2(0.04, 0.1),  # mountain
	Vector2(0.2, 0.0),  # plains
	Vector2(0.1, 0.0),  # water
]

# speed is tiles per second, damage is per second, train_time is seconds.
const UNITS := {
	"settler": {"hp": 10.0, "damage": 0.0, "speed": 2.0, "food": 50, "wood": 30, "train_time": 12.0},
	"warrior": {"hp": 30.0, "damage": 5.0, "speed": 2.5, "food": 30, "wood": 10, "train_time": 8.0},
}

const ATTACK_RANGE := 1.2  # tiles
const MIN_CITY_DISTANCE := 4  # hexes between cities
const PLAYER_COLORS := [Color("3b7dd8"), Color("d8483b")]
