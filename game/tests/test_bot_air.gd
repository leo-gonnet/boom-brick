extends "res://tests/test_case.gd"

const ArenaHelper := preload("res://tests/arena_helper.gd")
const BotTests := preload("res://tests/test_bot_brain.gd")

const WEST := Vector2i(2, 5)
const EAST := Vector2i(10, 5)
const NORTH := Vector2i(6, 2)
const ENEMY := 2


func _reef_sim(start: Vector2i, air: float, time: float, level := BotBrain.Level.NORMAL) -> BotTests.Sim:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	var brain := BotBrain.new(level)
	brain.set_seed(7)
	brain.reaction_min = 0.0
	brain.reaction_max = 0.0
	brain.mistakes = false
	var sim := BotTests.Sim.new()
	sim.grid = grid
	sim.brain = brain
	sim.position = ArenaGrid.cell_to_world(start)
	sim.reef = true
	sim.air = air
	sim.time = time
	sim.capacity = 0
	return sim


## Runs until the bot stands on `vent` and refills; false if it never does in `seconds`.
func _breathes_at(sim: BotTests.Sim, vent: Vector2i, seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < seconds and sim.alive:
		var air := sim.air
		sim.step(BotTests.DT)
		elapsed += BotTests.DT
		if ArenaGrid.world_to_cell(sim.position) == vent and sim.air > air:
			return true
	return false


func test_goes_to_a_vent_when_low() -> void:
	for level: BotBrain.Level in [BotBrain.Level.EASY, BotBrain.Level.NORMAL, BotBrain.Level.HARD]:
		var sim := _reef_sim(Vector2i(5, 5), 3.0, 1.0, level)
		check(_breathes_at(sim, WEST, 4.0), "level %d swims to the near open vent" % level)
		check(not sim.drowned, "level %d never drowns" % level)


func test_stays_out_for_air_while_it_lasts() -> void:
	var sim := _reef_sim(Vector2i(6, 5), Tuning.AIR_MAX, 1.0)
	sim.run(0.5)
	check(sim.brain.goal() != BotBrain.Goal.AIR, "a full breath is no reason to swim")


func test_prefers_a_vent_that_stays_open() -> void:
	var sim := _reef_sim(Vector2i(3, 4), 6.0, Tuning.VENT_INTERVAL - 0.8)
	check(_breathes_at(sim, NORTH, 5.0), "swims to the starting vent, not the one about to stop")
	check(not sim.drowned, "and breathes in time")


func test_never_counts_on_a_vent_it_cannot_outlast() -> void:
	var sim := _reef_sim(NORTH, 3.0, 1.0)
	sim.run(1.0)
	check(ArenaGrid.world_to_cell(sim.position) != NORTH, "leaves a vent that opens too late")
	check(_breathes_at(sim, WEST, 4.0), "and breathes at an open one")


func test_ignores_a_blocked_vent() -> void:
	var sim := _reef_sim(Vector2i(6, 5), 4.0, 1.0)
	sim.add_bomb(WEST, Tuning.BOMB_FUSE, ENEMY, 1)
	check(_breathes_at(sim, EAST, 4.0), "a bomb on the west vent sends it east")
	check(not sim.drowned, "in time")


func test_waits_out_a_bomb_on_the_way_to_air() -> void:
	var sim := _reef_sim(Vector2i(7, 9), 8.0, 1.0)
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			if not (y == 5 and x >= 6 or x == 7 and y >= 5):
				sim.grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	sim.add_bomb(EAST + 2 * Vector2i.LEFT, Tuning.BOMB_FUSE, ENEMY, 1)
	sim.run(2.0)
	check(ArenaGrid.world_to_cell(sim.position).y <= 6, "waits by the blast, not back where it started")
	check(_breathes_at(sim, EAST, Tuning.AIR_MAX), "and breathes once the bomb is gone")
	check(not sim.drowned, "in time")


func test_never_waits_on_a_vent_in_a_blast() -> void:
	var sim := _reef_sim(WEST, 2.0, 1.0)
	sim.add_bomb(WEST + Vector2i(2, 0), 1.0, ENEMY, 2)
	sim.run(1.6)
	check(sim.alive, "flees the blast even short of air")
	check(_breathes_at(sim, WEST, 3.0), "and comes back to breathe once it is over")
	check(sim.alive, "without drowning")


func test_leaves_the_vent_once_full() -> void:
	var sim := _reef_sim(WEST, 3.0, 1.0)
	sim.capacity = 1
	var elapsed := 0.0
	while elapsed < Tuning.AIR_REFILL_TIME + 0.2 and sim.air < Tuning.AIR_MAX - 0.3:
		sim.step(BotTests.DT)
		elapsed += BotTests.DT
	check(sim.air >= Tuning.AIR_MAX - 0.3, "refilled")
	sim.run(1.5)
	check(sim.brain.goal() != BotBrain.Goal.AIR, "back to playing")


func test_digs_to_a_vent_when_boxed_in() -> void:
	var sim := _reef_sim(Vector2i(1, 1), Tuning.AIR_MAX, 1.0)
	sim.capacity = 1
	for brick: Vector2i in [Vector2i(1, 3), Vector2i(2, 2), Vector2i(3, 1)]:
		sim.grid.set_cell(brick, ArenaGrid.Cell.BRICK)
	check(_breathes_at(sim, WEST, Tuning.AIR_MAX), "bombs its way out and breathes")
	check(not sim.drowned, "in time")


func test_digs_out_of_a_reef_start_in_one_breath() -> void:
	var sim := _reef_sim(Vector2i(11, 1), Tuning.AIR_MAX, 0.0)
	sim.capacity = 1
	sim.grid = ArenaHelper.from_rows([
		"...bb.#b...",
		".b##...#.b.",
		"bb#b#.b#b#b",
		"#.#b#.##b.b",
		"...........",
		"#.###.#b#.b",
		"bb#bb.bbb#b",
		".b##...#bb.",
		"...bb.b#...",
	])
	check(_breathes_at(sim, EAST, Tuning.AIR_MAX + Tuning.GASP_TIME), "two bricks from the vent: bombs its way to it")


func test_never_bombs_a_vent() -> void:
	var sim := _reef_sim(WEST, Tuning.AIR_MAX, 1.0)
	sim.capacity = 1
	sim.grid.set_cell(WEST + Vector2i.RIGHT, ArenaGrid.Cell.BRICK)
	sim.grid.set_cell(WEST + Vector2i.UP, ArenaGrid.Cell.BRICK)
	sim.run(1.0)
	check(not sim.bombs.has(WEST), "no bomb on the vent")


func test_bombs_on_when_its_air_lasts_until_sudden_death() -> void:
	var sim := _reef_sim(Vector2i(6, 5), Tuning.AIR_MAX, 57.0)
	sim.sudden_death_at = 60.0
	sim.capacity = 1
	sim.grid.set_cell(Vector2i(7, 5), ArenaGrid.Cell.BRICK)
	sim.run(1.0)
	check_eq(sim.own_bombs(), 1, "no vent opens again, but sudden death fills its air: it bombs the brick")


func test_plays_on_with_air_to_spare_while_no_vent_shows() -> void:
	var sim := _reef_sim(Vector2i(6, 7), Tuning.AIR_MAX - 1.0, Tuning.VENT_INTERVAL - 3.5, BotBrain.Level.EASY)
	sim.capacity = 1
	sim.grid.set_cell(Vector2i(7, 7), ArenaGrid.Cell.BRICK)
	sim.run(1.0)
	check_eq(sim.own_bombs(), 1, "the open pair stops too soon and the next one is not showing: it bombs the brick")
