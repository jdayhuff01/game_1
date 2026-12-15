class_name Game
extends Node
## The rules of the game.
##
## Only the HOST runs the simulation. A player never changes the game directly:
## they send a "request_..." message to the host, the host checks it is allowed,
## and then sends everyone the new state. That keeps both screens in agreement.

const SNAPSHOT_INTERVAL := 0.1  # seconds between state updates to the guest
const ZOMBIES := -1  # stands in for a player number; every wall blocks zombies
const NO_JOB := Vector2i(-1, -1)
var map: WorldMap
var players: Array[Player] = []  # people first (index 0 is the host), then NPCs
var starts: Array  # starting cell of each player
var units := {}  # id -> {owner, type, pos, hp, path}
var zombies := {}  # id -> {pos, hp, path, target}. The guest only gets pos and hp.
var time_to_collect := ResourceTypes.COLLECT_INTERVAL  # seconds until the next payout
var settlements := {}  # id -> {owner, cell, hp, training, time_left}
var clock := 0.0  # seconds since the match started
var turrets := {}  # id -> {owner, cell, time_left, reload}, where time_left 0 means finished
var bullets := {}  # id -> {pos, angle, target}. The guest only gets pos and angle.
## id -> {settlement, pos, goal, wait, job}, where job is the hex it works, or
## NO_JOB. The guest doesn't get goal or wait.
var citizens := {}

var walls := {}  # id -> {owner, a, b, hp, time_left}; it stands on the edge between hexes a and b

var _next_id := 1
var _growth := {}  # settlement id -> the part of a citizen gained (+) or lost (-) so far
var _snapshot_timer := 0.0
var _was_night := false  # to notice the moment night falls
var _spawn_progress := 0.0  # builds up at SPAWN_RATE; each whole 1 is a zombie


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


## The id of the wall on the edge between two neighbouring hexes, or -1.
func wall_at(a: Vector2i, b: Vector2i) -> int:
	for id in walls:
		var wall: Dictionary = walls[id]
		if (wall.a == a and wall.b == b) or (wall.a == b and wall.b == a):
			return id
	return -1


## Whether a player could put a wall between two hexes: neighbours, both land, at
## least one of them theirs. Says nothing about whether they can pay for it.
func can_build_wall(player: int, a: Vector2i, b: Vector2i) -> bool:
	if not map.is_land(a) or not map.is_land(b) or Hex.distance(a, b) != 1:
		return false
	if map.tile_at(a).owner != player and map.tile_at(b).owner != player:
		return false
	return wall_at(a, b) < 0


## Walls only get in the way once built, and never in their owner's way.
func _wall_stops(wall: Dictionary, mover: int) -> bool:
	return wall.time_left <= 0.0 and wall.owner != mover


## The id of the wall that stops "mover" stepping from hex a to hex b, or -1.
func _wall_blocking(a: Vector2i, b: Vector2i, mover: int) -> int:
	if a == b:
		return -1
	var id := wall_at(a, b)
	return id if id >= 0 and _wall_stops(walls[id], mover) else -1


## Every edge "mover" can't cross, in the form WorldMap.find_path wants.
func _edges_blocked_for(mover: int) -> Array:
	return walls.values().filter(_wall_stops.bind(mover)).map(func(wall): return [wall.a, wall.b])


## The match starts in daytime, then swaps every PHASE_LENGTH seconds.
func is_night() -> bool:
	return int(clock / DayNightSettings.PHASE_LENGTH) % 2 == 1


## Seconds until day turns to night, or night turns to day.
func time_left_in_phase() -> float:
	return DayNightSettings.PHASE_LENGTH - fmod(clock, DayNightSettings.PHASE_LENGTH)


## What a player's workers make each payout.
func production_of(player: int) -> PackedInt32Array:
	var total := PackedInt32Array()
	total.resize(Citizen.OUTPUT.size())  # all zeros
	for citizen in citizens.values():
		if citizen.job == NO_JOB or not settlements.has(citizen.settlement) \
				or settlements[citizen.settlement].owner != player:
			continue
		var amounts := map.tile_at(citizen.job).yields()
		for i in amounts.size():
			total[i] += amounts[i]
	if players[player].happiness < Citizen.UNHAPPY:
		for i in total.size():
			total[i] = int(total[i] * Citizen.UNHAPPY_OUTPUT)
	return total


