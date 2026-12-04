class_name PlayerStats
extends RefCounted
## A player's bomb capacity, flame range and speed, and how power-ups change them.

const BASE_CAPACITY := 1
const BASE_RANGE := 2
## Speeds are in cells per second.
const BASE_SPEED := 3.5
const SPEED_STEP := 0.5
const MAX_SPEED_BONUSES := 3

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
