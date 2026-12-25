class_name GoldMine
## The gold mine in the middle of the map: a neutral country of miners. Nobody can
## attack it. It makes gold, and spends that gold at the market price on what the
## other countries have left over once they have traded with each other.

const SPRITE := "res://art/buildables/gold_mine.png"
const SIZE := 1.2  # how big it is drawn; 1 is the width of a hex
const CLEARANCE := 3  # settlements can't be founded closer than this many hexes
const START_MINERS := 10
const MAX_MINERS := 250
const GOLD_PER_MINER := 20.0  # mined each payout; about what a miner's upkeep costs
const START_GOLD := 100.0
# Miners need what citizens need, every payout (see Citizen.NEEDS).
# A new miner also costs this much of [oil, wood, stone, cows].
const BUILD_COST := [0.0, 2.0, 2.0, 1.0]
const GROWTH_RATE := 0.12  # new miners each payout, as a share of the miners, while all are fed
const STARVE_RATE := 0.15  # miners lost each payout, as a share, if none are fed
