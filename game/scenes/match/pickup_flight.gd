class_name PickupFlight
extends TextureRect
## A power-up the local player picks up flies from the floor to where it now lives: the action button or the stats
## panel. It shows which pickups take the button without any text.

const TIME := 0.5
const ARC := 0.35
const LAND_POP := 1.35
const LAND_TIME := 0.18

var _from := Rect2()
var _to := Rect2()
var _landing: Control


static func launch(parent: Control, texture_in: Texture2D, from: Rect2, to: Rect2, landing: Control) -> void:
	var flight := PickupFlight.new()
	flight.texture = texture_in
	flight.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flight.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	flight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flight._from = from
	flight._to = to
	flight._landing = landing
	parent.add_child(flight)
	flight._step(0.0)
	var tween := flight.create_tween()
	tween.tween_method(flight._step, 0.0, 1.0, TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(flight._land)


func _step(t: float) -> void:
	var centre := _from.get_center().lerp(_to.get_center(), t)
	# A sideways bow, so the path reads as a throw and not a slide.
	var side := (_to.get_center() - _from.get_center()).orthogonal()
	centre += side * ARC * sin(t * PI) * 0.5
	size = _from.size.lerp(_to.size, t)
	position = centre - size / 2.0


func _land() -> void:
	if is_instance_valid(_landing) and _landing.is_visible_in_tree():
		_landing.pivot_offset = _landing.size / 2.0
		_landing.scale = Vector2.ONE * LAND_POP
		_landing.create_tween().tween_property(_landing, "scale", Vector2.ONE, LAND_TIME)
	queue_free()
