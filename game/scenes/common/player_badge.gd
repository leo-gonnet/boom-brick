class_name PlayerBadge
extends PanelContainer

const SIZE := 56.0
const FRAME_SIZE := 64

var _color_index := -1
var _sprite: TextureRect


## bot_level: a BotBrain.Level shows the robot monkey; Net.SLOT_NONE (or any other value) a human.
static func create(color_index: int, bot_level: int = Net.SLOT_NONE) -> PlayerBadge:
	var badge := PlayerBadge.new()
	badge.custom_minimum_size = Vector2(SIZE, SIZE)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var has_player := color_index >= 0 and color_index < Net.PLAYER_COLORS.size()

	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(int(SIZE / 2.0))
	style.set_border_width_all(4)
	style.set_content_margin_all(4.0)
	if has_player:
		style.bg_color = Color(1.0, 0.95, 0.82)
		style.border_color = Net.PLAYER_COLORS[color_index]
	else:
		style.bg_color = Color(0.08, 0.18, 0.11)
		style.border_color = Color(0.22, 0.36, 0.26)
	badge.add_theme_stylebox_override("panel", style)

	if has_player:
		badge._color_index = color_index
		badge._sprite = TextureRect.new()
		badge._sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge._sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		badge.add_child(badge._sprite)
		badge.set_bot_level(bot_level)
	return badge


## Swaps between the human and the robot monkey (an away player's autopilot shows as a bot).
func set_bot_level(bot_level: int) -> void:
	if _sprite == null:
		return
	var sheet := Main.load_texture(Player.sheet_path(_color_index, bot_level))
	if sheet == null:
		_sprite.texture = null
		return
	var frame := AtlasTexture.new()
	frame.atlas = sheet
	frame.region = Rect2(0, 0, mini(FRAME_SIZE, sheet.get_width()), FRAME_SIZE)
	_sprite.texture = frame