## How many citizens a player has.
func population_of(player: int) -> int:
	var count := 0
	for citizen in citizens.values():
		if settlements.has(citizen.settlement) and settlements[citizen.settlement].owner == player:
			count += 1
	return count


## What the next payout adds to a player's stores, after their citizens have
## eaten. Negative means the stores are running down.
func income_of(player: int) -> PackedInt32Array:
	var total := production_of(player)
	total.resize(ResourceTypes.NAMES.size())  # gold too, which nobody makes yet
	var people := population_of(player)
	for i in Citizen.NEEDS.size():
		total[i] -= people * Citizen.NEEDS[i]
	return total


func citizens_of(settlement_id: int) -> Array:
	return citizens.values().filter(func(citizen): return citizen.settlement == settlement_id)


## The hexes a settlement's citizens can work: its owner's land within reach.
func work_cells(settlement_id: int) -> Array:
	var settlement: Dictionary = settlements[settlement_id]
	return Hex.area(settlement.cell, Settlement.CLAIM_RADIUS).filter(
		func(cell): return map.in_bounds(cell) and map.is_land(cell) \
				and map.tile_at(cell).owner == settlement.owner)


## A settlement can't grow past the number of places there are to work.
func capacity_of(settlement_id: int) -> int:
	return work_cells(settlement_id).size() * Citizen.PER_HEX


func workers_on(cell: Vector2i) -> int:
	var count := 0
	for citizen in citizens.values():
		if citizen.job == cell:
			count += 1
	return count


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
	var blocked := _edges_blocked_for(player)
	var slot := 0
	for id in unit_ids:
		if not units.has(id) or units[id].owner != player:
			continue
		var goal: Vector2i = goals[slot % goals.size()]
		var from := _walking_from(units[id].pos)
		var path := map.find_path(from, goal, blocked)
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
	var settlement_id := _take_id()
	settlements[settlement_id] = {"owner": player, "cell": cell, "hp": Settlement.HP, "training": "", "time_left": 0.0}
	_claim(player, Hex.area(cell, Settlement.CLAIM_RADIUS))
	for i in Citizen.START_COUNT:
		_spawn_citizen(settlement_id)
	units.erase(unit_id)
	_retarget_zombies()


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
	turrets[_take_id()] = {"owner": player, "cell": cell, "time_left": Turret.TRAIN_TIME, "reload": 0.0}


@rpc("any_peer", "call_local", "reliable")
func request_build_wall(a: Vector2i, b: Vector2i) -> void:
	var player := _sender_index()
	if player < 0 or not can_build_wall(player, a, b) or not players[player].can_afford(Walls.COST):
		return
	players[player].pay(Walls.COST)
	walls[_take_id()] = {"owner": player, "a": a, "b": b, "hp": float(Walls.HP), "time_left": Walls.BUILD_TIME}


func _sender_index() -> int:
	return _index_of_peer(multiplayer.get_remote_sender_id())


# --- Simulation (host only) --------------------------------------------------

func _physics_process(delta: float) -> void:
	if map == null or not multiplayer.is_server():
		return
	clock += delta
	_run_walls(delta)
	_move_units(delta)
	_spawn_zombies(delta)
	_run_zombies(delta)
	_run_citizens(delta)
	_run_bullets(delta)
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
		var next: Vector2 = unit.pos.move_toward(goal, step)
		var here := Hex.cell_at(unit.pos)
		if _wall_blocking(here, Hex.cell_at(next), unit.owner) >= 0:
			# Cutting across from off-centre can clip a wall: go to the middle first.
			# Otherwise the wall is in the way, so find another route (or stop).
			if not _step_back_to_middle(unit, here, unit.owner):
				unit.path = map.find_path(here, unit.path[-1], _edges_blocked_for(unit.owner))
			continue
		unit.pos = next
		if unit.pos == goal:
			unit.path.remove_at(0)


