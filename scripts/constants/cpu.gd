class_name CpuSettings
## How the computer's countries behave. They have the same levers as people, and
## no hidden bonuses.

const THINK_INTERVAL := 2.0  # seconds between decisions

# tax: what it likes to charge. tariff: on everyone's goods. embargo_leader:
# whether it refuses to trade with the biggest rival.
const PERSONALITIES := [
	{"name": "merchant", "tax": 0.2, "tariff": 0.0, "embargo_leader": false, "settlements": 6, "warriors": 1},
	{"name": "warlord", "tax": 0.3, "tariff": 0.1, "embargo_leader": true, "settlements": 5, "warriors": 4},
	{"name": "settler", "tax": 0.2, "tariff": 0.25, "embargo_leader": false, "settlements": 10, "warriors": 2},
]
const SEARCH_RADIUS := 8  # how far from its first settlement it looks for a new site
