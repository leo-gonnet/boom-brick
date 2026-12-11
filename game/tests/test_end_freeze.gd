extends "res://tests/test_case.gd"


func test_stops_the_arena_until_cleared() -> void:
	var state := MatchState.new()
	state.bomb_layer = Node2D.new()
	var freeze := EndFreeze.new(state)
	freeze.start([], 1.0)
	check(freeze.active, "frozen once the round is decided")
	check(state.bomb_layer.process_mode == Node.PROCESS_MODE_DISABLED, "bombs stop")
	freeze.clear()
	check(not freeze.active, "the next round runs")
	check(state.bomb_layer.process_mode == Node.PROCESS_MODE_INHERIT, "bombs run again")
	state.bomb_layer.free()
