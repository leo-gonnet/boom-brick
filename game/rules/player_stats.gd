class_name PlayerStats
extends RefCounted

const BASE_CAPACITY := Tuning.BASE_BOMB_CAPACITY
const BASE_RANGE := Tuning.BASE_FLAME_RANGE
const BASE_SPEED := Tuning.BASE_SPEED
const SPEED_STEP := Tuning.SPEED_STEP
const MAX_SPEED_BONUSES := Tuning.MAX_SPEED_BONUSES
const SKATE_BONUS := Tuning.SKATE_BONUS
const CONFUSED_SPEED := Tuning.CONFUSED_SPEED
const GASP_SPEED_FACTOR := Tuning.GASP_SPEED_FACTOR
const STATS: Array[PowerUp.Kind] = [PowerUp.Kind.BOMB, PowerUp.Kind.FLAME, PowerUp.Kind.SPEED,
		PowerUp.Kind.GLOVE, PowerUp.Kind.SKATE]

var bomb_capacity := BASE_CAPACITY
var flame_range := BASE_RANGE
var speed_bonuses := 0
var glove := false
var skate := false
var item := PowerUp.Kind.NONE
var item_uses := 0
var confused_left := 0.0
var sleep_left := 0.0
var gasping := false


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


func has_stat(kind: PowerUp.Kind) -> bool:
	match kind:
		PowerUp.Kind.BOMB:
			return bomb_capacity > BASE_CAPACITY
		PowerUp.Kind.FLAME:
			return flame_range > BASE_RANGE
		PowerUp.Kind.SPEED:
			return speed_bonuses > 0
		PowerUp.Kind.GLOVE:
			return glove
		PowerUp.Kind.SKATE:
			return skate
	return false


## The stat power-up a dart knocks loose: the rarest by drop weight, the first of STATS on a tie.
func rarest_stat() -> PowerUp.Kind:
	var rarest := PowerUp.Kind.NONE
	for kind: PowerUp.Kind in STATS:
		if has_stat(kind) and (rarest == PowerUp.Kind.NONE or PowerUp.WEIGHTS[kind] < PowerUp.WEIGHTS[rarest]):
			rarest = kind
	return rarest


func lose(kind: PowerUp.Kind) -> void:
	if not has_stat(kind):
		return
	match kind:
		PowerUp.Kind.BOMB:
			bomb_capacity -= 1
		PowerUp.Kind.FLAME:
			flame_range -= 1
		PowerUp.Kind.SPEED:
			speed_bonuses -= 1
		PowerUp.Kind.GLOVE:
			glove = false
		PowerUp.Kind.SKATE:
			skate = false


func has_item() -> bool:
	return item != PowerUp.Kind.NONE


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


func is_asleep() -> bool:
	return sleep_left > 0.0


func speed_bonus() -> float:
	var boots := SPEED_STEP * speed_bonuses
	return maxf(boots, SKATE_BONUS) if skate else boots


func speed() -> float:
	return walk_speed(is_confused())


func walk_speed(confused: bool) -> float:
	var walk := CONFUSED_SPEED if confused else BASE_SPEED + speed_bonus()
	return walk * GASP_SPEED_FACTOR if gasping else walk


func speed_pixels() -> float:
	return speed() * ArenaGrid.CELL_SIZE


func reset() -> void:
	bomb_capacity = BASE_CAPACITY
	flame_range = BASE_RANGE
	speed_bonuses = 0
	glove = false
	skate = false
	item = PowerUp.Kind.NONE
	item_uses = 0
	confused_left = 0.0
	sleep_left = 0.0
	gasping = false
