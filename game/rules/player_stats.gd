class_name PlayerStats
extends RefCounted
## A player's bomb capacity, flame range, speed and gear, and how power-ups change them.

## Values come from [Tuning]. Speeds are in cells per second.
const BASE_CAPACITY := Tuning.BASE_BOMB_CAPACITY
const BASE_RANGE := Tuning.BASE_FLAME_RANGE
const BASE_SPEED := Tuning.BASE_SPEED
const SPEED_STEP := Tuning.SPEED_STEP
const MAX_SPEED_BONUSES := Tuning.MAX_SPEED_BONUSES
const SKATE_BONUS := Tuning.SKATE_BONUS

var bomb_capacity := BASE_CAPACITY
var flame_range := BASE_RANGE
## Boots picked up (Kind.SPEED), at most MAX_SPEED_BONUSES.
var speed_bonuses := 0
## Glove: the player can push bombs.
var glove := false
## Skateboard: flat speed bonus, not added to the Boots (the larger one counts).
var skate := false


## Applies a picked-up power-up. Returns false if it changed nothing (Boots cap,
## second Glove or Skateboard).
func apply(kind: PowerUp.Kind) -> bool:
	match kind:
		PowerUp.Kind.BOMB:
			bomb_capacity += 1
			return true
		PowerUp.Kind.FLAME:
			flame_range += 1
			return true
		PowerUp.Kind.SPEED:
			if speed_bonuses >= MAX_SPEED_BONUSES:
				return false
			speed_bonuses += 1
			return true
		PowerUp.Kind.GLOVE:
			if glove:
				return false
			glove = true
			return true
		PowerUp.Kind.SKATE:
			if skate:
				return false
			skate = true
			return true
	return false


## Speed bonus in cells per second: the larger of the Boots total and the Skateboard.
func speed_bonus() -> float:
	var boots := SPEED_STEP * speed_bonuses
	return maxf(boots, SKATE_BONUS) if skate else boots


## Current speed in cells per second.
func speed() -> float:
	return BASE_SPEED + speed_bonus()


## Current speed in world units (pixels) per second.
func speed_pixels() -> float:
	return speed() * ArenaGrid.CELL_SIZE


## Back to base stats (new round).
func reset() -> void:
	bomb_capacity = BASE_CAPACITY
	flame_range = BASE_RANGE
	speed_bonuses = 0
	glove = false
	skate = false
