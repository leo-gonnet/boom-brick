extends Control

signal navigate_requested(scene_path: String)

const GOLD := Color(1, 0.82, 0.25)
const STATS_FONT_SIZE := 18
const MEDAL_COLORS: Array[Color] = [Color(1, 0.82, 0.25), Color(0.82, 0.86, 0.9), Color(0.85, 0.55, 0.3)]
const CHIP_BACK := Color(0.06, 0.14, 0.09, 0.85)
const MEDAL_FIRST := 0.5
const MEDAL_STEP := 0.45

@onready var _subtitle: Label = %Subtitle
@onready var _winner: Label = %Winner
@onready var _rows: VBoxContainer = %Rows
@onready var _rivalry: Label = %Rivalry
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
	var record: Dictionary = results.get("record", {})
	var rounds := int(record.get("rounds", 0))
	if rounds > 0:
		var seconds := roundi(float(record.get("duration", 0.0)))
		_subtitle.text = "Match over  ·  %d round%s  ·  %d:%02d" % [rounds, "" if rounds == 1 else "s",
				seconds / 60, seconds % 60]
	var players: Dictionary = record.get("players", {})
	var awards: Array = record.get("awards", [])
	var rows: Array = results.get("rows", [])
	var names := {}
	var medal_boxes := {}
	var score_labels: Array[Control] = []
	var rank := 0
	for index: int in rows.size():
		var row: Dictionary = rows[index]
		if index == 0 or int(row.get("score", 0)) != int(rows[index - 1].get("score", 0)):
			rank = index + 1
		var peer_id := int(row.get("peer_id", 0))
		names[peer_id] = row.get("name", "?")
		var medals := VBoxContainer.new()
		medals.add_theme_constant_override("separation", 4)
		medals.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		medal_boxes[peer_id] = medals
		var panel := make_row(rank, row, peer_id == winner_id, players.get(peer_id, {}), medals)
		_rows.add_child(panel)
		score_labels.append(panel.get_child(0).get_child(-1))
	var shown := 0
	for award: Dictionary in awards:
		var medals: VBoxContainer = medal_boxes.get(int(award.get("peer_id", 0)))
		if medals != null:
			_show_medal(medals, make_medal(award), shown)
			shown += 1
	var medal_columns: Array[Control] = []
	for medals: VBoxContainer in medal_boxes.values():
		medals.visible = medals.get_child_count() > 0
		medal_columns.append(medals)
	_share_width(medal_columns)
	_share_width(score_labels)
	_rivalry.text = _rivalry_text(record.get("rivalry", {}), names)
	_rivalry.visible = not _rivalry.text.is_empty()
	_back_button.grab_focus(true)

	print("[Results] winner=%s rows=%d awards=%d" % [winner_name, rows.size(), shown])
	if DevFlags.has("quit-after-results"):
		get_tree().create_timer(1.0).timeout.connect(get_tree().quit)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_go_back()


static func make_row(rank: int, row: Dictionary, is_winner: bool, stats: Dictionary, medals: Control) -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"RowPanel"
	if is_winner:
		var style := panel.get_theme_stylebox("panel", &"RowPanel").duplicate() as StyleBoxFlat
		if style != null:
			style.border_color = GOLD
			style.set_border_width_all(3)
			panel.add_theme_stylebox_override("panel", style)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	panel.add_child(hbox)

	var rank_label := Label.new()
	rank_label.text = "%d." % rank
	rank_label.custom_minimum_size = Vector2(36, 0)
	rank_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(rank_label)
	var badge := PlayerBadge.create(int(row.get("color", -1)), int(row.get("bot_level", Net.SLOT_NONE)))
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(badge)

	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.alignment = BoxContainer.ALIGNMENT_CENTER
	text_box.add_theme_constant_override("separation", 2)
	hbox.add_child(text_box)
	var name_label := Label.new()
	name_label.text = str(row.get("name", "?"))
	name_label.add_theme_font_size_override("font_size", 28)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if is_winner:
		name_label.add_theme_color_override("font_color", GOLD)
	text_box.add_child(name_label)
	if not stats.is_empty():
		var stats_label := Label.new()
		stats_label.text = _stats_text(stats)
		stats_label.theme_type_variation = &"HintLabel"
		stats_label.add_theme_font_size_override("font_size", STATS_FONT_SIZE)
		text_box.add_child(stats_label)
	hbox.add_child(medals)

	var score_label := Label.new()
	score_label.text = str(int(row.get("score", 0)))
	score_label.theme_type_variation = &"TitleLabel"
	score_label.add_theme_font_size_override("font_size", 36)
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(score_label)
	return panel


