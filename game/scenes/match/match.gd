extends Control
## PLACEHOLDER match, to be replaced by the real one (see "Net API for the match" in
## docs/design-v1.md). Shows the players; the host's "End match" button sends fake
## results through Net.end_match().


@onready var _players: Label = %Players
@onready var _hint: Label = %Hint
@onready var _end_button: Button = %EndButton
@onready var _leave_button: Button = %LeaveButton


func _ready() -> void:
	_end_button.visible = Net.is_host()
	_end_button.pressed.connect(_end_with_fake_results)
	_leave_button.pressed.connect(Net.leave)
	_hint.text = "Host: press End match." if Net.is_host() else "Waiting for the host..."
	Net.players_changed.connect(_refresh)
	_refresh()
	print("[Match] placeholder running with %d players" % Net.players.size())
	var auto_end := float(DevFlags.get_value("auto-end", "0"))
	if Net.is_host() and auto_end > 0.0:
		get_tree().create_timer(auto_end).timeout.connect(_end_with_fake_results)


func _refresh() -> void:
	var names: Array[String] = []
	for peer_id: int in Net.get_player_ids():
		names.append("%s (%s)" % [Net.get_player_name(peer_id),
				Net.COLOR_NAMES[Net.get_color_index(peer_id)]])
	_players.text = "\n".join(names)


func _end_with_fake_results() -> void:
	if not Net.is_host() or not Net.match_running:
		return
	var ids := Net.get_player_ids()
	var scores: Dictionary[int, int] = {}
	for peer_id: int in ids:
		scores[peer_id] = randi_range(0, 2)
	var winner_id: int = ids[0]
	scores[winner_id] = 3
	Net.end_match(scores, winner_id)
