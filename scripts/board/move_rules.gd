class_name MoveRules
extends RefCounted
## Which lines the player may move and how far. The only place with these rules: gestures,
## the preview, the shift itself, the search for possible moves, NO MOVES and starting
## boards all ask here, through evaluate().
##
## A gesture moves its line together with every line joined to it by worms, through any
## chain of them: rows for a row, columns for a column, all by the same offset. Ordinary
## apples wrap around the edges, the ends of worms do not. One frozen apple in any of the
## lines keeps all of them in place.
##
## evaluate() decides it in this order, once for the whole system:
##     _get_affected_line      the line of the gesture exists
##     _collect_worm_graph     the lines joined to it and the ends of their worms
##     _evaluate_freeze        frozen apples in any of them block everything
##     _evaluate_worm_bounds   how far the ends may go before an edge
##     _allow_shift            the result: blocked, pinned, limited or free

## No end of a worm in the lines: they move by any number of cells.
const UNLIMITED: int = 1 << 30

enum Verdict {
	## Any offset.
	FREE,
	## Worms limit the offset, and there is room in at least one direction.
	LIMITED,
	## Worms touch both edges: no room at all.
	PINNED,
	## A frozen apple in one of the lines.
	FROZEN,
	NO_LINE,
}


## Everything about one possible gesture. Made by evaluate(); read only.
class Options extends RefCounted:
	var axis: MoveSystem.Axis
	var line: int
	## All moved lines, in increasing order.
	var lines: Array[int] = []
	## The frozen apples of all lines.
	var frozen_cells: Array[Vector2i] = []
	## The ends of the worms in all lines.
	var worm_ends: Array[Vector2i] = []
	## The offset allowed back (0 or less) and forward (0 or more).
	var back: int = -UNLIMITED
	var forward: int = UNLIMITED
	var verdict: Verdict = Verdict.FREE

	## True if the lines may be moved by some offset.
	func can_move() -> bool:
		return verdict == Verdict.FREE or verdict == Verdict.LIMITED

	func is_cyclic() -> bool:
		return verdict == Verdict.FREE

	func allows(offset: int) -> bool:
		return can_move() and offset >= back and offset <= forward

	func clamp(offset: float) -> float:
		return clampf(offset, back, forward) if can_move() else 0.0

	## What keeps the lines from moving: the frozen apples, or the ends at both edges.
	func get_blockers() -> Array[Vector2i]:
		match verdict:
			Verdict.FROZEN:
				return frozen_cells.duplicate()
			Verdict.PINNED:
				return worm_ends.duplicate()
		return []


static func evaluate(board: BoardModel, axis: MoveSystem.Axis, line: int) -> Options:
	var options: Options = Options.new()
	options.axis = axis
	options.line = line
	if not _get_affected_line(board, options):
		options.verdict = Verdict.NO_LINE
		return options
	_collect_worm_graph(board, options)
	_evaluate_freeze(board, options)
	_evaluate_worm_bounds(board, options)
	_allow_shift(options)
	return options


static func _get_affected_line(board: BoardModel, options: Options) -> bool:
	return line_exists(board, options.axis, options.line)


## Breadth first through the worms: every joined line once.
static func _collect_worm_graph(board: BoardModel, options: Options) -> void:
	var queue: Array[int] = [options.line]
	var found: Dictionary[int, bool] = {options.line: true}
	while not queue.is_empty():
		var current: int = queue.pop_front()
		options.lines.append(current)
		for index: int in line_length(board, options.axis):
			var cell: Vector2i = line_cell(options.axis, current, index)
			var tile: Tile = board.get_tile(cell.x, cell.y)
			if tile == null or tile.worm_id == Tile.NO_WORM:
				continue
			var worm: WormConnection = board.get_worm(tile.worm_id)
			if worm == null:
				continue
			options.worm_ends.append(cell)
			var other: Vector2i = board.find_cell(worm.other_end(tile))
			var other_line: int = other.y if options.axis == MoveSystem.Axis.HORIZONTAL else other.x
			if not found.has(other_line):
				found[other_line] = true
				queue.append(other_line)
	options.lines.sort()


