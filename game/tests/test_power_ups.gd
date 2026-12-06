extends "res://tests/test_case.gd"
## Power-up drop roll and player stats.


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
	for kind: PowerUp.Kind in [PowerUp.Kind.BOMB, PowerUp.Kind.FLAME, PowerUp.Kind.SPEED]:
		var kind_count: int = counts.get(kind, 0)
		check_near(float(kind_count) / drops, 1.0 / 3.0, "share of kind %d" % kind, 0.04)


func test_roll_extremes() -> void:
	var rng := RandomNumberGenerator.new()
	for i: int in 100:
		check(PowerUp.roll(rng, 0.0) == PowerUp.Kind.NONE, "chance 0 never drops")
		check(PowerUp.roll(rng, 1.0) != PowerUp.Kind.NONE, "chance 1 always drops")


func test_base_stats() -> void:
	var stats := PlayerStats.new()
	check_eq(stats.bomb_capacity, 1, "base capacity")
	check_eq(stats.flame_range, 2, "base range")
	check_near(stats.speed(), 2.5, "base speed", 0.0001)
	check_near(stats.speed_pixels(), 2.5 * 64.0, "base speed px", 0.0001)


func test_bonuses() -> void:
	var stats := PlayerStats.new()
	check(stats.apply(PowerUp.Kind.BOMB), "bomb applies")
	check(stats.apply(PowerUp.Kind.FLAME), "flame applies")
	check_eq(stats.bomb_capacity, 2, "capacity +1")
	check_eq(stats.flame_range, 3, "range +1")
	check(not stats.apply(PowerUp.Kind.NONE), "NONE changes nothing")


func test_speed_cap() -> void:
	var stats := PlayerStats.new()
	for i: int in 4:
		check(stats.apply(PowerUp.Kind.SPEED), "speed bonus %d applies" % (i + 1))
	check(not stats.apply(PowerUp.Kind.SPEED), "5th speed bonus refused")
	check_eq(stats.speed_bonuses, 4, "4 bonuses max")
	check_near(stats.speed(), 2.5 + 4 * 0.35, "capped speed", 0.0001)
	stats.reset()
	check_near(stats.speed(), 2.5, "reset speed", 0.0001)
