class_name Tile
extends RefCounted
## One hex of the map. Anything a single hex needs to remember goes here.

const NO_OWNER := -1

var cell: Vector2i  # its column and row
var values: PackedFloat32Array  # [desert, forest, mountain, plains], empty for water
var terrain: int  # a Defs.Terrain value
var owner := NO_OWNER  # index into Game.players
var collect_timer := 0.0  # seconds since the owner last collected


func _init(tile_cell: Vector2i, tile_values: PackedFloat32Array) -> void:
	cell = tile_cell
	values = tile_values
	terrain = _highest_value()


func is_land() -> bool:
	return terrain != Defs.Terrain.WATER


## What the owner gets each time: each value times 10, rounded up.
## Water has no values, so it gives nothing.
func yields() -> PackedInt32Array:
	var result := PackedInt32Array()
	for value in values:
		result.append(ceili(value * 10.0))
	return result


## The terrain of a hex is whichever of its values is highest.
func _highest_value() -> int:
	if values.is_empty():
		return Defs.Terrain.WATER
	var best := 0
	for i in range(1, values.size()):
		if values[i] > values[best]:
			best = i
	return best
