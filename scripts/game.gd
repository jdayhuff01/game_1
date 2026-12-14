class_name Game
extends Node
## The rules of the game.
##
## Only the HOST runs the simulation. A player never changes the game directly:
## they send a "request_..." message to the host, the host checks it is allowed,
## and then sends everyone the new state. That keeps both screens in agreement.

const SNAPSHOT_INTERVAL := 0.1  # seconds between state updates to the guest
var map: WorldMap
var players: Array[Player] = []  # people first (index 0 is the host), then NPCs
var starts: Array  # starting cell of each player
var units := {}  # id -> {owner, type, pos, hp, path}
var time_to_collect := ResourceTypes.COLLECT_INTERVAL  # seconds until the next payout
var settlements := {}  # id -> {owner, cell, training, time_left}
var clock := 0.0  # seconds since the match started
var turrets := {}  # id -> {owner, cell, time_left}, where time_left 0 means finished

var _next_id := 1
var _snapshot_timer := 0.0


## "ids" has one network id per player, with 0 standing for an NPC.
func setup(tile_values: Array, start_cells: Array, ids: Array) -> void:
	map = WorldMap.new(tile_values)
	starts = start_cells
	for i in ids.size():
		var color: Color = PlayerSettings.NPC_COLOR if ids[i] == 0 else PlayerSettings.COLORS[i]
		players.append(Player.new(ids[i], color))
	if multiplayer.is_server():
		# Only players with a starting cell begin with units.
		for i in starts.size():
			_spawn_unit(i, "settler", starts[i])
			# Stand the warrior beside the settler, not on top of them.
			var beside: Vector2i = starts[i]
			for cell in Hex.neighbors(starts[i]):
				if map.is_land(cell):
					beside = cell
					break
			_spawn_unit(i, "warrior", beside)


## Which player is sitting at this computer.
func my_index() -> int:
	return _index_of_peer(multiplayer.get_unique_id())


func _index_of_peer(peer_id: int) -> int:
	for i in players.size():
		if players[i].peer_id == peer_id:
			return i
	return -1


func can_found_settlement(cell: Vector2i) -> bool:
	if not map.is_land(cell):
		return false
	for settlement in settlements.values():
		if Hex.distance(settlement.cell, cell) < Settlement.MIN_DISTANCE:
			return false
	return turret_at(cell) < 0


## The id of the turret standing on a hex, or -1 if there is none.
func turret_at(cell: Vector2i) -> int:
	for id in turrets:
		if turrets[id].cell == cell:
			return id
	return -1


## Whether a player could put a building on this hex: it has to be theirs and empty.
## Says nothing about whether they can pay for it.
func can_build_on(player: int, cell: Vector2i) -> bool:
	if not map.in_bounds(cell) or not map.is_land(cell) or map.tile_at(cell).owner != player:
		return false
	for settlement in settlements.values():
		if settlement.cell == cell:
			return false
	return turret_at(cell) < 0


## The match starts in daytime, then swaps every PHASE_LENGTH seconds.
func is_night() -> bool:
	return int(clock / DayNightSettings.PHASE_LENGTH) % 2 == 1


## Seconds until day turns to night, or night turns to day.
func time_left_in_phase() -> float:
	return DayNightSettings.PHASE_LENGTH - fmod(clock, DayNightSettings.PHASE_LENGTH)


## What a player collects every 20 seconds from all the tiles they own.
func income_of(player: int) -> PackedInt32Array:
	var total := PackedInt32Array()
	total.resize(ResourceTypes.NAMES.size())  # all zeros
	for tile in map.tiles:
		if tile.owner != player:
			continue
		var amounts := tile.yields()
		for i in amounts.size():
			total[i] += amounts[i]
	return total


## Gives a player every unowned tile among "cells".
func _claim(player: int, cells: Array[Vector2i]) -> void:
	for cell in cells:
		if map.in_bounds(cell) and map.tile_at(cell).owner == Tile.NO_OWNER:
			map.tile_at(cell).owner = player


# --- Requests from players (run on the host) ---------------------------------

@rpc("any_peer", "call_local", "reliable")
func request_move(unit_ids: Array, target: Vector2i) -> void:
	var player := _sender_index()
	if player < 0 or not map.is_land(target):
		return
	# A group gathers around the clicked hex, so they don't stack.
	var goals := Hex.area(target, 2).filter(map.is_land)
	var slot := 0
	for id in unit_ids:
		if not units.has(id) or units[id].owner != player:
			continue
		var goal: Vector2i = goals[slot % goals.size()]
		var from := _walking_from(units[id].pos)
		var path := map.find_path(from, goal)
		# An empty path to our own cell just means "stop in the middle of it".
		if path.is_empty() and goal == from:
			path = [goal]
		units[id].path = path
		slot += 1


## The hex a route should start from. A unit cutting a corner can be just over
## the water's edge, so use the land next to it in that case.
func _walking_from(pos: Vector2) -> Vector2i:
	var cell := Hex.cell_at(pos)
	if map.is_land(cell):
		return cell
	for other in Hex.neighbors(cell):
		if map.is_land(other):
			return other
	return cell


