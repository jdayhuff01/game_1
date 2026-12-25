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
const MINE := -2  # stands in for a player number: the gold mine, in trades
const WORLD := -1  # likewise the outside world
var map: WorldMap
var players: Array[Player] = []  # people first (index 0 is the host), then NPCs
var starts: Array  # starting cell of each player
var units := {}  # id -> {owner, type, pos, hp, path}
var zombies := {}  # id -> {pos, hp, path, target, atk, chase, chase_cell}. The guest only gets pos, hp and atk.
# "atk" is where it is hitting right now, or null. "chase" is the unit that hit it and
# that it is going after, or -1.
var settlements := {}  # id -> {owner, cell, hp, training, time_left}
var clock := 0.0  # seconds since the match started
var turrets := {}  # id -> {owner, cell, time_left, reload}, where time_left 0 means finished
var bullets := {}  # id -> {pos, angle, target}. The guest only gets pos and angle.
## id -> {settlement, pos, goal, wait, job}, where job is the hex it works, or
## NO_JOB. The guest doesn't get goal or wait.
var citizens := {}

var walls := {}  # id -> {owner, a, b, hp, time_left}; it stands on the edge between hexes a and b

## Gold per unit of each resource, in the same order as ResourceTypes.NAMES.
var prices := PackedFloat32Array([Economy.BASE_PRICE, Economy.BASE_PRICE, Economy.BASE_PRICE, Economy.BASE_PRICE])

var markets := {}  # cell -> level (1 to Marketplace.MAX_LEVEL): the hexes with a marketplace
var buildings := {}  # cell -> level (1 to WorkBuildings.MAX_LEVEL): the hexes with a work building

## What changed hands at the last payout, as [seller, buyer, resource, amount]
## (MINE for the gold mine, WORLD for the outside world), and how many payouts there have been. Both are sent to guests.
var last_trades: Array = []
var payouts := 0
var _flows: Array = []  # filled in by run_market()
var _mine_deal := {}  # what the gold mine bought at the last run_market(): bought, spent

## The gold mine: {cell, miners, gold, stock, fed, carry}. "stock" is goods it has
## bought towards its next miners, "fed" how much of its upkeep it got last payout
## (0 to 1) and "carry" the part of a miner it has grown or lost so far.
var mine := {}

var cpus: Array[CpuPlayer] = []  # host only: the countries the computer runs

var winner := -1  # the player who has won, or -1 while the match is on
var win_reason := ""
## For each player, how many payouts in a row they've held [population, territory].
var held: Array = []

## Turns: everyone plans at once, then the turn plays out. Orders are only taken
## while planning, and nothing moves until the turn is played.
var turn := 1
var resolving := false  # true while the turn plays out
var plan_time_left := TurnSettings.PLAN_TIME
var action_time := 0.0  # game seconds the action phase has run
var orders: Array = []  # per player: the orders they have given this turn, in order
var _running: Array = []  # host only: the move each player's list is waiting on

var done: Array = []  # for each player, whether they have finished planning (computer countries always have)

var _next_id := 1
var _growth := {}  # settlement id -> the part of a citizen gained (+) or lost (-) so far
var _snapshot_timer := 0.0
var _was_night := false  # to notice the moment night falls


## "ids" has one network id per player, with 0 standing for an NPC.
func setup(tile_values: Array, start_cells: Array, ids: Array) -> void:
	map = WorldMap.new(tile_values)
	starts = start_cells
	mine = {"cell": map.nearest_land(WorldMapSettings.SIZE / 2), "miners": GoldMine.START_MINERS,
			"gold": GoldMine.START_GOLD, "stock": PackedFloat32Array([0, 0, 0, 0]), "fed": 1.0, "carry": 0.0}
	for i in ids.size():
		players.append(Player.new(ids[i], PlayerSettings.COLORS[i]))
		if ids[i] == 0:
			cpus.append(CpuPlayer.new(i, CpuSettings.PERSONALITIES[cpus.size() % CpuSettings.PERSONALITIES.size()]))
	for i in players.size():
		held.append([0, 0])
		orders.append([])
		_running.append(null)
	done.resize(players.size())
	done.fill(false)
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
		_start_planning()  # the first turn, once everyone has something to give orders to


## Which player is sitting at this computer.
func my_index() -> int:
	return _index_of_peer(multiplayer.get_unique_id())


func _index_of_peer(peer_id: int) -> int:
	for i in players.size():
		if players[i].peer_id == peer_id:
			return i
	return -1


func can_found_settlement(cell: Vector2i) -> bool:
	if not map.is_land(cell) or Hex.distance(mine.cell, cell) < GoldMine.CLEARANCE:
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
	if not map.in_bounds(cell) or not map.is_land(cell) or map.tile_at(cell).owner != player or cell == mine.cell:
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


## What a player's workers make each payout, after tax has slowed them down.
func production_of(player: int) -> PackedFloat32Array:
	var total := PackedFloat32Array()
	total.resize(ResourceTypes.NAMES.size())  # all zeros
	for citizen in citizens.values():
		if citizen.job == NO_JOB or not settlements.has(citizen.settlement) \
				or settlements[citizen.settlement].owner != player:
			continue
		var amounts := yields_at(citizen.job)
		for i in amounts.size():
			total[i] += amounts[i]
	var effort := 1.0 - players[player].tax
	if players[player].happiness < Citizen.UNHAPPY:
		effort *= Citizen.UNHAPPY_OUTPUT
	for i in total.size():
		total[i] *= effort
	return total


## 0 if there is no work building on the hex.
func building_level(cell: Vector2i) -> int:
	return buildings.get(cell, 0)


## Whether a player could build, or improve, a work building on a hex: it must be
## theirs, free of settlements and turrets, and not already at the top level.
func can_upgrade(player: int, cell: Vector2i) -> bool:
	return can_build_on(player, cell) and not markets.has(cell) and building_level(cell) < WorkBuildings.MAX_LEVEL


## 0 if there is no marketplace on the hex.
func market_level(cell: Vector2i) -> int:
	return markets.get(cell, 0)


## Whether a player could build, or improve, a marketplace on a hex: theirs, free,
## and without a work building (a marketplace takes the hex off the workers).
func can_upgrade_market(player: int, cell: Vector2i) -> bool:
	return can_build_on(player, cell) and not buildings.has(cell) and market_level(cell) < Marketplace.MAX_LEVEL


func market_upgrade_cost(cell: Vector2i) -> int:
	return Marketplace.GOLD_COST[mini(market_level(cell) + 1, Marketplace.MAX_LEVEL)]


## The share taken off a player's shipping costs by all their marketplaces.
func trade_discount(player: int) -> float:
	var keep := 1.0
	for cell in markets:
		if map.tile_at(cell).owner == player:
			keep *= 1.0 - Marketplace.SHIPPING_DISCOUNT[markets[cell]]
	return 1.0 - keep


## The settlements goods leave from or arrive at: a country's, or the gold mine's hex.
func _trade_ends(player: int) -> Array[Vector2i]:
	var ends: Array[Vector2i] = []
	if player == MINE:
		ends.append(mine.cell)
	else:
		for settlement in settlements.values():
			if settlement.owner == player:
				ends.append(settlement.cell)
	return ends


## The hexes goods walk between two countries (or a country and the gold mine, MINE),
## from one settlement to another, over land. It uses the nearest pair of settlements
## that are connected. Empty if there is no way to get there.
func trade_route(a: int, b: int) -> Array[Vector2i]:
	var pairs := []
	for from in _trade_ends(a):
		for to in _trade_ends(b):
			pairs.append([Hex.distance(from, to), from, to])
	pairs.sort_custom(func(x, y): return x[0] < y[0])
	for k in mini(pairs.size(), 4):  # an island's neighbours may not be reachable
		var path := map.find_path(pairs[k][1], pairs[k][2])
		if not path.is_empty() or pairs[k][1] == pairs[k][2]:
			var route: Array[Vector2i] = [pairs[k][1]]
			route.append_array(path)
			return route
	var none: Array[Vector2i] = []
	return none


