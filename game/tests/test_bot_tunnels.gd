extends "res://tests/test_case.gd"

const ArenaHelper := preload("res://tests/arena_helper.gd")
const BotTests := preload("res://tests/test_bot_brain.gd")

const WEST := Vector2i(2, 5)
const EAST := Vector2i(10, 5)
const OPEN := Tuning.VENT_FIRST + 1.0
const SAFE_BOMB := Vector2i(6, 1)


func _sim(grid: ArenaGrid, start: Vector2i, time := OPEN) -> BotTests.Sim:
	var brain := BotBrain.new()
	brain.set_seed(7)
	brain.reaction_min = 0.0
	brain.reaction_max = 0.0
	brain.mistakes = false
	var sim := BotTests.Sim.new()
	sim.grid = grid
	sim.brain = brain
	sim.position = ArenaGrid.cell_to_world(start)
	sim.reef = true
	sim.time = time
	sim.capacity = 0
	return sim


## Dead ends (1..3, 5) and (9..11, 5) that only the west and east vents link.
func _two_pockets() -> ArenaGrid:
	return ArenaHelper.from_rows([
		"RRRRRRRRRRR", "RRRRRRRRRRR", "RRRRRRRRRRR", "RRRRRRRRRRR", "...RRRRR...",
		"RRRRRRRRRRR", "RRRRRRRRRRR", "RRRRRRRRRRR", "RRRRRRRRRRR"] as Array[String])


## A brain that has just seen this scene, still bound to its helpers.
func _looks(grid: ArenaGrid, at: Vector2i, opens_in: float, armed: bool, bomb := SAFE_BOMB,
		time_left := 4.0) -> BotBrain:
	var brain := BotBrain.new()
	brain.reaction_min = 0.0
	brain.reaction_max = 0.0
	brain.mistakes = false
	var snap := BotBrain.Snapshot.new()
	snap.grid = grid
	snap.position = ArenaGrid.cell_to_world(at)
	snap.bombs_left = 0
	snap.vent_armed = armed
	snap.tunnels = {WEST: Vector2(opens_in, opens_in + 9.0), EAST: Vector2(opens_in, opens_in + 9.0)}
	snap.add_bomb(1, bomb, 1, time_left, 5)
	brain.update(snap, BotTests.DT)
	brain._tunnels.brain = brain
	return brain


func _release(brain: BotBrain) -> void:
	brain._tunnels.brain = null


func test_rides_to_a_power_up_across_the_map() -> void:
	var sim := _sim(_two_pockets(), Vector2i(3, 5))
	sim.power_ups[Vector2i(9, 5)] = PowerUp.Kind.FLAME
	sim.run(4.0)
	check_eq(sim.picked, 1, "picked up on the far side")
	check_eq(sim.rides, 1, "one ride")


func test_stays_when_the_vents_are_closed() -> void:
	var sim := _sim(_two_pockets(), Vector2i(3, 5), 0.0)
	sim.power_ups[Vector2i(9, 5)] = PowerUp.Kind.FLAME
	sim.run(2.0)
	check_eq(sim.rides, 0, "no way across")


func test_rides_away_from_a_blast() -> void:
	for start: Vector2i in [Vector2i(1, 5), Vector2i(3, 5)]:
		var sim := _sim(_two_pockets(), start)
		sim.add_bomb(start, 2.5, 5, 3)
		sim.ignored.append(start)
		sim.run(4.0)
		check(sim.alive, "escapes from %s through the vent" % start)


func test_a_corked_vent_is_no_way_out() -> void:
	for cork: Vector2i in [WEST, EAST]:
		var brain := _looks(_two_pockets(), Vector2i(3, 5), 0.0, true, cork)
		check(not brain._search(true).parents.has(Vector2i(9, 5)), "a bomb on %s shuts the tunnel" % cork)
		_release(brain)


func test_a_vent_is_shut_while_its_cork_burns() -> void:
	var brain := _looks(_two_pockets(), Vector2i(3, 5), 0.0, true, EAST, 0.6)
	var past: Array[Vector2i] = [Vector2i(3, 5), WEST, Vector2i(1, 5)]
	check(brain._path_is_safe(past, true), "walks past while the far end burns")
	check(brain._can_stay(WEST, 0.5), "rides once the flames are out")
	_release(brain)
	var early := _looks(_two_pockets(), Vector2i(3, 5), 0.0, true, EAST, 3.0)
	check(early._path_is_safe(past, true), "walks past long before the blast")
	_release(early)


