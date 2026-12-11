class_name EndFreeze
extends RefCounted
## Once a round is decided, the arena stays frozen until the next round while the survivors cheer.

var active := false

var _state: MatchState


func _init(state: MatchState) -> void:
	_state = state


func start(dancers: Array[Player], cheer_seconds: float) -> void:
	active = true
	_set_layers_running(false)
	for dancer: Player in dancers:
		dancer.cheer(cheer_seconds)


func clear() -> void:
	active = false
	_set_layers_running(true)


func _set_layers_running(running: bool) -> void:
	for layer: Node2D in [_state.power_up_layer, _state.mine_layer, _state.bomb_layer, _state.flame_layer,
			_state.dart_layer, _state.pineapple_layer]:
		if layer != null:
			layer.process_mode = Node.PROCESS_MODE_INHERIT if running else Node.PROCESS_MODE_DISABLED
