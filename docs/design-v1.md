# Boom Brick - V1 reference

Values live in `game/rules/tuning.gd` unless noted. Sizes: cell 64 px.

## Rules
| Item | Value |
|---|---|
| Arena | 13 x 11 cells incl. border (11 x 9 playable); side walls shown full, top/bottom rows half height |
| Players | 2-4 (1 for tests); spawns: top-left, bottom-right, top-right, bottom-left. Each round the host draws the start corners (`rules/seats.gd`): the seats take the first corners of that order (2 players: opposite corners), mirrored left-right half the time, in a random order, so a colour has no corner of its own |
| Your monkey | From the countdown until 2 s after Go: a large bouncing "YOU" arrow in your colour and pulse rings on your monkey (`scenes/match/you_marker.gd`); it points from inside the arena (below a monkey in the top half) and fades out in 0.5 s |
| Colours (slot order) | Red, Blue, Green, Yellow |
| Speed | 2.0 cells/s; Boots +0.3 (max 4); Skateboard +1.3 (not added to Boots, larger wins) |
| Collision | Circle r 0.4 cell vs walls, bricks, bombs; grid based |
| Corner assist | 0.45 cell |
| Turn buffer | 0.2 s |
| Bomb | Fuse 4.0 s; capacity 1; range 1; one per cell |
| Flames | Last 0.5 s, kill, destroy power-ups; cross the sea (Pirate); first brick per direction stops them; a bomb not yet exploded stops them (and chains), one already exploded in the same chain does not |
| Glove push | Bomb slides 7 cells/s; explodes only centred on a cell |
| River current | 1 cell/s on water (players, bombs, power-ups) |
| Ice slide | 4 cells/s on Christmas ponds (players, tree-popped power-ups) (`Tuning.ICE_SLIDE_SPEED`) |
| Bricks | 75 % of free cells, never on water, sea or ice or in spawn L-shapes (bridges may get one) |
| Rocks | 24 (Jungle), 20 (Christmas, Zoo), 16 (Pirate), 14 (River) |
| Banana trees | 0-2; indestructible; flame or hammer on a ripe tree pops a random power-up on a free neighbour, then it regrows in 6 s (bananas grow green to yellow, ripe ones sway and shine) |
| Power-up drop | 30 % per brick |
| Round | Ends at <= 1 alive; the survivor +1; all dead = draw |
| Showdown | No human who plays is alive (an away player's autopilot counts like a bot) and 2+ players left: after 0.7 s (`Tuning.SHOWDOWN_DELAY`, so players see the last death), "SHOWDOWN!", sudden death starts (if not yet) and the game speeds up evenly from 1x to 3x over 4 real seconds (`Tuning.SHOWDOWN_SPEED`, `SHOWDOWN_RAMP`), then stays at 3x until the round ends. Normal speed again at once if an away player is back in control (a paused phone resumed) |
| Round timer | 1:30 from "Go" (HUD top centre, red and pulsing in the last 10 s); then "HURRY UP!" and sudden death |
| Sudden death | Stone blocks close every playable cell in one unbroken chain (each block next to the one before), from a random corner, clockwise or not. The chain closes the cells nearest the edge first (each side's gap shrinks in step, so it winds like a spiral toward the final area), then a random 3 x 3 final area (`Tuning.FINAL_AREA`): its ring, then its middle. The host picks, each round, the corner, the direction and the final area: not touching the outer ring of playable cells, among those with the most floor or brick cells without water, and only where an unbroken chain can end (its top-left cell the corners' colour on a chess board). 1 block every 0.3 s for the first 45 blocks, then 1 every 0.6 s (`CLOSE_INTERVAL`, `CLOSE_SLOW_INTERVAL`, `CLOSE_SLOW_AFTER`); the final area stays open 15 s more (`FINAL_AREA_TIME`), then closes at 0.6 s a block (~60 s in all). Each cell warns 0.75 s before (growing, blinking shadow); 10 s before the first shadow, a small red "!" on the first cell and a red arrow toward the second one, blinking slowly from see-through to full colour |
| Match | First to 3 points (the host picks 1, 3, 5 or 7 in the lobby: `Tuning.TARGET_SCORE_OPTIONS`), alone in the lead (a tie plays another round) |
| Match point | During the countdown, a gold tag over the arena: "MATCH POINT" and the names (joined with "&") of the players who can win the match this round (one more point puts them at the target, alone in the lead; `Scoring.match_point_ids`). Hidden at Go |
| Crown | The player alone in the lead (1+ points) wears a small gold crown on the arena (`Scoring.leader`); hidden while confused |
| Timing | Countdown 3 s, scoreboard 3 s; multiplayer: every player has a `Hold` button on the scoreboard, with a bar inside that fills until the next round starts. Hold stops it ("Name holds the next round."); then anyone taps `Next round ›` to start at once |

- Own bomb: players overlapping a new bomb pass through it freely until they stop overlapping it; then it is solid.
- Input: two directions (primary and secondary); blocked primary falls back to secondary.
- Kill credit (`rules/match_record.gd`, host): a flame belongs to the closest bomb whose own flame reached the cell (`Explosion.Result.sources`; a tie: the bomb that went off first), even when another player's blast set that bomb off. A cell still burning keeps its owner unless a new blast comes from a closer bomb. Your own flame is an own goal, not a kill. Mines, pineapples and the hammer credit their owner (a bomb on a mine, or a pineapple landing on a bomb, goes off as the larger blast: its owner gets the credit, the bomb's on a tie); walls (sudden death) and cannons credit nobody. Bricks count for the same owner.
- Kill feed (side layout only, under the player list): up to 3 short lines, "killer [icon] victim" in the players' colours, each gone after 4 s; "victim oops!" for an own goal; the icon shows the bomb, mine, pineapple, hammer, cannon or wall.
- Death cancels poses, wind-up and confusion; a dead player's flying dart keeps flying and still hits. Round end cancels all of these, flying darts and flying pineapples.
- Landing block: a player whose centre is in the cell dies; one only grazing it is pushed out to the free side. A bomb there explodes at once; power-ups and mines are removed; bricks, rocks, trees and water are replaced. The block is permanent and indestructible.

