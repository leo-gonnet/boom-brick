class_name Tuning
extends RefCounted
## Every gameplay tuning value, in one place. Rules and match read them from here.
## Change a value, then run the tests: cd game && godot --headless -s tests/run_tests.gd

## Player speed, in cells per second.
const BASE_SPEED := 2.5
## Speed added by each Speed+ power-up, in cells per second.
const SPEED_STEP := 0.35
const MAX_SPEED_BONUSES := 4

const BASE_BOMB_CAPACITY := 1
const BASE_FLAME_RANGE := 2
## Seconds between a bomb drop and its explosion.
const BOMB_FUSE := 3.0
## Seconds a flame stays on screen and stays lethal.
const FLAME_LIFETIME := 0.6
## Chance that a destroyed brick drops a power-up.
const POWER_UP_DROP_CHANCE := 0.3

## Corner assist reach, as a share of a cell: a blocked player this close to a free
## lane slides into it.
const CORNER_ASSIST := 0.45
## Seconds a blocked turn stays remembered (input buffering).
const TURN_BUFFER := 0.2
