class_name TunnelSystem
extends RefCounted

var _match: Match
var _state: MatchState
var _vents := VentView.new()
var _shown_pair := Tunnels.NO_PAIR


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


## The vents lie on the floor above `above`.
func add_views(world: Node2D, above: Node) -> void:
	_vents.name = "Vents"
	_vents.setup(_state)
	world.add_child(_vents)
	world.move_child(_vents, above.get_index() + 1)


func reset_round() -> void:
	_shown_pair = Tunnels.NO_PAIR
	_vents.reset(_state.has_reef)


func stop() -> void:
	_vents.stop()


func advance(_delta: float) -> void:
	if not _state.has_reef:
		return
	_vents.advance(_state.round_time, _state.sudden_death_at)
	var pair := Tunnels.active_pair(_state.round_time)
	if pair != _shown_pair and _state.round_time < _state.sudden_death_at:
		_shown_pair = pair
		print("[Match] vents open pair=%d" % pair)
