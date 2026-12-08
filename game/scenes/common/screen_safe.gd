class_name ScreenSafe
extends RefCounted

const CORNER := 40.0
const CACHE_MSEC := 250

static var _cached: Vector4 = Vector4.ZERO
static var _cached_at: int = -CACHE_MSEC


## Cached for a short time: callers ask per input event.
## Use read_fresh() to poll for changes (a 180 degree rotation changes the insets without
## resizing the viewport); it also refreshes the cache.
static func read_fresh(item: CanvasItem) -> Vector4:
	_cached = _read_insets(item)
	_cached_at = Time.get_ticks_msec()
	return _cached


static func insets(item: CanvasItem) -> Vector4:
	var now := Time.get_ticks_msec()
	if now - _cached_at >= CACHE_MSEC:
		_cached = _read_insets(item)
		_cached_at = now
	return _cached


static func _read_insets(item: CanvasItem) -> Vector4:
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


static func safe_rect(item: CanvasItem, area_size: Vector2) -> Rect2:
	var inset := insets(item)
	return Rect2(Vector2(inset.x, inset.y), area_size - Vector2(inset.x + inset.z, inset.y + inset.w))


## Puts a button in one corner of its parent screen: inside the safe area, CORNER px from both edges.
static func place_in_corner(control: Control, right: bool, bottom: bool) -> void:
	var parent := control.get_parent_control()
	if parent == null:
		return
	var safe := safe_rect(control, parent.size)
	var box := control.get_combined_minimum_size().max(control.size)
	control.size = box
	var x := safe.end.x - CORNER - box.x if right else safe.position.x + CORNER
	var y := safe.end.y - CORNER - box.y if bottom else safe.position.y + CORNER
	control.position = Vector2(x, y).round()
