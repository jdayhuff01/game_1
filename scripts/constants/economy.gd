class_name Economy
## Numbers for gold, tax and the market.

const STARTING_GOLD := 250.0
const STARTING_SAVINGS := 40.0  # each country's citizens begin with this much to spend

# Tax. Citizens work less the higher it is: each 1% of tax is 1% less output.
# Their player gets that share of whatever they make beyond their needs.
const TAX_START := 0.2
const TAX_MAX := 0.6
const TAX_STEP := 0.05

# Citizens store up to this many payouts' worth of each need, and live off the
# stores when what they make no longer covers it.
const RESERVE_PAYOUTS := 5.0

# The market. Countries sell to each other at the market price, plus any tariff.
# What they don't buy from each other, the gold mine buys at the market price.
# The outside world sells anything, in any amount, at this many times the market
# price. It never buys. Gold paid to it leaves the game.
const WORLD_SELL := 2.0
const EMBARGO := -1.0  # a "tariff" meaning no trade at all, either way
# At no tariff citizens buy all they can from a rival. The share falls evenly as
# the tariff rises, down to nothing at this one.
const TARIFF_MAX := 0.5
const TARIFF_STEP := 0.01
# Moving goods costs this share of their price for each hex they travel (the
# shortest way over land between the two countries' nearest settlements). It is
# paid by whoever buys, or by the seller when the gold mine buys, and goes to the
# carters, so it leaves the game. It counts like a tariff nobody collects: the
# further away the buyer, the less of its shortfall it will buy from there.
const SHIPPING_PER_HEX := 0.0015
const BASE_PRICE := 5.0
const PRICE_MIN := 2.0
const PRICE_MAX := 10.0
const PRICE_POWER := 0.5  # how hard scarcity pushes a price
const PRICE_SPEED := 0.2  # how far a price moves towards its target each payout
# Added to both the amount wanted and the amount made when working out a price.
# It stops a handful of citizens swinging prices wildly; make it smaller to give
# players more say.
const PRICE_BALLAST := 50.0
