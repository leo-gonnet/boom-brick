extends Control
## Lobby: the 4 player slots, Start (host only) and Leave.
## Everyone comes back here after a match (Results -> Back to lobby).
## A slot shows a human, a bot or "none". The host clicks (or taps, or selects and
## confirms) a slot without a human to cycle it: Easy, Normal, Hard, none.

## Net's script, to call its static functions without going through the autoload instance.
const NetScript := preload("res://autoload/net.gd")
const LEVEL_COLORS := {
	BotBrain.Level.EASY: Color(0.45, 0.85, 0.45),
	BotBrain.Level.NORMAL: Color(0.95, 0.8, 0.3),
	BotBrain.Level.HARD: Color(0.95, 0.4, 0.35),
}

## Dev flag --auto-start fires once per run, not again after the match.
static var _auto_started: bool = false

## Slot whose row gets the focus back after a refresh (-1 = none).
var _focus_slot := -1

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
		var row := _make_row(color_index, int(by_color.get(color_index, 0)))
		_player_list.add_child(row)
		if color_index == _focus_slot and row.focus_mode != Control.FOCUS_NONE:
			row.grab_focus.call_deferred()
	_focus_slot = -1

	_start_button.disabled = not Net.can_start_match()
	var humans := Net.human_count()
	var bots := Net.players.size() - humans
	var count_text := "%d %s + %d %s" % [humans, "player" if humans == 1 else "players",
			bots, "bot" if bots == 1 else "bots"]
	if Net.is_host():
		_hint.text = "%s. Tap a bot or free slot to change its difficulty." % count_text
	else:
		_hint.text = count_text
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

	var badge := PlayerBadge.create(color_index if peer_id != 0 else -1)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(badge)
	if peer_id == 0:
		name_label.text = "No bot (free slot)"
		name_label.modulate = Color(1, 1, 1, 0.45)
		tag_label.text = "Tap to add a bot" if Net.can_cycle_bot_slot(color_index) else ""
	else:
		name_label.text = Net.get_player_name(peer_id)
		name_label.add_theme_font_size_override("font_size", 30)
		var tags: Array[String] = []
		if Net.is_bot(peer_id):
			var level := Net.get_bot_level(peer_id)
			tags.append("Bot · %s" % NetScript.level_name(level))
			tag_label.add_theme_color_override("font_color", LEVEL_COLORS[level])
		if peer_id == Net.HOST_ID:
			tags.append("Host")
		if peer_id == Net.my_id():
			tags.append("You")
		tag_label.text = " · ".join(tags)
	hbox.add_child(name_label)
	hbox.add_child(tag_label)
	if Net.can_cycle_bot_slot(color_index):
		_make_clickable(row, color_index)
	return row


## Host: the row of a slot without a human cycles its bot on click, tap or ui_accept.
func _make_clickable(row: PanelContainer, slot: int) -> void:
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.focus_mode = Control.FOCUS_ALL
	row.tooltip_text = "Change bot: Easy, Normal, Hard, none"
	row.mouse_entered.connect(func() -> void: row.modulate = Color(1.15, 1.15, 1.15))
	row.mouse_exited.connect(func() -> void: row.modulate = Color.WHITE)
	row.focus_entered.connect(func() -> void: row.modulate = Color(1.15, 1.15, 1.15))
	row.focus_exited.connect(func() -> void: row.modulate = Color.WHITE)
	row.gui_input.connect(func(event: InputEvent) -> void:
		var mouse := event as InputEventMouseButton
		var clicked := mouse != null and mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT
		if clicked or event.is_action_pressed("ui_accept"):
			row.accept_event()
			_cycle_slot.call_deferred(slot))


func _cycle_slot(slot: int) -> void:
	_focus_slot = slot if get_viewport().gui_get_focus_owner() != null else -1
	Net.cycle_bot_slot(slot)


func _try_auto_start() -> void:
	var wanted := int(DevFlags.get_value("auto-start", "0"))
	if _auto_started or wanted <= 0:
		return
	if Net.human_count() >= wanted and Net.can_start_match():
		_auto_started = true
		print("[Lobby] auto-start with %d humans, %d bots" % [Net.human_count(),
				Net.players.size() - Net.human_count()])
		Net.start_match.call_deferred()


static func _local_address() -> String:
	for address: String in IP.get_local_addresses():
		if address.begins_with("192.168.") or address.begins_with("10.") \
				or address.begins_with("172."):
			return address
	return "127.0.0.1"
