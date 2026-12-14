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
# The four resources, in the same order as a tile's values.
const RESOURCE_NAMES := ["Oil", "Wood", "Stone", "Cows"]
const STARTING_RESOURCES := [0, 50, 50, 50]
const COLLECT_INTERVAL := 20.0  # seconds between collections from a tile

# speed is tiles per second, damage is per second, train_time is seconds.
# cost is [oil, wood, stone, cows].
const UNITS := {
	"settler": {"hp": 10.0, "damage": 0.0, "speed": 2.0, "cost": [0, 50, 0, 50], "train_time": 12.0},
	"warrior": {"hp": 30.0, "damage": 5.0, "speed": 2.5, "cost": [0, 0, 30, 20], "train_time": 8.0},
}

const ATTACK_RANGE := 1.2  # tiles
const MIN_CITY_DISTANCE := 4  # hexes between cities
const PLAYER_COLORS := [Color("3b7dd8"), Color("d8483b")]
const NPC_COLOR := Color("9a9a9a")
