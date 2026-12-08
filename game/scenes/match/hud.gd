class_name Hud
extends Control

signal leave_confirmed()
## The system safe-area insets changed (e.g. a 180 degree rotation); the owner must re-run its layout.
signal safe_area_changed()

const COUNTED_STATS: Array[PowerUp.Kind] = [PowerUp.Kind.BOMB, PowerUp.Kind.FLAME, PowerUp.Kind.SPEED]
const GEAR: Array[PowerUp.Kind] = [PowerUp.Kind.GLOVE, PowerUp.Kind.SKATE]
const STAT_ICON_SIZE := 34.0
const GEAR_MISSING := Color(0.45, 0.45, 0.45, 0.35)
const BADGE_SIZE := 44.0
const MAX_PANEL_WIDTH := 240.0
const DEAD_ALPHA := 0.4
const GOLD := Color(1.0, 0.82, 0.25)
const ALERT := Color(1.0, 0.32, 0.25)
const TIMER_FONT_SIZE := 28
const TIMER_PULSE := 0.25
const SAFE_AREA_POLL := 0.5
const SUDDEN_DEATH_TEXT := "SUDDEN DEATH"

var _target_score := 3
var _rows: Dictionary[int, Control] = {}
var _row_stars: Dictionary[int, ScorePips] = {}
var _row_crosses: Dictionary[int, CrossMark] = {}
var _stat_labels: Array[Label] = []
var _gear_icons: Dictionary[PowerUp.Kind, TextureRect] = {}
var _item_icon: TextureRect
var _item_label: Label
var _banner_tween: Tween
var _scoreboard_tween: Tween
var _controls_wanted := false
var _timer_panel := PanelContainer.new()
var _timer_label := Label.new()
var _timer_anchor := Vector2.ZERO
var _timer_top := 0.0
var _timer_alert := false
var _timer_beat := 0.0
var _safe_poll := 0.0
var _announced_insets := Vector4.ZERO

@onready var _players_panel: PanelContainer = %PlayersPanel
@onready var _player_list: BoxContainer = %PlayerList
@onready var _stats_panel: PanelContainer = %StatsPanel
@onready var _round_label: Label = %RoundLabel
@onready var _stats_box: BoxContainer = %StatsBox
@onready var _stats_list: BoxContainer = %StatsList
@onready var _overlay: Control = %Overlay
@onready var _big_label: Label = %BigLabel
@onready var _band: ColorRect = %Band
@onready var _scoreboard: Control = %Scoreboard
@onready var _scoreboard_rows: VBoxContainer = %ScoreboardRows
@onready var _leave_dialog: Control = %LeaveDialog
@onready var _stay_button: Button = %StayButton
@onready var _leave_button: Button = %LeaveButton
@onready var _hint: Label = %Hint
@onready var _pause_button: Button = %PauseButton
@onready var _touch_controls: TouchControls = %TouchControls


func _ready() -> void:
	_stay_button.pressed.connect(close_leave_dialog)
	_leave_button.pressed.connect(leave_confirmed.emit)
	_pause_button.pressed.connect(open_leave_dialog)
	_pause_button.visible = _touch_controls.visible
	_hint.visible = not _touch_controls.visible
	for kind: PowerUp.Kind in COUNTED_STATS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(_make_stat_icon(kind))
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 26)
		row.add_child(label)
		_stats_list.add_child(row)
		_stat_labels.append(label)
	var gear_row := HBoxContainer.new()
	gear_row.add_theme_constant_override("separation", 8)
	for kind: PowerUp.Kind in GEAR:
		var picture := _make_stat_icon(kind)
		picture.modulate = GEAR_MISSING
		gear_row.add_child(picture)
		_gear_icons[kind] = picture
	_stats_list.add_child(gear_row)
	var item_row := HBoxContainer.new()
	item_row.add_theme_constant_override("separation", 8)
	_item_icon = _make_stat_icon(PowerUp.Kind.BLOWGUN)
	item_row.add_child(_item_icon)
	_item_label = Label.new()
	_item_label.add_theme_font_size_override("font_size", 26)
	item_row.add_child(_item_label)
	_stats_list.add_child(item_row)
	_make_timer()
	_big_label.hide()
	_scoreboard.hide()
	_leave_dialog.hide()
	_update_controls()


