class_name WorldMap
extends RefCounted
## The grid of terrain, plus pathfinding over it.

var tiles: Array[Tile] = []  # one per hex, row by row
var astar := AStar2D.new()  # finds routes between connected points


## "tile_values" is what generate() returns: one array of values per hex.
func _init(tile_values: Array) -> void:
	for i in tile_values.size():
		var cell := Vector2i(i % WorldMapSettings.SIZE.x, i / WorldMapSettings.SIZE.x)
		tiles.append(Tile.new(cell, tile_values[i]))
	# One point for each land hex, joined to its land neighbours.
	for y in WorldMapSettings.SIZE.y:
		for x in WorldMapSettings.SIZE.x:
			var cell := Vector2i(x, y)
			if not is_land(cell):
				continue
			astar.add_point(_point_id(cell), Hex.center(cell))
			for other in Hex.neighbors(cell):
				if is_land(other) and astar.has_point(_point_id(other)):
					astar.connect_points(_point_id(cell), _point_id(other))


func _point_id(cell: Vector2i) -> int:
	return cell.y * WorldMapSettings.SIZE.x + cell.x


static func generate(map_seed: int, biome_size := WorldMapSettings.BIOME_SIZE) -> Array:
	var water := _make_noise(map_seed, WorldMapSettings.WATER_FREQUENCY)
	# One noise map for each value, in the same order as the Terrain enum.
	var noises: Array[FastNoiseLite] = []
	for i in 4:
		noises.append(_make_noise(map_seed + 1 + i,
				WorldMapSettings.BIOME_FREQUENCY / biome_size))

	var data := []
	for y in WorldMapSettings.SIZE.y:
		for x in WorldMapSettings.SIZE.x:
			var entry := PackedFloat32Array()
			if water.get_noise_2d(x, y) >= WorldMapSettings.WATER_LEVEL:
				for noise in noises:
					# Noise runs from -1 to 1; shift it to 0 to 1 so it can be
					# used as a resource amount.
					entry.append((noise.get_noise_2d(x, y) + 1.0) / 2.0)
			data.append(entry)
	_balance(data)
	return data


## Nudges each terrain's values up or down until every terrain wins about the
## same number of land hexes, so no map is mostly one terrain.
static func _balance(data: Array) -> void:
	var land := 0
	for entry in data:
		if not entry.is_empty():
			land += 1
	if land == 0:
		return
	var kinds := 4
	var bias := PackedFloat32Array()
	bias.resize(kinds)
	for attempt in 300:
		var counts := PackedInt32Array()
		counts.resize(kinds)
		for entry in data:
			if entry.is_empty():
				continue
			var best := 0
			for i in range(1, kinds):
				if entry[i] + bias[i] > entry[best] + bias[best]:
					best = i
			counts[best] += 1
		var worst := 0.0
		for i in kinds:
			var share := float(counts[i]) / land
			worst = maxf(worst, absf(share - 1.0 / kinds))
			bias[i] += (1.0 / kinds - share) * 0.15
		if worst < 0.01:
			break
	# Shifted values may leave 0..1; only their order and size matter downstream.
	for entry in data:
		if entry.is_empty():
			continue
		for i in kinds:
			entry[i] += bias[i]


static func _make_noise(noise_seed: int, frequency: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.frequency = frequency
	return noise


func in_bounds(cell: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, WorldMapSettings.SIZE).has_point(cell)


## The Tile object for a hex. The cell must be on the map.
func tile_at(cell: Vector2i) -> Tile:
	return tiles[_point_id(cell)]


func terrain_at(cell: Vector2i) -> int:
	return tile_at(cell).terrain


## [desert, forest, mountain, plains] for a hex, or empty for water.
func values_at(cell: Vector2i) -> PackedFloat32Array:
	return tile_at(cell).values


func is_land(cell: Vector2i) -> bool:
	return in_bounds(cell) and tile_at(cell).is_land()


func nearest_land(target: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	for y in WorldMapSettings.SIZE.y:
		for x in WorldMapSettings.SIZE.x:
			var cell := Vector2i(x, y)
			if is_land(cell) and (best.x < 0 or cell.distance_squared_to(target) < best.distance_squared_to(target)):
				best = cell
	return best


## Returns the cells to walk through, not including the starting cell.
## Empty if there is no way to get there. "blocked" lists pairs of neighbouring
## cells, [a, b], that can't be stepped between.
func find_path(from: Vector2i, to: Vector2i, blocked: Array = []) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if not is_land(from) or not is_land(to):
		return path
	# Cut those links just for this search, then put them back.
	var cut := []
	for pair in blocked:
		var a := _point_id(pair[0])
		var b := _point_id(pair[1])
		if astar.has_point(a) and astar.has_point(b) and astar.are_points_connected(a, b):
			astar.disconnect_points(a, b)
			cut.append([a, b])
	for id in astar.get_id_path(_point_id(from), _point_id(to)):
		path.append(Vector2i(id % WorldMapSettings.SIZE.x, id / WorldMapSettings.SIZE.x))
	for link in cut:
		astar.connect_points(link[0], link[1])
	if not path.is_empty():
		path.remove_at(0)
	return path