## For a unit or zombie that has run into a wall while between hex middles. It may
## only have clipped a corner; if so, going to the middle of its hex first gets it
## past. Says no when the wall really is between it and where it's heading.
func _step_back_to_middle(mover: Dictionary, here: Vector2i, owner: int) -> bool:
	if mover.pos == Hex.center(here) or mover.path[0] == here \
			or _wall_blocking(here, mover.path[0], owner) >= 0:
		return false
	mover.path.push_front(here)
	return true


func _run_walls(delta: float) -> void:
	for wall in walls.values():
		if wall.time_left > 0.0:
			wall.time_left = maxf(wall.time_left - delta, 0.0)
			if wall.time_left <= 0.0:
				_retarget_zombies()  # their routes may now be blocked


func _fight(delta: float) -> void:
	for unit in units.values():
		var damage: float = Units.TYPES[unit.type].DAMAGE
		if damage <= 0.0:
			continue
		var target_found := false
		for other in units.values():
			if other.owner != unit.owner and unit.pos.distance_to(other.pos) <= Units.TYPES[unit.type].ATTACK_RANGE:
				other.hp -= damage * delta
				target_found = true
				break  # one target at a time
		if target_found:
			continue
		for zombie in zombies.values():
			if unit.pos.distance_to(zombie.pos) <= Units.TYPES[unit.type].ATTACK_RANGE:
				zombie.hp -= damage * delta
				break
	# Remove the dead after everyone has swung, so neither side gets to hit first.
	for id in units.keys():
		if units[id].hp <= 0.0:
			units.erase(id)
	for id in zombies.keys():
		if zombies[id].hp <= 0.0:
			zombies.erase(id)


# --- Citizens (host only) ----------------------------------------------------
# Each one works a hex and uses up resources. Until there is a market, what they
# make and eat goes through their owner's stores.

func _spawn_citizen(settlement_id: int) -> void:
	# Just in front of the settlement, so it isn't hidden behind the picture.
	var pos := Hex.center(settlements[settlement_id].cell) + Vector2(0, Citizen.ROAM)
	var citizen := {"settlement": settlement_id, "pos": pos, "goal": pos, "wait": 0.0, "job": NO_JOB}
	citizens[_take_id()] = citizen
	_choose_job(citizen)


## Takes the free hex that helps most with whatever its owner is shortest of.
## A hex that stays no better than the current job doesn't tempt it away.
func _choose_job(citizen: Dictionary) -> void:
	var owner: int = settlements[citizen.settlement].owner
	var current: Vector2i = citizen.job
	citizen.job = NO_JOB  # so its own work isn't counted
	# What the stores will hold once everyone else has done their work.
	var expected := production_of(owner)
	for i in expected.size():
		expected[i] += players[owner].resources[i]
	var best := NO_JOB
	var best_score := 0.0
	var cells := work_cells(citizen.settlement)
	if cells.has(current):
		cells.push_front(current)  # first, so it wins a tie
	for cell in cells:
		if workers_on(cell) >= Citizen.PER_HEX:
			continue
		var amounts := map.tile_at(cell).yields()
		var score := 0.0
		for i in amounts.size():
			score += float(amounts[i]) / (expected[i] + 1)
		if score > best_score:
			best = cell
			best_score = score
	citizen.job = best


## How happiness changes at a payout, given what's in the stores before eating.
func happiness_change(stores: PackedInt32Array, people: int) -> float:
	var missing := 0.0  # 1.0 for each resource there is none of at all
	for i in Citizen.NEEDS.size():
		var needed: int = people * Citizen.NEEDS[i]
		if stores[i] < needed:
			missing += 1.0 - float(stores[i]) / needed
	if missing == 0.0:
		return Citizen.HAPPINESS_GAIN
	return -Citizen.HAPPINESS_LOSS * (pow(Citizen.LOSS_BASE, missing) - 1.0)


