class_name WorldMapSettings
## How the random map is made.

const SIZE := Vector2i(48, 48)  # in hexes
const START_INSET := 3  # how many hexes in from the edges a player's corner is
const START_MAX_DRIFT := 10  # make a new map if the nearest land is further from the corner

# How big the patches of each terrain are: 1 is small and mixed, higher means
# wider stretches of one kind, so countries specialize and need to trade.
const BIOME_SIZE := 4.0
const BIOME_FREQUENCY := 0.03  # the noise frequency at a size of 1
const WATER_FREQUENCY := 0.08  # lakes and seas don't change with the biome size
const WATER_LEVEL := -0.25  # noise below this is water; higher means more of it
