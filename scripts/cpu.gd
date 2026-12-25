class_name CpuPlayer
extends RefCounted
## Runs one of the computer's countries. Host only: it uses the same actions a
## person's clicks lead to.

var index: int  # which player it is
var style: Dictionary  # one of CpuSettings.PERSONALITIES
var _sites := {}  # settler id -> the hex it is heading for


func _init(player_index: int, personality: Dictionary) -> void:
	index = player_index
	style = personality


func think(game: Game) -> void:
	_set_policy(game)
	_lead_settlers(game)
	_spend(game)


func _set_policy(game: Game) -> void:
	var me := game.players[index]
	# Ease off the tax while citizens are unhappy, and go back once they aren't.
	if me.happiness < Citizen.CONTENT:
		me.tax = maxf(me.tax - Economy.TAX_STEP, Economy.TAX_STEP * 2)
	elif me.tax < style.tax:
		me.tax = minf(me.tax + Economy.TAX_STEP, style.tax)

	var leader := -1
	var most := 0
	for other in game.players.size():
		if other != index and game.population_of(other) > most:
			leader = other
			most = game.population_of(other)
	for other in game.players.size():
		if other == index:
			continue
		# Only shut out a leader that is actually ahead.
		var shut: bool = style.embargo_leader and other == leader and most > game.population_of(index)
		me.tariffs[other] = Economy.EMBARGO if shut else style.tariff


func _lead_settlers(game: Game) -> void:
	for id in game.units.keys():
		var unit: Dictionary = game.units[id]
		if unit.owner != index or unit.type != "settler":
			continue
		var here := Hex.cell_at(unit.pos)
		var homes := _my_settlements(game)
		# The first one settles straight away, wherever it is.
		if homes.is_empty():
			game.queue_order(index, {"type": "found", "unit": id})
			continue
		# Otherwise walk to a good spot and settle there, as two orders in a row.
		var site := _sites.get(id, Game.NO_JOB) as Vector2i
		if site == Game.NO_JOB or not game.can_found_settlement(site):
			site = _find_site(game, game.settlements[homes[0]].cell, here)
		if site == Game.NO_JOB:
			continue
		_sites[id] = site
		if site != here:
			game.queue_order(index, {"type": "move", "units": [id], "target": site})
		game.queue_order(index, {"type": "found", "unit": id})


## The reachable place near "middle" with the most kinds of terrain around it.
func _find_site(game: Game, middle: Vector2i, from: Vector2i) -> Vector2i:
	var scored := []
	for cell in Hex.area(middle, CpuSettings.SEARCH_RADIUS):
		if not game.can_found_settlement(cell):
			continue
		var kinds := {}
		var room := 0
		for near in Hex.area(cell, Settlement.CLAIM_RADIUS):
			if game.map.is_land(near) and game.map.tile_at(near).owner == Tile.NO_OWNER:
				kinds[game.map.terrain_at(near)] = true
				room += 1
		scored.append([kinds.size() * 10 + room - Hex.distance(cell, from), cell])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	for entry in scored:
		if not game.map.find_path(from, entry[1]).is_empty():
			return entry[1]
	return Game.NO_JOB


func _spend(game: Game) -> void:
	var me := game.players[index]
	var homes := _my_settlements(game)
	var settlers := 0
	var warriors := 0
	var archers := 0
	for unit in game.units.values():
		if unit.owner == index:
			settlers += int(unit.type == "settler")
			warriors += int(unit.type == "warrior")
			archers += int(unit.type == "archer")
	for id in homes:
		settlers += int(game.settlements[id].training == "settler")
		warriors += int(game.settlements[id].training == "warrior")
		archers += int(game.settlements[id].training == "archer")

	# A turret for each settlement comes first, to hold off the zombies.
	var turrets := game.turrets.values().filter(func(turret): return turret.owner == index).size()
	if turrets < homes.size() and game.available_gold(index) >= Turret.COST:
		for cell in game.work_cells(homes[turrets]):
			if game.can_build_on(index, cell) and not game.buildings.has(cell):
				game.queue_order(index, {"type": "turret", "cell": cell})
				break
		return
	for id in homes:
		if game.settlements[id].training != "":
			continue
		if settlers == 0 and homes.size() < style.settlements:
			# Save up for it rather than spending the gold on warriors.
			if game.available_gold(index) >= game.train_cost(index, "settler"):
				game.queue_order(index, {"type": "train", "settlement": id, "unit_type": "settler"})
				settlers += 1
		elif warriors < style.warriors and game.available_gold(index) >= Warrior.COST:
			game.queue_order(index, {"type": "train", "settlement": id, "unit_type": "warrior"})
			warriors += 1
		elif archers < ceili(style.warriors / 2.0) and game.available_gold(index) >= Archer.COST:
			game.queue_order(index, {"type": "train", "settlement": id, "unit_type": "archer"})
			archers += 1


func _my_settlements(game: Game) -> Array:
	return game.settlements.keys().filter(func(id): return game.settlements[id].owner == index)