## Maps (`rules/map_gen.gd`)
- New map each round, random among the maps on in the lobby, never the same kind twice in a row (unless only one map is on).
- Jungle: rocks at random, 0-2 trees; at least 1 row and 1 column stay free of rocks and trees, so a flame can run a whole lane.
- River: 5 x 5 clockwise water loop around a 3 x 3 island, 0-2 trees.
- Christmas: snowy arena, gift boxes for bricks, firs and snowmen for rocks, a decorated tree for banana trees (same rules). Layout is mirrored by a half turn, so trees come as a pair (or one in the centre cell when it fits).
- Christmas ice (`rules/ice.gd`): two frozen ponds of 3 x 3 cells (`Tuning.POND_SIZE`), a mirrored pair, each a free cell from the walls, the spawn zones and the other pond. Nothing is placed on ice (no brick, rock or tree). The snow stays connected without crossing a pond (`MapGen.is_all_connected`), so every snow cell can be reached on foot.
  - A player who moves onto ice slides on in the pressed direction at 4 cells/s, input ignored, centred on the lane. The slide stops against a solid cell or a bomb (the player can then walk off, and slides again on the next step), or once the player's centre is off the ice (walking resumes at once). Other players never stop a slide. Each phone slides its own player (no new message); the host slides the bots.
  - A power-up a decorated tree pops onto ice slides away from the tree, a cell at a time (`_rpc_power_up_drift`), and stops on the first cell off the ice, or before a solid cell, a bomb or another power-up. Glove-pushed bombs already slide until blocked: ice changes nothing for them.
  - Bots plan their walks around the ponds (a slide would carry them off their plan); one already on ice may walk on it.