## What it costs to move goods between two countries (or MINE), as a share of their
## price. -1 if they can't get to each other.
func shipping_rate(a: int, b: int) -> float:
	var route := trade_route(a, b)
	if route.is_empty():
		return -1.0
	var rate: float = (route.size() - 1) * Economy.SHIPPING_PER_HEX
	for end in [a, b]:
		if end >= 0:
			rate *= 1.0 - trade_discount(end)
	return rate


## Workers whose hex has just been taken away look for work elsewhere.
func _rehome_workers(cell: Vector2i) -> void:
	for citizen in citizens.values():
		if citizen.job == cell:
			_choose_job(citizen)


## What it costs a player, in gold, to take the hex's building up a level.
func upgrade_cost(cell: Vector2i) -> int:
	return WorkBuildings.GOLD_COST[mini(building_level(cell) + 1, WorkBuildings.MAX_LEVEL)]


## What one untaxed worker makes on a hex, counting any work building.
func yields_at(cell: Vector2i) -> PackedFloat32Array:
	return map.tile_at(cell).yields(building_level(cell))


## What a player's citizens use up each payout.
func needs_of(player: int) -> PackedFloat32Array:
	var people := population_of(player)
	var total := PackedFloat32Array()
	for amount in Citizen.NEEDS:
		total.append(people * amount)
	return total


## How many citizens a player has.
func population_of(player: int) -> int:
	var count := 0
	for citizen in citizens.values():
		if settlements.has(citizen.settlement) and settlements[citizen.settlement].owner == player:
			count += 1
	return count


## What amounts of the four resources are worth at today's prices.
func value_of(amounts: PackedFloat32Array) -> float:
	var value := 0.0
	for i in amounts.size():
		value += amounts[i] * prices[i]
	return value


## Gold a player's tax and tariffs bring in from a payout's account.
func gold_income(player: int, account: Dictionary) -> float:
	return maxf(account.earned - account.cost, 0.0) * players[player].tax + account.duties


## How much of each resource "seller" sent to "buyer" at the last payout. Either
## can be MINE (the gold mine, which only buys).
func traded_last_payout(seller: int, buyer: int) -> PackedFloat32Array:
	var total := PackedFloat32Array([0, 0, 0, 0])
	for flow in last_trades:
		if flow[0] == seller and flow[1] == buyer:
			total[flow[2]] += flow[3]
	return total


func trades_between(a: int, b: int) -> bool:
	return players[a].tariffs[b] != Economy.EMBARGO and players[b].tariffs[a] != Economy.EMBARGO


## The share of what citizens lack that they will buy from a rival at a tariff.
func rival_share(rate: float) -> float:
	return clampf(1.0 - rate / Economy.TARIFF_MAX, 0.0, 1.0)


## Works out who buys what from whom this payout, without changing anything.
## Citizens use what they made first. Then they buy what they lack from rivals,
## lowest tariff first, as far as rival_share() allows. Whatever is left over goes to the gold mine, as far as it
## wants it and has gold to pay. Returns one account per player: "earned" and
## "cost" are in gold ("own" is the part of both that citizens made and used themselves), "purchases" the part of the cost spent on rivals' goods,
## "duties" the tariffs in that, "bought" and "sold" the amounts traded with
## rivals, "to_mine" the amounts sold to the mine and "imported" those bought from
## the outside world, which citizens only turn to once their stores run out.
func run_market() -> Array:
	_flows = []
	var accounts := []
	var lacking := []
	var spare := []
	for player in players.size():
		var made := production_of(player)
		var needs := needs_of(player)
		var own := PackedFloat32Array()
		var short := PackedFloat32Array()
		var extra := PackedFloat32Array()
		for i in prices.size():
			own.append(minf(made[i], needs[i]))
			short.append(needs[i] - own[i])
			extra.append(made[i] - own[i])
		lacking.append(short)
		spare.append(extra)
		accounts.append({"own": value_of(own), "earned": value_of(own), "cost": value_of(own), "duties": 0.0, "purchases": 0.0,
				"shipping": 0.0,
				"bought": PackedFloat32Array([0, 0, 0, 0]), "sold": PackedFloat32Array([0, 0, 0, 0]),
				"to_mine": PackedFloat32Array([0, 0, 0, 0]),
				"imported": PackedFloat32Array([0, 0, 0, 0])})

	var shortage := lacking.duplicate(true)  # as it was before any trade
	# What moving goods costs between each pair of countries, and to the gold mine.
	var ship := []
	for buyer in players.size():
		ship.append([])
		for seller in players.size():
			ship[buyer].append(0.0)
	for first in players.size():
		for second in range(first + 1, players.size()):
			var rate := shipping_rate(first, second)
			ship[first][second] = rate
			ship[second][first] = rate
	var mine_ship := []
	for player in players.size():
		mine_ship.append(shipping_rate(player, MINE))
	# What a buyer pays over the price for goods from each seller: tariff plus
	# shipping, or -1 if they can't trade at all (embargo, or no way to get there).
	var landed := []
	for buyer in players.size():
		landed.append([])
		for seller in players.size():
			var open: bool = seller != buyer and trades_between(buyer, seller) and ship[buyer][seller] >= 0.0
			landed[buyer].append(players[buyer].tariffs[seller] + ship[buyer][seller] if open else -1.0)
	# The rates low enough for anyone to buy at, cheapest first.
	var rates := []
	for buyer in players.size():
		for seller in players.size():
			var rate: float = landed[buyer][seller]
			if rate >= 0.0 and rival_share(rate) > 0.0 and not rates.has(rate):
				rates.append(rate)
	rates.sort()
	for i in prices.size():
		for rate in rates:
			# Each buyer asks its sellers in proportion to what they have to spare...
			var orders := []  # [buyer, seller, amount]
			var asked := {}  # seller -> total asked of it
			for buyer in players.size():
				var sellers := range(players.size()).filter(func(seller):
					return seller != buyer and spare[seller][i] > 0.0 and landed[buyer][seller] == rate)
				var on_offer := 0.0
				for seller in sellers:
					on_offer += spare[seller][i]
				# No more than this tariff leaves them willing to take, counting
				# what they already bought more cheaply.
				var willing: float = shortage[buyer][i] * rival_share(rate) - accounts[buyer].bought[i]
				var wanted := minf(minf(willing, lacking[buyer][i]), on_offer)
				if wanted <= 0.0:
					continue
				for seller in sellers:
					var amount: float = wanted * spare[seller][i] / on_offer
					orders.append([buyer, seller, amount])
					asked[seller] = asked.get(seller, 0.0) + amount
			# ...and a seller asked for more than it has shares it out.
			var shares := {}
			for seller in asked:
				shares[seller] = minf(spare[seller][i] / asked[seller], 1.0)
			for order in orders:
				var buyer: int = order[0]
				var seller: int = order[1]
				var amount: float = order[2] * shares[seller]
				lacking[buyer][i] -= amount
				spare[seller][i] -= amount
				accounts[buyer].bought[i] += amount
				accounts[seller].sold[i] += amount
				accounts[buyer].cost += amount * prices[i] * (1.0 + rate)
				accounts[buyer].purchases += amount * prices[i] * (1.0 + rate)
				accounts[buyer].duties += amount * prices[i] * players[buyer].tariffs[seller]
				accounts[buyer].shipping += amount * prices[i] * ship[buyer][seller]
				accounts[seller].earned += amount * prices[i]
				if amount > 0.0:
					_flows.append([seller, buyer, i, amount])
	# Last, the gold mine buys some of what is left, up to what it wants and can pay for.
	# The seller pays to get it there.
	var wanted := mine_demand()
	var gold_left: float = mine.gold
	var from_mine := PackedFloat32Array([0, 0, 0, 0])
	for i in prices.size():
		var on_offer := 0.0
		for player in players.size():
			if mine_ship[player] >= 0.0:
				on_offer += spare[player][i]
		var amount := minf(minf(wanted.upkeep[i] + wanted.growth[i], on_offer), gold_left / prices[i])
		if amount <= 0.0:
			continue
		for player in players.size():
			if mine_ship[player] < 0.0:
				continue
			var part: float = amount * spare[player][i] / on_offer
			if part > 0.0:
				accounts[player].earned += part * prices[i]
				accounts[player].cost += part * prices[i] * mine_ship[player]
				accounts[player].shipping += part * prices[i] * mine_ship[player]
				accounts[player].to_mine[i] += part
				_flows.append([player, MINE, i, part])
		from_mine[i] = amount
		gold_left -= amount * prices[i]
	_mine_deal = {"bought": from_mine, "spent": mine.gold - gold_left}
	for player in players.size():
		_buy_from_world(player, accounts[player], lacking[player])
	return accounts


