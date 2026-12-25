class_name Player
extends RefCounted
## Someone who can own tiles, cities and units: a person or an NPC.

var peer_id: int  # which computer they play on; 0 means an NPC
var color: Color
var happiness := Citizen.HAPPINESS_START  # how their citizens feel, 0 to 100
var gold := Economy.STARTING_GOLD
var income := 0.0  # gold their tax and tariffs brought in at the last payout
var sales := 0.0  # what their citizens sold at the last payout, in gold
var spending := 0.0  # and what they bought
var tax := Economy.TAX_START  # share of their citizens' production, 0 to TAX_MAX
var needs_met := 1.0  # the share of their needs citizens could afford last payout
var reserves := PackedFloat32Array([0, 0, 0, 0])  # what their citizens have stored
var shipping := 0.0  # gold their trade cost to move at the last payout
var savings := Economy.STARTING_SAVINGS  # gold's worth their citizens can put into work buildings
# What they charge on goods bought from each player, or Economy.EMBARGO.
var tariffs := PackedFloat32Array([0, 0, 0, 0])


func _init(player_peer_id: int, player_color: Color) -> void:
	peer_id = player_peer_id
	color = player_color


func is_npc() -> bool:
	return peer_id == 0


func can_afford(cost: float) -> bool:
	return gold >= cost


func pay(cost: float) -> void:
	gold -= cost
