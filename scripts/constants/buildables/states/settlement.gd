class_name Settlement

const SPRITE := "res://art/buildables/states/settlement.png"
const SIZE := 1.0  # how big it is drawn; 1 is the width of a hex
const MIN_DISTANCE := 4  # hexes between settlements
const HP := 100.0
const COST := [0, 100, 100, 0]
const CLAIM_RADIUS := 1  # you own every unclaimed hex up to this many hexes away
const TRAIN_TIME := 60.0