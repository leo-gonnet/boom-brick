class_name Tuning
extends RefCounted

const BASE_SPEED := 2.0
const SPEED_STEP := 0.3
const MAX_SPEED_BONUSES := 4
const SKATE_BONUS := 1.3

const BASE_BOMB_CAPACITY := 1
const BASE_FLAME_RANGE := 1
const BOMB_FUSE := 4.0
const FLAME_LIFETIME := 0.5
const BOMB_SLIDE_SPEED := 7.0

const CONVEYOR_SPEED := 1.0
## Christmas ice: players and power-ups slide at this speed (cells/s), faster than any walk.
const ICE_SLIDE_SPEED := 4.0
## Christmas: frozen ponds of POND_SIZE x POND_SIZE cells, a mirrored pair.
const POND_SIZE := 3

const ROCK_COUNT := 20
const RIVER_ROCK_COUNT := ROCK_COUNT - 6
const JUNGLE_ROCK_COUNT := ROCK_COUNT + 4
const JUNGLE_MIN_OPEN_LANES := 1
const PIRATE_ROCK_COUNT := ROCK_COUNT - 4
## Pirate: every map has 1 treasure chest (its banana tree); this is the chance of a second one.
const PIRATE_SECOND_CHEST_CHANCE := 0.2
const BRICK_RATIO := 0.75
const MAX_BANANA_TREES := 2
const TREE_REGROW_TIME := 6.0

## Pirate map: the two side cannons fire in turn, one shot every CANNON_INTERVAL from CANNON_FIRST
## (round seconds), each after CANNON_WARNING seconds of smoke and a blinking lane.
const CANNON_FIRST := 12.0
const CANNON_INTERVAL := 9.0
const CANNON_WARNING := 1.5

## Zoo map: the keeper visits a side wall every KEEPER_INTERVAL from KEEPER_FIRST (round seconds),
## after KEEPER_WARNING seconds of warning. He feeds (KEEPER_FEED_CHANCE): throws KEEPER_FEED_MIN to
## KEEPER_FEED_MAX power-ups that land KEEPER_THROW_FLIGHT later; or he is mad: KEEPER_DARTS sleep
## darts along his row, KEEPER_DART_GAP apart. A monkey hit sleeps SLEEP_TIME (no move, bomb or item).
const KEEPER_FIRST := 10.0
const KEEPER_INTERVAL := 12.0
const KEEPER_WARNING := 1.5
const KEEPER_FEED_CHANCE := 0.6
const KEEPER_FEED_MIN := 2
const KEEPER_FEED_MAX := 3
const KEEPER_THROW_FLIGHT := 0.6
const KEEPER_DARTS := 3
const KEEPER_DART_GAP := 0.4
const SLEEP_TIME := 2.0

const POWER_UP_DROP_CHANCE := 0.3
const WEIGHT_BOMB := 26
const WEIGHT_FLAME := 26
const WEIGHT_BOOTS := 16
const WEIGHT_GLOVE := 8
const WEIGHT_SKATE := 6
const WEIGHT_BLOWGUN := 6
const WEIGHT_MINE := 6
const WEIGHT_HAMMER := 6
const WEIGHT_PINEAPPLE := 6

const BLOWGUN_USES := 1
const MINE_USES := 1
const HAMMER_USES := 2
const PINEAPPLE_USES := 1
const BLOW_TIME := 0.25
const DART_SPEED := 12.0
const CONFUSE_TIME := 4.0
# Longest flight a late peer skips to catch up with the host's dart.
const DART_MAX_CATCH_UP := 0.3
const CONFUSED_SPEED := 0.5
const HAMMER_WINDUP := 0.6
const THROW_TIME := 0.25
const PINEAPPLE_DISTANCE := 3
const PINEAPPLE_FLIGHT := 0.45

const PLAYER_RADIUS := 0.4
const CORNER_ASSIST := 0.45
const TURN_BUFFER := 0.2

const ROUND_TIME := 90.0
const FAST_ROUND_TIME := 20.0
const TIMER_ALERT := 10.0
## Sudden death: one block every CLOSE_INTERVAL s, then every CLOSE_SLOW_INTERVAL s once
## CLOSE_SLOW_AFTER blocks are down. A random FINAL_AREA x FINAL_AREA square (3: its ring, then
## its middle) stays open FINAL_AREA_TIME s more, then closes too.
const CLOSE_INTERVAL := 0.3
const CLOSE_SLOW_INTERVAL := 0.6
const CLOSE_SLOW_AFTER := 45
const CLOSE_WARNING := 0.75
const FINAL_AREA := 3
const FINAL_AREA_TIME := 15.0
## Showdown (no human alive, 2+ players left): after SHOWDOWN_DELAY seconds, sudden death starts
## and the game speeds up evenly from 1x to SHOWDOWN_SPEED over SHOWDOWN_RAMP real seconds.
const SHOWDOWN_DELAY := 0.7
const SHOWDOWN_SPEED := 3.0
const SHOWDOWN_RAMP := 4.0

# Match flow
const DEFAULT_TARGET_SCORE := 3
## Lobby: the points to win the host can pick (tap cycles them); DEFAULT_TARGET_SCORE must be one.
const TARGET_SCORE_OPTIONS: Array[int] = [1, 3, 5, 7]
const COUNTDOWN_TIME := 3.0
const END_DELAY := 1.0
const BANNER_TIME := 1.6
const SCOREBOARD_TIME := 3.0
const FAST_ROUNDS_PACE := 0.3
## Bot level (BotBrain.Level: 0 Easy, 1 Normal, 2 Hard) that plays the seat of an away player.
## Easy: the seat is not a free kill, and going away never helps.
const AUTOPILOT_LEVEL := 0
const MAX_BOMB_DISTANCE := 1
## A mine arms when its owner leaves it; if the host never saw them on it (a late position), after this.
const MINE_ARM_GRACE := 0.3
const PUSH_REQUEST_INTERVAL := 0.25
