extends Control

signal navigate_requested(scene_path: String)

const CREAM := Color(1, 0.97, 0.88)
const MEDAL_COLORS: Array[Color] = [Color(1, 0.82, 0.25), Color(0.82, 0.86, 0.9), Color(0.85, 0.55, 0.3)]
const WINNER_FONT_SIZE := 52
const WINNER_MIN_FONT_SIZE := 28
const ROW_FIRST := 0.6
const ROW_STEP := 0.15
const ROW_FADE := 0.25
const MEDAL_STEP := 0.45

@onready var _stage: WinnerStage = %Stage
@onready var _winner: Label = %Winner
@onready var _wins: Label = %Wins
@onready var _subtitle: Label = %Subtitle
@onready var _rows: VBoxContainer = %Rows
@onready var _back_button: Button = %BackButton


func _ready() -> void:
	_back_button.pressed.connect(_go_back)
	var results := Net.last_results
	var winner_id := int(results.get("winner_id", 0))
	var winner_name := str(results.get("winner_name", ""))
	var record: Dictionary = results.get("record", {})
	var rows: Array = results.get("rows", [])
	_show_headline(winner_id, winner_name, rows)
	var rounds := int(record.get("rounds", 0))
	if rounds > 0:
		var seconds := roundi(float(record.get("duration", 0.0)))
		_subtitle.text = "Match over  ·  %d round%s  ·  %d:%02d" % [rounds, "" if rounds == 1 else "s",
				seconds / 60, seconds % 60]
	var players: Dictionary = record.get("players", {})
	var names := {}
	var medal_boxes := {}
	var best_score := _best_score(rows)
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
		var panel := make_row(rank, row, peer_id == winner_id, players.get(peer_id, {}), medals, best_score)
		_rows.add_child(panel)
		_fade_in(panel, ROW_FIRST + ROW_STEP * index)
	var first_medal := ROW_FIRST + ROW_STEP * rows.size() + ROW_FADE
	var shown := 0
	for award: Dictionary in record.get("awards", []):
		var medals: VBoxContainer = medal_boxes.get(int(award.get("peer_id", 0)))
		if medals != null:
			_show_medal(medals, make_medal(award, names.get(int(award.get("victim", 0)), "?")), first_medal + MEDAL_STEP * shown)
			shown += 1
	var medal_columns: Array[Control] = []
	for medals: VBoxContainer in medal_boxes.values():
		medals.visible = medals.get_child_count() > 0
		medal_columns.append(medals)
	_share_width(medal_columns)
	_back_button.grab_focus(true)

	print("[Results] winner=%s rows=%d awards=%d" % [winner_name, rows.size(), shown])
	if DevFlags.has("quit-after-results"):
		get_tree().create_timer(1.0).timeout.connect(get_tree().quit)


func _show_headline(winner_id: int, winner_name: String, rows: Array) -> void:
	if winner_id == 0 or winner_name.is_empty():
		_wins.text = "Draw!"
		_winner.hide()
		var leaders: Array[Dictionary] = []
		for row: Dictionary in rows:
			if int(row.get("score", 0)) == _best_score(rows):
				leaders.append(row)
		_stage.show_draw(leaders)
		return
	_winner.text = winner_name
	_winner.add_theme_font_size_override("font_size", fitting_font_size(_winner, WinnerStage.STAGE_SIZE.x))
	for row: Dictionary in rows:
		if int(row.get("peer_id", 0)) == winner_id:
			_stage.show_winner(row)


static func fitting_font_size(label: Label, width: float) -> int:
	var font := label.get_theme_font("font")
	var room := width - label.get_theme_constant("outline_size")
	var font_size := WINNER_FONT_SIZE
	while font_size > WINNER_MIN_FONT_SIZE and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > room:
		font_size -= 2
	return font_size


static func _best_score(rows: Array) -> int:
	var best := 0
	for row: Dictionary in rows:
		best = maxi(best, int(row.get("score", 0)))
	return best


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_go_back()


static func make_row(rank: int, row: Dictionary, is_winner: bool, stats: Dictionary, medals: Control, best_score: int) -> Control:
	var color := int(row.get("color", -1))
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"RowPanel"
	if is_winner:
		var style := panel.get_theme_stylebox("panel", &"RowPanel").duplicate() as StyleBoxFlat
		if style != null:
			style.border_color = Net.PLAYER_COLORS[color] if color >= 0 and color < Net.PLAYER_COLORS.size() else CREAM
			style.set_border_width_all(3)
			panel.add_theme_stylebox_override("panel", style)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	panel.add_child(hbox)

	var rank_label := Label.new()
	rank_label.text = "%d." % rank
	rank_label.custom_minimum_size = Vector2(28, 0)
	rank_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(rank_label)
	var badge := PlayerBadge.create(color, int(row.get("bot_level", Net.SLOT_NONE)))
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
	text_box.add_child(name_label)
	var score_line := HBoxContainer.new()
	score_line.add_theme_constant_override("separation", 10)
	text_box.add_child(score_line)
	var stars := Hud.ScorePips.new()
	stars.set_score(int(row.get("score", 0)), best_score)
	stars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	score_line.add_child(stars)
	if not stats.is_empty():
		var kills := int(stats.get("kills", 0))
		score_line.add_child(_small_label("%d kill%s" % [kills, "" if kills == 1 else "s"], 18))
	hbox.add_child(medals)
	return panel


static func _small_label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"SubtitleLabel"
	label.add_theme_font_size_override("font_size", font_size)
	return label


static func _share_width(controls: Array[Control]) -> void:
	var width := 0.0
	for control: Control in controls:
		width = maxf(width, control.get_combined_minimum_size().x)
	for control: Control in controls:
		control.custom_minimum_size.x = width


static func make_medal(award: Dictionary, victim_name: String = "") -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	var medal := Medal.new()
	medal.color = MEDAL_COLORS[clampi(int(award.get("medal", 0)), 0, MEDAL_COLORS.size() - 1)]
	hbox.add_child(medal)
	var text_box := VBoxContainer.new()
	text_box.add_theme_constant_override("separation", -4)
	hbox.add_child(text_box)
	var title := Label.new()
	title.text = str(award.get("title", ""))
	title.add_theme_font_size_override("font_size", 20)
	text_box.add_child(title)
	text_box.add_child(_small_label(str(award.get("text", "")).format({"victim": victim_name}), 18))
	return hbox


static func _fade_in(control: Control, delay: float) -> void:
	control.modulate.a = 0.0
	control.create_tween().tween_property(control, "modulate:a", 1.0, ROW_FADE).set_delay(delay)


func _show_medal(box: Control, medal: Control, delay: float) -> void:
	medal.modulate.a = 0.0
	box.add_child(medal)
	var tween := medal.create_tween()
	tween.tween_interval(delay)
	tween.tween_callback(Audio.play.bind("item_pickup", 0.03))
	tween.tween_callback(func() -> void: medal.pivot_offset = medal.size / 2.0)
	tween.tween_property(medal, "scale", Vector2.ONE * 1.25, 0.0)
	tween.tween_property(medal, "modulate:a", 1.0, 0.15)
	tween.tween_property(medal, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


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
