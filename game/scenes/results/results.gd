extends Control
## Results: winner and final scores from Net.last_results, then back to the lobby.

signal navigate_requested(scene_path: String)

@onready var _winner: Label = %Winner
@onready var _rows: VBoxContainer = %Rows
@onready var _back_button: Button = %BackButton


func _ready() -> void:
	_back_button.pressed.connect(_go_back)
	var results := Net.last_results
	var winner_id := int(results.get("winner_id", 0))
	var winner_name := str(results.get("winner_name", ""))
	if winner_id != 0 and not winner_name.is_empty():
		_winner.text = "%s wins!" % winner_name
	else:
		_winner.text = "Draw!"
	var rows: Array = results.get("rows", [])
	for index: int in rows.size():
		var row: Dictionary = rows[index]
		_rows.add_child(_make_row(index + 1, row, int(row.get("peer_id", 0)) == winner_id))
	_back_button.grab_focus()

	print("[Results] winner=%s rows=%d" % [winner_name, rows.size()])
	if DevFlags.has("quit-after-results"):
		get_tree().create_timer(1.0).timeout.connect(get_tree().quit)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_go_back()


func _make_row(rank: int, row: Dictionary, is_winner: bool) -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"RowPanel"
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	panel.add_child(hbox)

	var rank_label := Label.new()
	rank_label.text = "%d." % rank
	rank_label.custom_minimum_size = Vector2(36, 0)
	rank_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(rank_label)
	hbox.add_child(PlayerBadge.create(int(row.get("color", -1))))

	var name_label := Label.new()
	name_label.text = str(row.get("name", "?"))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 30)
	if is_winner:
		name_label.add_theme_color_override("font_color", Color(1, 0.82, 0.25))
	hbox.add_child(name_label)

	var score_label := Label.new()
	score_label.text = str(int(row.get("score", 0)))
	score_label.theme_type_variation = &"TitleLabel"
	score_label.add_theme_font_size_override("font_size", 36)
	score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(score_label)
	return panel


func _go_back() -> void:
	navigate_requested.emit(Main.LOBBY if Net.is_online() else Main.MENU)
