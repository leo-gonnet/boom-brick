class_name Tuning
extends RefCounted
## Every gameplay tuning value, in one place. Rules and match read them from here.
## Change a value, then run the tests: cd game && godot --headless -s tests/run_tests.gd

## Player speed, in cells per second.
const BASE_SPEED := 2.0
## Speed added by each Boots power-up (Kind.SPEED), in cells per second.
const SPEED_STEP := 0.3
const MAX_SPEED_BONUSES := 4
## Flat speed bonus of the Skateboard, in cells per second. Not added to the Boots:
## a player gets the larger of the two bonuses.
const SKATE_BONUS := 1.3

const BASE_BOMB_CAPACITY := 1
const BASE_FLAME_RANGE := 2
## Seconds between a bomb drop and its explosion.
const BOMB_FUSE := 4.0
## Seconds a flame stays on screen and stays lethal.
const FLAME_LIFETIME := 0.5
## Speed of a bomb pushed with the Glove, in cells per second.
const BOMB_SLIDE_SPEED := 7.0

## Speed of the river current (players, bombs and power-ups on water), in cells per second.
const CONVEYOR_SPEED := 1.0

## Map generation: rocks per map, share of the free cells that get a brick, most banana
## trees per map (0 to that, at random).
const ROCK_COUNT := 20
const BRICK_RATIO := 0.75
const MAX_BANANA_TREES := 2
## Seconds a shaken banana tree needs to grow its bananas back.
const TREE_REGROW_TIME := 6.0

## Chance that a destroyed brick drops a power-up.
const POWER_UP_DROP_CHANCE := 0.3
## Relative weights of the power-up kinds, when a brick drops one.
const WEIGHT_BOMB := 26
const WEIGHT_FLAME := 26
const WEIGHT_BOOTS := 16
const WEIGHT_GLOVE := 8
const WEIGHT_SKATE := 6
const WEIGHT_BANANA := 6
const WEIGHT_MINE := 6
const WEIGHT_HAMMER := 6

## Consumable items (held one at a time): uses per pickup.
const BANANA_USES := 1
const MINE_USES := 1
const HAMMER_USES := 2
## Banana: eating time before the throw (the monkey is frozen), peel speed in cells per
## second, how long a hit player stays confused and their speed meanwhile (cells/s).
const EAT_TIME := 0.35
const PEEL_SPEED := 9.0
const CONFUSE_TIME := 3.0
const CONFUSED_SPEED := 0.5
## Hammer: wind-up before the smash (the monkey is frozen).
const HAMMER_WINDUP := 0.6

## Corner assist reach, as a share of a cell: a blocked player this close to a free
## lane slides into it.
const CORNER_ASSIST := 0.45
## Seconds a blocked turn stays remembered (input buffering).
const TURN_BUFFER := 0.2
