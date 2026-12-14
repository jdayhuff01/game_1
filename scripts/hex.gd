class_name Hex
## Math for a grid of hexagons with a point at the top.
##
## A "cell" is (column, row) in the grid. Every other row is shifted right by
## half a hex. A "position" is a spot on the flat ground, measured so that the
## centres of two neighbouring hexes are exactly 1 apart.

const ROW_HEIGHT := 0.8660254  # distance between rows
const RADIUS := 0.5773503  # centre of a hex to one of its points

# The six neighbours differ between even and odd rows because of the shift.
const EVEN_ROW := [
	Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
]
const ODD_ROW := [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 1),
]


static func center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x + 0.5 + 0.5 * (cell.y & 1), cell.y * ROW_HEIGHT + RADIUS)


## Which hex a position is inside: the one with the nearest centre.
static func cell_at(pos: Vector2) -> Vector2i:
	var row := roundi((pos.y - RADIUS) / ROW_HEIGHT)
	var best := Vector2i.ZERO
	var best_distance := INF
	for y in range(row - 1, row + 2):
		var x := roundi(pos.x - 0.5 - 0.5 * (y & 1))
		var distance := pos.distance_squared_to(center(Vector2i(x, y)))
		if distance < best_distance:
			best = Vector2i(x, y)
			best_distance = distance
	return best


static func neighbors(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for offset in (ODD_ROW if cell.y & 1 else EVEN_ROW):
		result.append(cell + offset)
	return result


## Every cell within "radius" steps, nearest first (the cell itself comes first).
static func area(cell: Vector2i, radius: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = [cell]
	var ring: Array[Vector2i] = [cell]
	for step in radius:
		var next: Array[Vector2i] = []
		for from in ring:
			for to in neighbors(from):
				if not result.has(to):
					result.append(to)
					next.append(to)
		ring = next
	return result


## How many steps it takes to get from one cell to another.
static func distance(a: Vector2i, b: Vector2i) -> int:
	var aq := a.x - (a.y - (a.y & 1)) / 2
	var bq := b.x - (b.y - (b.y & 1)) / 2
	var dq := aq - bq
	var dr := a.y - b.y
	return (absi(dq) + absi(dr) + absi(dq + dr)) / 2


## One of the six points of a hex, as a position. Corner 0 is upper right.
static func corner(cell: Vector2i, index: int) -> Vector2:
	return center(cell) + Vector2.from_angle(deg_to_rad(60.0 * index - 30.0)) * RADIUS
