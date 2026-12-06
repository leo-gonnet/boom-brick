class_name PlayerStats
extends RefCounted
## A player's bomb capacity, flame range and speed, and how power-ups change them.

## Values come from [Tuning]. Speeds are in cells per second.
const BASE_CAPACITY := Tuning.BASE_BOMB_CAPACITY
const BASE_RANGE := Tuning.BASE_FLAME_RANGE
const BASE_SPEED := Tuning.BASE_SPEED
const SPEED_STEP := Tuning.SPEED_STEP
const MAX_SPEED_BONUSES := Tuning.MAX_SPEED_BONUSES

var bomb_capacity := BASE_CAPACITY
var flame_range := BASE_RANGE
var speed_bonuses := 0


## Applies a picked-up power-up. Returns false if it changed nothing (speed cap).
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
	return false


## Current speed in cells per second.
func speed() -> float:
	return BASE_SPEED + SPEED_STEP * speed_bonuses


## Current speed in world units (pixels) per second.
func speed_pixels() -> float:
	return speed() * ArenaGrid.CELL_SIZE


## Back to base stats (new round).
func reset() -> void:
	bomb_capacity = BASE_CAPACITY
	flame_range = BASE_RANGE
	speed_bonuses = 0
