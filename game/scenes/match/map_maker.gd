class_name MapMaker
extends RefCounted
## Host: makes the next map on a worker thread, so a slow phone never freezes between two rounds.

const NO_TASK := -1

var kind := MapGen.Kind.JUNGLE

var _state: MatchState
var _grid: ArenaGrid
var _task := NO_TASK


func _init(state: MatchState) -> void:
	_state = state


func start() -> void:
	kind = _next_kind()
	# Its own generator, seeded here: the match keeps drawing from _state.rng while the thread works.
	var rng := RandomNumberGenerator.new()
	rng.seed = _state.rng.randi()
	_task = WorkerThreadPool.add_task(_generate.bind(rng))


func take() -> ArenaGrid:
	finish()
	Net.played_kinds.append(kind)
	return _grid


## A task must be waited for, even when nobody plays its map.
func finish() -> void:
	if _task != NO_TASK:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = NO_TASK


## Runs on the worker thread: no node, no shared state.
func _generate(rng: RandomNumberGenerator) -> void:
	_grid = MapGen.generate(kind, rng)


func _next_kind() -> MapGen.Kind:
	var drawn := MapGen.pick_kind(_state.rng, Net.played_kinds, Net.map_kinds)
	var forced := MapGen.NAMES.find(DevFlags.get_value("map").capitalize())
	return forced as MapGen.Kind if forced >= 0 else drawn