static func _share_width(controls: Array[Control]) -> void:
	var width := 0.0
	for control: Control in controls:
		width = maxf(width, control.get_combined_minimum_size().x)
	for control: Control in controls:
		control.custom_minimum_size.x = width


static func _stats_text(stats: Dictionary) -> String:
	var parts := PackedStringArray()
	var kills := int(stats.get("kills", 0))
	parts.append("%d kill%s" % [kills, "" if kills == 1 else "s"])
	parts.append("%d bombs" % int(stats.get("bombs", 0)))
	parts.append("%d bricks" % int(stats.get("bricks", 0)))
	var own := int(stats.get("own_goals", 0))
	if own > 0:
		parts.append("%d self-destruct%s" % [own, "" if own == 1 else "s"])
	return "  ·  ".join(parts)


static func make_medal(award: Dictionary) -> Control:
	var color := MEDAL_COLORS[clampi(int(award.get("medal", 0)), 0, MEDAL_COLORS.size() - 1)]
	var chip := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = CHIP_BACK
	style.border_color = color
	style.set_border_width_all(2)
	style.set_corner_radius_all(16)
	style.content_margin_left = 6.0
	style.content_margin_right = 12.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	chip.add_theme_stylebox_override("panel", style)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	chip.add_child(hbox)
	var medal := Medal.new()
	medal.color = color
	hbox.add_child(medal)
	var title := Label.new()
	title.text = str(award.get("title", ""))
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", color)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(title)
	var detail := Label.new()
	detail.text = str(award.get("text", ""))
	detail.add_theme_font_size_override("font_size", 16)
	detail.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(detail)
	return chip


func _show_medal(box: Control, chip: Control, index: int) -> void:
	chip.modulate.a = 0.0
	box.add_child(chip)
	var tween := chip.create_tween()
	tween.tween_interval(MEDAL_FIRST + MEDAL_STEP * index)
	tween.tween_callback(Audio.play.bind("item_pickup", 0.03))
	tween.tween_callback(func() -> void: chip.pivot_offset = chip.size / 2.0)
	tween.tween_property(chip, "scale", Vector2.ONE * 1.25, 0.0)
	tween.tween_property(chip, "modulate:a", 1.0, 0.15)
	tween.tween_property(chip, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func _rivalry_text(rivalry: Dictionary, names: Dictionary) -> String:
	var killer := int(rivalry.get("killer", 0))
	var victim := int(rivalry.get("victim", 0))
	if not names.has(killer) or not names.has(victim):
		return ""
	return "Rivalry: %s got %s %d times" % [names[killer], names[victim], int(rivalry.get("count", 0))]


func _go_back() -> void:
	navigate_requested.emit(Main.LOBBY if Net.is_online() else Main.MENU)


class Medal:
	extends Control

	const SIZE := 28.0

	var color := Color.WHITE

	func _ready() -> void:
		custom_minimum_size = Vector2(SIZE, SIZE)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		var ribbon := Color(0.75, 0.2, 0.2)
		draw_colored_polygon(PackedVector2Array([Vector2(SIZE * 0.2, 0), Vector2(SIZE * 0.45, 0),
				Vector2(SIZE * 0.6, SIZE * 0.45), Vector2(SIZE * 0.4, SIZE * 0.5)]), ribbon)
		draw_colored_polygon(PackedVector2Array([Vector2(SIZE * 0.55, 0), Vector2(SIZE * 0.8, 0),
				Vector2(SIZE * 0.6, SIZE * 0.5), Vector2(SIZE * 0.4, SIZE * 0.45)]), ribbon.darkened(0.25))
		var centre := Vector2(SIZE / 2.0, SIZE * 0.66)
		var radius := SIZE * 0.32
		draw_circle(centre, radius, color)
		draw_arc(centre, radius, 0.0, TAU, 24, color.darkened(0.45), 2.0, true)
		draw_colored_polygon(Hud.ScorePips.star_points(centre, radius * 0.6), color.darkened(0.3))
