class_name Tile
extends RefCounted
## One hex of the map. Anything a single hex needs to remember goes here.

const NO_OWNER := -1

var cell: Vector2i  # its column and row
var values: PackedFloat32Array  # [desert, forest, mountain, plains], empty for water
var terrain: int  # a TerrainTypes.Type value
var owner := NO_OWNER  # index into Game.players
var richness := 0  # how much one worker makes here, before any work building; 0 for water


func _init(tile_cell: Vector2i, tile_values: PackedFloat32Array) -> void:
	cell = tile_cell
	values = tile_values
	terrain = _highest_value()
	if is_land():
		richness = _richness_of(cell, values)


func is_land() -> bool:
	return terrain != TerrainTypes.Type.WATER


## What one untaxed worker on this hex makes each payout: only its terrain's
## resource, and more of it with a work building. Water can't be worked.
func yields(built := false) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	if not is_land():
		return result
	result.resize(ResourceTypes.NAMES.size())  # all zeros
	result[terrain] = richness * (Citizen.BUILT_MULTIPLIER if built else 1.0)
	return result


## A number from RICHNESS_MIN to RICHNESS_MAX that looks random but comes out the
## same on every computer for the same map, so nothing has to be sent over the network.
static func _richness_of(tile_cell: Vector2i, tile_values: PackedFloat32Array) -> int:
	var mixed := tile_cell.x * 73856093 + tile_cell.y * 19349663
	for value in tile_values:
		mixed = mixed * 31 + int(value * 1000000.0)
	mixed &= 0x7fffffff
	mixed = ((mixed >> 16) ^ mixed) * 0x45d9f3b & 0x7fffffff
	mixed = ((mixed >> 16) ^ mixed) * 0x45d9f3b & 0x7fffffff
	mixed = (mixed >> 16) ^ mixed
	var span := Citizen.RICHNESS_MAX - Citizen.RICHNESS_MIN + 1
	return Citizen.RICHNESS_MIN + mixed % span


## The terrain of a hex is whichever of its values is highest.
func _highest_value() -> int:
	if values.is_empty():
		return TerrainTypes.Type.WATER
	var best := 0
	for i in range(1, values.size()):
		if values[i] > values[best]:
			best = i
	return best
