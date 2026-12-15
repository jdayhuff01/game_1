class_name Economy
## Numbers for gold, tax and the market.

const STARTING_GOLD := 150.0

# Tax. Citizens work less the higher it is: each 1% of tax is 1% less output.
# Their player gets that share of whatever they make beyond their needs.
const TAX_START := 0.2
const TAX_MAX := 0.6
const TAX_STEP := 0.05

# Citizens store up to this many payouts' worth of each need, and live off the
# stores when what they make no longer covers it.
const RESERVE_PAYOUTS := 5.0

# The market. Countries sell to each other at the market price, plus any tariff.
# The outside world always buys and sells too, at worse prices.
const WORLD_BUY := 0.9  # what it pays, as a share of the market price
const WORLD_SELL := 1.15  # what it charges
const EMBARGO := -1.0  # a "tariff" meaning no trade at all, either way
# At no tariff citizens buy all they can from a rival. The share falls evenly as
# the tariff rises, down to nothing at this one.
const TARIFF_MAX := 0.5
const TARIFF_STEP := 0.01
const BASE_PRICE := 1.0
const PRICE_MIN := 0.25
const PRICE_MAX := 4.0
const PRICE_POWER := 0.5  # how hard scarcity pushes a price
const PRICE_SPEED := 0.2  # how far a price moves towards its target each payout
# The rest of the world makes and uses this much of each resource every payout.
# It stops a handful of citizens swinging prices wildly; make it smaller to give
# players more say.
const WORLD_TRADE := 200.0
