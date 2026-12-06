# Boom Brick — V1 design

Goal of V1: find out whether the game is fun with friends. Ship the smallest complete
game loop, cleanly built. Anything not listed here is out of scope (see "Later").

## 1. Game rules

### Arena
- Grid of **13 × 11 cells** including an indestructible border (playable inside: 11 × 9).
- **A new map every round** (host picks at random, never the same kind twice in a row,
  sent with the round start). Generators in `rules/map_gen.gd` (`MapGen`):
  - **Jungle**: ~20 indestructible rocks at random, 0–2 banana trees.
  - **River**: a 5 × 5 loop of shallow water around a 3 × 3 island (clockwise), ~14 rocks,
    0–2 banana trees; the rest like Jungle.
- Shared map rules: no rock or tree within 2 steps of a spawn; no 2 × 2 block and no
  straight line of 3 indestructible cells; every walkable cell has ≥ 2 walkable
  neighbours and all are connected; each spawn corner has ≥ 2 exits.
- Bricks (breakable) fill **75 %** of the remaining free cells (never on water).
- Each spawn corner is kept free of bricks: the corner cell and its two neighbours (L shape).
- **Water** is walkable floor (bombs allowed, flames pass). Its current (**1 cell/s**)
  carries players (added to their own move, normal collisions, stops when blocked),
  bombs and power-ups (cell to cell; a bomb waits behind another bomb, and only
  explodes centred on a cell). The host decides bomb and power-up steps.
- **Banana tree**: solid, stops flames, never destroyed. A flame on a tree with
  bananas pops one random power-up onto a free neighbour cell and empties it; it
  regrows in **6 s**. Empty trees ignore flames.
- Cell size: **64 px** in world units.
- On screen: the left and right border columns are shown in **full**; the top and
  bottom border rows are shown at **half height** (13 × 10 cells shown). That view is
  scaled to fill the screen as much as possible (see "Screen layout").

### Players
- 2 to 4 players (1 allowed for testing). Spawn order: top-left, bottom-right, top-right, bottom-left.
- Each player has a colour: red, blue, green, yellow (by join order).
- **Bots**: there are 4 slots (one per colour). Every slot without a human holds a
  computer player by default ("Bot Red", ...). In the lobby the host taps a bot to
  remove it (slot "none") or a free slot to add one back. A joining human takes the
  lowest slot without a human, replacing its bot. The host simulates the bots.
- Movement: free movement in 4 directions only (no diagonals), constant speed, no acceleration.
- Base speed **2.0 cells/s**, **+0.3** per Boots, max **4** Boots; the Skateboard gives
  a flat **+1.3**, not added to the Boots (the larger bonus counts, so the Skateboard
  beats even 4 Boots). An owned Skateboard is drawn under the player
  (a slower, more deliberate pace, close to the Flash game "Bomb It").
- Collision is grid-based, not physics: a player is a circle of radius ~0.4 cell
  against solid cells (walls, bricks, bombs).
- **Corner assist**: if movement is blocked but the player is within **0.45 cell** of the
  free lane, slide them toward the lane centre (forgiving turns).
- **Two directions** (keyboard and touch): the most recently pressed direction is the
  *primary*; another held perpendicular direction (two keys, or a D-pad diagonal) is the
  *secondary*. If the primary is blocked, the player moves along the secondary and takes
  the primary as soon as it opens (corner assist included). Holding up + right in a
  horizontal corridor walks right and turns up at the first opening.
- **Input buffering**: a newly pressed direction that is blocked is remembered for
  **0.2 s**; meanwhile the player keeps moving as before and turns as soon as possible.
- Facing follows the actual movement direction.
- A player overlapping a cell when a bomb appears on it may walk off it, never back
  onto it. While still on it, any move that brings their centre closer to the bomb
  cell centre (on the move axis) is refused, unless the other way cannot take them
  off the bomb (wall, or another bomb they stand on): nobody gets trapped.
- One hit from an explosion kills.

### Bombs
- Placed on the cell under the player's centre. One bomb per cell.
- Fuse: **4.0 s**. Default capacity **1** bomb, default range **2** cells.
- Explosion: a cross from the bomb cell, stopped by walls. Destroys the **first** brick
  in each direction and stops there. Triggers other bombs it reaches (chain reaction).
- Flame sprites follow each cell's links (merged over all bombs): 4 → cross, 2 opposite
  → arm, 1 → end, 3 → T, 2 adjacent → corner, 0 → solo; rotated to fit.