- Pirate: two ships split by a row of sea (row 5). Nobody walks on the sea (bombs, mines and players stop at it; a pineapple landing there moves back toward the thrower, like on any solid cell); flames and darts cross it. Bridges at columns 3, 6, 9 are the only crossings. Barrels and crates for bricks, masts and anchors for rocks, a treasure chest for the banana tree (same rules, the gold heap is the fruit). Always 1 chest, a second one 20 % of the time (`Tuning.PIRATE_SECOND_CHEST_CHANCE`); chests are placed before the rocks so they always fit. No rock or tree on a bridge or on the 2 cells in front of each cannon (`Cannons.CLEAR_CELLS`).
- Pirate cannons (`rules/cannons.gd`): one in the left wall at row 3 (fires right), one in the right wall at row 7 (fires left). They fire in turn on the round clock, from 12 s every 9 s (each cannon every 18 s) (`Tuning.CANNON_FIRST`, `CANNON_INTERVAL`); for 1.5 s before (`CANNON_WARNING`) the cannon smokes and its lane blinks. A shot is the host's explosion from the wall cell with the whole row as range: it passes behind rocks (masts and anchors stay; the flame shows through and around them), stops at the first brick (and breaks it) or chest, and a bomb in the row goes off and stops it (same as a bomb flame). Every phone runs the warning and recoil from the round clock; only the host fires, and only while the round is playing.
- Zoo: the monkeys are the exhibit. Sandy enclosure, food crates and hay bales for bricks, tyre stacks and boulders for rocks, banana trees (same rules). The rim is a cage: bars on the arena side, a visitors' path behind them, a "MONKEYS - DO NOT FEED" sign on the bottom rim. A single round winner reads "Name is the star of the zoo!" (match win unchanged); the kill feed says "bad monkey!" for an own goal.
- Zoo keeper (`rules/keeper.gd`): visits a side wall cell (one whose row has an open cell his darts can reach) every 12 s from 10 s (`Tuning.KEEPER_FIRST`, `KEEPER_INTERVAL`); he rises from behind the wall 1.5 s before acting (`KEEPER_WARNING`) and leaves after. 60 % of visits he feeds (`KEEPER_FEED_CHANCE`): happy, whistles; 2-3 blinking shadows mark free floor cells (no bomb or power-up); he throws bananas that fly 0.6 s (`KEEPER_THROW_FLIGHT`) and land as random power-ups (normal weights); a cell taken meanwhile (bomb, power-up, closing wall) loses its banana. Otherwise he is mad: red face, growls, his row blinks purple, then 3 sleep darts along his row, 0.4 s apart (`KEEPER_DARTS`, `KEEPER_DART_GAP`), from his wall cell. Keeper darts fly like blowgun darts (stop at bricks, rocks and bombs; hit the first player near the line, any player), except that they fly over sudden death's stones, so he stays a threat while the arena closes (his row blinks only on open cells). A monkey hit sleeps 2 s (`SLEEP_TIME`): no move, bomb or item, tilted, "Z z z" over its head, a soft falling lullaby; a new hit restarts the 2 s. Only the host picks moods, wall cells and landing cells, lands the bananas and fires the darts; every phone shows the warning and the throw from the round clock. A visit whose whole warning the clock skipped (stall, app paused) is skipped.
- Shared: no rock/tree within 2 steps of a spawn; no 2 x 2 block; no line of 3 solid cells.
- Shared: all walkable cells connected, each with >= 2 walkable neighbours; each spawn has >= 2 exits.

## Power-ups and items
| Kind | Weight | Effect |
|---|---|---|
| Bomb+ | 26 | Capacity +1 |
| Flame+ | 26 | Range +1 (base range 1) |
| Boots | 16 | Speed +0.3 |
| Glove | 8 | Push bombs |
| Skateboard | 6 | Speed +1.3 |
| Blowgun | 6 | Item, 1 use |
| Mine | 6 | Item, 1 use |
| Hammer | 6 | Item, 2 uses |
| Pineapple | 6 | Item, 1 use |