func _process(delta: float) -> void:
	_safe_poll += delta
	if _safe_poll < SAFE_AREA_POLL:
		return
	_safe_poll = 0.0
	var fresh := ScreenSafe.read_fresh(self)
	if fresh != _announced_insets:
		_announced_insets = fresh
		_touch_controls.refresh_layout()
		safe_area_changed.emit()


func place(arena_rect: Rect2, side_mode: bool, safe: Rect2, margin: float) -> void:
	_player_list.vertical = side_mode
	_stats_box.vertical = side_mode
	_stats_list.vertical = side_mode
	var corner := ScreenSafe.CORNER
	if side_mode:
		var left_gutter := arena_rect.position.x - safe.position.x
		var right_gutter := safe.end.x - arena_rect.end.x
		var left_width := clampf(left_gutter - 2.0 * margin, 0.0, MAX_PANEL_WIDTH)
		var right_width := clampf(right_gutter - 2.0 * margin, 0.0, MAX_PANEL_WIDTH)
		_players_panel.size = Vector2(left_width, 0.0)
		_stats_panel.size = Vector2(right_width, 0.0)
		var left_x := safe.position.x + (left_gutter - _players_panel.size.x) / 2.0
		var right_x := arena_rect.end.x + (right_gutter - _stats_panel.size.x) / 2.0
		_players_panel.position = Vector2(left_x, safe.position.y + corner).round()
		_stats_panel.position = Vector2(right_x, safe.position.y + corner).round()
	else:
		var left := maxf(arena_rect.position.x, safe.position.x + corner)
		var width := minf(arena_rect.end.x, safe.end.x - corner) - left
		_players_panel.size = Vector2(width, 0.0)
		_stats_panel.size = Vector2(width, 0.0)
		_players_panel.position = Vector2(left, safe.position.y + margin).round()
		_stats_panel.position = Vector2(left, safe.end.y - margin - _stats_panel.size.y).round()
	_overlay.position = arena_rect.position
	_overlay.size = arena_rect.size
	var strip := arena_rect.size.y / (ArenaGrid.HEIGHT - 1) / 2.0
	_timer_anchor = Vector2(arena_rect.get_center().x, arena_rect.position.y + strip / 2.0)
	_timer_top = safe.position.y + margin / 2.0
	_place_timer()


func set_players(ids: Array[int], local_id: int, target_score: int) -> void:
	_target_score = target_score
	for child: Node in _player_list.get_children():
		child.queue_free()
	_rows.clear()
	_row_stars.clear()
	_row_crosses.clear()
	for peer_id: int in ids:
		var row := _make_player_row(peer_id, peer_id == local_id, _row_stars, _row_crosses)
		_rows[peer_id] = row
		_player_list.add_child(row)


func remove_player(peer_id: int) -> void:
	if _rows.has(peer_id):
		_rows[peer_id].queue_free()
		_rows.erase(peer_id)
		_row_stars.erase(peer_id)
		_row_crosses.erase(peer_id)


func set_alive(peer_id: int, alive: bool) -> void:
	if not _rows.has(peer_id):
		return
	_rows[peer_id].modulate.a = 1.0 if alive else DEAD_ALPHA
	_row_crosses[peer_id].visible = not alive


func set_scores(scores: Dictionary) -> void:
	for peer_id: int in _row_stars:
		_row_stars[peer_id].set_score(int(scores.get(peer_id, 0)), _target_score)


func set_round(round_number: int, map_name: String) -> void:
	_round_label.text = "Round %d\n%s" % [round_number, map_name]


func set_local_stats(stats: PlayerStats) -> void:
	_stat_labels[0].text = "x%d" % stats.bomb_capacity
	_stat_labels[1].text = "x%d" % stats.flame_range
	_stat_labels[2].text = "x%d" % (stats.speed_bonuses + 1)
	_gear_icons[PowerUp.Kind.GLOVE].modulate = Color.WHITE if stats.glove else GEAR_MISSING
	_gear_icons[PowerUp.Kind.SKATE].modulate = Color.WHITE if stats.skate else GEAR_MISSING
	var icon: Texture2D = PowerUpItem.icon(stats.item) if stats.has_item() else null
	# An empty slot keeps its place, so the panel does not jump.
	_item_icon.modulate.a = 1.0 if icon != null else 0.0
	if icon != null:
		_item_icon.texture = icon
	_item_label.text = "x%d" % stats.item_uses if icon != null else ""
	_touch_controls.set_item(icon, stats.item_uses)