## Buys from the outside world what citizens still lack and can't take out of their
## stores, as far as their sales, savings and remaining stores will pay for it.
func _buy_from_world(player: int, account: Dictionary, lacking: PackedFloat32Array) -> void:
	var owner := players[player]
	var wanted := PackedFloat32Array()
	var spare_stores := PackedFloat32Array()
	for i in prices.size():
		wanted.append(maxf(lacking[i] - owner.reserves[i], 0.0))
		spare_stores.append(maxf(owner.reserves[i] - lacking[i], 0.0))
	var bill := value_of(wanted) * Economy.WORLD_SELL
	if bill <= 0.0:
		return
	var money: float = account.earned - account.cost + owner.savings + value_of(spare_stores)
	var share := clampf(money / bill, 0.0, 1.0)
	for i in prices.size():
		var amount: float = wanted[i] * share
		if amount > 0.0:
			account.imported[i] = amount
			account.cost += amount * prices[i] * Economy.WORLD_SELL
			_flows.append([WORLD, player, i, amount])


## What the mine would like to buy this payout: "upkeep" for the miners it has,
## and "growth", the goods towards the next miners that it doesn't already hold.
func mine_demand() -> Dictionary:
	var upkeep := PackedFloat32Array()
	var growth := PackedFloat32Array()
	var new_miners := 0
	if mine.miners < GoldMine.MAX_MINERS:
		new_miners = maxi(1, roundi(mine.miners * GoldMine.GROWTH_RATE))
	for i in prices.size():
		upkeep.append(mine.miners * Citizen.NEEDS[i])
		growth.append(maxf(new_miners * GoldMine.BUILD_COST[i] - mine.stock[i], 0.0))
	return {"upkeep": upkeep, "growth": growth}


## Run at each payout, once the market has run: the mine pays for what it bought,
## its miners eat, and then they either grow in number or go hungry. Last, they mine.
func _run_mine() -> void:
	var bought: PackedFloat32Array = _mine_deal.bought
	var wanted := mine_demand()
	mine.gold -= _mine_deal.spent
	var fed := 0.0
	for i in prices.size():
		var eaten := minf(bought[i], wanted.upkeep[i])
		fed += eaten / wanted.upkeep[i] if wanted.upkeep[i] > 0.0 else 1.0
		mine.stock[i] += bought[i] - eaten  # the rest goes towards new miners
	mine.fed = fed / prices.size()
	if mine.fed < 0.999:
		mine.carry -= mine.miners * GoldMine.STARVE_RATE * (1.0 - mine.fed)
	else:
		# As many new miners as the stock pays for, up to this payout's share.
		var room := 0 if mine.miners >= GoldMine.MAX_MINERS else maxi(1, roundi(mine.miners * GoldMine.GROWTH_RATE))
		var affordable := room
		for i in prices.size():
			if GoldMine.BUILD_COST[i] > 0.0:
				affordable = mini(affordable, floori(mine.stock[i] / GoldMine.BUILD_COST[i]))
		for i in prices.size():
			mine.stock[i] -= affordable * GoldMine.BUILD_COST[i]
		mine.miners += affordable
	var change := int(mine.carry)  # whole miners only; the rest carries over
	mine.carry -= change
	mine.miners = clampi(mine.miners + change, 1, GoldMine.MAX_MINERS)
	mine.gold += mine.miners * GoldMine.GOLD_PER_MINER


## Gold to train a unit. Settlers cost more the more settlements you have.
func train_cost(player: int, type: String) -> int:
	if type != "settler":
		return Units.TYPES[type].COST
	var owned := settlements.values().filter(func(settlement): return settlement.owner == player).size()
	return Settlement.COST + Settlement.COST_STEP * owned


func citizens_of(settlement_id: int) -> Array:
	return citizens.values().filter(func(citizen): return citizen.settlement == settlement_id)


## The hexes a settlement's citizens can work: its owner's land within reach.
func work_cells(settlement_id: int) -> Array:
	var settlement: Dictionary = settlements[settlement_id]
	return Hex.area(settlement.cell, Settlement.CLAIM_RADIUS).filter(
		func(cell): return map.in_bounds(cell) and map.is_land(cell) \
				and map.tile_at(cell).owner == settlement.owner and not markets.has(cell))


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


# --- Orders --------------------------------------------------------------------
# While planning, a request only adds an order to the player's list: nothing on
# the board changes. When the action phase starts, every player's orders run in
# the order they were given (all players at once). A move order holds up the ones
# after it until its units have arrived.

## Sent to the player it belongs to, whenever something happens that they should hear about.
signal alert(text: String, cell: Variant)


## Gold a player would have left if every queued order went ahead.
func available_gold(player: int) -> float:
	var total: float = players[player].gold
	for order in orders[player]:
		total -= order.cost
	return total


func has_order(player: int, type: String, key: String, value) -> bool:
	for order in orders[player]:
		if order.type == type and order.get(key) == value:
			return true
	return false


## The level a building or marketplace on the hex will have once the queued orders are done.
func pending_level(player: int, cell: Vector2i, type: String) -> int:
	var level := building_level(cell) if type == "upgrade" else market_level(cell)
	for order in orders[player]:
		if order.type == type and order.cell == cell:
			level += 1
	return level


func order_cost(player: int, order: Dictionary) -> int:
	match order.type:
		"train":
			return train_cost(player, order.unit_type)
		"turret":
			return Turret.COST
		"upgrade":
			return WorkBuildings.GOLD_COST[mini(pending_level(player, order.cell, "upgrade") + 1, WorkBuildings.MAX_LEVEL)]
		"market":
			return Marketplace.GOLD_COST[mini(pending_level(player, order.cell, "market") + 1, Marketplace.MAX_LEVEL)]
		"wall":
			return Walls.COST
	return 0


## Where a unit will be once the orders given so far are done (for founding a settlement there).
func planned_cell(player: int, unit_id: int) -> Vector2i:
	for i in range(orders[player].size() - 1, -1, -1):
		var order: Dictionary = orders[player][i]
		if order.type == "move" and order.goals.has(unit_id):
			return order.goals[unit_id]
	return Hex.cell_at(units[unit_id].pos)


func order_text(order: Dictionary) -> String:
	match order.type:
		"move":
			return "Move %s to %s" % ["1 unit" if order.units.size() == 1 else "%d units" % order.units.size(), _cell_text(order.target)]
		"found":
			return "Found a settlement"
		"train":
			return "Train a %s" % order.unit_type
		"turret":
			return "Build a turret"
		"upgrade":
			return "%s, level %d" % [WorkBuildings.NAMES[map.terrain_at(order.cell)], order.level]
		"market":
			return "Marketplace, level %d" % order.level
		"demolish":
			return "Demolish a turret"
		"wall":
			return "Build a wall"
	return order.type


func _cell_text(cell: Vector2i) -> String:
	return "(%d, %d)" % [cell.x, cell.y]


