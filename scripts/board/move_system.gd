class_name MoveSystem
extends RefCounted
## Player moves: a whole row or column shifted cyclically. Which lines may be moved is
## decided by MoveRules.

## HORIZONTAL moves a row, VERTICAL moves a column.
enum Axis { HORIZONTAL, VERTICAL }


## One possible move.
class Move extends RefCounted:
	var axis: Axis
	var line: int
	var offset: int

	func _init(move_axis: Axis, move_line: int, move_offset: int) -> void:
		axis = move_axis
		line = move_line
		offset = move_offset


## The same shift as 0..length-1 cells right or down; 0 means the line does not change.
## With the line given, lines held by worms do not go around: their offset stays as it is.
static func normalize_offset(board: BoardModel, axis: Axis, offset: int, line: int = -1) -> int:
	if line >= 0 and not MoveRules.evaluate(board, axis, line).worm_ends.is_empty():
		return offset
	return posmod(offset, MoveRules.line_length(board, axis))


## Shifts a row or column in place, together with the lines its worms join, all by the
## same number of cells: positive is right or down, negative is left or up. Tiles leaving
## one edge come back at the other. Returns false, changing nothing, if the lines may not
## be moved that far or the line does not exist.
static func shift_line(board: BoardModel, axis: Axis, line: int, offset: int) -> bool:
	var options: MoveRules.Options = MoveRules.evaluate(board, axis, line)
	if not options.allows(offset):
		return false
	var normalized: int = normalize_offset(board, axis, offset)
	if normalized == 0:
		return true
	for moved: int in options.lines:
		_shift_one(board, axis, moved, normalized)
	return true


## Moves one line in place, by 1..length-1 cells.
static func _shift_one(board: BoardModel, axis: Axis, line: int, normalized: int) -> void:
	var length: int = MoveRules.line_length(board, axis)
	var tiles: Array[Tile] = []
	for index: int in length:
		var cell: Vector2i = MoveRules.line_cell(axis, line, index)
		tiles.append(board.get_tile(cell.x, cell.y))
	for index: int in length:
		var cell: Vector2i = MoveRules.line_cell(axis, line, (index + normalized) % length)
		board.set_tile(cell.x, cell.y, tiles[index])


## Where the tile of the cell is after its line is shifted.
static func shifted_cell(board: BoardModel, axis: Axis, cell: Vector2i, offset: int) -> Vector2i:
	if axis == Axis.HORIZONTAL:
		return Vector2i(posmod(cell.x + offset, board.get_width()), cell.y)
	return Vector2i(cell.x, posmod(cell.y + offset, board.get_height()))


## Groups the board would have after the shift. Empty if the line would not change, may
## not be moved or does not exist. Does not change the board.
static func find_matches_after_shift(board: BoardModel, axis: Axis, line: int,
		offset: int) -> Array[MatchGroup]:
	var shifted: BoardModel = board.copy()
	if normalize_offset(board, axis, offset, line) == 0 or not shift_line(shifted, axis, line, offset):
		return []
	return MatchFinder.find_matches(shifted)


## True if some allowed shift makes a group. Expects a board without ready-made groups.
## Does not change the board. The search is MoveFinder's, without a time limit, so the
## answer is the same on every machine.
static func has_possible_move(board: BoardModel) -> bool:
	return not MoveFinder.search(board, 1, MoveFinder.DEFAULT_MAX_SHIFTS, 0).moves.is_empty()


## The moves themselves (see MoveFinder.search); no more than limit, if it is positive.
static func find_possible_moves(board: BoardModel, limit: int = 0) -> Array[Move]:
	return MoveFinder.search(board, limit, MoveFinder.DEFAULT_MAX_SHIFTS, 0).moves