func set_timer(seconds_left: float) -> void:
	var text := SUDDEN_DEATH_TEXT
	if seconds_left > 0.0:
		var whole := ceili(seconds_left)
		text = "%d:%02d" % [whole / 60, whole % 60]
	if text != _timer_label.text:
		_timer_label.text = text
		_place_timer()
	var alert := seconds_left <= Tuning.TIMER_ALERT
	if alert != _timer_alert:
		_timer_alert = alert
		_timer_label.add_theme_color_override("font_color", ALERT if alert else GOLD)
	var beat := 0.0
	if alert and seconds_left > 0.0:
		beat = clampf((seconds_left - floorf(seconds_left) - 0.6) / 0.4, 0.0, 1.0)
	if beat != _timer_beat:
		_timer_beat = beat
		_timer_label.pivot_offset = _timer_label.size / 2.0
		_timer_label.scale = Vector2.ONE * (1.0 + TIMER_PULSE * beat * beat)


func show_hurry_up() -> void:
	show_big_text("HURRY UP!", 110, 0.6, true)
	_big_label.add_theme_color_override("font_color", ALERT)


func show_big_text(text: String, font_size: int = 120, hold: float = 0.0, banded: bool = false) -> void:
	if _banner_tween != null:
		_banner_tween.kill()
	_band.visible = banded and not text.is_empty()
	if text.is_empty():
		_big_label.hide()
		return
	_big_label.text = text
	_big_label.add_theme_font_size_override("font_size", font_size)
	_big_label.remove_theme_color_override("font_color")
	_big_label.show()
	_big_label.modulate.a = 1.0
	_big_label.pivot_offset = _big_label.size / 2.0
	_big_label.scale = Vector2.ONE * 1.8
	_banner_tween = create_tween()
	_banner_tween.tween_property(_big_label, "scale", Vector2.ONE, 0.35) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if hold > 0.0:
		_banner_tween.tween_interval(hold)
		_banner_tween.tween_property(_big_label, "modulate:a", 0.0, 0.25)
		_banner_tween.tween_callback(_big_label.hide)
		_banner_tween.tween_callback(_band.hide)


func show_scoreboard(ids: Array[int], scores: Dictionary) -> void:
	for child: Node in _scoreboard_rows.get_children():
		child.queue_free()
	var stars: Dictionary[int, ScorePips] = {}
	var crosses: Dictionary[int, CrossMark] = {}
	for peer_id: int in ids:
		_scoreboard_rows.add_child(_make_player_row(peer_id, false, stars, crosses))
	for peer_id: int in stars:
		stars[peer_id].set_score(int(scores.get(peer_id, 0)), _target_score)
	_big_label.hide()
	_band.hide()
	_scoreboard.show()
	_scoreboard.pivot_offset = _scoreboard.size / 2.0
	_scoreboard.scale = Vector2.ONE * 0.6
	if _scoreboard_tween != null:
		_scoreboard_tween.kill()
	_scoreboard_tween = create_tween()
	_scoreboard_tween.tween_property(_scoreboard, "scale", Vector2.ONE, 0.3) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func hide_overlays() -> void:
	show_big_text("")
	_scoreboard.hide()


func is_leave_dialog_open() -> bool:
	return _leave_dialog.visible


func open_leave_dialog() -> void:
	_leave_dialog.show()
	_stay_button.grab_focus()
	_update_controls()


func close_leave_dialog() -> void:
	_leave_dialog.hide()
	_update_controls()


func set_controls_active(active: bool) -> void:
	_controls_wanted = active
	_update_controls()


func _update_controls() -> void:
	_touch_controls.active = _controls_wanted and not _leave_dialog.visible