- One held item; a new one replaces it. Bomb button uses the item. Rounds start empty.
- Blowgun: the dart leaves at once from where the shooter stands (on their lane), then a 0.25 s blow pose (no move, bomb or item). Flies 12 cells/s; stops at walls, blocks and bombs (not the shooter's own cell), flies over the sea; hits the first other player near its line, also one standing on a bomb. Victim confused 4 s at 0.5 cells/s. No shot (item kept) when the cell ahead is a wall, block or bomb.
- Mine: hidden, owner-only view; arms when owner leaves cell (the host must have seen them on it, or `Tuning.MINE_ARM_GRACE` passed: their position reaches it late); any player's centre or a flame sets it off.
- Hammer: wind-up 0.6 s, smashes the front cell (brick, rock; kills a player there). A ripe tree drops its item but stays. A bomb or buried mine in the cell explodes at once (also a sliding bomb).
- Pineapple: owner sees a dotted arc and a target on the landing cell. Lands 3 cells ahead, over everything; a solid or outside cell moves it back toward the thrower (own cell if none; water is fine). Throw pose 0.25 s (no bomb or item meanwhile), flight 0.45 s, then a normal explosion with the thrower's flame range at throw time; not counted in bomb capacity. Still explodes if the thrower dies; cancelled at round end. A landing cell closed by sudden death during the flight is resolved again the same way.
- Bots use all items (Easy never throws a pineapple whose blast would reach a player); every bot treats a flying pineapple's blast as danger.
- Bots may wait up to 1.5 s on a safe cell for a flame ahead to burn out.
- Pirate: bots see the next cannon shot (within 4 s) like a pineapple about to land in the wall, and they count flames and darts across the sea.
- Zoo: bots see a mad keeper's darts like a pineapple in his wall cell (range: the whole row) from his warning until his last dart, so they leave his row (past a sudden death stone, each open cell of his row counts as a one-cell blast); they pick up his bananas like any power-up.
- Sudden death: bots treat cells closing within 2 s as deadly, cross later ones only before they close, dig toward the final area and shelter in the cells that close last.

## Bots
- 4 slots, one per colour; free slots hold bots (ids -1..-4). The host's colour is random (with `--seed`, the seed picks it); a joining human takes a random slot without a human (empty or a bot's).
- Lobby rows: humans first, then the other slots (bots, free), each in colour order.
- Look: a robot monkey in the slot colour (antenna with a cyan light, metal ear bolts, cyan LED eyes). Eye shape shows the level: round Easy, square Normal, slanted Hard. Same look on the arena and on the lobby, HUD and results badges. An away player's seat looks like an Easy bot (the autopilot's level) on the arena and HUD while away, and gets its own look back on return; lobby and results keep the human look.
- Names, by colour: Red Chili, Blue Splash, Green Kiwi, Yellow Banana (`Net.BOT_NAMES`).
- Single player: you and up to 3 bots; your colour is random each time, so you meet every bot. Multiplayer: Start needs at least 2 humans; bots fill the free slots.
- Lobby host cycles a slot: Easy, Normal, Hard, none. A slot set to none stays none after a human leaves it.
- Run on the host (`rules/bot_brain.gd`); positions streamed to clients at 30 Hz.
- Bots see what a player sees. Levels differ in reaction, aggression and judgement (`rules/bot_profile.gd`).
- Misjudged bombs (Easy, Normal), rolled once per bomb, like a player's guesses:

  | | Easy | Normal | Hard |
  |---|---|---|---|
  | Enemy fuse error | -0.2 to +0.8 s | -0.1 to +0.3 s | exact |
  | Own fuse error | 0 to +0.3 s | exact | exact |
  | Enemy range read 1 cell short, per cell past the first (1-cell blast: never) | 10 %, max 40 % | 4 %, max 15 % | never |
  | Misses a chain reaction | always | 50 % | never |
  | Runs to a worse safe cell (up to 1 s farther) | 25 % | never | never |
  | Highest hunt chance | 15 % | 80 % | 90 % |
