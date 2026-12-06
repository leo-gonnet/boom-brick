class_name Explosion
extends RefCounted
## Explosion propagation and chain reactions. Pure logic, no nodes.
##
## Use [method compute] once per tick with the bombs whose fuse ran out; the
## result lists every flame cell, the destroyed bricks, the banana trees hit, the
## bombs that exploded (fuse or chain) and the destroyed power-ups.
## [br][br]
## Rules:[br]
## - Flames go from the bomb cell in 4 directions, up to the bomb range.[br]
## - Any solid cell stops a flame and gets no flame. A brick is destroyed, a banana
##   tree with bananas is listed in [member Result.hit_trees]. Cells are read from the
##   grid as it was before this explosion, so a brick shields what is behind it even
##   when another bomb of the same chain destroys it. Each brick or tree is listed once.[br]
## - A bomb cell reached by a flame gets flame, explodes in the same chain, and
##   stops that flame (its own flames take over). Each bomb explodes once.[br]
## - Power-ups do not stop flames; any power-up on a flame cell is destroyed.
## [br][br]
## Sprites: every flame cell stores [member Flame.links], a bit mask of the neighbours
## it connects to, OR-ed over all bombs. [method sprite_of] turns a mask into a sheet
## row ([enum Piece]) and a rotation.

## Sheet rows of the explosion sprite. Unrotated, a piece links to: CROSS all sides,
## ARM left + right, END left (tip pointing right), TEE left + right + down,
## CORNER left + down, SOLO nothing.
enum Piece { CROSS, ARM, END, TEE, CORNER, SOLO }

const LINK_UP := 1
const LINK_DOWN := 2
const LINK_LEFT := 4
const LINK_RIGHT := 8

const DIRECTIONS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]


const _PIECE_LINKS: Dictionary[Piece, int] = {
	Piece.CROSS: LINK_UP | LINK_DOWN | LINK_LEFT | LINK_RIGHT,
	Piece.ARM: LINK_LEFT | LINK_RIGHT,
	Piece.END: LINK_LEFT,
	Piece.TEE: LINK_LEFT | LINK_RIGHT | LINK_DOWN,
	Piece.CORNER: LINK_LEFT | LINK_DOWN,
	Piece.SOLO: 0,
}


## One flame cell.
class Flame:
	extends RefCounted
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
	## Banana trees with bananas a flame reached, each once, in hit order.
	var hit_trees: Array[Vector2i] = []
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
	var blocks_hit: Dictionary[Vector2i, bool] = {}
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
				if kind != ArenaGrid.Cell.FLOOR:
					if not blocks_hit.has(cell):
						blocks_hit[cell] = true
						if kind == ArenaGrid.Cell.BRICK:
							result.destroyed_bricks.append(cell)
						elif kind == ArenaGrid.Cell.TREE:
							result.hit_trees.append(cell)
					break
				_add_link(links, previous, direction)
				_add_link(links, cell, -direction)
				previous = cell
				if bombs.has(cell):
					if not exploded.has(cell):
						queue.append(cell)
					break

	for cell: Vector2i in links:
		var flame := Flame.new()
		flame.links = links[cell]
		result.flames[cell] = flame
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


## Sheet row and rotation for a flame cell with [param links]: x is the [enum Piece],
## y the number of clockwise quarter turns (on screen, y down) to apply to it.
static func sprite_of(links: int) -> Vector2i:
	for piece: Piece in _PIECE_LINKS:
		var mask := _PIECE_LINKS[piece]
		for turns: int in 4:
			if mask == links:
				return Vector2i(piece, turns)
			mask = rotate_links(mask)
	return Vector2i(Piece.CROSS, 0)


## [param links] turned a quarter clockwise on screen: up -> right -> down -> left -> up.
static func rotate_links(links: int) -> int:
	var result := 0
	if links & LINK_UP:
		result |= LINK_RIGHT
	if links & LINK_RIGHT:
		result |= LINK_DOWN
	if links & LINK_DOWN:
		result |= LINK_LEFT
	if links & LINK_LEFT:
		result |= LINK_UP
	return result