func test_the_path_names_the_entry() -> void:
	var brain := _looks(_two_pockets(), Vector2i(3, 5), 0.0, true)
	var reach := brain._search(true)
	var path := brain._path_to(reach.parents, Vector2i(9, 5))
	check_eq(path, [Vector2i(3, 5), WEST, EAST, Vector2i(9, 5)] as Array[Vector2i], "in, out, then on")
	check(brain._path_is_safe(path, true), "a safe plan")
	check(brain._path_to(reach.parents, Vector2i(1, 5)).has(EAST), "past an open vent: only there and back")
	check(not brain._path_is_safe([Vector2i(3, 5), WEST, Vector2i(1, 5)] as Array[Vector2i], true), "nor plans to")
	check(brain._search_free().has(EAST), "the free area goes on past the vent")
	_release(brain)


func test_does_not_ride_into_flames() -> void:
	var burning := _looks(_two_pockets(), Vector2i(3, 5), 0.0, true, Vector2i(11, 5), 0.6)
	check(not burning._search(true).parents.has(EAST), "the far end burns on arrival")
	_release(burning)


func test_a_vent_about_to_open_carries_who_rests_on_it() -> void:
	var calm := _looks(_two_pockets(), WEST, 2.0, true)
	check(calm._can_stay(WEST, 0.0), "a ride to a calm place is fine")
	_release(calm)
	var risky := _looks(_two_pockets(), WEST, 2.0, true, Vector2i(11, 5), 2.5)
	check(not risky._can_stay(WEST, 0.0), "carried into a blast")
	check(risky._search(true).parents.has(Vector2i(1, 5)), "but it can still walk off")
	_release(risky)


func test_the_start_on_a_vent() -> void:
	var armed := _looks(_two_pockets(), WEST, 0.0, true)
	check(armed._search(true).parents.has(EAST), "about to be carried")
	check(not armed._search(true).parents.has(Vector2i(1, 5)), "too late to walk on")
	_release(armed)
	var fresh := _looks(_two_pockets(), WEST, 0.0, false)
	check(fresh._can_stay(WEST, 0.0), "just out of the vent: it may stay")
	var reach := fresh._search(true)
	check(reach.parents.has(Vector2i(1, 5)), "or walk off")
	check_eq(fresh._path_to(reach.parents, EAST).slice(-2), [WEST, EAST] as Array[Vector2i], "or step back in")
	_release(fresh)


func test_an_enemy_can_flee_through_a_vent() -> void:
	var grid := _two_pockets()
	var open := _looks(grid, Vector2i(9, 5), 0.0, true, Vector2i(3, 5), 2.0)
	check(open._has_escape_from(Vector2i(1, 5)), "an open vent leads out")
	_release(open)
	var shut := _looks(grid, Vector2i(9, 5), 30.0, true, Vector2i(3, 5), 2.0)
	shut._bombs[Vector2i(3, 5)].flame_range = 3
	shut._danger = BotBrain.danger_map(grid, shut._bombs, {})
	check(not shut._has_escape_from(Vector2i(1, 5)), "trapped while it is shut")
	_release(shut)


func test_its_own_bomb_on_a_vent_corks_the_tunnel() -> void:
	var brain := _looks(_two_pockets(), WEST, 0.0, false)
	brain._snap.bombs_left = 1
	check(not brain._try_drop(BotBrain.Intent.new()), "it would shut the only way out")
	brain._cell = Vector2i(3, 5)
	brain._snap.position = ArenaGrid.cell_to_world(brain._cell)
	brain._snap.flame_range = 3
	check(brain._try_drop(BotBrain.Intent.new()), "beside the vent it can still ride away")
	_release(brain)


func test_does_not_go_back_and_forth() -> void:
	var sim := _sim(ArenaHelper.open_arena(), Vector2i(3, 4))
	sim.run(15.0)
	check(sim.rides <= 1, "no pointless rides (%d)" % sim.rides)