func _make_player_row(peer_id: int, is_local: bool, stars_out: Dictionary[int, ScorePips],
		crosses_out: Dictionary[int, CrossMark]) -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _row_style())
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	row.add_child(hbox)

	var badge := PlayerBadge.create(Net.get_color_index(peer_id))
	badge.custom_minimum_size = Vector2(BADGE_SIZE, BADGE_SIZE)
	var cross := CrossMark.new()
	cross.hide()
	badge.add_child(cross)
	crosses_out[peer_id] = cross
	hbox.add_child(badge)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(vbox)
	var name_label := Label.new()
	name_label.text = Net.get_player_name(peer_id)
	name_label.add_theme_font_size_override("font_size", 22)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if is_local:
		name_label.add_theme_color_override("font_color", GOLD)
	vbox.add_child(name_label)
	var stars := ScorePips.new()
	stars.set_score(0, _target_score)
	vbox.add_child(stars)
	stars_out[peer_id] = stars
	return row


func _make_timer() -> void:
	var style := (_players_panel.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
	style.content_margin_top = 2.0
	style.content_margin_bottom = 4.0
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.set_corner_radius_all(14)
	_timer_panel.add_theme_stylebox_override("panel", style)
	_timer_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer_label.theme_type_variation = &"TitleLabel"
	_timer_label.add_theme_font_size_override("font_size", TIMER_FONT_SIZE)
	_timer_label.add_theme_constant_override("outline_size", 8)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_panel.add_child(_timer_label)
	add_child(_timer_panel)
	move_child(_timer_panel, _overlay.get_index())
	var font := _timer_label.get_theme_font("font")
	_timer_label.custom_minimum_size.x = font.get_string_size("0:00", HORIZONTAL_ALIGNMENT_LEFT, -1,
			TIMER_FONT_SIZE).x + 6.0


func _place_timer() -> void:
	_timer_panel.reset_size()
	var size := _timer_panel.get_combined_minimum_size()
	_timer_panel.size = size
	_timer_panel.position = Vector2(_timer_anchor.x - size.x / 2.0,
			maxf(_timer_anchor.y - size.y / 2.0, _timer_top)).round()


static func _make_stat_icon(kind: PowerUp.Kind) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = PowerUpItem.icon(kind)
	picture.custom_minimum_size = Vector2(STAT_ICON_SIZE, STAT_ICON_SIZE)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return picture


static func _row_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.16, 0.33, 0.21)
	style.set_corner_radius_all(12)
	style.content_margin_left = 6.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


class ScorePips:
	extends Control

	const STAR_SIZE := 18.0
	const GAP := 3.0

	var _score := 0
	var _target := 3

	func set_score(score: int, target: int) -> void:
		_score = score
		_target = maxi(maxi(target, 1), score)
		custom_minimum_size = Vector2(_target * (STAR_SIZE + GAP), STAR_SIZE)
		queue_redraw()

	func _draw() -> void:
		for index: int in _target:
			var centre := Vector2(index * (STAR_SIZE + GAP) + STAR_SIZE / 2.0, STAR_SIZE / 2.0)
			var points := _star_points(centre, STAR_SIZE / 2.0)
			if index < _score:
				draw_colored_polygon(points, Hud.GOLD)
			else:
				draw_colored_polygon(points, Color(1, 1, 1, 0.14))
			points.append(points[0])
			var edge := Color(0.35, 0.15, 0.02) if index < _score else Color(1, 1, 1, 0.35)
			draw_polyline(points, edge, 1.5, true)

	static func _star_points(centre: Vector2, radius: float) -> PackedVector2Array:
		var points := PackedVector2Array()
		for index: int in 10:
			var reach := radius if index % 2 == 0 else radius * 0.45
			var angle := -PI / 2.0 + index * PI / 5.0
			points.append(centre + Vector2.from_angle(angle) * reach)
		return points


class CrossMark:
	extends Control

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var inset := size * 0.18
		var colour := Color(0.85, 0.1, 0.08)
		draw_line(inset, size - inset, colour, 5.0, true)
		draw_line(Vector2(size.x - inset.x, inset.y), Vector2(inset.x, size.y - inset.y), colour, 5.0, true)
