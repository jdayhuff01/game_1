class_name TerrainTypes

# The first four are also the order of the values stored in each hex:
# [desert, forest, mountain, plains]. Water hexes have no values.
enum Type { DESERT, FOREST, MOUNTAIN, PLAINS, WATER }

# Ground picture in art/ for each type (same order).
const TEXTURES := ["terrain/desert", "terrain/forest", "terrain/mountain", "terrain/plains", "terrain/water"]
