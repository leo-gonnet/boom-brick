class_name PlayerStats
extends RefCounted
## A player's bomb capacity, flame range, speed, gear, held item and confusion, and how
## power-ups change them.

## Values come from [Tuning]. Speeds are in cells per second.
const BASE_CAPACITY := Tuning.BASE_BOMB_CAPACITY
const BASE_RANGE := Tuning.BASE_FLAME_RANGE
const BASE_SPEED := Tuning.BASE_SPEED
const SPEED_STEP := Tuning.SPEED_STEP
const MAX_SPEED_BONUSES := Tuning.MAX_SPEED_BONUSES
const SKATE_BONUS := Tuning.SKATE_BONUS
const CONFUSED_SPEED := Tuning.CONFUSED_SPEED

var bomb_capacity := BASE_CAPACITY
var flame_range := BASE_RANGE
## Boots picked up (Kind.SPEED), at most MAX_SPEED_BONUSES.
var speed_bonuses := 0
## Glove: the player can push bombs.
var glove := false
## Skateboard: flat speed bonus, not added to the Boots (the larger one counts).
var skate := false
## Held consumable item ([constant PowerUp.Kind.NONE] when none) and its uses left.
var item := PowerUp.Kind.NONE
var item_uses := 0
## Seconds of banana confusion left: the speed is [constant CONFUSED_SPEED] meanwhile.
var confused_left := 0.0


## Applies a picked-up power-up. Returns false if it changed nothing (Boots cap,
## second Glove or Skateboard). An item replaces the held one, with full uses.
func apply(kind: PowerUp.Kind) -> bool:
	if PowerUp.is_item(kind):
		item = kind
		item_uses = PowerUp.ITEM_USES[kind]
		return true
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


func has_item() -> bool:
	return item != PowerUp.Kind.NONE


## Spends one use of the held item and returns its kind (NONE when nothing is held).
## The slot empties when the last use is spent.
func use_item() -> PowerUp.Kind:
	var used := item
	if used == PowerUp.Kind.NONE:
		return used
	item_uses -= 1
	if item_uses <= 0:
		item = PowerUp.Kind.NONE
		item_uses = 0
	return used


func is_confused() -> bool:
	return confused_left > 0.0


## Speed bonus in cells per second: the larger of the Boots total and the Skateboard.
func speed_bonus() -> float:
	var boots := SPEED_STEP * speed_bonuses
	return maxf(boots, SKATE_BONUS) if skate else boots


## Current speed in cells per second. Confusion overrides every bonus.
func speed() -> float:
	return CONFUSED_SPEED if is_confused() else BASE_SPEED + speed_bonus()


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
	item = PowerUp.Kind.NONE
	item_uses = 0
	confused_left = 0.0
