class_name MoveSystem
extends RefCounted
## Rules of player moves: a whole row or column shifted cyclically.

## HORIZONTAL moves a row, VERTICAL moves a column.
enum Axis { HORIZONTAL, VERTICAL }


## The same shift as 0..length-1 cells right or down; 0 means the line does not change.
static func normalize_offset(board: BoardModel, axis: Axis, offset: int) -> int:
	return posmod(offset,
			board.get_width() if axis == Axis.HORIZONTAL else board.get_height())


## Shifts one row or column in place by any number of cells: positive is right
## or down, negative is left or up. Tiles leaving one edge come back at the other.
## Returns false, changing nothing, if there is no such line.
static func shift_line(board: BoardModel, axis: Axis, line: int, offset: int) -> bool:
	var horizontal: bool = axis == Axis.HORIZONTAL
	if line < 0 or line >= (board.get_height() if horizontal else board.get_width()):
		return false
	var normalized: int = normalize_offset(board, axis, offset)
	if normalized == 0:
		return true
	var shifted: BoardModel
	if horizontal:
		shifted = _with_shifted_row(board, line, normalized)
		for col: int in board.get_width():
			board.set_tile(col, line, shifted.get_tile(col, line))
	else:
		shifted = _with_shifted_column(board, line, normalized)
		for row: int in board.get_height():
			board.set_tile(line, row, shifted.get_tile(line, row))
	return true


## Where the tile of the cell is after its line is shifted.
static func shifted_cell(board: BoardModel, axis: Axis, cell: Vector2i, offset: int) -> Vector2i:
	if axis == Axis.HORIZONTAL:
		return Vector2i(posmod(cell.x + offset, board.get_width()), cell.y)
	return Vector2i(cell.x, posmod(cell.y + offset, board.get_height()))


## Groups the board would have after the shift. Empty if the line would not change
## or does not exist. Does not change the board.
static func find_matches_after_shift(board: BoardModel, axis: Axis, line: int,
		offset: int) -> Array[MatchGroup]:
	var shifted: BoardModel = _copy(board)
	if normalize_offset(board, axis, offset) == 0 or not shift_line(shifted, axis, line, offset):
		return []
	return MatchFinder.find_matches(shifted)


## True if some cyclic shift of one row or column by 1..length-1 cells creates a group.
## Expects a board without ready-made groups. Does not change the board.
static func has_possible_move(board: BoardModel) -> bool:
	# Shifting by k one way equals shifting by length-k the other way,
	# so one direction covers both.
	for row: int in board.get_height():
		for offset: int in range(1, board.get_width()):
			if not MatchFinder.find_matches(_with_shifted_row(board, row, offset)).is_empty():
				return true
	for col: int in board.get_width():
		for offset: int in range(1, board.get_height()):
			if not MatchFinder.find_matches(_with_shifted_column(board, col, offset)).is_empty():
				return true
	return false


## Copy of the board with the row moved right. Tiles are shared, not copied.
static func _with_shifted_row(board: BoardModel, row: int, offset: int) -> BoardModel:
	var result: BoardModel = _copy(board)
	for col: int in board.get_width():
		result.set_tile((col + offset) % board.get_width(), row, board.get_tile(col, row))
	return result


## Copy of the board with the column moved down. Tiles are shared, not copied.
static func _with_shifted_column(board: BoardModel, col: int, offset: int) -> BoardModel:
	var result: BoardModel = _copy(board)
	for row: int in board.get_height():
		result.set_tile(col, (row + offset) % board.get_height(), board.get_tile(col, row))
	return result


static func _copy(board: BoardModel) -> BoardModel:
	var result: BoardModel = BoardModel.new(board.get_width(), board.get_height())
	for row: int in board.get_height():
		for col: int in board.get_width():
			result.set_tile(col, row, board.get_tile(col, row))
	return result
