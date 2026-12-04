extends Control
## Lobby: the players in the session, Start (host only) and Leave.
## Everyone comes back here after a match (Results -> Back to lobby).

## Dev flag --auto-start fires once per run, not again after the match.
static var _auto_started: bool = false

@onready var _subtitle: Label = %Subtitle
@onready var _player_list: VBoxContainer = %PlayerList
@onready var _hint: Label = %Hint
@onready var _leave_button: Button = %LeaveButton
@onready var _start_button: Button = %StartButton


func _ready() -> void:
	_leave_button.pressed.connect(Net.leave)
	_start_button.pressed.connect(Net.start_match)
	_start_button.visible = Net.is_host()
	Net.players_changed.connect(_refresh)
	if Net.is_host():
		_subtitle.text = "Your address: %s" % _local_address()
		_start_button.grab_focus()
	else:
		_subtitle.text = "Waiting for the host to start the match"
		_leave_button.grab_focus()
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Net.leave()


func _refresh() -> void:
	for child: Node in _player_list.get_children():
		child.queue_free()
	var by_color: Dictionary[int, int] = {}
	for peer_id: int in Net.get_player_ids():
		by_color[Net.get_color_index(peer_id)] = peer_id
	for color_index: int in Net.MAX_PLAYERS:
		_player_list.add_child(_make_row(color_index, int(by_color.get(color_index, 0))))

	_start_button.disabled = not Net.can_start_match()
	var count := Net.players.size()
	if Net.is_host():
		_hint.text = "%d / %d players. Start when everyone is in!" % [count, Net.MAX_PLAYERS]
	else:
		_hint.text = "%d / %d players" % [count, Net.MAX_PLAYERS]
	_try_auto_start()


func _make_row(color_index: int, peer_id: int) -> Control:
	var row := PanelContainer.new()
	row.theme_type_variation = &"RowPanel"
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	row.add_child(hbox)

	var name_label := Label.new()
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var tag_label := Label.new()
	tag_label.theme_type_variation = &"SubtitleLabel"
	tag_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	if peer_id == 0:
		hbox.add_child(PlayerBadge.create(-1))
		name_label.text = "Waiting for a player..."
		name_label.modulate = Color(1, 1, 1, 0.45)
	else:
		hbox.add_child(PlayerBadge.create(color_index))
		name_label.text = Net.get_player_name(peer_id)
		name_label.add_theme_font_size_override("font_size", 30)
		var tags: Array[String] = []
		if peer_id == Net.HOST_ID:
			tags.append("Host")
		if peer_id == Net.my_id():
			tags.append("You")
		tag_label.text = " · ".join(tags)
	hbox.add_child(name_label)
	hbox.add_child(tag_label)
	return row


func _try_auto_start() -> void:
	var wanted := int(DevFlags.get_value("auto-start", "0"))
	if _auto_started or wanted <= 0:
		return
	if Net.players.size() >= wanted and Net.can_start_match():
		_auto_started = true
		print("[Lobby] auto-start with %d players" % Net.players.size())
		Net.start_match.call_deferred()


static func _local_address() -> String:
	for address: String in IP.get_local_addresses():
		if address.begins_with("192.168.") or address.begins_with("10.") \
				or address.begins_with("172."):
			return address
	return "127.0.0.1"
