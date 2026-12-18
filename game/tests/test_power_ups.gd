extends "res://tests/test_case.gd"


func test_roll_chance() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var counts: Dictionary[PowerUp.Kind, int] = {}
	var drops := 0
	var total := 10000
	for i: int in total:
		var kind := PowerUp.roll(rng)
		if kind != PowerUp.Kind.NONE:
			drops += 1
			counts[kind] = counts.get(kind, 0) + 1
	check_near(float(drops) / total, PowerUp.DROP_CHANCE, "drop rate", 0.02)
	var expected: Dictionary[PowerUp.Kind, float] = {
		PowerUp.Kind.BOMB: 25.0 / 104.0,
		PowerUp.Kind.FLAME: 26.0 / 104.0,
		PowerUp.Kind.SPEED: 16.0 / 104.0,
		PowerUp.Kind.GLOVE: 8.0 / 104.0,
		PowerUp.Kind.SKATE: 5.0 / 104.0,
		PowerUp.Kind.BLOWGUN: 6.0 / 104.0,
		PowerUp.Kind.MINE: 6.0 / 104.0,
		PowerUp.Kind.HAMMER: 6.0 / 104.0,
		PowerUp.Kind.PINEAPPLE: 6.0 / 104.0,
	}
	for kind: PowerUp.Kind in expected:
		var kind_count: int = counts.get(kind, 0)
		check_near(float(kind_count) / drops, expected[kind], "share of kind %d" % kind, 0.025)
	check_eq(counts.size(), expected.size(), "only known kinds drop")


func test_roll_extremes() -> void:
	var rng := RandomNumberGenerator.new()
	for i: int in 100:
		check(PowerUp.roll(rng, 0.0) == PowerUp.Kind.NONE, "chance 0 never drops")
		check(PowerUp.roll(rng, 1.0) != PowerUp.Kind.NONE, "chance 1 always drops")


func test_base_stats() -> void:
	var stats := PlayerStats.new()
	check_eq(stats.bomb_capacity, 1, "base capacity")
	check_eq(stats.flame_range, 1, "base range")
	check_near(stats.speed(), 2.0, "base speed", 0.0001)
	check_near(stats.speed_pixels(), 2.0 * 64.0, "base speed px", 0.0001)
	check(not stats.glove and not stats.skate, "no gear at start")


func test_bonuses() -> void:
	var stats := PlayerStats.new()
	check(stats.apply(PowerUp.Kind.BOMB), "bomb applies")
	check(stats.apply(PowerUp.Kind.FLAME), "flame applies")
	check_eq(stats.bomb_capacity, 2, "capacity +1")
	check_eq(stats.flame_range, 2, "range +1")
	check(not stats.apply(PowerUp.Kind.NONE), "NONE changes nothing")


func test_rarest_stat_goes_first() -> void:
	var stats := PlayerStats.new()
	check_eq(stats.rarest_stat(), PowerUp.Kind.NONE, "base stats: nothing to lose")
	stats.apply(PowerUp.Kind.BLOWGUN)
	check_eq(stats.rarest_stat(), PowerUp.Kind.NONE, "items never count")
	for kind: PowerUp.Kind in [PowerUp.Kind.FLAME, PowerUp.Kind.BOMB, PowerUp.Kind.SPEED, PowerUp.Kind.GLOVE,
			PowerUp.Kind.SKATE]:
		stats.apply(kind)
	var order: Array[PowerUp.Kind] = []
	while stats.rarest_stat() != PowerUp.Kind.NONE:
		order.append(stats.rarest_stat())
		stats.lose(order.back())
	check_eq(order, [PowerUp.Kind.SKATE, PowerUp.Kind.GLOVE, PowerUp.Kind.SPEED, PowerUp.Kind.BOMB,
			PowerUp.Kind.FLAME] as Array[PowerUp.Kind], "rarest first: bomb (25) before flame (26)")
	check_eq(stats.bomb_capacity, PlayerStats.BASE_CAPACITY, "back to base bombs")
	check_eq(stats.flame_range, PlayerStats.BASE_RANGE, "back to base range")
	check_eq(stats.item, PowerUp.Kind.BLOWGUN, "item kept")


func test_lose_never_goes_below_base() -> void:
	var stats := PlayerStats.new()
	stats.lose(PowerUp.Kind.BOMB)
	stats.lose(PowerUp.Kind.SPEED)
	check_eq(stats.bomb_capacity, PlayerStats.BASE_CAPACITY, "bombs stay at base")
	check_eq(stats.speed_bonuses, 0, "speed stays at base")


func test_speed_cap() -> void:
	var stats := PlayerStats.new()
	for i: int in 4:
		check(stats.apply(PowerUp.Kind.SPEED), "speed bonus %d applies" % (i + 1))
	check(not stats.apply(PowerUp.Kind.SPEED), "5th speed bonus refused")
	check_eq(stats.speed_bonuses, 4, "4 bonuses max")
	check_near(stats.speed(), 2.0 + 4 * 0.3, "capped speed", 0.0001)
	stats.reset()
	check_near(stats.speed(), 2.0, "reset speed", 0.0001)


