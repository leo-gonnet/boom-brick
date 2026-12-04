# Boom Brick — V1 design

Goal of V1: find out whether the game is fun with friends. Ship the smallest complete
game loop, cleanly built. Anything not listed here is out of scope (see "Later").

## 1. Game rules

### Arena
- Grid of **13 × 11 cells** including an indestructible border (playable inside: 11 × 9).
- Classic layout: indestructible pillars on every cell where both inner x and inner y
  are odd (i.e. grid x and y both even, border excluded).
- Bricks (breakable) fill **~70 %** of the remaining free cells, chosen randomly by the host.
- Each spawn corner is kept free: the corner cell and its two neighbours (L shape).
- Cell size: **64 px** in world units. A `Camera2D` fits the arena to the screen.

### Players
- 2 to 4 players (1 allowed for testing). Spawn order: top-left, bottom-right, top-right, bottom-left.
- Each player has a colour: red, blue, green, yellow (by join order).
- Movement: free movement in 4 directions only (no diagonals), constant speed, no acceleration.
- Base speed **3.5 cells/s**, **+0.5** per speed bonus, max 3 speed bonuses.
- Collision is grid-based, not physics: a player is a circle of radius ~0.4 cell
  against solid cells (walls, bricks, bombs).
- **Corner assist**: if movement is blocked but the player is within 0.35 cell of the
  free lane, slide them toward the lane centre. Essential for touch controls later.
- A player may walk off a bomb they stand on, but not back onto it.
- One hit from an explosion kills.

### Bombs
- Placed on the cell under the player's centre. One bomb per cell.
- Fuse: **2.5 s**. Default capacity **1** bomb, default range **2** cells.
- Explosion: a cross from the bomb cell, stopped by walls. Destroys the **first** brick
  in each direction and stops there. Triggers other bombs it reaches (chain reaction).
- Flames are lethal for their whole lifetime (**0.5 s**), and destroy power-ups.

### Power-ups
- A destroyed brick drops a power-up with **30 %** probability (decided by the host).
- Three kinds only: **Bomb+** (capacity +1), **Flame+** (range +1), **Speed+**.
- Picked up by walking onto the cell.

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
3. **Lobby**: list of up to 4 players with their colours. The host sees *Start*
   (enabled with ≥ 1 player). Everyone sees *Leave*.
4. **Match**: arena + a slim HUD (each player's colour, name, score, alive/dead).
   Round-start countdown, round-end banner.
5. **Results**: winner, final scores, *Back to lobby*.

Controls (V1, keyboard): arrows or WASD to move, Space or Enter to drop a bomb,
Escape to leave the match (with confirmation). Input goes through the InputMap actions
`move_up`, `move_down`, `move_left`, `move_right`, `drop_bomb`, so touch controls can
be added later without touching gameplay code.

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
    placement (clients *request*, host validates), explosions, brick destruction,
    power-up spawn and pickup, player stats, deaths, scores, round and match flow.
  - The host decides deaths from the latest known positions.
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
    match/            # match.tscn: round flow, HUD, camera
      arena.gd        # grid state + drawing (TileMapLayer)
      player.tscn/gd
      bomb.tscn/gd
      flame.tscn/gd
      power_up.tscn/gd
    common/           # shared UI theme, widgets
  rules/
    arena_rules.gd    # pure logic: generation, explosion propagation (no nodes)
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

- **Players**: `Net.players: Dictionary[int, Dictionary]`, peer id →
  `{"name": String, "color": int}`. `color` is 0..3 (red, blue, green, yellow) and is
  also the spawn slot (0 top-left, 1 bottom-right, 2 top-right, 3 bottom-left).
  Helpers: `get_player_ids()` (sorted by colour), `get_player_name(id)`,
  `get_color_index(id)`, `get_color(id)`, `Net.PLAYER_COLORS`, `Net.COLOR_NAMES`.
  The registry is frozen during a match except for leavers. Do not edit it.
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
  (rows: `{"peer_id", "name", "color", "score"}`, best first), `match_running` is
  false, and Main shows Results. *Back to lobby* returns to the Lobby; the session
  stays open, so the host can start again.
- **Placeholder**: the current `scenes/match/match.tscn/gd` is a stand-in (names +
  host-only *End match* with fake scores). Replace both files; keep the root node
  name `Match`.

## 5. Art direction

- Bright cartoon jungle look (the old menu background and Bomber Friends inspirations).
- Mascot "Squib" is a firecracker: players are small firecracker characters in 4 colours.
- Reuse the hand-made explosion sheet (`Squib/images/explosionBombe.png`, 7 × 5 frames
  of 64 px). Everything else is redrawn clean and consistent at 64 px per cell.
- Fonts: Luckiest Guy (titles), Passion One (UI) — both under the SIL Open Font License.

## Later (not V1)
Touch controls and Android build, sounds and music, shrinking-arena sudden death,
more power-ups and weapons (mines, dynamite…), themes and map variety, bots,
online play, settings screen, animations polish.
