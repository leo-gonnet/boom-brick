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
	var expected: Dictionary[PowerUp.Kind, float] = {
		PowerUp.Kind.BOMB: 0.3,
		PowerUp.Kind.FLAME: 0.3,
		PowerUp.Kind.SPEED: 0.2,
		PowerUp.Kind.GLOVE: 0.1,
		PowerUp.Kind.SKATE: 0.1,
	}
	for kind: PowerUp.Kind in expected:
		var kind_count: int = counts.get(kind, 0)
		check_near(float(kind_count) / drops, expected[kind], "share of kind %d" % kind, 0.03)
	check_eq(counts.size(), expected.size(), "only known kinds drop")


func test_roll_extremes() -> void:
	var rng := RandomNumberGenerator.new()
	for i: int in 100:
		check(PowerUp.roll(rng, 0.0) == PowerUp.Kind.NONE, "chance 0 never drops")
		check(PowerUp.roll(rng, 1.0) != PowerUp.Kind.NONE, "chance 1 always drops")


func test_base_stats() -> void:
	var stats := PlayerStats.new()
	check_eq(stats.bomb_capacity, 1, "base capacity")
	check_eq(stats.flame_range, 2, "base range")
	check_near(stats.speed(), 2.2, "base speed", 0.0001)
	check_near(stats.speed_pixels(), 2.2 * 64.0, "base speed px", 0.0001)
	check(not stats.glove and not stats.skate, "no gear at start")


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
	check_near(stats.speed(), 2.2 + 4 * 0.3, "capped speed", 0.0001)
	stats.reset()
	check_near(stats.speed(), 2.2, "reset speed", 0.0001)


func test_glove() -> void:
	var stats := PlayerStats.new()
	check(stats.apply(PowerUp.Kind.GLOVE), "glove applies")
	check(stats.glove, "glove owned")
	check(not stats.apply(PowerUp.Kind.GLOVE), "second glove changes nothing")
	check_near(stats.speed(), 2.2, "glove keeps speed", 0.0001)
	stats.reset()
	check(not stats.glove, "reset drops the glove")


func test_skate_not_cumulative_with_boots() -> void:
	var stats := PlayerStats.new()
	check(stats.apply(PowerUp.Kind.SKATE), "skate applies")
	check_near(stats.speed(), 2.8, "skate alone: +0.6", 0.0001)
	check(not stats.apply(PowerUp.Kind.SKATE), "second skate changes nothing")
	check_near(stats.speed(), 2.8, "second skate: still +0.6", 0.0001)
	stats.apply(PowerUp.Kind.SPEED)
	check_near(stats.speed(), 2.8, "skate + 1 boots (0.3): skate wins", 0.0001)
	stats.apply(PowerUp.Kind.SPEED)
	check_near(stats.speed(), 2.8, "skate + 2 boots (0.6): equal", 0.0001)
	stats.apply(PowerUp.Kind.SPEED)
	check_near(stats.speed(), 3.1, "skate + 3 boots (0.9): boots win", 0.0001)
	stats.reset()
	check(not stats.skate, "reset drops the skate")


func test_boots_then_skate() -> void:
	var stats := PlayerStats.new()
	for i: int in 4:
		stats.apply(PowerUp.Kind.SPEED)
	check(stats.apply(PowerUp.Kind.SKATE), "skate still picked up with max boots")
	check_near(stats.speed(), 3.4, "max boots beat the skate", 0.0001)