- Flames are lethal for their whole lifetime (**0.5 s**), and destroy power-ups.
- **Pushing** (Glove owned): walking into a resting bomb in the next cell (the player
  touches it, the bomb is the next cell from the player's centre cell in the walking
  direction) pushes it. It slides at **7 cells/s**, cell by cell, and stops on the last
  free cell before a solid cell or another bomb (it passes under players and over
  power-ups, without picking up or destroying them). The
  host checks the way again at each cell centre, so something that moves into the path
  stops the bomb early. A bomb only explodes centred on a cell: if its fuse runs out
  while sliding, or it reaches a burning cell, it explodes on the next cell centre it
  reaches. A sliding bomb is out of chain reactions until then. For collisions and
  explosions a sliding bomb counts as being in the cell it is moving into.

### Power-ups
- A destroyed brick drops a power-up with **30 %** probability (decided by the host).
- Eight kinds, with drop weights: **Bomb+** 26 (capacity +1), **Flame+** 26 (range +1),
  **Boots** 16 (speed +0.3, max 4), **Glove** 8 (push bombs), **Skateboard** 6
  (speed +1.3, not cumulative with Boots), **Banana** 6, **Mine** 6, **Hammer** 6 (items,
  below). A second Glove or Skateboard does nothing. Banana trees pop any kind.
- The HUD shows bombs, range and Boots counts, Glove and Skateboard icons
  (dimmed until owned), and the held item with its uses.
- Picked up by walking onto the cell.

### Items (consumables)
- One **held item** at most, with uses: Banana 1, Mine 1, Hammer 2. A new item replaces
  it (full uses). Rounds start empty.
- While an item is held, the bomb button / key **uses it** instead of dropping a bomb.
  The touch bomb button shows the item and its uses.
- A small icon of the held item (with uses when > 1) sits by every monkey's head.
- **Banana**: eat for **0.35 s** (frozen), then throw the peel forward at **9 cells/s**.
  A wall, brick, rock, tree or bomb stops it. The first other player it reaches
  (centre cell, or centre within 0.6 cell and not behind it) is **confused 3 s**:
  speed **0.5 cells/s** whatever the gear, stars over the head.
- **Mine**: buries a bomb in the player's cell (no bomb, mine, flame or water there),
  with the owner's flame range. Only the owner sees it (faint mound). It arms once the
  owner's centre leaves the cell; armed, any player's centre on it sets it off. A flame
  also sets it off. It never blocks and does not count against bomb capacity.
- **Hammer**: wind up **0.6 s** (frozen), then smash the cell in front: brick broken
  (may drop a power-up), rock or tree removed, walls and bombs untouched, a player whose
  centre is on that cell dies.
- Death and round end stop eating, wind-up, confusion and flying peels.
- Bots pick items up but do not use them yet (they still drop bombs).
- Rules: `rules/items.gd` (`Items`); slot and confusion in `PlayerStats`.

### Tuning
All tuning values live in **one place**: `game/rules/tuning.gd` (`Tuning` constants:
speeds, Boots step and cap, Skateboard bonus, capacity, range, fuse, flame lifetime,
slide speed, drop chance and weights, item uses and timings, corner assist, turn buffer). Rules and match read
them from there. Check after a change: a bot must still escape its own bomb (3 cells at
base speed = 1.5 s < 4.0 s fuse). Map tuning there too: rock count, brick ratio, banana
trees, tree regrow time, river speed.

### Round and match
- Round ends when ≤ 1 player is alive. The survivor scores 1 point. All dead = draw.
- Match: first to **3 points** wins.
- Between rounds: scoreboard for 3 s, then a 3-2-1 countdown on the new arena.
- After the match: results screen, then everyone returns to the lobby.

## 2. Screens

1. **Main menu**: title, name field (3–12 chars, remembered between launches),
   buttons *Host game*, *Join game*, *Quit*.
2. **Join**: list of games found on the local network (auto-refreshing), plus a manual
   IP field. *Back* button.
3. **Lobby**: the 4 slots with their colours: a human, a bot (tagged *Bot*) or free.
   The host taps a bot or free slot to switch it between bot and none; clients only see
   the rows. The host sees *Start* (enabled with ≥ 1 player). Everyone sees *Leave*.
