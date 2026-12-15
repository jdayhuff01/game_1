class_name Citizen
const SPRITE_PATH = "res://art/sprites/citizen.png"
const SIZE := .2  # how big it is drawn; 1 is the width of a hex
const SPEED := 0.5  # hexes per second
const MAX_PAUSE := 4.0  # the longest it stands still between strolls, in seconds
const ROAM := 0.25  # how far from a hex's middle it goes; keep under 0.28 so it stays inside