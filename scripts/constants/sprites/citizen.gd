class_name Citizen
const SPRITE_PATH = "res://art/sprites/citizen.png"
const SIZE := .2  # how big it is drawn; 1 is the width of a hex
const SPEED := 0.5  # hexes per second
const MAX_PAUSE := 4.0  # the longest it stands still between strolls, in seconds
const ROAM := 0.25  # how far from a hex's middle it goes; keep under 0.28 so it stays inside

# Work
const START_COUNT := 3  # citizens in a new settlement
const PER_HEX := 2  # the most that can work one hex
# What one worker makes each payout depends on the hex: a number from
# RICHNESS_MIN to RICHNESS_MAX, picked at random for each hex when the map is made.
# Each terrain makes only its own resource. A work building multiplies it.
const RICHNESS_MIN := 1
const RICHNESS_MAX := 12
const BUILT_MULTIPLIER := 2.0
const JOB_REVIEW_CHANCE := 0.5  # each payout, the chance a citizen rethinks its job

# Needs
const NEEDS := [1, 1, 1, 1]  # [oil, wood, stone, cows] each citizen uses per payout
# Happiness, from 0 to 100. Citizens only care whether each need is met: having
# spare of one resource never makes up for lacking another.
const HAPPINESS_START := 60.0
const HAPPINESS_GAIN := 5.0  # each payout with every need met
# The loss each payout is HAPPINESS_LOSS * (LOSS_BASE ^ missing - 1), where
# "missing" adds up the unmet share of each need. Going wholly without 1, 2, 3
# or 4 resources costs 5, 15, 35 or 75.
const HAPPINESS_LOSS := 5.0
const LOSS_BASE := 2.0
const CONTENT := 60.0  # from here up, settlements grow
const UNHAPPY := 40.0  # below this, workers make less
const MISERABLE := 25.0  # below this, citizens leave
const UNHAPPY_OUTPUT := 0.75  # the share of normal output when unhappy

const GROWTH_RATE := 0.05  # fraction added each payout while content
const LEAVE_RATE := 0.05  # fraction lost each payout while miserable
