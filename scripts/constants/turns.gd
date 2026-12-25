class_name TurnSettings
## The game is played in turns. Everyone plans at the same time, then the turn
## plays out and a new one starts.

const PLAN_TIME := 30.0  # seconds to choose moves, unless everyone clicks Done sooner
# Seconds of game time that pass in one turn. The speeds in the other settings are
# per second, so a unit with SPEED 0.5 walks 15 hexes in a 30 second turn.
# Trading happens once as each turn ends, and the economy's numbers (what a worker
# makes, what a citizen uses, how fast prices move) are the amounts for one trade,
# so this is also what sets how fast the economy runs next to everything else.
# Lowering it speeds the economy up in step.
const TURN_LENGTH := 30.0

# The action phase plays the orders out faster than the clock, and ends as soon as
# nothing is left moving, building or fighting (all in game seconds).
const ACTION_SPEED := 3.0
const MIN_ACTION_QUIET := 6.0  # the shortest it lasts by day
const MIN_ACTION_ZOMBIES := 24.0  # and while zombies are about, so they can close in
const MAX_ACTION := 150.0  # the longest, in case something gets stuck
