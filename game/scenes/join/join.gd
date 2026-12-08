extends Control

signal navigate_requested(scene_path: String)

const BLOCKED_COLOR := Color(1.0, 0.62, 0.35)

var _joining: bool = false

@onready var _game_list: VBoxContainer = %GameList
@onready var _ip_edit: LineEdit = %IpEdit
@onready var _connect_button: Button = %ConnectButton
@onready var _status: Label = %Status
@onready var _back_button: Button = %BackButton


func _ready() -> void:
	_connect_button.pressed.connect(_on_connect_pressed)
	_ip_edit.text_submitted.connect(func(_text: String) -> void: _on_connect_pressed())
	_ip_edit.text_changed.connect(func(_text: String) -> void: _update_buttons())
	_back_button.pressed.connect(_go_back)
	resized.connect(ScreenSafe.place_in_corner.bind(_back_button, false, false))
	ScreenSafe.place_in_corner.call_deferred(_back_button, false, false)
	LanDiscovery.games_changed.connect(_refresh_games)
	LanDiscovery.start_searching()
	_refresh_games()
	_back_button.grab_focus(true)


func _exit_tree() -> void:
	LanDiscovery.stop_searching()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_go_back()


func _refresh_games() -> void:
	for child: Node in _game_list.get_children():
		child.queue_free()
	var games := LanDiscovery.get_games()
	if games.is_empty():
		var searching := Label.new()
		searching.text = "Searching for games..."
		searching.theme_type_variation = &"SubtitleLabel"
		searching.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		searching.size_flags_vertical = Control.SIZE_EXPAND_FILL
		searching.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_game_list.add_child(searching)
		return
	for game: Dictionary in games:
		_game_list.add_child(_make_game_button(game))
	_try_auto_join(games)


func _make_game_button(game: Dictionary) -> Button:
	var button := Button.new()
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.theme_type_variation = &"SecondaryButton"
	var players := int(game["players"])
	var max_players := int(game["max_players"])
	var text := "%s   %d/%d" % [str(game["name"]), players, max_players]
	var blocked_reason := _blocked_reason(game)
	if not blocked_reason.is_empty():
		text += "\nCan't join: %s" % blocked_reason
		button.add_theme_color_override("font_disabled_color", BLOCKED_COLOR)
	elif bool(game["in_match"]):
		text += "\nMatch running: you play from the next round"
	button.text = text
	button.disabled = _joining or not blocked_reason.is_empty()
	button.pressed.connect(_join.bind(str(game["ip"])))
	return button


func _blocked_reason(game: Dictionary) -> String:
	if str(game["version"]) != Net.game_version:
		return "different version (host %s, you %s)" % [str(game["version"]), Net.game_version]
	# During a match the count includes dropped seats, whose phones may come back: the host decides.
	if not bool(game["in_match"]) and int(game["players"]) >= int(game["max_players"]):
		return "the game is full"
	return ""


func _try_auto_join(games: Array[Dictionary]) -> void:
	if _joining or not DevFlags.has("auto-discover"):
		return
	for game: Dictionary in games:
		if _blocked_reason(game).is_empty():
			print("[Join] discovered '%s' at %s" % [str(game["name"]), str(game["ip"])])
			_join(str(game["ip"]))
			return


func _on_connect_pressed() -> void:
	var address := _ip_edit.text.strip_edges()
	if address.is_empty() or _joining:
		return
	_join(address)


func _join(address: String) -> void:
	var error := Net.join_game(address, Settings.player_name)
	if error != OK:
		_status.text = "Invalid address: %s" % address
		Audio.play("ui_error", 0.0)
		return
	_joining = true
	_status.text = "Connecting to %s..." % address
	_update_buttons()


func _update_buttons() -> void:
	_connect_button.disabled = _joining or _ip_edit.text.strip_edges().is_empty()
	_ip_edit.editable = not _joining
	for child: Node in _game_list.get_children():
		if child is Button:
			(child as Button).disabled = _joining or (child as Button).disabled


func _go_back() -> void:
	if Net.is_connecting():
		Net.leave()
		return
	navigate_requested.emit(Main.MENU)