- Autopilot: an away player's seat (app paused, or dropped) is played by a host bot at Easy (`Tuning.AUTOPILOT_LEVEL`): not a free kill, and going away never helps. Its points count for the player. The name shows `(away)` in grey.

## Controls
- Keyboard: arrows or WASD move; Space or Enter bomb/item; Esc: single player pause (Resume / Leave), multiplayer leave (confirm; "The match keeps running.").
- Gamepad: D-pad or left stick move; A or B bomb/item.
- Touch (when the Touch controls setting is on, or `--touch`): D-pad bottom left (left 45 % of screen, 30 degree diagonal wedge); bomb button bottom right; Pause button (single player; `Leave` in multiplayer); Android back = Esc (on the menu it closes the Host / Join choice, then quits). The setting starts on when the device has a touchscreen.
- Phones (and `--touch`): buttons have no hover look, so a tapped button does not stay lit (a tap leaves the emulated mouse where the finger lifted).
- Vibration (phones, Vibration setting, on by default): 30 ms when you drop a bomb, 250 ms when you die, 120 ms when you win a round.
- Nothing within 40 px of a screen corner; HUD stays in the safe area.
- InputMap: `move_up`, `move_down`, `move_left`, `move_right`, `drop_bomb`.

## Screens
Results: rounds played and match time; one column, one row per player (gold border for the winner; name, "kills · bombs · bricks · oops", score); the player's awards stand as medal chips on the right of their row, beside the score (medal, title in the medal's colour, what earned it), popping in one by one, rarest first; a rivalry line when one player got another 2+ times. Medals: gold for rare stories (weight 70+), silver (40+), bronze. Awards (`MatchRecord.AWARDS`, up to 4): each goes to one player only (a tie gives none), rare stories first, one per player before a second, 2 per player at most; bots win them too. Flawless, Remontada (the winner was alone in last place once), Hammer time, Sweet revenge, Hunter, Oops master, Pacifist (round wins, no kill), Sniper (mine or pineapple kills), Crushed, Walk the plank, Cockroach (time alive in sudden death), Sharpshooter (dart hits), First out (all killed by the first deadly blast count), Demolition, Bomb factory, Collector, Bully (pushes), Gadget fan (items), Survivor (time alive). Times compare in tenths of a second.
Menu (name 3-12 chars; Single player, Multiplayer) -> Single player: private Lobby with bots. Multiplayer: the panel swaps to Host game / Join game -> Join (LAN list + manual IP) / Lobby (4 slots, host Start) -> Match -> Results -> Lobby.
Lobby match settings: the panel's back side. `Match settings` (next to Start; alone for clients) turns the panel like a card (0.14 s to edge-on, sides swap, 0.14 s back) to the back side; `‹ Players` or Esc / Android back turns it back. Both sides keep the panel's size. The host taps them, clients see them read-only ("The host picks these"): `Points to win` (a tap cycles 1, 3, 5, 7) and `Maps` (one button per map, orange when on, dark green when off; the list wraps, so new maps add buttons by themselves; the last map on cannot be turned off). Never saved: each new hosted or single player game starts at 3 points with every map on. Kept between matches of the same game. Dev flags `--target-score` and `--map` override them.
Corner buttons, inside the safe area, 40 px from the edges: every way back is top left (`‹ Back`; `‹ Leave` in the lobby, away from Start), so panels hold only forward actions. Menu gear (Settings) top right, Quit bottom left (PC only: phones quit with back).
Join list: a game you cannot join is greyed out with a second line in orange: `Can't join: different version (host X, you Y)` or `the game is full`. A running match with a free seat shows `Match running: you play from the next round`.
Rejoin screen (`‹ Cancel` top left): "Reconnecting..." while a client tries to reach its match again, "Waiting for the next round" while the host holds its join.
Single player pause: Esc, the Pause button or the app being paused (Android) stops the whole match (round clock, bombs, bots, sudden death); it stays paused until Resume.
Menu gear -> Settings: music and sound volume, touch controls on/off, vibration on/off (phones only). Saved at once in `user://settings.cfg` by `autoload/settings.gd`.