## Why an order isn't allowed right now, or "" if it is.
func _check_order(player: int, order: Dictionary) -> String:
	match order.type:
		"move":
			if order.units.is_empty():
				return "No units to move."
			if not map.in_bounds(order.target) or not map.is_land(order.target):
				return "Units can only move over land."
		"found":
			if not units.has(order.unit) or units[order.unit].owner != player or units[order.unit].type != "settler":
				return "Only your settlers can found a settlement."
			if has_order(player, "found", "unit", order.unit):
				return "That settler already has a settlement planned."
			var here := planned_cell(player, order.unit)
			if not can_found_settlement(here):
				return "A settlement can't be founded there."
			for other in orders[player]:
				if other.type == "found" and Hex.distance(planned_cell(player, other.unit), here) < Settlement.MIN_DISTANCE:
					return "That's too close to another settlement you have planned."
			order.cell = here
		"train":
			if not settlements.has(order.settlement) or settlements[order.settlement].owner != player \
					or not Units.TYPES.has(order.unit_type):
				return "Nothing to train there."
			if settlements[order.settlement].training != "" or has_order(player, "train", "settlement", order.settlement):
				return "That settlement is already training something."
		"turret":
			if not can_build_on(player, order.cell):
				return "You can't build there."
			if has_order(player, "turret", "cell", order.cell):
				return "A turret is already planned there."
		"upgrade":
			if not can_upgrade(player, order.cell) or has_order(player, "turret", "cell", order.cell) \
					or has_order(player, "market", "cell", order.cell) \
					or pending_level(player, order.cell, "upgrade") >= WorkBuildings.MAX_LEVEL:
				return "You can't build that there."
			order.level = pending_level(player, order.cell, "upgrade") + 1
		"market":
			if not can_upgrade_market(player, order.cell) or has_order(player, "turret", "cell", order.cell) \
					or has_order(player, "upgrade", "cell", order.cell) \
					or pending_level(player, order.cell, "market") >= Marketplace.MAX_LEVEL:
				return "You can't build that there."
			order.level = pending_level(player, order.cell, "market") + 1
		"demolish":
			if not turrets.has(order.turret) or turrets[order.turret].owner != player \
					or has_order(player, "demolish", "turret", order.turret):
				return "There is no turret of yours to demolish."
		"wall":
			if not can_build_wall(player, order.a, order.b):
				return "You can't build a wall there."
			for other in orders[player]:
				if other.type == "wall" and ((other.a == order.a and other.b == order.b) or (other.a == order.b and other.b == order.a)):
					return "A wall is already planned there."
		_:
			return "Unknown order."
	return ""


## Adds an order to a player's list. Returns "" if it was added, or says why not.
func queue_order(player: int, order: Dictionary) -> String:
	var problem := ""
	if player < 0 or player >= players.size():
		return "Not a player."
	if resolving:
		problem = "Orders can only be given while planning."
	elif winner >= 0:
		problem = "The match is over."
	else:
		problem = _check_order(player, order)
	if problem == "":
		order.cost = order_cost(player, order)
		if order.cost > available_gold(player):
			problem = "Not enough gold for that on top of your other orders."
	if problem != "":
		_notify(player, problem, null)
		return problem
	if order.type == "move":
		order.goals = _move_goals(order.units, order.target)
	order.state = "queued"
	orders[player].append(order)
	_send_orders(player)
	return ""


@rpc("any_peer", "call_local", "reliable")
func request_move(unit_ids: Array, target: Vector2i) -> void:
	var player := _sender_index()
	if player < 0:
		return
	var mine := unit_ids.filter(func(id): return units.has(id) and units[id].owner == player)
	queue_order(player, {"type": "move", "units": mine, "target": target})


@rpc("any_peer", "call_local", "reliable")
func request_found_settlement(unit_id: int) -> void:
	queue_order(_sender_index(), {"type": "found", "unit": unit_id})


@rpc("any_peer", "call_local", "reliable")
func request_train(settlement_id: int, type: String) -> void:
	queue_order(_sender_index(), {"type": "train", "settlement": settlement_id, "unit_type": type})


@rpc("any_peer", "call_local", "reliable")
func request_build_turret(cell: Vector2i) -> void:
	queue_order(_sender_index(), {"type": "turret", "cell": cell})


## Pay gold to build a work building, or to take it up a level.
@rpc("any_peer", "call_local", "reliable")
func request_upgrade_building(cell: Vector2i) -> void:
	queue_order(_sender_index(), {"type": "upgrade", "cell": cell})


## Pay gold to build a marketplace, or to take it up a level.
@rpc("any_peer", "call_local", "reliable")
func request_upgrade_market(cell: Vector2i) -> void:
	queue_order(_sender_index(), {"type": "market", "cell": cell})


@rpc("any_peer", "call_local", "reliable")
func request_demolish_turret(turret_id: int) -> void:
	queue_order(_sender_index(), {"type": "demolish", "turret": turret_id})


@rpc("any_peer", "call_local", "reliable")
func request_build_wall(a: Vector2i, b: Vector2i) -> void:
	queue_order(_sender_index(), {"type": "wall", "a": a, "b": b})


@rpc("any_peer", "call_local", "reliable")
func request_cancel_order(index: int) -> void:
	var player := _sender_index()
	if player < 0 or resolving or index < 0 or index >= orders[player].size():
		return
	orders[player].remove_at(index)
	_send_orders(player)


## Moves an order one place earlier (-1) or later (+1) in the list.
@rpc("any_peer", "call_local", "reliable")
func request_shift_order(index: int, direction: int) -> void:
	var player := _sender_index()
	var other := index + direction
	if player < 0 or resolving or index < 0 or other < 0 or index >= orders[player].size() or other >= orders[player].size():
		return
	var moved: Dictionary = orders[player][index]
	orders[player][index] = orders[player][other]
	orders[player][other] = moved
	_send_orders(player)


## Throws away every order, and lets the costs go back to your gold.
@rpc("any_peer", "call_local", "reliable")
func request_clear_orders() -> void:
	var player := _sender_index()
	if player >= 0 and not resolving:
		orders[player] = []
		_send_orders(player)


## Click Done (or click again to take it back) while planning.
@rpc("any_peer", "call_local", "reliable")
func request_set_done(value: bool) -> void:
	var player := _sender_index()
	if player >= 0 and not resolving:
		done[player] = value


## Guests only hear about their own orders. The host reads its own straight from the list.
func _send_orders(player: int) -> void:
	var peer: int = players[player].peer_id
	if peer != 0 and peer != multiplayer.get_unique_id():
		receive_orders.rpc_id(peer, orders[player])


@rpc("authority", "call_remote", "reliable")
func receive_orders(list: Array) -> void:
	var me := my_index()
	if me >= 0:
		orders[me] = list


func _notify(player: int, text: String, cell = null) -> void:
	if player < 0 or players[player].is_npc():
		return
	var peer: int = players[player].peer_id
	if peer == multiplayer.get_unique_id():
		alert.emit(text, cell)
	else:
		receive_alert.rpc_id(peer, text, cell)


@rpc("authority", "call_remote", "reliable")
func receive_alert(text: String, cell) -> void:
	alert.emit(text, cell)


# --- Carrying the orders out (host only) --------------------------------------

## Where each unit of a group is sent. A group gathers around the clicked hex, so they don't stack.
func _move_goals(unit_ids: Array, target: Vector2i) -> Dictionary:
	var goals := Hex.area(target, 2).filter(map.is_land)
	var result := {}
	var slot := 0
	for id in unit_ids:
		if units.has(id) and not goals.is_empty():
			result[id] = goals[slot % goals.size()]
			slot += 1
	return result


func _order_move(player: int, unit_ids: Array, target: Vector2i) -> void:
	if player < 0 or not map.is_land(target):
		return
	var goals := _move_goals(unit_ids, target)
	var blocked := _edges_blocked_for(player)
	for id in goals:
		if units[id].owner != player:
			continue
		var goal: Vector2i = goals[id]
		var from := _walking_from(units[id].pos)
		var path := map.find_path(from, goal, blocked)
		# An empty path to our own cell just means "stop in the middle of it".
		if path.is_empty() and goal == from:
			path = [goal]
		units[id].path = path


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


## The action phase begins: nobody has started on their list yet.
func _begin_action() -> void:
	resolving = true
	action_time = 0.0
	for i in players.size():
		_running[i] = null
		for order in orders[i]:
			order.state = "queued"
		_send_orders(i)


## Each step: finish the move a player is waiting on, then start their next orders.
func _run_orders() -> void:
	for player in players.size():
		var running = _running[player]
		if running != null:
			var walking: bool = running.units.any(func(id): return units.has(id) and not units[id].path.is_empty())
			if walking:
				continue
			running.state = "done"
			_running[player] = null
			if running.units.any(func(id): return units.has(id)):
				_notify(player, "Your units arrived at %s" % _cell_text(running.target), running.target)
			_send_orders(player)
		while _running[player] == null:
			var next = null
			for order in orders[player]:
				if order.state == "queued":
					next = order
					break
			if next == null:
				break
			_start_order(player, next)
			_send_orders(player)


