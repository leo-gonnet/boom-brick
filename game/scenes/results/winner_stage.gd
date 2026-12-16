class_name WinnerStage
extends Control

const STAGE_SIZE := Vector2(320, 250)
const MONKEY_SIZE := 200.0
const FEET_MARGIN := 14.0
const RAYS := 12
const GLOW_RADIUS := 122.0
const POP_TIME := 0.45
const HOP_HEIGHT := 22.0
const HOP_TIME := 0.18
const HOPS := 3
const CONFETTI_COUNT := 70

var _glow := Color.TRANSPARENT


func _init() -> void:
	custom_minimum_size = STAGE_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_winner(row: Dictionary) -> void:
	_glow = Net.PLAYER_COLORS[clampi(int(row.get("color", 0)), 0, Net.PLAYER_COLORS.size() - 1)]
	_add_monkeys([row])
	_add_confetti()
	queue_redraw()


func show_draw(leaders: Array[Dictionary]) -> void:
	_glow = Color(0.8, 0.9, 0.8)
	_add_monkeys(leaders)
	queue_redraw()


func _draw() -> void:
	var centre := STAGE_SIZE / 2.0
	draw_circle(centre, GLOW_RADIUS, Color(_glow, 0.22), true, -1.0, true)
	for index: int in RAYS:
		var angle := TAU * index / RAYS
		var half := TAU / RAYS / 4.0
		draw_colored_polygon(PackedVector2Array([centre, centre + Vector2.from_angle(angle - half) * GLOW_RADIUS,
				centre + Vector2.from_angle(angle + half) * GLOW_RADIUS]), Color(_glow, 0.22))


func _add_monkeys(rows: Array[Dictionary]) -> void:
	var slot := STAGE_SIZE.x / maxi(rows.size(), 1)
	var side := minf(MONKEY_SIZE, slot)
	for index: int in rows.size():
		var monkey := TextureRect.new()
		monkey.texture = _portrait(int(rows[index].get("color", -1)), int(rows[index].get("bot_level", Net.SLOT_NONE)))
		monkey.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		monkey.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		monkey.mouse_filter = Control.MOUSE_FILTER_IGNORE
		monkey.size = Vector2(side, side)
		monkey.position = Vector2(slot * (index + 0.5) - side / 2.0, (STAGE_SIZE.y - side) / 2.0)
		monkey.pivot_offset = Vector2(side / 2.0, side - FEET_MARGIN)
		monkey.scale = Vector2.ZERO
		add_child(monkey)
		_pop_in(monkey, rows.size() == 1)


static func _portrait(color_index: int, bot_level: int) -> Texture2D:
	if color_index < 0 or color_index >= Net.PLAYER_COLORS.size():
		return null
	return Main.load_texture(Player.sheet_path(color_index, bot_level).replace("player_", "portrait_"))


func _pop_in(monkey: Control, hops: bool) -> void:
	var tween := monkey.create_tween()
	tween.tween_property(monkey, "scale", Vector2.ONE, POP_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if not hops:
		return
	var ground := monkey.position.y
	for hop: int in HOPS:
		tween.tween_property(monkey, "position:y", ground - HOP_HEIGHT, HOP_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(monkey, "position:y", ground, HOP_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _add_confetti() -> void:
	var confetti := CPUParticles2D.new()
	confetti.position = Vector2(STAGE_SIZE.x / 2.0, STAGE_SIZE.y * 0.45)
	confetti.amount = CONFETTI_COUNT
	confetti.one_shot = true
	confetti.explosiveness = 0.95
	confetti.lifetime = 2.6
	confetti.direction = Vector2.UP
	confetti.spread = 75.0
	confetti.gravity = Vector2(0, 260)
	confetti.initial_velocity_min = 140.0
	confetti.initial_velocity_max = 330.0
	confetti.angle_max = 360.0
	confetti.angular_velocity_min = -300.0
	confetti.angular_velocity_max = 300.0
	confetti.scale_amount_min = 5.0
	confetti.scale_amount_max = 10.0
	var paper := Gradient.new()
	paper.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	paper.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75])
	paper.colors = PackedColorArray(Net.PLAYER_COLORS.slice(0, 4))
	confetti.color_initial_ramp = paper
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.7, 1.0])
	fade.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	confetti.color_ramp = fade
	add_child(confetti)
	confetti.emitting = true