## Run at each payout, after the workers' output has been added: everyone eats,
## happiness moves, settlements grow or shrink, then some citizens rethink their jobs.
func _feed_citizens(player: int) -> void:
	var people := population_of(player)
	if people == 0:
		return
	var owner := players[player]
	owner.happiness = clampf(owner.happiness + happiness_change(owner.resources, people), 0.0, 100.0)
	for i in Citizen.NEEDS.size():
		owner.resources[i] = maxi(owner.resources[i] - people * Citizen.NEEDS[i], 0)

	var rate := 0.0
	if owner.happiness >= Citizen.CONTENT:
		rate = Citizen.GROWTH_RATE
	elif owner.happiness < Citizen.MISERABLE:
		rate = -Citizen.LEAVE_RATE
	for id in settlements:
		if settlements[id].owner != player:
			continue
		var residents := citizens_of(id).size()
		_growth[id] = _growth.get(id, 0.0) + residents * rate
		var change := int(_growth[id])  # whole citizens only; the rest carries over
		_growth[id] -= change
		if change > 0:
			for i in mini(change, capacity_of(id) - residents):
				_spawn_citizen(id)
		elif change < 0:
			# The last citizen always stays, so a settlement can recover.
			var leaving := mini(-change, residents - 1)
			for citizen_id in citizens.keys():
				if leaving <= 0:
					break
				if citizens[citizen_id].settlement == id:
					citizens.erase(citizen_id)
					leaving -= 1

	for citizen in citizens.values():
		if settlements[citizen.settlement].owner == player \
				and (citizen.job == NO_JOB or randf() < Citizen.JOB_REVIEW_CHANCE):
			_choose_job(citizen)


## Walk to work, then potter about there.
func _run_citizens(delta: float) -> void:
	for citizen in citizens.values():
		if citizen.pos != citizen.goal:
			citizen.pos = citizen.pos.move_toward(citizen.goal, Citizen.SPEED * delta)
		elif citizen.wait > 0.0:
			citizen.wait -= delta
		else:
			citizen.goal = _stroll_goal(citizen)
			citizen.wait = randf_range(0.0, Citizen.MAX_PAUSE)


## A spot on the hex it works. One that isn't next to that hex goes by way of the
## settlement, so it never cuts across water or someone else's ground.
func _stroll_goal(citizen: Dictionary) -> Vector2:
	var home: Vector2i = settlements[citizen.settlement].cell
	var cell: Vector2i = home if citizen.job == NO_JOB else citizen.job
	if Hex.distance(Hex.cell_at(citizen.pos), cell) > 1:
		cell = home
	return Hex.center(cell) + Vector2.from_angle(randf() * TAU) * randf() * Citizen.ROAM


# --- Zombies (host only) -----------------------------------------------------

## A burst of zombies when night falls, then a steady stream until morning,
## when any still alive die.
func _spawn_zombies(delta: float) -> void:
	if not is_night():
		_was_night = false
		zombies.clear()
		return
	var count := 0  # how many to add near each settlement right now
	if not _was_night:
		_was_night = true
		_spawn_progress = 0.0
		count = Zombie.INITIAL_SPAWN
	else:
		_spawn_progress += Zombie.SPAWN_RATE * delta
		count = int(_spawn_progress)
		_spawn_progress -= count
	if count == 0:
		return
	# Shuffled, so no settlement is always first in line when near MAX_ALIVE.
	var targets := settlements.values()
	targets.shuffle()
	for settlement in targets:
		_spawn_zombies_near(settlement.cell, mini(count, Zombie.MAX_ALIVE - zombies.size()))


## Puts zombies on random hexes that nobody owns, not too close and not too far.
func _spawn_zombies_near(middle: Vector2i, count: int) -> void:
	if count <= 0:
		return
	var cells := Hex.area(middle, Zombie.SPAWN_MAX_DISTANCE).filter(
		func(cell): return map.is_land(cell) and map.tile_at(cell).owner == Tile.NO_OWNER \
				and Hex.distance(cell, middle) >= Zombie.SPAWN_MIN_DISTANCE)
	cells.shuffle()
	for cell in cells:
		# Skip hexes cut off by water, such as small islands.
		if map.find_path(cell, middle).is_empty():
			continue
		zombies[_take_id()] = {"pos": Hex.center(cell), "hp": Zombie.HP, "path": [], "target": -1}
		count -= 1
		if count == 0:
			return


