class_name Settlement

const SPRITE := "res://art/buildables/states/settlement.png"
const SIZE := 1.0  # how big it is drawn; 1 is the width of a hex
const MIN_DISTANCE := 4  # hexes between settlements
const HP := 100.0
# Gold to train the settler that founds one: COST, plus COST_STEP for each
# settlement you already have.
const COST := 100
const COST_STEP := 25
const CLAIM_RADIUS := 1  # you own every unclaimed hex up to this many hexes away
const TRAIN_TIME := 60.0