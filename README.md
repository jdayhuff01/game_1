# Hearthlands

A small real-time, two-player strategy game made with Godot 4.8 and GDScript.
Hex tiles on a 3D ground, with 2D pixel sprites standing on them.

## Run it
1. Open Godot, click **Import**, and pick `project.godot` in this folder.
2. Press **F5** (or the play button, top right).
3. Click **Play against the computer** to try it by yourself.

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
| Right click one of your turrets | Demolish it for a quarter of its cost back |
| 1 / 2 | Selected settlement trains a warrior / settler |
| Economy button or E | Open or close prices and rivals (Esc also closes it) |
| Build button, bottom right | Open the build tab: Walls, Settler, Warrior (Esc closes it) |
| Build tab: Settler or Warrior | Train one in the selected settlement, or any free one |
| Build tab: Walls | Enter wall mode |
| Build mode: left click or drag along hex sides | Plan walls (click a planned one to remove it) |
| Build mode: Build button or Enter | Build the planned walls |
| Build mode: Done, Esc or right click | Leave build mode |
| Hold the scroll wheel down and drag | Move the camera |
| Two fingers on a track pad, or the arrow keys | Move the camera |
| Mouse wheel, pinching, or Ctrl and scroll | Zoom |

## Resources and citizens
Building a settlement claims every unowned hex within `CLAIM_RADIUS` of it and brings 3 citizens.
Each citizen picks a hex to work, at most 2 to a hex, favouring whatever you are shortest of. A hex
makes only its terrain's resource: forest gives wood, mountain stone and plains cows,
and desert oil. How many a worker makes depends on the hex: each has its own number from 1 to 12, shown faintly
on the hex. Land with nobody working it gives nothing. Players hold only gold, and you start
with 150.

**Tax** (0 to 60%, starting at 20%, slider at the bottom left) slows work down: each 1% of tax is 1%
less output. Every 30 seconds citizens cover their needs (1 oil, 1 wood, 1 stone and 1 cow each,
traded at market prices) from what they made. You get the tax share of anything beyond that, so
pushing tax too high earns less, not more.

**Stores.** What is left fills stores of up to 5 payouts' worth of each need. They are used when
production no longer covers needs, so a well stocked country can carry a high tax for a while.

**Work buildings.** Once stores are full, citizens save up and put up mines, lumber camps, quarries
and farms by themselves. A building doubles what a worker makes on that hex, so richer land can bear more tax.

One market sets a price for each resource, shown in the Economy panel. What is made less than it is wanted
gets dearer. Prices start at 1, move a fifth of the way to their target each payout and stay
between 0.25 and 4. Citizens work whichever hex earns the most. The numbers are in `scripts/constants/economy.gd`.

The happiness bar (0 to 100, starting at 60) rises by 5 when every need is affordable and falls when any
is short. Spare of one resource never makes up for lacking another, and the fall grows
exponentially: going wholly without 1, 2, 3 or 4 resources costs 5, 15, 35 or 75.

| Happiness | Effect |
|---|---|
| 60 and up | Settlements grow 5%, up to 2 citizens for each hex |
| 40 to 59 | No change |
| 25 to 39 | Workers make a quarter less |
| Below 25 | Workers make a quarter less, and 5% of citizens leave |

The last citizen in a settlement always stays.

Citizens can't be selected or hurt, and they vanish if their settlement is destroyed. Their numbers
are in `scripts/constants/sprites/citizen.gd`.

A warrior costs 30 gold. A settler costs 100, plus 25 for each settlement you have.

## Trade, tariffs and migration
A match has four countries. The computer runs any that a person doesn't: a merchant (low tax, open
trade), a warlord (higher tax, more warriors, shuts out the leader) and a settler (expands). Their
numbers are in `scripts/constants/cpu.gd`.

Citizens use what they made, then buy what they lack from rivals. A rival sells at the market price
plus your tariff. Each rival has a tariff slider (0 to 50%) and an embargo box in the Economy panel.
At 0% your citizens buy all they can from that rival, at 25% only half of what they lack, and at 50%
nothing, so a middle tariff collects the most. You collect what your citizens pay. An embargo by
either side stops trade both ways. When its stores run out, its citizens buy the rest
from the outside world at 2 times the market price, if they can pay. The outside world never buys,
and gold paid to it leaves the game.

## The gold mine
A neutral gold mine stands in the middle of the map. Nobody can attack it. Its miners each mine 20
gold a payout and need what citizens need; the mine also buys goods to train more miners (8% more
each payout while all are fed). After the countries have traded with each other, the mine buys what
is left over at the market price, with the gold it mined. That is the only way gold enters the game,
so it is where a surplus turns into money. If it can't buy enough to feed its miners they leave.
Its numbers are in `scripts/constants/mine.gd`. Settlements can't be founded within 3 hexes of it.

The map size, starting corners and size of each patch of terrain (`BIOME_SIZE`) are in `scripts/constants/world_map.gd`.

Citizens leaving a miserable country move to the happiest rival that has happiness of 60 or more and
room for them.

## Winning
Any of these wins the match. The numbers are in `scripts/constants/victory.gd`.

- Have 60 citizens, and keep them for 5 more payouts.
- Own 60 hexes, and keep them for 5 more payouts.
- Be the only country with a settlement or a settler left.
- After 45 minutes, whoever is closest to either target wins.

## Zombies
When night falls a group of zombies appears near each settlement, on land nobody owns, and
more keep arriving until morning. They walk to the nearest settlement and attack it. At 0 HP the settlement and its land are lost.
Warriors attack zombies within range. All zombies die when day comes. Their numbers are
in `scripts/constants/sprites/zombie.gd`.

## Turrets
A turret costs 40 gold and takes 30 seconds to build, on a hex you own
that has no settlement or turret. Once built it shoots the nearest zombie in range, one bullet
a second. Turrets cannot be damaged yet. Its numbers are in
`scripts/constants/buildables/defense/turret.gd`.

## Walls
A wall costs 5 gold and takes 5 seconds to build. Press **Build**, choose **Walls**, pick as many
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
Upgrading a settlement to a city, capturing settlements, fog of war, more unit types, buildings,
technology, sound.
