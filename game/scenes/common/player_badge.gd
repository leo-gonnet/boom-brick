class_name PlayerBadge
extends PanelContainer
## Round badge showing a player's character in their colour. Built from code:
## [code]PlayerBadge.create(color_index)[/code]. Index -1 draws an empty slot.

const SIZE := 56.0
const SPRITE_PATHS: Array[String] = [
	"res://assets/sprites/player_red.png",
	"res://assets/sprites/player_blue.png",
	"res://assets/sprites/player_green.png",
	"res://assets/sprites/player_yellow.png",
]
const FRAME_SIZE := 64


static func create(color_index: int) -> PlayerBadge:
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
		var sheet := Main.load_texture(SPRITE_PATHS[color_index])
		if sheet != null:
			var frame := AtlasTexture.new()
			frame.atlas = sheet
			frame.region = Rect2(0, 0, mini(FRAME_SIZE, sheet.get_width()), FRAME_SIZE)
			var sprite := TextureRect.new()
			sprite.texture = frame
			sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			badge.add_child(sprite)
	return badge