func test_glove() -> void:
	var stats := PlayerStats.new()
	check(stats.apply(PowerUp.Kind.GLOVE), "glove applies")
	check(stats.glove, "glove owned")
	check(not stats.apply(PowerUp.Kind.GLOVE), "second glove changes nothing")
	check_near(stats.speed(), 2.0, "glove keeps speed", 0.0001)
	stats.reset()
	check(not stats.glove, "reset drops the glove")


func test_skate_not_cumulative_with_boots() -> void:
	var stats := PlayerStats.new()
	check(stats.apply(PowerUp.Kind.SKATE), "skate applies")
	check_near(stats.speed(), 3.3, "skate alone: +1.3", 0.0001)
	check(not stats.apply(PowerUp.Kind.SKATE), "second skate changes nothing")
	check_near(stats.speed(), 3.3, "second skate: still +1.3", 0.0001)
	for i: int in 4:
		stats.apply(PowerUp.Kind.SPEED)
	check_near(stats.speed(), 3.3, "skate + 4 boots (1.2): skate still wins", 0.0001)
	stats.reset()
	check(not stats.skate, "reset drops the skate")


func test_boots_then_skate() -> void:
	var stats := PlayerStats.new()
	for i: int in 4:
		stats.apply(PowerUp.Kind.SPEED)
	check_near(stats.speed(), 3.2, "max boots", 0.0001)
	check(stats.apply(PowerUp.Kind.SKATE), "skate still picked up with max boots")
	check_near(stats.speed(), 3.3, "the skate beats max boots", 0.0001)


func test_drop_weights() -> void:
	var total := 0
	for kind: PowerUp.Kind in PowerUp.WEIGHTS:
		total += PowerUp.WEIGHTS[kind]
	check_eq(total, 104, "weights add up to 104")
	check_eq(PowerUp.WEIGHTS[PowerUp.Kind.BOMB], 25, "Bomb+ weight")
	check_eq(PowerUp.WEIGHTS[PowerUp.Kind.HAMMER], 6, "Hammer weight")
	check_eq(PowerUp.WEIGHTS[PowerUp.Kind.PINEAPPLE], 6, "Pineapple weight")
	check_near(PowerUp.DROP_CHANCE, 0.3, "drop chance", 0.0001)


func test_item_slot_uses() -> void:
	var stats := PlayerStats.new()
	check(not stats.has_item(), "empty at start")
	check_eq(stats.use_item(), PowerUp.Kind.NONE, "nothing to use")
	check(stats.apply(PowerUp.Kind.HAMMER), "hammer picked")
	check_eq(stats.item_uses, 2, "hammer: 2 uses")
	check_eq(stats.use_item(), PowerUp.Kind.HAMMER, "first swing")
	check(stats.has_item(), "one swing left")
	check_eq(stats.use_item(), PowerUp.Kind.HAMMER, "second swing")
	check(not stats.has_item(), "slot empty after the last use")
	check_eq(stats.item_uses, 0, "no uses left")
	check(stats.apply(PowerUp.Kind.BLOWGUN), "blowgun picked")
	check_eq(stats.item_uses, 1, "blowgun: 1 use")
	check(stats.apply(PowerUp.Kind.PINEAPPLE), "pineapple picked")
	check_eq(stats.item_uses, 1, "pineapple: 1 use")
	check_eq(stats.use_item(), PowerUp.Kind.PINEAPPLE, "pineapple thrown")
	check(not stats.has_item(), "slot empty after the throw")
	stats.apply(PowerUp.Kind.BLOWGUN)
	stats.reset()
	check(not stats.has_item(), "reset empties the slot")


func test_item_slot_replace() -> void:
	var stats := PlayerStats.new()
	stats.apply(PowerUp.Kind.HAMMER)
	stats.use_item()
	check(stats.apply(PowerUp.Kind.MINE), "mine replaces the hammer")
	check_eq(stats.item, PowerUp.Kind.MINE, "mine held")
	check_eq(stats.item_uses, 1, "mine: 1 use")
	stats.apply(PowerUp.Kind.HAMMER)
	check_eq(stats.item_uses, 2, "new hammer: full uses")
	stats.apply(PowerUp.Kind.BOMB)
	check_eq(stats.item, PowerUp.Kind.HAMMER, "a stat power-up keeps the item")
	check_eq(stats.bomb_capacity, 2, "and still applies")


func test_gasping_slows_down() -> void:
	var stats := PlayerStats.new()
	stats.speed_bonuses = 2
	stats.gasping = true
	check_near(stats.speed(), (Tuning.BASE_SPEED + 2 * Tuning.SPEED_STEP) * Tuning.GASP_SPEED_FACTOR,
			"gasping: a share of the speed", 0.0001)
	stats.confused_left = 1.0
	check_near(stats.speed(), Tuning.CONFUSED_SPEED * Tuning.GASP_SPEED_FACTOR, "confused and gasping", 0.0001)
	stats.reset()
	check(not stats.gasping, "reset breathes again")


func test_confusion_overrides_speed() -> void:
	var stats := PlayerStats.new()
	stats.apply(PowerUp.Kind.SKATE)
	for i: int in 4:
		stats.apply(PowerUp.Kind.SPEED)
	stats.confused_left = 3.0
	check_near(stats.speed(), 0.5, "confused: 0.5 cells/s whatever the gear", 0.0001)
	stats.confused_left = 0.0
	check_near(stats.speed(), 3.3, "back to normal", 0.0001)
