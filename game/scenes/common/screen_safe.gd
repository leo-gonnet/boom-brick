class_name ScreenSafe
extends RefCounted
## Screen parts that UI must avoid: rounded screen corners (every screen keeps
## [constant CORNER] px clear at each corner) and, on Android, notches and cut-outs
## (the display safe area).

## Design pixels kept free of UI at each screen corner.
const CORNER := 40.0


## Insets in canvas units (x = left, y = top, z = right, w = bottom) between the
## viewport edges and the display safe area. Zero except on Android, or with the dev
## flag --safe-inset=PX (simulates a notch of PX on the left).
static func insets(item: CanvasItem) -> Vector4:
	var simulated := float(DevFlags.get_value("safe-inset", "0"))
	if simulated > 0.0:
		return Vector4(simulated, 0.0, 0.0, 0.0)
	if OS.get_name() != "Android" or not item.is_inside_tree():
		return Vector4.ZERO
	var window := Vector2(DisplayServer.window_get_size())
	if window.x <= 0.0 or window.y <= 0.0:
		return Vector4.ZERO
	var visible := item.get_viewport_rect().size
	var ratio := visible / window
	var area := Rect2(DisplayServer.get_display_safe_area())
	area.position -= Vector2(DisplayServer.window_get_position())
	var top_left := (area.position * ratio).max(Vector2.ZERO)
	var bottom_right := ((window - area.end) * ratio).max(Vector2.ZERO)
	# Ignore absurd values (a bad report must not hide the whole game).
	if top_left.x + bottom_right.x > visible.x * 0.3 or top_left.y + bottom_right.y > visible.y * 0.3:
		return Vector4.ZERO
	return Vector4(top_left.x, top_left.y, bottom_right.x, bottom_right.y)


## The safe part of an area of [param area_size] that starts at the viewport origin.
static func safe_rect(item: CanvasItem, area_size: Vector2) -> Rect2:
	var inset := insets(item)
	return Rect2(Vector2(inset.x, inset.y), area_size - Vector2(inset.x + inset.z, inset.y + inset.w))