func _start_order(player: int, order: Dictionary) -> void:
	var ok := true
	match order.type:
		"move":
			_order_move(player, order.units, order.target)
			if order.units.any(func(id): return units.has(id) and not units[id].path.is_empty()):
				order.state = "running"
				_running[player] = order
				return
			ok = false
		"found":
			ok = _found(player, order.unit)
			if ok:
				_notify(player, "Settlement founded at %s" % _cell_text(order.cell), order.cell)
		"train":
			ok = _train(player, order.settlement, order.unit_type)
		"turret":
			ok = _build_turret(player, order.cell)
		"upgrade":
			ok = _upgrade_building(player, order.cell)
			if ok:
				_notify(player, "Built: %s" % order_text(order), order.cell)
		"market":
			ok = _upgrade_market(player, order.cell)
			if ok:
				_notify(player, "Built: %s" % order_text(order), order.cell)
		"demolish":
			ok = _demolish_turret(player, order.turret)
			if ok:
				_notify(player, "Turret demolished", null)
		"wall":
			ok = _build_wall(player, order.a, order.b)
	order.state = "done" if ok else "failed"
	if not ok:
		_notify(player, "Couldn't carry out: %s" % order_text(order), null)


## True once nothing is left to see: every list is finished, nothing is walking, building or swinging.
func _action_idle() -> bool:
	for player in players.size():
		if _running[player] != null or orders[player].any(func(order): return order.state == "queued"):
			return false
	if units.values().any(func(unit): return not unit.path.is_empty() or unit.atk != null):
		return false
	if zombies.values().any(func(zombie): return zombie.atk != null) or not bullets.is_empty():
		return false
	if settlements.values().any(func(settlement): return settlement.training != ""):
		return false
	if turrets.values().any(func(turret): return turret.time_left > 0.0):
		return false
	return not walls.values().any(func(wall): return wall.time_left > 0.0)


func _found(player: int, unit_id: int) -> bool:
	if not units.has(unit_id):
		return false
	var unit: Dictionary = units[unit_id]
	var cell := Hex.cell_at(unit.pos)
	if unit.owner != player or unit.type != "settler" or not can_found_settlement(cell):
		return false
	var settlement_id := _take_id()
	settlements[settlement_id] = {"owner": player, "cell": cell, "hp": Settlement.HP, "training": "", "time_left": 0.0}
	_claim(player, Hex.area(cell, Settlement.CLAIM_RADIUS))
	for i in Citizen.START_COUNT:
		_spawn_citizen(settlement_id)
	units.erase(unit_id)
	_retarget_zombies()
	return true


func _train(player: int, settlement_id: int, type: String) -> bool:
	if not settlements.has(settlement_id) or not Units.TYPES.has(type):
		return false
	var settlement: Dictionary = settlements[settlement_id]
	var info: GDScript = Units.TYPES[type]
	if settlement.owner != player or settlement.training != "":
		return false
	var cost := train_cost(player, type)
	if not players[player].can_afford(cost):
		return false
	players[player].pay(cost)
	settlement.training = type
	settlement.time_left = info.TRAIN_TIME
	return true


func _build_turret(player: int, cell: Vector2i) -> bool:
	if player < 0 or not can_build_on(player, cell) or not players[player].can_afford(Turret.COST):
		return false
	players[player].pay(Turret.COST)
	buildings.erase(cell)  # a turret takes the place of any work building
	markets.erase(cell)  # or marketplace
	turrets[_take_id()] = {"owner": player, "cell": cell, "time_left": Turret.TRAIN_TIME, "reload": 0.0}
	return true


func _upgrade_building(player: int, cell: Vector2i) -> bool:
	if player < 0 or not map.in_bounds(cell) or not can_upgrade(player, cell):
		return false
	var cost := upgrade_cost(cell)
	if not players[player].can_afford(cost):
		return false
	players[player].pay(cost)
	buildings[cell] = building_level(cell) + 1
	for id in settlements:
		if settlements[id].owner == player and work_cells(id).has(cell):
			_staff_building(cell, id)
			break
	return true


func _upgrade_market(player: int, cell: Vector2i) -> bool:
	if player < 0 or not map.in_bounds(cell) or not can_upgrade_market(player, cell):
		return false
	var cost := market_upgrade_cost(cell)
	if not players[player].can_afford(cost):
		return false
	players[player].pay(cost)
	markets[cell] = market_level(cell) + 1
	if markets[cell] == 1:
		_rehome_workers(cell)
	return true


## The owner can pull a turret down for a quarter of what it cost.
func _demolish_turret(player: int, turret_id: int) -> bool:
	if player < 0 or not turrets.has(turret_id) or turrets[turret_id].owner != player:
		return false
	turrets.erase(turret_id)
	players[player].gold += Turret.COST * Turret.REFUND
	return true


func _build_wall(player: int, a: Vector2i, b: Vector2i) -> bool:
	if player < 0 or not can_build_wall(player, a, b) or not players[player].can_afford(Walls.COST):
		return false
	players[player].pay(Walls.COST)
	walls[_take_id()] = {"owner": player, "a": a, "b": b, "hp": float(Walls.HP), "time_left": float(Walls.BUILD_TIME)}
	return true


@rpc("any_peer", "call_local", "reliable")
func request_set_tax(rate: float) -> void:
	var player := _sender_index()
	if player >= 0 and not resolving:
		players[player].tax = clampf(rate, 0.0, Economy.TAX_MAX)


@rpc("any_peer", "call_local", "reliable")
func request_set_tariff(rival: int, rate: float) -> void:
	var player := _sender_index()
	if resolving or player < 0 or rival == player or rival < 0 or rival >= players.size():
		return
	players[player].tariffs[rival] = Economy.EMBARGO if rate == Economy.EMBARGO \
			else clampf(rate, 0.0, Economy.TARIFF_MAX)


func _sender_index() -> int:
	var peer := multiplayer.get_remote_sender_id()
	return -1 if peer == 0 else _index_of_peer(peer)  # 0 would match a computer player


# --- Simulation (host only) --------------------------------------------------

func _physics_process(delta: float) -> void:
	if map == null or not multiplayer.is_server():
		return
	# Once someone has won, everything stops where it is.
	if winner < 0:
		_run_citizens(delta)  # cosmetic, so they stroll even while players are planning
		_run_turn(delta)

	_snapshot_timer += delta
	if _snapshot_timer >= SNAPSHOT_INTERVAL and multiplayer.get_peers().size() > 0:
		_snapshot_timer = 0.0
		receive_state.rpc(_pack_state())


## While planning, the clock runs down until everyone is done (or it hits zero).
## Then the turn plays out for TURN_LENGTH seconds of game time.
func _run_turn(delta: float) -> void:
	if resolving:
		# The action phase is played faster than real time, and ends once nothing is left moving.
		var step := delta * TurnSettings.ACTION_SPEED
		_simulate(step)
		action_time += step
		var least := TurnSettings.MIN_ACTION_QUIET if zombies.is_empty() else TurnSettings.MIN_ACTION_ZOMBIES
		if winner < 0 and (action_time >= TurnSettings.MAX_ACTION or (action_time >= least and _action_idle())):
			# Day and night, and the time limit, count whole turns however short this one was.
			clock += maxf(TurnSettings.TURN_LENGTH - action_time, 0.0)
			_pay_out()  # trading happens as each turn ends
			turn += 1
			_start_planning()
		return
	plan_time_left -= delta
	if plan_time_left <= 0.0 or not done.has(false):
		_begin_action()


## A new turn begins.
func _start_planning() -> void:
	resolving = false
	# Nobody is swinging while players plan.
	for unit in units.values():
		unit.atk = null
	for zombie in zombies.values():
		zombie.atk = null
	plan_time_left = TurnSettings.PLAN_TIME
	for i in players.size():
		done[i] = players[i].is_npc()
	for i in players.size():
		orders[i] = []
		_running[i] = null
		_send_orders(i)
	_spawn_zombies()
	# The computer's countries choose their moves for the turn straight away.
	for cpu in cpus:
		cpu.think(self)


