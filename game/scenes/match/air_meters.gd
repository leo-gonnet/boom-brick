class_name AirMeters
extends Node2D
## Reef: an air ring above each monkey that is not full. Your own is big and blinks when low; the others
## are smaller and fainter until they run low. Gasping: the whole ring blinks red.

const OWN_OFFSET := Vector2(0.0, -52.0)
const OTHER_OFFSET := Vector2(0.0, -46.0)
const OWN_RADIUS := 14.0
const OTHER_RADIUS := 9.0
const OWN_WIDTH := 5.0
const OTHER_WIDTH := 4.0
const INK_MARGIN := 2.5
const AIR_COLOR := Color(0.6, 0.95, 1.0)
const LOW_COLOR := Color(1.0, 0.5, 0.2)
const GASP_COLOR := Color(1.0, 0.15, 0.15)
const GASP_FLASH := Color(1.0, 0.92, 0.88)
const INK := Color(0.03, 0.08, 0.14)
const TRACK := Color(0.14, 0.24, 0.32)
const LOW_TRACK := Color(0.5, 0.2, 0.08)
const CORE := Color(0.03, 0.1, 0.18, 0.55)
const OTHER_ALPHA := 0.8
const BLINK_HZ := 4.0
const GASP_BLINK_HZ := 6.0
const BLINK_ALPHA := 0.35
const ARC_POINTS := 32

var _state: MatchState
var _time := 0.0
var _drawn := false


func _ready() -> void:
	z_index = 1


func setup(state: MatchState) -> void:
	_state = state


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	var showing := _any_shown()
	if showing or _drawn:
		queue_redraw()
	_drawn = showing


## Over the hud like every other z_index 1 world overlay, so the rings go with the live round, before the scores.
func _any_shown() -> bool:
	if _state == null or not _state.is_live():
		return false
	for peer_id: int in _state.players:
		if _shown(peer_id):
			return true
	return false


func _shown(peer_id: int) -> bool:
	return _state.players[peer_id].alive and _state.air_of(peer_id) < Tuning.AIR_MAX


func _draw() -> void:
	if not _any_shown():
		return
	for peer_id: int in _state.players:
		if _shown(peer_id):
			_draw_meter(to_local(_state.players[peer_id].global_position), _state.air_of(peer_id), peer_id == Net.my_id())


func _draw_meter(at: Vector2, air: float, own: bool) -> void:
	var low := Oxygen.is_low(air)
	var gasping := Oxygen.is_gasping(air)
	var radius := OWN_RADIUS if own else OTHER_RADIUS
	var width := OWN_WIDTH if own else OTHER_WIDTH
	var center := at + (OWN_OFFSET if own else OTHER_OFFSET)
	var alpha := 1.0 if own or low else OTHER_ALPHA
	var blink_off := (gasping or own and low) and fmod(_time * (GASP_BLINK_HZ if gasping else BLINK_HZ), 1.0) >= 0.5
	draw_circle(center, radius - width / 2.0, Color(CORE, CORE.a * alpha))
	draw_arc(center, radius, 0.0, TAU, ARC_POINTS, Color(INK, alpha), width + INK_MARGIN * 2.0, true)
	draw_arc(center, radius, 0.0, TAU, ARC_POINTS, Color(LOW_TRACK if low else TRACK, alpha), width, true)
	if gasping:
		draw_arc(center, radius, 0.0, TAU, ARC_POINTS, GASP_FLASH if blink_off else GASP_COLOR, width + INK_MARGIN, true)
		return
	var color := LOW_COLOR if low else AIR_COLOR
	color.a = alpha * (BLINK_ALPHA if blink_off else 1.0)
	var start := -PI / 2.0
	draw_arc(center, radius, start, start + TAU * Oxygen.share(air), ARC_POINTS, color, width, true)
