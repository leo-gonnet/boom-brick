class_name MoveIntent
extends RefCounted
## Turns held directions into a move, for one local player (keyboard and touch).
## Pure logic, no nodes; it keeps a little state between frames, so use one
## instance per player and call [method reset] at each round start.
## [br][br]
## Each frame the caller gives:[br]
## - a [b]primary[/b] direction: the most recently pressed one (or ZERO);[br]
## - an optional [b]secondary[/b] direction: another held direction, perpendicular
##   to the primary (e.g. the other half of a diagonal), or ZERO.[br]
## The first direction in this list with room ahead wins (if none has, the first
## that still moves the player a little, e.g. up to a wall):[br]
## 1. the buffered turn, if any (see below);[br]
## 2. the primary;[br]
## 3. the secondary;[br]
## 4. while a turn is buffered: the direction the player was moving in.[br]
## So holding up+right (up pressed last) in a horizontal corridor walks right and
## turns up at the first opening, as soon as corner assist can take it.
## [br][br]
## Input buffering: when a newly pressed primary is blocked, it is remembered for
## [constant BUFFER_TIME] s. Meanwhile the player keeps moving as before (even if
## the key was already released) and turns as soon as the turn is possible.

const BUFFER_TIME := Tuning.TURN_BUFFER
## A direction is "open" if the player could walk this far along it (world units),
## so pressing toward a wall a few pixels away does not count as a turn.
const PROBE := 0.25 * ArenaGrid.CELL_SIZE
## Smallest move that counts as progress (world units).
const MIN_PROGRESS := 0.01

## Direction of the last move (or the pushed direction when blocked). Use it for facing.
var facing := Vector2i.DOWN

var _last_primary := Vector2i.ZERO
## Direction actually moved in on the previous update (ZERO if the player did not move).
var _moving := Vector2i.ZERO
var _buffered := Vector2i.ZERO
var _buffer_left := 0.0


## Forgets the buffered turn and the previous move (new round, respawn).
func reset() -> void:
	facing = Vector2i.DOWN
	_last_primary = Vector2i.ZERO
	_moving = Vector2i.ZERO
	_buffered = Vector2i.ZERO
	_buffer_left = 0.0


## The direction currently buffered (ZERO when none). For tests and debugging.
func buffered() -> Vector2i:
	return _buffered


## Moves the player at [param position] by up to [param distance] world units and
## returns the new position. [param delta] is the frame time (for the buffer).
## [param is_solid] and [param ignored] are as in [method Movement.move].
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
	if chosen == _buffered:
		_buffered = Vector2i.ZERO
	_moving = chosen
	facing = chosen
	return moved


## True if a move in [param direction] has room for at least [param distance] (and
## at least [constant PROBE]): free ahead, or a corner-assist slide into a free lane.
static func is_open(position: Vector2, direction: Vector2i, distance: float, is_solid: Callable,
		ignored: Array[Vector2i] = []) -> bool:
	var probe := maxf(distance, PROBE)
	var moved := Movement.move(position, direction, probe, is_solid, ignored)
	return _travel(position, moved) >= probe - 0.01


## Distance walked between two positions (sideways slide + forward).
static func _travel(from: Vector2, to: Vector2) -> float:
	return absf(to.x - from.x) + absf(to.y - from.y)
