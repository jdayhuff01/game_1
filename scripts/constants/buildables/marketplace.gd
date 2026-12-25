class_name Marketplace
## A marketplace cuts what it costs to move your goods to and from other countries
## and the gold mine. Citizens build and improve them out of their savings once
## shipping costs them enough, and a player can pay gold to do the same. It takes
## up a hex that would otherwise be worked, and shares it with no work building.

const NAME := "Marketplace"
const MAX_LEVEL := 5
const FRAMES := 4  # pictures in each sheet, side by side
const FPS := 4.0
const SIZE := 0.85  # how wide a whole 32 pixel picture is drawn; 1 is the width of a hex

# Everything below is indexed by level. Level 0 means no marketplace.
# The share of shipping cost this one takes off, for goods you send or receive.
# Several marketplaces stack, each taking its share off what is left.
const SHIPPING_DISCOUNT := [0.0, 0.10, 0.20, 0.30, 0.40, 0.50]
# What citizens pay out of their savings to reach each level on their own:
const SAVINGS_COST := [0.0, 50.0, 80.0, 120.0, 170.0, 230.0]
# What a player pays in gold to reach each level:
const GOLD_COST := [0, 70, 100, 140, 190, 260]