## Makes every zombie choose again, after a settlement appears or disappears.
func _retarget_zombies() -> void:
	for zombie in zombies.values():
		zombie.target = -1


## Heads for the nearest settlement that can be walked to. If walls shut off every
## one, heads for the nearest anyway and breaks through.
func _choose_target(zombie: Dictionary) -> void:
	var from := _walking_from(zombie.pos)
	var ids := settlements.keys()
	ids.sort_custom(func(a, b):
		return Hex.distance(from, settlements[a].cell) < Hex.distance(from, settlements[b].cell))
	for blocked in [_edges_blocked_for(ZOMBIES), []]:
		for id in ids:
			var path := map.find_path(from, settlements[id].cell, blocked)
			if not path.is_empty() or from == settlements[id].cell:
				zombie.target = id
				zombie.path = path
				return
	zombie.target = -2  # nowhere to go until the settlements change
	zombie.path = []


func _run_zombies(delta: float) -> void:
	for zombie in zombies.values():
		if zombie.target == -1:
			_choose_target(zombie)
		if not settlements.has(zombie.target):
			continue
		var settlement: Dictionary = settlements[zombie.target]
		var here := Hex.cell_at(zombie.pos)
		if zombie.pos.distance_to(Hex.center(settlement.cell)) <= Zombie.ATTACK_RANGE \
				and _wall_blocking(here, settlement.cell, ZOMBIES) < 0:
			settlement.hp -= Zombie.DAMAGE * delta
			if settlement.hp <= 0.0:
				_destroy_settlement(zombie.target)
		elif not zombie.path.is_empty():
			var goal := Hex.center(zombie.path[0])
			var next: Vector2 = zombie.pos.move_toward(goal, Zombie.SPEED * delta)
			var wall_id := _wall_blocking(here, Hex.cell_at(next), ZOMBIES)
			if wall_id >= 0:
				if not _step_back_to_middle(zombie, here, ZOMBIES):
					_damage_wall(wall_id, Zombie.DAMAGE * delta)
				continue
			zombie.pos = next
			if zombie.pos == goal:
				zombie.path.remove_at(0)


func _damage_wall(id: int, damage: float) -> void:
	walls[id].hp -= damage
	if walls[id].hp <= 0.0:
		walls.erase(id)
		_retarget_zombies()


## The owner loses the settlement and the land around it.
func _destroy_settlement(id: int) -> void:
	var lost: Dictionary = settlements[id]
	settlements.erase(id)
	_growth.erase(id)
	for citizen_id in citizens.keys():
		if citizens[citizen_id].settlement == id:
			citizens.erase(citizen_id)  # its home was destroyed
	for cell in Hex.area(lost.cell, Settlement.CLAIM_RADIUS):
		if map.in_bounds(cell) and map.tile_at(cell).owner == lost.owner:
			map.tile_at(cell).owner = Tile.NO_OWNER
	# Hand back any of those hexes that another settlement also covers.
	for other in settlements.values():
		_claim(other.owner, Hex.area(other.cell, Settlement.CLAIM_RADIUS))
	_retarget_zombies()


func _run_settlements(delta: float) -> void:
	for settlement in settlements.values():
		if settlement.training == "":
			continue
		settlement.time_left -= delta
		if settlement.time_left <= 0.0:
			_spawn_unit(settlement.owner, settlement.training, settlement.cell)
			settlement.training = ""


## Finishes building turrets, and fires the ones that are ready.
func _run_turrets(delta: float) -> void:
	for turret in turrets.values():
		if turret.time_left > 0.0:
			turret.time_left = maxf(turret.time_left - delta, 0.0)
			continue
		turret.reload = maxf(turret.reload - delta, 0.0)
		if turret.reload > 0.0:
			continue
		var from := Hex.center(turret.cell)
		var target := _nearest_zombie(from, Turret.ATTACK_RANGE)
		if target < 0:
			continue  # stays loaded until something comes into range
		bullets[_take_id()] = {"pos": from, "angle": from.angle_to_point(zombies[target].pos), "target": target}
		turret.reload = 1.0 / Turret.ATTACK_SPEED