4. **Match**: arena + a slim HUD (each player's colour, name, score, alive/dead).
   Round-start countdown, round-end banner.
5. **Results**: winner, final scores, *Back to lobby*.

Controls, keyboard: arrows or WASD to move (two keys = two directions, see Players),
Space or Enter to drop a bomb, Escape to leave the match (with confirmation).

Controls, touch (shown on touch screens, or with the dev flag `--touch`):
- A big **fixed D-pad** cross at the bottom left (250 px across at the 1152 × 648 design
  size), semi-transparent, pressed arms highlighted. Any touch in the left 45 % of the
  screen counts: its angle from the cross centre picks the direction. A 30° wedge
  between two arms holds **both** directions (diagonal). Small dead zone at the centre.
  Sliding the thumb switches direction at once (no hysteresis).
- A big **bomb button** at the bottom right (192 px wide, 140 px hit radius). A short
  vibration (30 ms) confirms each own bomb on phones. It shows the held item instead
  of the bomb, with a uses badge.
- A *Pause* button in the HUD replaces the Esc hint. The Android back button = Escape.
- Every held action is released on death, round end, leave dialog and focus loss.

Input goes through the InputMap actions `move_up`, `move_down`, `move_left`,
`move_right`, `drop_bomb`: gameplay code reads keys and touch the same way.

### Screen layout
- **No UI in screen corners**: nothing interactive or informative within **40 px**
  (design size) of a screen corner, on every screen (phones have rounded corners).
- On Android, the match HUD and controls stay inside the display safe area (notch,
  cut-out). Dev flag `--safe-inset=PX` simulates a notch on the left.
- Match: the shown arena (full side walls, half top and bottom rows, see Arena) is as large as the safe area allows,
  centred. Wide screens (16:9, 2.2:1, 4:3): player list left and stats right of the
  arena, 40 px below the top. Narrow screens (portrait fallback): player list above,
  stats below. On 16:9 and 4:3 the touch controls overlap the arena edges.

## 3. Network

- Local network only. Godot high-level multiplayer over **ENet**, game port **24680**.
- **Discovery** (UDP, port **24681**): the host listens on 24681. A client on the Join
  screen sends a small `DISCOVER` packet every second to the broadcast address
  `255.255.255.255` and to `127.0.0.1`. The host answers to the sender with a JSON
  payload: game name, player count, max players, game version. Only the host binds the
  fixed port, so several clients can run on one machine.
- **Version check**: a client with a different `application/config/version` is refused.
- **Authority split**:
  - Each peer is authoritative over **its own player's position** (smooth movement).
    It sends position + facing at ~30 Hz (unreliable ordered). Other peers interpolate.
  - The **host** is authoritative over everything else: arena generation, bomb
    placement and pushes (clients *request*, host validates and simulates the slide;
    every peer animates it from the host's start message), explosions, brick destruction,
    power-up spawn and pickup, player stats, deaths, scores, round and match flow.
  - The host decides deaths from the latest known positions.
  - **Items**: the client asks (its cell + facing); the host checks, spends the use and
    tells everyone; the user's peer freezes it during eating / wind-up. The host flies
    the peel, picks the victim and confusion; the confused player's own peer slows it.
    The host keeps mines secret: only the owner gets the mine's cell, others learn it
    from the explosion.
  - **Bots** run on the host: a `BotBrain` (rules/bot_brain.gd) per bot turns a snapshot
    of the round into a move, a bomb drop or a push, applied with the same rules and
    host checks as a human's. The host streams all bot positions to the clients (~30 Hz).
    Bot behaviour: never walks into a blast it knows about, drops a bomb only with a sure
    escape, takes near power-ups, breaks bricks, hunts and traps players. It notices
    others' bombs after 0.15–0.3 s and, more and more often as a round goes on, late
    (1.5–3 s): that is how bots make mistakes and rounds end.
- Map transfer: the host sends the full cell grid at round start.
- Disconnects: if the host leaves, clients return to the main menu with a message.
  If a client leaves, its player is removed (counts as dead in the current round).
- No joining during a match: late joiners are refused.

## 4. Code architecture

```
game/
  autoload/
    net.gd            # Net: host/join/leave, peers, player registry, version check
    lan_discovery.gd  # LanDiscovery: host announce responder + client finder
    settings.gd       # Settings: player name persistence (user://settings.cfg)
  scenes/
    main/             # entry scene, switches screens
    menu/  join/  lobby/  results/
    match/            # match.tscn: round flow, layout, HUD, touch controls
      arena.gd        # grid state + drawing (TileMapLayer)
      player.tscn/gd
      bomb.tscn/gd
      flame.tscn/gd
      power_up.tscn/gd
    common/           # shared UI theme, widgets
  rules/
    tuning.gd         # every gameplay tuning value
    arena_grid.gd  explosion.gd  movement.gd  move_intent.gd  player_stats.gd  power_up.gd
    bomb_slide.gd     # pure logic (no nodes): generation, explosions, movement, stats, pushes
    map_gen.gd        # MapGen: one generator per map kind + shared layout rules
    conveyor.gd       # Conveyor: river current (player drift, next cell for items)
    bot_brain.gd      # BotBrain: computer player decisions (danger map, goals, paths)
  assets/
    sprites/ fonts/ ui/
  tests/
    run_tests.gd      # headless test runner for rules/
```

- Pure game rules (grid generation, explosion propagation, chain reactions) live in
  `rules/` as plain `RefCounted` classes, so they can be tested headless.
- Static typing everywhere. Signals over direct references between scenes.
- One `Theme` resource for all UI (fonts, colours, buttons).

### Screen routing
`scenes/main/main.tscn` stays loaded and shows one screen at a time under its `Screen`
node. Net signals drive network moves (joined → Lobby, left / join failed / host left
→ Menu with a message, match started → Match, match ended → Results). A screen asks
for a local move by emitting `navigate_requested(scene_path)` with a `Main.*` constant.
`Main.show_message(text)` shows a modal message. The match root is always at
`/root/Main/Screen/Match` on every peer, so RPC node paths match.

### Net API for the match
Full reference: the doc comment at the top of `autoload/net.gd`.

- **Players**: `Net.players: Dictionary[int, Dictionary]`, player id →
  `{"name": String, "color": int, "is_bot": bool}`. `color` is 0..3 (red, blue, green,
  yellow) and is also the slot and spawn slot (0 top-left, 1 bottom-right, 2 top-right,
  3 bottom-left). Helpers: `get_player_ids()` (sorted by colour), `get_player_name(id)`,
  `get_color_index(id)`, `get_color(id)`, `Net.PLAYER_COLORS`, `Net.COLOR_NAMES`.
  The registry is frozen during a match except for leavers. Do not edit it.
- **Bots**: entries with `is_bot` true; their id is `Net.bot_id(slot)` = -1..-4, never
  an ENet peer id. Helpers: `is_bot(id)`, `human_count()`, `get_slot_player(slot)`
  (0 = empty). Lobby (host): `can_cycle_bot_slot(slot)`, `cycle_bot_slot(slot)` (Easy, Normal, Hard, none; bots carry `bot_level`).
  Bots never leave during a match; the host simulates them (no RPC comes from them).
- **Who am I**: `Net.my_id()`, `Net.is_host()`, `Net.HOST_ID` (= 1). Host-only logic
  checks `Net.is_host()`; host → clients RPCs use `@rpc("authority", ...)`.
- **State**: `Net.match_running` is true on every peer from start to end of a match.
- **Start**: the lobby host calls `Net.start_match()`; every peer gets `match_started`
  and Main loads `res://scenes/match/match.tscn`. The match builds the round in
  `_ready()` (the host generates the arena and sends it; clients wait for it).
- **During the match**: listen to `Net.player_left(peer_id)` (remove the player,
  counts as dead) and optionally `Net.players_changed`. `Net.host_left` is handled by
  Main (it frees the match and shows the menu): the match needs no code for it.
  Escape → confirmation → `Net.leave()` (Main shows the menu).
- **End**: the host calls `Net.end_match(scores: Dictionary, winner_id: int)` with
  peer id → points and the winner's id (0 = no winner). Every peer then has
  `Net.last_results = {"winner_id": int, "winner_name": String, "rows": Array}`
  (rows: `{"peer_id", "name", "color", "score", "is_bot"}`, best first), `match_running` is
  false, and Main shows Results. *Back to lobby* returns to the Lobby; the session
  stays open, so the host can start again.
- **Placeholder**: the current `scenes/match/match.tscn/gd` is a stand-in (names +
  host-only *End match* with fake scores). Replace both files; keep the root node
  name `Match`.

## 5. Art direction

- Bright cartoon jungle look (the old menu background and Bomber Friends inspirations).
- Mascot "Squib" is a firecracker: players are small firecracker characters in 4 colours.
- Reuse the hand-made explosion sheet (`Squib/images/explosionBombe.png`, 7 × 6 frames
  of 64 px). Everything else is redrawn clean and consistent at 64 px per cell.
- Fonts: Luckiest Guy (titles), Passion One (UI) — both under the SIL Open Font License.

## Later (not V1)
Sounds and music, shrinking-arena sudden death,
bots using items, more weapons (dynamite…), themes and map variety,
online play, settings screen, animations polish.