static func _evaluate_freeze(board: BoardModel, options: Options) -> void:
	for line: int in options.lines:
		for index: int in line_length(board, options.axis):
			var cell: Vector2i = line_cell(options.axis, line, index)
			var tile: Tile = board.get_tile(cell.x, cell.y)
			if tile != null and tile.frozen:
				options.frozen_cells.append(cell)


static func _evaluate_worm_bounds(board: BoardModel, options: Options) -> void:
	var length: int = line_length(board, options.axis)
	for cell: Vector2i in options.worm_ends:
		var index: int = cell.x if options.axis == MoveSystem.Axis.HORIZONTAL else cell.y
		options.back = maxi(options.back, -index)
		options.forward = mini(options.forward, length - 1 - index)


## Ice is the strictest: it blocks whatever the worms allow.
static func _allow_shift(options: Options) -> void:
	if not options.frozen_cells.is_empty():
		options.verdict = Verdict.FROZEN
		options.back = 0
		options.forward = 0
	elif options.worm_ends.is_empty():
		options.verdict = Verdict.FREE
	elif options.back == 0 and options.forward == 0:
		options.verdict = Verdict.PINNED
	else:
		options.verdict = Verdict.LIMITED


# The same answers one at a time.

static func line_exists(board: BoardModel, axis: MoveSystem.Axis, line: int) -> bool:
	return line >= 0 and line < line_count(board, axis)


static func line_count(board: BoardModel, axis: MoveSystem.Axis) -> int:
	return board.get_height() if axis == MoveSystem.Axis.HORIZONTAL else board.get_width()


static func line_length(board: BoardModel, axis: MoveSystem.Axis) -> int:
	return board.get_width() if axis == MoveSystem.Axis.HORIZONTAL else board.get_height()


static func line_cell(axis: MoveSystem.Axis, line: int, index: int) -> Vector2i:
	return Vector2i(index, line) if axis == MoveSystem.Axis.HORIZONTAL else Vector2i(line, index)


## The lines a gesture on the line moves, in increasing order. Empty if there is no line.
static func find_moved_lines(board: BoardModel, axis: MoveSystem.Axis, line: int) -> Array[int]:
	return evaluate(board, axis, line).lines


## True if the lines may be moved by some offset.
static func can_move(board: BoardModel, axis: MoveSystem.Axis, line: int) -> bool:
	return evaluate(board, axis, line).can_move()


static func find_blockers(board: BoardModel, axis: MoveSystem.Axis, line: int) -> Array[Vector2i]:
	return evaluate(board, axis, line).get_blockers()


## How far the worms let the lines go: x back, y forward; UNLIMITED without worms.
static func find_offset_range(board: BoardModel, axis: MoveSystem.Axis, line: int) -> Vector2i:
	var options: Options = evaluate(board, axis, line)
	if options.worm_ends.is_empty():
		return Vector2i(-UNLIMITED, UNLIMITED)
	var bounds: Options = Options.new()
	bounds.axis = axis
	bounds.worm_ends = options.worm_ends
	_evaluate_worm_bounds(board, bounds)
	return Vector2i(bounds.back, bounds.forward)


static func is_cyclic(board: BoardModel, axis: MoveSystem.Axis, line: int) -> bool:
	return evaluate(board, axis, line).worm_ends.is_empty()


static func clamp_offset(board: BoardModel, axis: MoveSystem.Axis, line: int, offset: float) -> float:
	return evaluate(board, axis, line).clamp(offset)


static func can_shift(board: BoardModel, axis: MoveSystem.Axis, line: int, offset: int) -> bool:
	return evaluate(board, axis, line).allows(offset)