## Network
- ENet, game port 24680; discovery UDP 24681 (`--port=N`: N and N+1) (`DISCOVER` every 1 s to 255.255.255.255 and 127.0.0.1).
- Version mismatch is refused: the exact build version must match. It comes from git (`tools/version.sh`: `0.2.0` on tag `v0.2.0`, `0.2.0-5-g630c9d4` after it, `-dirty` with uncommitted changes), is written to `res://version.txt` by `tools/build.sh`, and is `dev` when run from the editor or tests, and in every debug build (`tools/build.sh <preset> debug`), so all test copies can play together; only release builds carry the git version. A refused join shows the host's and your version. Never edited by hand; Start waits until pending joins finish.
- ENet peer timeout 10 s; 2 min (`Net.AWAY_TIMEOUT_MS`) for a peer that said it is away. If the discovery port is busy the host still hosts and the lobby shows "Not discoverable. Join by IP".
- Each peer owns its player position (30 Hz, unreliable ordered); others interpolate. The host ignores non-finite positions and clamps them to the arena.
- Host owns everything else: arena, bombs, pushes, explosions, power-ups, items, mines, stats, deaths, scores, flow.
- Sudden death: the timer comes with `_rpc_start_round`; `_rpc_go` carries the host clock, so each peer aligns its round clock (snapshot clock offset). Every peer closes cells on the same schedule (`rules/sudden_death.gd`) and pushes out its own players; the host kills, explodes bombs and removes power-ups and mines (`_rpc_player_died`, `_rpc_explosion`).
- Single player hosts on 127.0.0.1 only, is not discoverable, and refuses every join (`Net.solo`).
- Host leaves (Leave or quit, announced by `_rpc_host_closing`): clients go to the menu. Client taps Leave (announced by `_rpc_leaving`): its player counts as dead and its seat is freed.

