class_name ResourceTypes

# The first four are in the same order as a tile's values.
# No tile gives gold yet.
const NAMES := ["Oil", "Wood", "Stone", "Cows", "Gold"]
# Picture for each resource, in art/resources/ (same order).
const ICONS := ["oil", "wood", "stone", "cow", "gold"]
const STARTING := [50, 50, 50, 50, 0]
const COLLECT_INTERVAL := 30.0  # seconds between payouts
