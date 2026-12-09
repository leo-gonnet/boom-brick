class_name MoveIntent
extends RefCounted

const BUFFER_TIME := Tuning.TURN_BUFFER
const PROBE := 0.25 * ArenaGrid.CELL_SIZE
const MIN_PROGRESS := 0.01

var facing := Vector2i.DOWN

var _last_primary := Vector2i.ZERO
var _moving := Vector2i.ZERO
var _buffered := Vector2i.ZERO
var _buffer_left := 0.0


func reset() -> void:
	facing = Vector2i.DOWN
	_last_primary = Vector2i.ZERO
	_moving = Vector2i.ZERO
	_buffered = Vector2i.ZERO
	_buffer_left = 0.0


# No key held and nothing buffered: forget the current move, so the next blocked
# press does not fall back to it. The buffer is kept for quick taps.
func stop() -> void:
	_moving = Vector2i.ZERO
	_last_primary = Vector2i.ZERO


func buffered() -> Vector2i:
	return _buffered


func update(position: Vector2, primary: Vector2i, secondary: Vector2i, distance: float, delta: float,
		is_solid: Callable, ignored: Array[Vector2i] = []) -> Vector2:
	_buffer_left -= delta
	if _buffer_left <= 0.0:
		_buffered = Vector2i.ZERO
	# A new blocked primary is buffered. A new free one, other than the current
	# move, cancels the buffer. Releasing keys or going back to the current move
	# (a quick tap) keeps it.
	if primary != _last_primary and primary != Vector2i.ZERO:
		if not is_open(position, primary, distance, is_solid, ignored):
			_buffered = primary
			_buffer_left = BUFFER_TIME
		elif primary != _moving:
			_buffered = Vector2i.ZERO
	_last_primary = primary
	if secondary == primary or secondary == -primary:
		secondary = Vector2i.ZERO

	var candidates: Array[Vector2i] = []
	for direction: Vector2i in [_buffered, primary, secondary]:
		if direction != Vector2i.ZERO and not candidates.has(direction):
			candidates.append(direction)
	if _buffered != Vector2i.ZERO and _moving != Vector2i.ZERO and not candidates.has(_moving):
		candidates.append(_moving)

	# First choice: a direction with room ahead. Else: any progress (closing the
	# last gap to a wall), in the same order.
	var chosen := Vector2i.ZERO
	for direction: Vector2i in candidates:
		if is_open(position, direction, distance, is_solid, ignored):
			chosen = direction
			break
	var moved := position
	if chosen != Vector2i.ZERO:
		moved = Movement.move(position, chosen, distance, is_solid, ignored)
	else:
		for direction: Vector2i in candidates:
			moved = Movement.move(position, direction, distance, is_solid, ignored)
			if _travel(position, moved) >= MIN_PROGRESS:
				chosen = direction
				break
	if chosen == Vector2i.ZERO:
		_moving = Vector2i.ZERO
		if primary != Vector2i.ZERO:
			facing = primary
		return position
	# A started turn stays buffered while the monkey gets onto the lane, until it goes the new way.
	if chosen == _buffered:
		if Vector2(chosen).dot(moved - position) > 0.0:
			_buffered = Vector2i.ZERO
		else:
			_buffer_left = BUFFER_TIME
	_moving = chosen
	facing = chosen
	return moved


static func is_open(position: Vector2, direction: Vector2i, distance: float, is_solid: Callable,
		ignored: Array[Vector2i] = []) -> bool:
	var probe := maxf(distance, PROBE)
	var moved := Movement.move(position, direction, probe, is_solid, ignored)
	return _travel(position, moved) >= probe - 0.01


static func _travel(from: Vector2, to: Vector2) -> float:
	return absf(to.x - from.x) + absf(to.y - from.y)
