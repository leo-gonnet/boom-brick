class_name AirMeters
extends Node2D
## Reef: an air ring beside each monkey that is not full. Your own is clear and blinks when low;
## the others are faint until they run low.

const OWN_OFFSET := Vector2(-27.0, -20.0)
const OTHER_OFFSET := Vector2(-24.0, -18.0)
const OWN_RADIUS := 10.0
const OTHER_RADIUS := 7.0
const OWN_WIDTH := 4.0
const OTHER_WIDTH := 3.0
const AIR_COLOR := Color(0.55, 0.92, 1.0)
const LOW_COLOR := Color(1.0, 0.4, 0.25)
const BACK_COLOR := Color(0.03, 0.1, 0.2, 0.7)
const OTHER_ALPHA := 0.45
const BLINK_HZ := 4.0
const GASP_BLINK_HZ := 8.0
const BLINK_ALPHA := 0.3
const ARC_POINTS := 24

var _state: MatchState
var _time := 0.0


func setup(state: MatchState) -> void:
	_state = state


func _process(delta: float) -> void:
	if visible:
		_time += delta
		queue_redraw()


func _draw() -> void:
	if _state == null:
		return
	for peer_id: int in _state.players:
		var player := _state.players[peer_id]
		var air: float = _state.air.get(peer_id, Tuning.AIR_MAX)
		if player.alive and air < Tuning.AIR_MAX:
			_draw_meter(to_local(player.global_position), air, peer_id == Net.my_id())


func _draw_meter(at: Vector2, air: float, own: bool) -> void:
	var low := Oxygen.is_low(air)
	var alpha := 1.0 if own or low else OTHER_ALPHA
	if own and low and fmod(_time * (GASP_BLINK_HZ if Oxygen.is_gasping(air) else BLINK_HZ), 1.0) >= 0.5:
		alpha *= BLINK_ALPHA
	var radius := OWN_RADIUS if own else OTHER_RADIUS
	var width := OWN_WIDTH if own else OTHER_WIDTH
	var center := at + (OWN_OFFSET if own else OTHER_OFFSET)
	var back := BACK_COLOR
	back.a *= alpha
	draw_circle(center, radius + width / 2.0 + 1.0, back)
	var color := LOW_COLOR if low else AIR_COLOR
	color.a = alpha
	var share := Oxygen.share(air)
	if share > 0.0:
		draw_arc(center, radius, -PI / 2.0, -PI / 2.0 + TAU * share, ARC_POINTS, color, width, true)
	else:
		draw_circle(center, radius / 2.0, color)