## Everything that happens as game time passes.
func _simulate(delta: float) -> void:
	clock += delta
	_run_orders()
	_run_walls(delta)
	_move_units(delta)
	_run_zombies(delta)
	_run_bullets(delta)
	_fight(delta)
	_run_settlements(delta)
	_run_turrets(delta)
	_check_last_standing()
	_check_time_limit()


# --- Winning (checked on the host) -------------------------------------------

## How many hexes each player owns.
func territory() -> PackedInt32Array:
	var result := PackedInt32Array()
	result.resize(players.size())
	for tile in map.tiles:
		if tile.owner != Tile.NO_OWNER:
			result[tile.owner] += 1
	return result


## A player with no settlement and no settler to found one can't come back.
func is_out(player: int) -> bool:
	for settlement in settlements.values():
		if settlement.owner == player:
			return false
	for unit in units.values():
		if unit.owner == player and unit.type == "settler":
			return false
	return true


## The nearer a player is to either target, the higher. 1 is there.
func _progress(player: int, land: PackedInt32Array) -> float:
	return maxf(float(population_of(player)) / VictorySettings.POPULATION,
			float(land[player]) / VictorySettings.TERRITORY)


## Whoever is furthest along among "contenders", with gold settling a tie.
func _leader(contenders: Array) -> int:
	var land := territory()
	var best: int = contenders[0]
	for player in contenders:
		var ahead := _progress(player, land) - _progress(best, land)
		if ahead > 0.0 or (ahead == 0.0 and players[player].gold > players[best].gold):
			best = player
	return best


func _win(player: int, reason: String) -> void:
	winner = player
	win_reason = reason


func _check_last_standing() -> void:
	var left := range(players.size()).filter(func(player): return not is_out(player))
	if left.size() == 1:
		_win(left[0], "the last country standing")


## Run at each payout: a target has to be held for several in a row.
func _check_targets() -> void:
	var land := territory()
	var done := []
	for player in players.size():
		var reached := [population_of(player) >= VictorySettings.POPULATION,
				land[player] >= VictorySettings.TERRITORY]
		for i in 2:
			held[player][i] = held[player][i] + 1 if reached[i] else 0
		# The first payout at the target starts the count rather than adding to it.
		if held[player].max() > VictorySettings.HOLD_PAYOUTS:
			done.append(player)
	if not done.is_empty():
		var champion := _leader(done)
		_win(champion, "%d citizens" % VictorySettings.POPULATION
				if held[champion][0] > VictorySettings.HOLD_PAYOUTS
				else "%d hexes of land" % VictorySettings.TERRITORY)


func _check_time_limit() -> void:
	if winner < 0 and VictorySettings.TIME_LIMIT > 0.0 and clock >= VictorySettings.TIME_LIMIT:
		var everyone := range(players.size()).filter(func(player): return not is_out(player))
		if not everyone.is_empty():
			_win(_leader(everyone), "closest to a target when time ran out")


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
				_notify(wall.owner, "A wall is finished", (Hex.center(wall.a) + Hex.center(wall.b)) / 2.0)
				_retarget_zombies()  # their routes may now be blocked


func _fight(delta: float) -> void:
	for id in units:
		var unit: Dictionary = units[id]
		unit.atk = null
		var info: GDScript = Units.TYPES[unit.type]
		if info.DAMAGE <= 0.0:
			continue
		# Enemy units come first, then zombies; the nearest one in reach.
		var best_unit := {}
		var best: float = info.ATTACK_RANGE
		for other in units.values():
			var distance: float = unit.pos.distance_to(other.pos)
			if other.owner != unit.owner and distance <= best:
				best_unit = other
				best = distance
		if not best_unit.is_empty():
			best_unit.hp -= info.DAMAGE * delta
			unit.atk = best_unit.pos
			continue
		var best_zombie := -1
		best = info.ATTACK_RANGE
		for zombie_id in zombies:
			var distance: float = unit.pos.distance_to(zombies[zombie_id].pos)
			if distance <= best:
				best_zombie = zombie_id
				best = distance
		if best_zombie >= 0:
			var zombie: Dictionary = zombies[best_zombie]
			zombie.hp -= info.DAMAGE * delta
			unit.atk = zombie.pos
			# A zombie that is hit turns on whoever hit it, unless it is already after someone.
			if not units.has(zombie.chase):
				zombie.chase = id
	# Remove the dead after everyone has swung, so neither side gets to hit first.
	for id in units.keys():
		if units[id].hp <= 0.0:
			units.erase(id)
	for id in zombies.keys():
		if zombies[id].hp <= 0.0:
			zombies.erase(id)


# --- Citizens (host only) ----------------------------------------------------
# Each one works a hex. At each payout they cover their needs from what they
# made, their player taxes the rest, and what's left goes into stores, then savings.

func _spawn_citizen(settlement_id: int) -> void:
	# Just in front of the settlement, so it isn't hidden behind the picture.
	var pos := Hex.center(settlements[settlement_id].cell) + Vector2(0, Citizen.ROAM)
	var citizen := {"settlement": settlement_id, "pos": pos, "goal": pos, "wait": 0.0, "job": NO_JOB}
	citizens[_take_id()] = citizen
	_choose_job(citizen)


## Takes the free hex whose work sells for the most. A hex that pays no better
## than the current job doesn't tempt it away.
func _choose_job(citizen: Dictionary) -> void:
	var current: Vector2i = citizen.job
	citizen.job = NO_JOB  # so it doesn't take up its own place
	var best := NO_JOB
	var best_value := 0.0
	var cells := work_cells(citizen.settlement)
	if cells.has(current):
		cells.push_front(current)  # first, so it wins a tie
	for cell in cells:
		if workers_on(cell) >= Citizen.PER_HEX:
			continue
		var value := value_of(yields_at(cell))
		if value > best_value:
			best = cell
			best_value = value
	citizen.job = best


## How happiness changes at a payout. "needs_met" is the share of their needs
## citizens could cover, from 0 to 1.
func happiness_change(needs_met: float) -> float:
	# 1.0 for each resource's worth of needs they went without.
	var missing := (1.0 - needs_met) * Citizen.NEEDS.size()
	if missing <= 0.001:
		return Citizen.HAPPINESS_GAIN
	return -Citizen.HAPPINESS_LOSS * (pow(Citizen.LOSS_BASE, missing) - 1.0)


## Scarce things get dearer: each price drifts towards what the amount made and
## the amount wanted say it should be.
func _update_prices() -> void:
	var people := 0
	var made := PackedFloat32Array()
	made.resize(prices.size())
	for player in players.size():
		people += population_of(player)
		var amounts := production_of(player)
		for i in made.size():
			made[i] += amounts[i]
	for i in prices.size():
		var demand: float = (people + mine.miners) * Citizen.NEEDS[i] + Economy.PRICE_BALLAST
		var target := Economy.BASE_PRICE * pow(demand / (made[i] + Economy.PRICE_BALLAST), Economy.PRICE_POWER)
		target = clampf(target, Economy.PRICE_MIN, Economy.PRICE_MAX)
		prices[i] = lerpf(prices[i], target, Economy.PRICE_SPEED)


## Run at each payout: citizens cover their needs, pay tax and store or save the rest,
## happiness moves, settlements grow or shrink, then some citizens rethink their jobs.
func _feed_citizens(player: int, account: Dictionary) -> void:
	var owner := players[player]
	owner.income = 0.0
	owner.sales = account.earned - account.own
	owner.spending = account.cost - account.own
	owner.shipping = account.shipping
	var people := population_of(player)
	if people == 0:
		return
	_settle_accounts(player, account)
	owner.happiness = clampf(owner.happiness + happiness_change(owner.needs_met), 0.0, 100.0)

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
					_emigrate(citizen_id, player)
					leaving -= 1

	for citizen in citizens.values():
		if settlements[citizen.settlement].owner == player \
				and (citizen.job == NO_JOB or randf() < Citizen.JOB_REVIEW_CHANCE):
			_choose_job(citizen)