@rpc("any_peer", "call_local", "reliable")
func request_found_settlement(unit_id: int) -> void:
	var player := _sender_index()
	if not units.has(unit_id):
		return
	var unit: Dictionary = units[unit_id]
	var cell := Hex.cell_at(unit.pos)
	if unit.owner != player or unit.type != "settler" or not can_found_settlement(cell):
		return
	settlements[_take_id()] = {"owner": player, "cell": cell, "training": "", "time_left": 0.0}
	_claim(player, Hex.area(cell, Settlement.CLAIM_RADIUS))
	units.erase(unit_id)


@rpc("any_peer", "call_local", "reliable")
func request_train(settlement_id: int, type: String) -> void:
	var player := _sender_index()
	if not settlements.has(settlement_id) or not Units.TYPES.has(type):
		return
	var settlement: Dictionary = settlements[settlement_id]
	var info: GDScript = Units.TYPES[type]
	if settlement.owner != player or settlement.training != "":
		return
	if not players[player].can_afford(info.COST):
		return
	players[player].pay(info.COST)
	settlement.training = type
	settlement.time_left = info.TRAIN_TIME


@rpc("any_peer", "call_local", "reliable")
func request_build_turret(cell: Vector2i) -> void:
	var player := _sender_index()
	if player < 0 or not can_build_on(player, cell) or not players[player].can_afford(Turret.COST):
		return
	players[player].pay(Turret.COST)
	turrets[_take_id()] = {"owner": player, "cell": cell, "time_left": Turret.TRAIN_TIME}


func _sender_index() -> int:
	return _index_of_peer(multiplayer.get_remote_sender_id())


# --- Simulation (host only) --------------------------------------------------

func _physics_process(delta: float) -> void:
	if map == null or not multiplayer.is_server():
		return
	clock += delta
	_move_units(delta)
	_fight(delta)
	_run_settlements(delta)
	_run_turrets(delta)
	_collect(delta)

	_snapshot_timer += delta
	if _snapshot_timer >= SNAPSHOT_INTERVAL and multiplayer.get_peers().size() > 0:
		_snapshot_timer = 0.0
		receive_state.rpc(_pack_state())


func _move_units(delta: float) -> void:
	for unit in units.values():
		if unit.path.is_empty():
			continue
		var step: float = Units.TYPES[unit.type].SPEED * delta
		var goal := Hex.center(unit.path[0])
		unit.pos = unit.pos.move_toward(goal, step)
		if unit.pos == goal:
			unit.path.remove_at(0)


func _fight(delta: float) -> void:
	for unit in units.values():
		var damage: float = Units.TYPES[unit.type].DAMAGE
		if damage <= 0.0:
			continue
		for other in units.values():
			if other.owner != unit.owner and unit.pos.distance_to(other.pos) <= Units.TYPES[unit.type].ATTACK_RANGE:
				other.hp -= damage * delta
				break  # one target at a time
	# Remove the dead after everyone has swung, so neither side gets to hit first.
	for id in units.keys():
		if units[id].hp <= 0.0:
			units.erase(id)


func _run_settlements(delta: float) -> void:
	for settlement in settlements.values():
		if settlement.training == "":
			continue
		settlement.time_left -= delta
		if settlement.time_left <= 0.0:
			_spawn_unit(settlement.owner, settlement.training, settlement.cell)
			settlement.training = ""


## Counts down the turrets that are still being built.
func _run_turrets(delta: float) -> void:
	for turret in turrets.values():
		turret.time_left = maxf(turret.time_left - delta, 0.0)


## Every 20 seconds, all owned tiles pay their owners at once.
func _collect(delta: float) -> void:
	time_to_collect -= delta
	if time_to_collect > 0.0:
		return
	time_to_collect += ResourceTypes.COLLECT_INTERVAL
	for i in players.size():
		var amounts := income_of(i)
		for r in amounts.size():
			players[i].resources[r] += amounts[r]


func _spawn_unit(player: int, type: String, cell: Vector2i) -> void:
	units[_take_id()] = {
		"owner": player,
		"type": type,
		"pos": Hex.center(cell),
		"hp": Units.TYPES[type].HP,
		"path": [],
	}


func _take_id() -> int:
	_next_id += 1
	return _next_id


# --- State sent from the host to the guest -----------------------------------

## Squashes the state small enough to fit in one network packet.
func _pack_state() -> PackedByteArray:
	var resources := players.map(func(player): return player.resources)
	var owners := PackedByteArray()  # 0 = no owner, 1 = player 0, and so on
	for tile in map.tiles:
		owners.append(tile.owner + 1)
	var state := [units, settlements, resources, owners, time_to_collect, clock, turrets]
	return var_to_bytes(state).compress(FileAccess.COMPRESSION_GZIP)


@rpc("authority", "call_remote", "unreliable_ordered")
func receive_state(packed: PackedByteArray) -> void:
	var state: Array = bytes_to_var(packed.decompress_dynamic(1 << 20, FileAccess.COMPRESSION_GZIP))
	units = state[0]
	settlements = state[1]
	for i in players.size():
		players[i].resources = state[2][i]
	for i in map.tiles.size():
		map.tiles[i].owner = state[3][i] - 1
	time_to_collect = state[4]
	clock = state[5]
	turrets = state[6]
