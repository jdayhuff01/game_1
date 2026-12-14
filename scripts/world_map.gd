class_name WorldMap
extends RefCounted
## The grid of terrain, plus pathfinding over it.

# One entry per hex, row by row: [desert, forest, mountain, plains], each from
# 0 to 1. Water hexes have an empty array.
var values: Array
var tiles: PackedByteArray  # the Terrain of each hex, worked out from "values"
var astar := AStar2D.new()  # finds routes between connected points


func _init(tile_values: Array) -> void:
	values = tile_values
	for entry in values:
		tiles.append(_terrain_from(entry))
	# One point for each land hex, joined to its land neighbours.
	for y in Defs.MAP_SIZE.y:
		for x in Defs.MAP_SIZE.x:
			var cell := Vector2i(x, y)
			if not is_land(cell):
				continue
			astar.add_point(_point_id(cell), Hex.center(cell), 1.0 / Defs.SPEED_ON[terrain_at(cell)])
			for other in Hex.neighbors(cell):
				if is_land(other) and astar.has_point(_point_id(other)):
					astar.connect_points(_point_id(cell), _point_id(other))


func _point_id(cell: Vector2i) -> int:
	return cell.y * Defs.MAP_SIZE.x + cell.x


static func generate(map_seed: int) -> Array:
	var water := _make_noise(map_seed, 0.08)
	# One noise map for each value, in the same order as the Terrain enum.
	var noises: Array[FastNoiseLite] = []
	for i in 4:
		noises.append(_make_noise(map_seed + 1 + i, 0.1))

	var data := []
	for y in Defs.MAP_SIZE.y:
		for x in Defs.MAP_SIZE.x:
			var entry := PackedFloat32Array()
			if water.get_noise_2d(x, y) >= -0.25:
				for noise in noises:
					# Noise runs from -1 to 1; shift it to 0 to 1 so it can be
					# used as a resource amount.
					entry.append((noise.get_noise_2d(x, y) + 1.0) / 2.0)
			data.append(entry)
	return data


static func _make_noise(noise_seed: int, frequency: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.frequency = frequency
	return noise


## The terrain of a hex is whichever of its values is highest.
static func _terrain_from(entry: PackedFloat32Array) -> int:
	if entry.is_empty():
		return Defs.Terrain.WATER
	var best := 0
	for i in range(1, entry.size()):
		if entry[i] > entry[best]:
			best = i
	return best


func in_bounds(cell: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, Defs.MAP_SIZE).has_point(cell)


func terrain_at(cell: Vector2i) -> int:
	return tiles[_point_id(cell)]


## [desert, forest, mountain, plains] for a hex, or empty for water.
func values_at(cell: Vector2i) -> PackedFloat32Array:
	return values[_point_id(cell)]


func is_land(cell: Vector2i) -> bool:
	return in_bounds(cell) and terrain_at(cell) != Defs.Terrain.WATER


func nearest_land(target: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	for y in Defs.MAP_SIZE.y:
		for x in Defs.MAP_SIZE.x:
			var cell := Vector2i(x, y)
			if is_land(cell) and (best.x < 0 or cell.distance_squared_to(target) < best.distance_squared_to(target)):
				best = cell
	return best


## Returns the cells to walk through, not including the starting cell.
## Empty if there is no way to get there.
func find_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if not is_land(from) or not is_land(to):
		return path
	for id in astar.get_id_path(_point_id(from), _point_id(to)):
		path.append(Vector2i(id % Defs.MAP_SIZE.x, id / Defs.MAP_SIZE.x))
	if not path.is_empty():
		path.remove_at(0)
	return path