## A citizen leaving a miserable country moves to the happiest rival that is
## doing well and has room. If there is none, they are simply gone.
func _emigrate(citizen_id: int, from: int) -> void:
	var haven := -1
	var best := Citizen.CONTENT - 0.001
	for id in settlements:
		var owner: int = settlements[id].owner
		if owner != from and players[owner].happiness > best and citizens_of(id).size() < capacity_of(id):
			haven = id
			best = players[owner].happiness
	if haven < 0:
		citizens.erase(citizen_id)
		return
	var citizen: Dictionary = citizens[citizen_id]
	citizen.settlement = haven
	citizen.pos = Hex.center(settlements[haven].cell) + Vector2(0, Citizen.ROAM)
	citizen.goal = citizen.pos
	citizen.job = NO_JOB
	_choose_job(citizen)


## Works out how well a player's needs were met, and pays their tax out of what
## their citizens earned. What they lack that nobody sold them comes out of their
## stores. If what they bought cost more than they earned, they pay the difference
## out of the stores too, and buy less. Anything over fills their stores, then their
## savings.
func _settle_accounts(player: int, account: Dictionary) -> void:
	var owner := players[player]
	var needs := needs_of(player)
	var made := production_of(player)
	var got := PackedFloat32Array()  # how much of each need they have covered so far
	for i in needs.size():
		got.append(minf(made[i], needs[i]) + account.bought[i] + account.imported[i])
		var lacking := maxf(needs[i] - got[i], 0.0)
		var taken := minf(lacking, owner.reserves[i])
		owner.reserves[i] -= taken
		got[i] += taken
	var surplus: float = account.earned - account.cost
	if surplus >= 0.0:
		owner.income = gold_income(player, account)
		owner.gold += owner.income
		var left := surplus * (1.0 - owner.tax)
		var gaps := PackedFloat32Array()
		for i in needs.size():
			gaps.append(maxf(needs[i] * Economy.RESERVE_PAYOUTS - owner.reserves[i], 0.0))
		var gap_value := value_of(gaps)
		var filled := minf(left / gap_value, 1.0) if gap_value > 0.0 else 0.0
		for i in gaps.size():
			owner.reserves[i] += gaps[i] * filled
		owner.savings += left - gap_value * filled
	else:
		# The shortfall comes out of savings, then out of the stores.
		var shortfall := -surplus
		var spent := minf(shortfall, owner.savings)
		owner.savings -= spent
		shortfall -= spent
		var stored := value_of(owner.reserves)
		var drawn := minf(shortfall, stored)
		if stored > 0.0:
			for i in owner.reserves.size():
				owner.reserves[i] *= 1.0 - drawn / stored
		# What they still can't pay for, they don't buy.
		var afford := 1.0  # (it may all have gone to the outside world, which is already paid for)
		if account.purchases > 0.0:
			afford = clampf((account.purchases - (shortfall - drawn)) / account.purchases, 0.0, 1.0)
		for i in needs.size():
			got[i] -= account.bought[i] * (1.0 - afford)
		owner.income = account.duties * afford  # only on what was paid for
		owner.gold += owner.income
	var met := 0.0
	for i in needs.size():
		met += minf(got[i] / needs[i], 1.0) if needs[i] > 0.0 else 1.0
	owner.needs_met = met / needs.size()
	# A smaller population can't keep as much.
	for i in needs.size():
		owner.reserves[i] = minf(owner.reserves[i], needs[i] * Economy.RESERVE_PAYOUTS)


## Citizens with enough savings pay for one thing per payout. First, if their
## settlement hasn't got buildings enough for everyone to work in, a new one where it
## would earn most. Otherwise whichever pays back best: improving a building someone
## works in, or a marketplace (which pays back in cheaper shipping).
func _build_for_citizens(player: int) -> void:
	var savings: float = players[player].savings
	if savings < minf(WorkBuildings.SAVINGS_COST[1], Marketplace.SAVINGS_COST[1]):
		return
	var best := NO_JOB
	var best_score := 0.0
	var home := -1
	var best_upgrade := NO_JOB
	var best_upgrade_score := 0.0
	var best_market := NO_JOB
	var best_market_score := 0.0
	var paid: float = players[player].shipping  # what moving goods cost them last payout
	for id in settlements:
		if settlements[id].owner != player:
			continue
		var cells := work_cells(id)
		var housed := cells.filter(func(cell): return buildings.has(cell)).size() * Citizen.PER_HEX >= citizens_of(id).size()
		for cell in cells:
			if cell == settlements[id].cell or turret_at(cell) >= 0:
				continue
			var level := building_level(cell)
			var tile := map.tile_at(cell)
			if level == 0 and paid > 0.0 and Marketplace.SAVINGS_COST[1] <= savings:
				# A first marketplace here: the shipping it would save, less what the hex makes now.
				var net: float = paid * Marketplace.SHIPPING_DISCOUNT[1] \
						- value_of(yields_at(cell)) * workers_on(cell)
				var score: float = net / Marketplace.SAVINGS_COST[1]
				if score > best_market_score:
					best_market = cell
					best_market_score = score
			if level >= WorkBuildings.MAX_LEVEL or WorkBuildings.SAVINGS_COST[level + 1] > savings:
				continue
			var gain := value_of(tile.yields(level + 1)) - value_of(tile.yields(level))
			if level == 0:
				if not housed and gain > best_score:
					best = cell
					best_score = gain
					home = id
			else:
				# Worth more the more workers it has, and the less it costs.
				var score: float = gain * workers_on(cell) / WorkBuildings.SAVINGS_COST[level + 1]
				if score > best_upgrade_score:
					best_upgrade = cell
					best_upgrade_score = score
	# Improving a marketplace they have already got.
	if paid > 0.0:
		for cell in markets:
			var level: int = markets[cell]
			if map.tile_at(cell).owner != player or level >= Marketplace.MAX_LEVEL \
					or Marketplace.SAVINGS_COST[level + 1] > savings:
				continue
			var kept: float = (1.0 - Marketplace.SHIPPING_DISCOUNT[level + 1]) / (1.0 - Marketplace.SHIPPING_DISCOUNT[level])
			var score: float = paid * (1.0 - kept) / Marketplace.SAVINGS_COST[level + 1]
			if score > best_market_score:
				best_market = cell
				best_market_score = score
	if best != NO_JOB:
		players[player].savings -= WorkBuildings.SAVINGS_COST[1]
		buildings[best] = 1
		_staff_building(best, home)
	elif best_market != NO_JOB and best_market_score > best_upgrade_score:
		var level := market_level(best_market)
		players[player].savings -= Marketplace.SAVINGS_COST[level + 1]
		markets[best_market] = level + 1
		if level == 0:
			_rehome_workers(best_market)
	elif best_upgrade != NO_JOB:
		players[player].savings -= WorkBuildings.SAVINGS_COST[building_level(best_upgrade) + 1]
		buildings[best_upgrade] += 1


## Citizens of a settlement who are working somewhere without a building move over to a new one.
func _staff_building(cell: Vector2i, settlement_id: int) -> void:
	for citizen in citizens_of(settlement_id):
		if workers_on(cell) >= Citizen.PER_HEX:
			break
		if not buildings.has(citizen.job):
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

## Called as each new turn begins, so players see the zombies before they choose
## their moves. A group arrives when night falls, then a smaller one every night
## turn. At dawn any still alive die.
func _spawn_zombies() -> void:
	if not is_night():
		_was_night = false
		zombies.clear()
		return
	var count := Zombie.SPAWN_PER_TURN
	if not _was_night:
		_was_night = true
		count = Zombie.INITIAL_SPAWN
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
		zombies[_take_id()] = {"pos": Hex.center(cell), "hp": Zombie.HP, "path": [], "target": -1,
				"atk": null, "chase": -1, "chase_cell": Vector2i(-1, -1)}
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
		zombie.atk = null
		if zombie.chase >= 0 and _chase(zombie, delta):
			continue
		if zombie.target == -1:
			_choose_target(zombie)
		if not settlements.has(zombie.target):
			continue
		var settlement: Dictionary = settlements[zombie.target]
		var here := Hex.cell_at(zombie.pos)
		if zombie.pos.distance_to(Hex.center(settlement.cell)) <= Zombie.ATTACK_RANGE \
				and _wall_blocking(here, settlement.cell, ZOMBIES) < 0:
			settlement.hp -= Zombie.DAMAGE * delta
			zombie.atk = Hex.center(settlement.cell)
			if settlement.hp <= 0.0:
				_destroy_settlement(zombie.target)
		else:
			_zombie_step(zombie, delta)


