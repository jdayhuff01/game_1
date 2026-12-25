class_name WorkBuildings
## A hex with a work building makes more. Citizens build and improve them out of
## their savings, and a player can pay gold to do the same. There are MAX_LEVEL levels.

# In the same order as the terrains: desert, forest, mountain, plains.
const NAMES := ["Oil well", "Lumber camp", "Quarry", "Farm"]
const SPRITES := ["mine", "lumber_camp", "quarry", "farm"]  # art/buildables/work/<name>_<level>.png
const MAX_LEVEL := 5
const FRAMES := 4  # pictures in each sheet, side by side; the first is the still one
const FPS := 4.0  # how fast they play while the hex is being worked
const SIZE := 0.85  # how wide a whole 32 pixel picture is drawn; 1 is the width of a hex.
# Higher levels fill more of the picture, so they look bigger.

# Everything below is indexed by level. Level 0 means no building.
# What a worker makes, as a multiple of the hex's richness:
const OUTPUT := [1.0, 2.0, 2.5, 3.0, 3.5, 4.0]
# What citizens pay out of their savings to reach each level on their own:
const SAVINGS_COST := [0.0, 40.0, 60.0, 90.0, 130.0, 180.0]
# What a player pays in gold to reach each level:
const GOLD_COST := [0, 60, 90, 130, 180, 250]
