class_name Player
extends RefCounted
## Someone who can own tiles, cities and units: a person or an NPC.

var peer_id: int  # which computer they play on; 0 means an NPC
var color: Color
var happiness := Citizen.HAPPINESS_START  # how their citizens feel, 0 to 100
var resources := PackedInt32Array(ResourceTypes.STARTING)  # [oil, wood, stone, cows, gold]


func _init(player_peer_id: int, player_color: Color) -> void:
	peer_id = player_peer_id
	color = player_color


func is_npc() -> bool:
	return peer_id == 0


## "cost" is in the same order as "resources".
func can_afford(cost: Array) -> bool:
	for i in cost.size():
		if resources[i] < cost[i]:
			return false
	return true


func pay(cost: Array) -> void:
	for i in cost.size():
		resources[i] -= cost[i]
