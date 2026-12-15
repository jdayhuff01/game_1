# Hearthlands

A small real-time, two-player strategy game made with Godot 4.8 and GDScript.
Hex tiles on a 3D ground, with 2D pixel sprites standing on them.

## Run it
1. Open Godot, click **Import**, and pick `project.godot` in this folder.
2. Press **F5** (or the play button, top right).
3. Click **Play alone (practice)** to try it by yourself.

## Controls
| Input | Action |
|---|---|
| Left click your unit | Select it |
| Left click your settlement, with no units selected | Select it |
| Drag a box | Select the units inside it |
| Left click elsewhere, settlements included | Move selected units there |
| Esc (or drag a box over empty ground) | Deselect |
| Right click your settler | Build menu: settlement |
| Right click an empty hex you own | Build menu: turret |
| 1 / 2 | Selected settlement trains a warrior / settler |
| Build walls button, bottom right | Enter build mode |
| Build mode: left click or drag along hex sides | Plan walls (click a planned one to remove it) |
| Build mode: Build button or Enter | Build the planned walls |
| Build mode: Done, Esc or right click | Leave build mode |
| Hold the scroll wheel down and drag | Move the camera |
| Mouse wheel | Zoom |

## Resources
Building a settlement claims every unowned hex within `CLAIM_RADIUS` of it. Every 20 seconds each
owned hex gives its owner oil, wood, stone and cows: each of its values times 10,
rounded up.

## Citizens
Each new settlement spawns a citizen who wanders the settlement's own land. Citizens are only
for show: they can't be selected or hurt, and they vanish if the settlement is destroyed.
Their numbers are in `scripts/constants/sprites/citizen.gd`.

## Zombies
When night falls a group of zombies appears near each settlement, on land nobody owns, and
more keep arriving until morning. They walk to the nearest settlement and attack it. At 0 HP the settlement and its land are lost.
Warriors attack zombies within range. All zombies die when day comes. Their numbers are
in `scripts/constants/sprites/zombie.gd`.

## Turrets
A turret costs 20 oil, 50 wood and 50 stone and takes 30 seconds to build, on a hex you own
that has no settlement or turret. Once built it shoots the nearest zombie in range, one bullet
a second. Turrets cannot be damaged yet. Its numbers are in
`scripts/constants/buildables/defense/turret.gd`.

## Walls
A wall costs 10 wood and 20 stone and takes 5 seconds to build. Press **Build walls**, pick as many
hex sides as you like, then press **Build**. At least one of the two hexes touching that side must be yours.
Your own units walk through your walls; zombies and the other player's units can't. Zombies go
around if they can, and break through if walls shut off every settlement. Its numbers are in
`scripts/constants/buildables/defense/walls.gd`.

## Day and night
A match starts in daytime and swaps between day and night every 5 minutes. The top right
shows a sun or moon and the time left until the next swap. Night darkens
the screen and brings out zombies. The length, fade time and colour are in
`scripts/constants/day_night.gd`.

## Play together over Tailscale
1. Install Tailscale (tailscale.com/download) on both PCs.
2. Get both PCs on the same Tailscale network: invite the other person to yours,
   or share your machine with them from the Tailscale admin page.
3. Both PCs need Godot 4.8 and an identical copy of this folder.
4. One person clicks **Host a game**. If Windows Firewall asks, click Allow.
5. The other types the host's `100.x.x.x` address and clicks **Join**.

The game uses UDP port 24545.

## How it works
Godot builds games from **nodes** arranged in a tree. A script attached to a
node gives it behaviour. Two functions run by themselves: `_ready()` once when
the node appears, and `_process(delta)` every frame, where `delta` is the number
of seconds since the last frame. Multiplying speeds by `delta` is what makes the
game real time.

| File | What it does |
|---|---|
| `main.tscn` | The scene the game starts in (one node) |
| `scripts/main.gd` | Start menu, hosting and joining |
| `scripts/game.gd` | Rules: movement, combat, settlements, networking |
| `scripts/view.gd` | 3D drawing, camera, mouse and keyboard |
| `scripts/hex.gd` | Hex grid math |
| `objects/tile.gd` | The `Tile` class: one hex of the map |
| `objects/player.gd` | The `Player` class: a person or NPC and their resources |
| `scripts/world_map.gd` | Random map and pathfinding |
| `scripts/constants/` | Numbers and picture paths, one file per thing |
| `art/` | 16x16 PNG sprites (units, buildings) |
| `art/terrain/` | Ground textures for land and water |
| `art/resources/` | Icons for the top bar |
| `art/buildables/` | Settlement, city and turret pictures |
| `art/ui/` | Sun and moon icons |
| `tools/make_sprites.gd` | Made the starter sprites |

The host's PC is the referee. When you right click, your game does not move the
unit. It asks the host to (`request_move`), and the host sends both players the
result ten times a second. Any new action follows the same pattern.

## Changing the art
Open a PNG from `art/` in a pixel editor (LibreSprite is free, Piskel runs in a
browser), keep it 16x16, save over it, and run the game again. Copy the new art
to the other PC too, or you will each see different pictures.

## Not built yet
Upgrading a settlement to a city, capturing settlements, winning or losing, fog of war, more unit types, buildings,
technology, sound.
