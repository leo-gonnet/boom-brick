class_name Explosion
extends RefCounted
## Explosion propagation and chain reactions. Pure logic, no nodes.
##
## Use [method compute] once per tick with the bombs whose fuse ran out; the
## result lists every flame cell (with its sprite piece), the destroyed bricks,
## the bombs that exploded (fuse or chain) and the destroyed power-ups.
## [br][br]
## Rules:[br]
## - Flames go from the bomb cell in 4 directions, up to the bomb range.[br]
## - A wall stops a flame; the wall cell gets no flame.[br]
## - A brick stops a flame and is destroyed; the brick cell gets no flame
##   (render a brick-break effect there). Bricks are read from the grid as it was
##   before this explosion, so a brick shields what is behind it even when
##   another bomb of the same chain destroys it. Each brick is listed once.[br]
## - A bomb cell reached by a flame gets flame, explodes in the same chain, and
##   stops that flame (its own flames take over). Each bomb explodes once.[br]
## - Power-ups do not stop flames; any power-up on a flame cell is destroyed.
## [br][br]
## Flame merge rule: every flame cell stores [member Flame.links], a bit mask of
## the neighbours it connects to ([constant LINK_UP], ...). Masks from all bombs
## are OR-ed, then the piece is derived from the merged mask:[br]
## - exploding bomb cell, or links on both axes (crossing, T, L) -> CENTER;[br]
## - links on one axis, both sides -> ARM along that axis;[br]
## - one single link -> END, pointing away from the flame it ends.[br]
## So two flames meeting head-on make a straight ARM, and crossing flames make a
## CENTER piece. The mask is kept so richer sprites can be added later.

## Sprite piece of a flame cell.
enum Piece { CENTER, ARM, END }

const LINK_UP := 1
const LINK_DOWN := 2
const LINK_LEFT := 4
const LINK_RIGHT := 8

const DIRECTIONS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]


## One flame cell, ready for rendering.
class Flame:
	extends RefCounted
	var piece: Explosion.Piece = Explosion.Piece.CENTER
	## CENTER: ZERO. ARM: axis, RIGHT (horizontal) or DOWN (vertical).
	## END: outward direction (where the flame was heading).
	var direction := Vector2i.ZERO
	## Bit mask of connected neighbours (LINK_* constants).
	var links := 0


## Full outcome of one explosion chain.
class Result:
	extends RefCounted
	## Flame cell -> piece. Never contains walls or bricks.
	var flames: Dictionary[Vector2i, Explosion.Flame] = {}
	## Bombs that exploded, in explosion order (triggering bombs first).
	var exploded_bombs: Array[Vector2i] = []
	## Bricks destroyed, each once, in hit order.
	var destroyed_bricks: Array[Vector2i] = []
	## Power-up cells covered by a flame.
	var destroyed_power_ups: Array[Vector2i] = []

	func has_flame(cell: Vector2i) -> bool:
		return flames.has(cell)


## Computes the whole chain reaction started by [param triggered] bomb cells.
## [param bombs] maps every active bomb cell to its range (triggered ones
## included; triggered cells missing from it are ignored).
## [param power_ups] lists the cells holding a power-up.
static func compute(
		grid: ArenaGrid,
		bombs: Dictionary[Vector2i, int],
		triggered: Array[Vector2i],
		power_ups: Array[Vector2i] = []
) -> Result:
	var result := Result.new()
	var links: Dictionary[Vector2i, int] = {}
	var exploded: Dictionary[Vector2i, bool] = {}
	var bricks_hit: Dictionary[Vector2i, bool] = {}
	var queue: Array[Vector2i] = []
	queue.assign(triggered)

	var head := 0
	while head < queue.size():
		var origin := queue[head]
		head += 1
		if exploded.has(origin) or not bombs.has(origin):
			continue
		exploded[origin] = true
		result.exploded_bombs.append(origin)
		if not links.has(origin):
			links[origin] = 0

		var reach: int = bombs[origin]
		for direction: Vector2i in DIRECTIONS:
			var previous := origin
			for step: int in range(1, reach + 1):
				var cell := origin + direction * step
				var kind := grid.get_cell(cell)
				if kind == ArenaGrid.Cell.WALL:
					break
				if kind == ArenaGrid.Cell.BRICK:
					if not bricks_hit.has(cell):
						bricks_hit[cell] = true
						result.destroyed_bricks.append(cell)
					break
				_add_link(links, previous, direction)
				_add_link(links, cell, -direction)
				previous = cell
				if bombs.has(cell):
					if not exploded.has(cell):
						queue.append(cell)
					break

	for cell: Vector2i in links:
		result.flames[cell] = _make_flame(links[cell], exploded.has(cell))
	for cell: Vector2i in power_ups:
		if links.has(cell) and not result.destroyed_power_ups.has(cell):
			result.destroyed_power_ups.append(cell)
	return result


## Link bit for a unit direction.
static func link_bit(direction: Vector2i) -> int:
	match direction:
		Vector2i.UP:
			return LINK_UP
		Vector2i.DOWN:
			return LINK_DOWN
		Vector2i.LEFT:
			return LINK_LEFT
		Vector2i.RIGHT:
			return LINK_RIGHT
	return 0


static func _add_link(links: Dictionary[Vector2i, int], cell: Vector2i, direction: Vector2i) -> void:
	var mask: int = links.get(cell, 0)
	links[cell] = mask | link_bit(direction)


static func _make_flame(links: int, is_bomb: bool) -> Flame:
	var flame := Flame.new()
	flame.links = links
	var vertical := links & (LINK_UP | LINK_DOWN)
	var horizontal := links & (LINK_LEFT | LINK_RIGHT)
	if is_bomb or links == 0 or (vertical != 0 and horizontal != 0):
		flame.piece = Piece.CENTER
	elif horizontal == LINK_LEFT | LINK_RIGHT:
		flame.piece = Piece.ARM
		flame.direction = Vector2i.RIGHT
	elif vertical == LINK_UP | LINK_DOWN:
		flame.piece = Piece.ARM
		flame.direction = Vector2i.DOWN
	else:
		flame.piece = Piece.END
		for direction: Vector2i in DIRECTIONS:
			if links == link_bit(direction):
				flame.direction = -direction
	return flame
