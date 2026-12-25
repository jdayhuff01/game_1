# App brief: game_1

<!-- Written by Codedra from the code. Edit it freely: Codedra uses your version as the context for every description, and never overwrites it. Delete this file to have it written again. -->

## What it is
Hearthlands is a two-player (or player vs computer) real-time strategy and economy game made in Godot with GDScript. Players found settlements on a hex map, and citizens work tiles to produce resources. Players tax, trade, build turrets and walls, and defend against zombies at night. The goal is to reach a population or territory target, or to be the last country left.

## Who uses it
- Players who host or join a 2-player match over the network (the menu suggests Tailscale IPs)
- A single player who plays against computer-run countries

## Main features
- **Start menu and networking**: Host a game, join by IP, or play against the computer. The host generates the map and starts the match for everyone.
- **Hex world map**: A procedurally generated hex map of land and sea. Starting positions are in the corners, and the code retries generation until players can reach each other on foot.
- **Settlements and citizens**: Settlers found settlements. Settlements train units and citizens, and citizens work hexes to produce resources.
- **Resource economy**: There are four resources: Oil, Wood, Stone and Cows. Payouts happen every 30 seconds. Prices change with trade. Players only hold gold. Players set tax and tariffs, and happiness affects output.
- **Gold mine**: A neutral mine in the map centre. It buys goods and employs miners, and it appears as a trade partner.
- **Building**: Players build turrets and walls on the edges between hexes, and can demolish turrets. Walls block other players and zombies, but not their owner.
- **Day/night and zombies**: The game alternates day and night phases. Zombies spawn and attack, and turrets shoot bullets at them.
- **Computer players**: CPU countries have personalities. They set tax and embargoes, lead settlers to build sites, and spend gold using the same actions a human's clicks trigger.
- **Victory conditions**: A player wins by holding 40 citizens or 30 hexes for 5 payouts in a row, by being the last country left, or by being closest to a target when the 2700 s time limit ends.

## Domain terms
- **payout**: The periodic collection tick (every 30 s) when production, needs, trade and gold are settled.
- **host / guest**: The host runs the whole simulation. The guest only sends requests and displays the snapshots it receives.
- **request_***: An RPC from a player to the host asking for an action. The host validates the request before applying it.
- **snapshot**: The state the host sends to the guest every 0.1 s.
- **NPC / CPU player**: A computer-run country. It has peer id 0 in the ids array.
- **settler / warrior**: Unit types. Each player starts with one of each. A settler founds a settlement.
- **tax / tariff**: Per-player policy settings. Tax slows workers' output and affects happiness. The code doesn't show exactly what a tariff does.
- **embargo**: A CPU policy of shutting trade out to the leading player.
- **ZOMBIES / MINE / WORLD**: Negative constants used in place of a player number. Zombies is -1, mine is -2 and the outside world is -1 in trades.
- **hex / cell**: A map tile, addressed by Vector2i coordinates.
- **job**: The hex a citizen works, or NO_JOB (-1,-1).

## How it's built
Godot project in GDScript with no external dependencies. main.gd builds the menu and sets up ENet multiplayer. begin_match (an RPC) creates a Game node and a View node. Game (scripts/game.gd) holds all the rules and state in dictionaries keyed by id: units, zombies, settlements, turrets, walls, citizens and bullets. It is host-authoritative. Clients call request_* RPCs, the host validates them, and the host broadcasts state with receive_state. Game._physics_process drives the simulation, including the day/night cycle, payouts, CPU thinking and snapshots. View (scripts/view.gd) draws the map, UI and overlay and handles input. Helpers are WorldMap (map generation and pathfinding), Hex (hex maths), CpuPlayer, and Tile and Player objects. scripts/constants/ holds tuning constants as classes such as VictorySettings and ResourceTypes. The routes in the table are RPCs and Godot event callbacks, not HTTP endpoints.

## Data
Nothing is saved to disk. All state lives in memory in Game and is rebuilt per match. The map is passed as an array of tile values.

## External services
- **Tailscale (network, not an API)**: The host's Tailscale IP is shown so a remote player can join over ENet. The game doesn't call Tailscale directly.

## Conventions
- Doc comments with ## explain functions and variables.
- Settings live in constant-only classes with class_name, such as WorldMapSettings, PlayerSettings and CpuSettings. They sit in scripts/constants.
- Client-to-host RPCs are named request_*.
- Private helpers start with an underscore.
- Player index 0 is the host. Peer id 0 means an NPC.
- The Game node must have the same name on both machines so RPCs arrive.

## Open questions
- I didn't read game.gd past line 200 or view.gd. The exact rules for trade, tariffs, happiness and zombie behaviour aren't confirmed.
- I didn't check whether the guest sees full state or only partial state beyond the comments.
- The project has no README or manifest, so there are no project docs to confirm the game's intended design.
