class_name WorldMapSettings
## How the random map is made. Its size and starting corners are in map.gd.

# How big the patches of each terrain are: 1 is small and mixed, higher means
# wider stretches of one kind, so countries specialize and need to trade.
const BIOME_SIZE := 2.0
const BIOME_FREQUENCY := 0.03  # the noise frequency at a size of 1
const WATER_FREQUENCY := 0.08  # lakes and seas don't change with the biome size
const WATER_LEVEL := -0.25  # noise below this is water; higher means more of it