### Away, drop and rejoin
- Away: when Android pauses the app (call, power button, other app), `Net` sends `_rpc_set_away(true)` (client) or `_rpc_host_away(true)` (host) and flushes; both sides then wait up to 2 min. On resume it sends the same with `false`. Not sent in single player.
- Client away: the host's autopilot plays its seat (from the next round start too). Back: the host sends `_rpc_handover` (where the autopilot left the player) and the phone plays on from there, mid-round.
- Host away: every client freezes the match (tree paused) and shows "The host is away" with a 2 min countdown. Back: the round clock skips the paused time (host and clients). Not back in 2 min: clients go to the menu.
- Drop (silence over 10 s, or the app killed): during a match the host keeps the seat and its score until the match ends; the autopilot plays it. Outside a match a drop is a normal leave.
- Seat token: a random id per phone (`user://session.cfg`), sent with the join request. A phone with a seat's token gets that seat back, under its new peer id (score moved). If the old connection still looks alive (app killed and reopened fast), the host drops it.
- Joins during a match are held (auth reply `WAIT`) until the round break, then let in (`OK_MATCH`: straight to the match screen); the next round waits up to 3 s for their match screen. A phone that comes in during the round break sees the break itself (scores, Hold state and bar), not an empty arena; the round timer stays hidden until its first round. Between two rounds a join is let in at once. A new phone takes a free seat (a bot's or an empty slot) with 0 points; no free seat: refused. A join still held when the match ends goes to the lobby.
- Reconnect: a client that loses its host during a match (no goodbye) tries again every 2 s for 2 min on the Rejoin screen. A phone saves its game at each round start; if Android killed the app, the next launch (without dev flags) rejoins it for 5 min.
- Known issue: when two clients leave in the same instant, the host may log `Unable to send packet on channel 0` (ENet). The server relay (which forwards client positions to the other clients) tells one leaver about the other. Harmless; fixing it would mean relaying positions through the host by hand.

RPCs, host to all (`call_local`, reliable):
- `Net`: `_rpc_start_match`, `_rpc_end_match` (scores rows, winner, the match record summary for the results screen); remote only: `_rpc_sync_players` (players, match running, lobby settings: points to win, maps on), `_rpc_host_away` (away, paused ms), `_rpc_host_closing`, `_rpc_refused`
- Match flow: `_rpc_start_round` (round, map, grid, scores, target, timer, sudden death layout: final area x and y, start corner, clockwise; every peer builds the same closing order from it; start corners: one per colour slot), `_rpc_go` (round, host clock ms), `_rpc_round_ending` (round: decided, ends after the end delay; no cannon or keeper meanwhile), `_rpc_round_over`, `_rpc_player_died` (victim, killer or 0, cause), `_rpc_showdown` (round, on, round time, host clock ms at the switch; every peer follows the same speed curve from there), `_rpc_hold` (round, holding, by; sent only to peers whose match screen is ready); remote only: `_rpc_handover` (one client), `_rpc_sync_scores` (after a seat changes peer id), `_rpc_round_break` (to a phone that joins during the round break: scores, hold state, time left)
- Bombs: `_rpc_bomb_placed`, `_rpc_bomb_pushed`, `_rpc_bomb_drift`, `_rpc_explosion`; `_rpc_bomb_stopped` (remote only)
- World: `_rpc_power_up_drift`, `_rpc_tree_regrown`, `_rpc_power_up_taken`
- Zoo keeper: `_rpc_keeper_visit` (round, visit, mood, wall cell, landing cells; sent as the warning starts), `_rpc_keeper_fed` (round, x y kind per banana); his darts are `_rpc_dart_shot` with shooter 0
- Items: `_rpc_item_used`, `_rpc_dart_shot` (shooter, from, direction, start time: a late peer skips up to 0.3 s of flight), `_rpc_dart_ended` (dart, end, victim, from keeper: a peer may have dropped its own dart already), `_rpc_hammer_smash`, `_rpc_pineapple_thrown` (thrower, from, landing, range, start time); `_rpc_mine_buried` (remote only, owner)
- Bots: `_rpc_bot_states` (remote only, unreliable ordered, only while a round is playing)

RPCs, client to host (`any_peer`):
- `_rpc_client_ready`, `_rpc_request_bomb`, `_rpc_request_push`, `_rpc_request_item` (ignored from an away seat), `_rpc_request_hold` (round, holding)
- `Net`: `_rpc_set_away` (away), `_rpc_leaving`
- `_rpc_position` (unreliable ordered)

## Audio
- Buses: `Master` (compressor + hard limiter at -1 dB), `Music`, `SFX`; `SFX -0.30` .. `SFX +0.30` panner buses send to `SFX`.
- `autoload/audio.gd` (`Audio`): `play(name, pitch_jitter, pan, pitch)`; 20 pooled players; per-sound max voices and min interval (`autoload/voice_limiter.gd`), so a chain explosion is one sound. Pan +-0.3 from the arena x. Variants `name_1..4.wav` are picked at random, never twice in a row.
- Music: `play_music(name)` crossfades 0.6 s; `stop_music()`; `set_music_speed(1.12)` at hurry-up; `duck_music()` halves it under round-end stings. Files `assets/music/{menu,jungle,river,christmas,pirate,zoo,results}.ogg` (looping); a missing file is skipped silently.
- Screens: menu, join, lobby play `menu`; each round plays its map track; results play `results`.
- Volumes: music 70, SFX 85 (0-100, `-`/`+` on the Settings screen, saved in `settings.gd`). Android: muted while the app is paused.
- Sounds play on every peer in the RPC handlers; the mine bury only for its owner; the cannon fuse and shot from the round clock; the keeper's whistle or growl when his visit is announced, his throw from the round clock, `banana_land` when his bananas land, `fall_asleep` on a keeper dart hit. No fuse loop (the place sound has a short fizz).
- Sound effects are synthesized by `tools/audio/generate_sounds.py` (WAV, imported as QOA).

## Code layout
- `game/autoload/`: `net.gd` (host/join, players), `lan_discovery.gd`, `settings.gd`, `audio.gd`, `voice_limiter.gd`
- `game/rules/`: pure logic, no nodes (`tuning`, `arena_grid`, `map_gen`, `explosion`, `movement`, `move_intent`, `player_stats`, `power_up`, `items`, `bomb_slide`, `conveyor`, `ice` (Christmas ponds), `scoring`, `match_record` (kill credit, stats, awards), `sudden_death`, `cannons` (Pirate), `keeper` (Zoo), `seats` (who sits where during a match), `bot_brain` with `bot_profile`, `bot_danger`, `bot_items`)
- `game/scenes/`: `main` (screen routing), `menu`, `settings`, `join`, `rejoin`, `lobby`, `match`, `results`, `common`
- `game/tests/`: headless tests, `run_tests.gd` (finds `test_*.gd`, fails on engine errors); `bench.gd` micro benchmarks
- `tools/`: `build.sh` (stamps the version), `version.sh`, `test.sh` (all tests, used by CI), `net_smoke_test.sh`, `match_smoke_test.sh`, `profile_match.sh`, `art/generate_sprites.py`, `audio/generate_sounds.py`
- Match root is always `/root/Main/Screen/Match` so RPC paths match on every peer. `match.gd` keeps every RPC and the round flow; the logic sits in helpers beside it sharing one `MatchState`: `bomb_system`, `item_system`, `pilot_controller` (player movement), `bot_driver` (bot snapshots and states), `arena` (tiles per map), `arena_frame` (edge outline and corner posts), `cannon_view` (Pirate cannons, warning, recoil), `zoo_view` (Zoo sign, keeper, his warnings and bananas), `closing_walls`.
- Physics interpolation is on; remote players, power-ups and flying pineapples are positioned in `_process` with it off.

## Dev flags (`game/scenes/main/dev_flags.gd`, after `--`)
`--auto-host` (with `--solo`: single player), `--auto-join=IP`, `--auto-discover`, `--auto-start=N`, `--name=`, `--bot`, `--no-bots`, `--fast-rounds` (also 20 s timer), `--sudden-death=SECONDS` (timer, host), `--target-score=N`, `--quit-after-results`, `--leave-after`, `--map=Jungle|River|Christmas|Pirate|Zoo`, `--give-item=blowgun|mine|hammer|pineapple`, `--give-skate`, `--touch`, `--safe-inset=PX`, `--screenshot=SECONDS:PATH`, `--fake-version`, `--port=N`, `--connect-timeout=SECONDS` (join gives up sooner), `--max-rounds=N` (tests, host: the match ends after round N; the leader wins, a tie is a draw), `--seed=N` (host: maps, drops and host bots; every match prints `[Match] seed=N`, so a single player run can be replayed exactly), `--sim-clock` (single player only, ignored otherwise; tests: the round clock counts physics steps instead of the wall clock, for `godot --fixed-fps 60` runs at full CPU speed), `--profile` (prints the match physics frame cost at match end), `--fake-pause=AT:SECONDS` (tests: acts like Android pausing the app AT seconds of game time after round 1's Go, for SECONDS of wall clock; the process sleeps), `--hold-break=SECONDS` (tests: presses Hold at the first round break, then Next round SECONDS of game time later), `--token=X` (the seat token; without it, `--name=N` gives the token `name:N`, as test copies share one settings folder). Copies started with `--auto-join` or `--auto-discover` never save a game to rejoin.