## Walks along the zombie's path, hitting any wall that is in the way.
func _zombie_step(zombie: Dictionary, delta: float) -> void:
	if zombie.path.is_empty():
		return
	var here := Hex.cell_at(zombie.pos)
	var goal := Hex.center(zombie.path[0])
	var next: Vector2 = zombie.pos.move_toward(goal, Zombie.SPEED * delta)
	var wall_id := _wall_blocking(here, Hex.cell_at(next), ZOMBIES)
	if wall_id >= 0:
		if not _step_back_to_middle(zombie, here, ZOMBIES):
			zombie.atk = (Hex.center(walls[wall_id].a) + Hex.center(walls[wall_id].b)) / 2.0
			_damage_wall(wall_id, Zombie.DAMAGE * delta)
		return
	zombie.pos = next
	if zombie.pos == goal:
		zombie.path.remove_at(0)


## A zombie that was hit goes after the unit that hit it, and hits back. It gives
## up if the unit gets too far away or can't be reached. Returns false then, so it
## carries on to its settlement.
func _chase(zombie: Dictionary, delta: float) -> bool:
	var unit = units.get(zombie.chase)
	if unit == null or zombie.pos.distance_to(unit.pos) > Zombie.CHASE_RANGE:
		_stop_chase(zombie)
		return false
	var here := Hex.cell_at(zombie.pos)
	var there := Hex.cell_at(unit.pos)
	if zombie.pos.distance_to(unit.pos) <= Zombie.ATTACK_RANGE and _wall_blocking(here, there, ZOMBIES) < 0:
		unit.hp -= Zombie.DAMAGE * delta
		zombie.atk = unit.pos
		return true
	if here == there:
		zombie.pos = zombie.pos.move_toward(unit.pos, Zombie.SPEED * delta)
		return true
	if zombie.chase_cell != there or zombie.path.is_empty():
		zombie.chase_cell = there
		zombie.path = map.find_path(_walking_from(zombie.pos), there, _edges_blocked_for(ZOMBIES))
	if zombie.path.is_empty():
		_stop_chase(zombie)
		return false
	_zombie_step(zombie, delta)
	return true


func _stop_chase(zombie: Dictionary) -> void:
	zombie.chase = -1
	zombie.chase_cell = Vector2i(-1, -1)
	zombie.target = -1  # choose a settlement again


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
			_notify(settlement.owner, "A %s is ready" % settlement.training, settlement.cell)
			settlement.training = ""


## Finishes building turrets, and fires the ones that are ready.
func _run_turrets(delta: float) -> void:
	for turret in turrets.values():
		if turret.time_left > 0.0:
			turret.time_left = maxf(turret.time_left - delta, 0.0)
			if turret.time_left <= 0.0:
				_notify(turret.owner, "A turret is finished", turret.cell)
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


## When a turn ends: prices move, then everyone trades at them.
func _pay_out() -> void:
	_update_prices()
	var accounts := run_market()
	last_trades = _flows.duplicate()
	_run_mine()
	payouts += 1
	for i in players.size():
		_feed_citizens(i, accounts[i])
		_build_for_citizens(i)
	_check_targets()


func _spawn_unit(player: int, type: String, cell: Vector2i) -> void:
	units[_take_id()] = {
		"owner": player,
		"type": type,
		"pos": Hex.center(cell),
		"hp": Units.TYPES[type].HP,
		"path": [],
		"atk": null,  # where it is hitting right now, or null; the picture uses it
	}


func _take_id() -> int:
	_next_id += 1
	return _next_id


# --- State sent from the host to the guest -----------------------------------

## Squashes the state small enough to fit in one network packet.
func _pack_state() -> PackedByteArray:
	var accounts := players.map(func(player):
		return [player.gold, player.tax, player.needs_met, player.happiness, player.reserves, player.tariffs,
				player.income, player.sales, player.spending, player.shipping])
	var owners := PackedByteArray()  # 0 = no owner, 1 = player 0, and so on
	for tile in map.tiles:
		owners.append(tile.owner + 1)
	# Zombies go as a flat list (id, x, y, hp, hit x, hit y, id, ...) to keep this small.
	var packed_zombies := PackedFloat32Array()
	for id in zombies:
		var zombie: Dictionary = zombies[id]
		var hit: Vector2 = zombie.atk if zombie.atk != null else Vector2(NAN, NAN)
		packed_zombies.append_array([id, zombie.pos.x, zombie.pos.y, zombie.hp, hit.x, hit.y])
	var packed_bullets := PackedFloat32Array()  # id, x, y, angle, and so on
	for id in bullets:
		var bullet: Dictionary = bullets[id]
		packed_bullets.append_array([id, bullet.pos.x, bullet.pos.y, bullet.angle])
	var packed_citizens := PackedFloat32Array()  # id, x, y, settlement, job x, job y, and so on
	for id in citizens:
		var citizen: Dictionary = citizens[id]
		packed_citizens.append_array([id, citizen.pos.x, citizen.pos.y,
				citizen.settlement, citizen.job.x, citizen.job.y])
	var state := [units, settlements, accounts, owners, clock, turrets, packed_zombies, packed_bullets, packed_citizens, walls,
			prices, buildings, winner, win_reason, held, last_trades, payouts, mine,
			[resolving, turn, plan_time_left, action_time, done], markets]
	return var_to_bytes(state).compress(FileAccess.COMPRESSION_GZIP)


@rpc("authority", "call_remote", "unreliable_ordered")
func receive_state(packed: PackedByteArray) -> void:
	var state: Array = bytes_to_var(packed.decompress_dynamic(1 << 20, FileAccess.COMPRESSION_GZIP))
	units = state[0]
	settlements = state[1]
	for i in players.size():
		players[i].gold = state[2][i][0]
		players[i].tax = state[2][i][1]
		players[i].needs_met = state[2][i][2]
		players[i].happiness = state[2][i][3]
	for i in players.size():
		players[i].reserves = state[2][i][4]
		players[i].tariffs = state[2][i][5]
		players[i].income = state[2][i][6]
		players[i].sales = state[2][i][7]
		players[i].spending = state[2][i][8]
		players[i].shipping = state[2][i][9]
	prices = state[10]
	winner = state[12]
	win_reason = state[13]
	held = state[14]
	last_trades = state[15]
	payouts = state[16]
	mine = state[17]
	resolving = state[18][0]
	turn = state[18][1]
	plan_time_left = state[18][2]
	action_time = state[18][3]
	done = state[18][4]
	markets = state[19]
	buildings = state[11]
	for i in map.tiles.size():
		map.tiles[i].owner = state[3][i] - 1
	clock = state[4]
	turrets = state[5]
	walls = state[9]
	zombies = {}
	for i in range(0, state[6].size(), 6):
		zombies[int(state[6][i])] = {"pos": Vector2(state[6][i + 1], state[6][i + 2]), "hp": state[6][i + 3],
				"atk": null if is_nan(state[6][i + 4]) else Vector2(state[6][i + 4], state[6][i + 5])}
	bullets = {}
	for i in range(0, state[7].size(), 4):
		bullets[int(state[7][i])] = {"pos": Vector2(state[7][i + 1], state[7][i + 2]), "angle": state[7][i + 3]}
	citizens = {}
	for i in range(0, state[8].size(), 6):
		citizens[int(state[8][i])] = {"pos": Vector2(state[8][i + 1], state[8][i + 2]),
				"settlement": int(state[8][i + 3]), "job": Vector2i(int(state[8][i + 4]), int(state[8][i + 5]))}
