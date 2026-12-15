class_name Tile
extends RefCounted
## One hex of the map. Anything a single hex needs to remember goes here.

const NO_OWNER := -1

var cell: Vector2i  # its column and row
var values: PackedFloat32Array  # [desert, forest, mountain, plains], empty for water
var terrain: int  # a TerrainTypes.Type value
var owner := NO_OWNER  # index into Game.players


func _init(tile_cell: Vector2i, tile_values: PackedFloat32Array) -> void:
	cell = tile_cell
	values = tile_values
	terrain = _highest_value()


func is_land() -> bool:
	return terrain != TerrainTypes.Type.WATER


## What one untaxed worker on this hex makes each payout: only its terrain's
## resource, and more of it with a work building. Water can't be worked.
func yields(built := false) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	if not is_land():
		return result
	result.resize(Citizen.OUTPUT.size())  # all zeros
	result[terrain] = Citizen.OUTPUT_BUILT if built else Citizen.OUTPUT[terrain]
	return result


## The terrain of a hex is whichever of its values is highest.
func _highest_value() -> int:
	if values.is_empty():
		return TerrainTypes.Type.WATER
	var best := 0
	for i in range(1, values.size()):
		if values[i] > values[best]:
			best = i
	return best