## The id of the closest zombie within "reach" of a position, or -1 if there is none.
func _nearest_zombie(pos: Vector2, reach: float) -> int:
	var best := -1
	for id in zombies:
		var distance := pos.distance_to(zombies[id].pos)
		if distance <= reach:
			best = id
			reach = distance  # from now on, only something closer counts
	return best


## Bullets follow their zombie and hurt it when they get there.
func _run_bullets(delta: float) -> void:
	for id in bullets.keys():
		var bullet: Dictionary = bullets[id]
		if not zombies.has(bullet.target):
			bullets.erase(id)  # something else killed it first
			continue
		var zombie: Dictionary = zombies[bullet.target]
		var step := Bullet.SPEED * delta
		if bullet.pos.distance_to(zombie.pos) <= step:
			zombie.hp -= Turret.DAMAGE
			bullets.erase(id)
		else:
			bullet.angle = bullet.pos.angle_to_point(zombie.pos)
			bullet.pos = bullet.pos.move_toward(zombie.pos, step)


## Every COLLECT_INTERVAL seconds: workers hand in what they made, then eat.
func _collect(delta: float) -> void:
	time_to_collect -= delta
	if time_to_collect > 0.0:
		return
	time_to_collect += ResourceTypes.COLLECT_INTERVAL
	for i in players.size():
		var amounts := production_of(i)
		for r in amounts.size():
			players[i].resources[r] += amounts[r]
		_feed_citizens(i)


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
	# Zombies go as a flat list (id, x, y, hp, id, x, y, hp...) to keep this small.
	var packed_zombies := PackedFloat32Array()
	for id in zombies:
		var zombie: Dictionary = zombies[id]
		packed_zombies.append_array([id, zombie.pos.x, zombie.pos.y, zombie.hp])
	var packed_bullets := PackedFloat32Array()  # id, x, y, angle, and so on
	for id in bullets:
		var bullet: Dictionary = bullets[id]
		packed_bullets.append_array([id, bullet.pos.x, bullet.pos.y, bullet.angle])
	var packed_citizens := PackedFloat32Array()  # id, x, y, settlement, job x, job y, and so on
	for id in citizens:
		var citizen: Dictionary = citizens[id]
		packed_citizens.append_array([id, citizen.pos.x, citizen.pos.y,
				citizen.settlement, citizen.job.x, citizen.job.y])
	var state := [units, settlements, resources, owners, time_to_collect, clock, turrets, packed_zombies, packed_bullets, packed_citizens, walls,
			players.map(func(player): return player.happiness)]
	return var_to_bytes(state).compress(FileAccess.COMPRESSION_GZIP)


@rpc("authority", "call_remote", "unreliable_ordered")
func receive_state(packed: PackedByteArray) -> void:
	var state: Array = bytes_to_var(packed.decompress_dynamic(1 << 20, FileAccess.COMPRESSION_GZIP))
	units = state[0]
	settlements = state[1]
	for i in players.size():
		players[i].resources = state[2][i]
		players[i].happiness = state[11][i]
	for i in map.tiles.size():
		map.tiles[i].owner = state[3][i] - 1
	time_to_collect = state[4]
	clock = state[5]
	turrets = state[6]
	walls = state[10]
	zombies = {}
	for i in range(0, state[7].size(), 4):
		zombies[int(state[7][i])] = {"pos": Vector2(state[7][i + 1], state[7][i + 2]), "hp": state[7][i + 3]}
	bullets = {}
	for i in range(0, state[8].size(), 4):
		bullets[int(state[8][i])] = {"pos": Vector2(state[8][i + 1], state[8][i + 2]), "angle": state[8][i + 3]}
	citizens = {}
	for i in range(0, state[9].size(), 6):
		citizens[int(state[9][i])] = {"pos": Vector2(state[9][i + 1], state[9][i + 2]),
				"settlement": int(state[9][i + 3]), "job": Vector2i(int(state[9][i + 4]), int(state[9][i + 5]))}
