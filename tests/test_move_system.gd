extends SceneTree
## Run: godot --headless --path . --script res://tests/test_move_system.gd

const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}

var _failures: int = 0


func _initialize() -> void:
	_test_shift_line()
	_test_normalize_offset()
	_test_matches_after_shift()
	_test_possible_moves()
	_test_no_possible_moves()
	_test_board_is_not_changed()
	_test_random_boards()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_shift_line() -> void:
	var row: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
	var column: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
	var rows: Array = ["R C L* G", "G B E R", "E R C L"]
	_expect_shift("row right by 1", rows, row, 0, 1, ["G R C L*", "G B E R", "E R C L"])
	_expect_shift("row left by 1", rows, row, 0, -1, ["C L* G R", "G B E R", "E R C L"])
	_expect_shift("row right by 3 wraps", rows, row, 1, 3, ["R C L* G", "B E R G", "E R C L"])
	_expect_shift("row left by 2 wraps", rows, row, 2, -2, ["R C L* G", "G B E R", "C L E R"])
	_expect_shift("column down by 1", rows, column, 0, 1, ["E C L* G", "R B E R", "G R C L"])
	_expect_shift("column up by 1", rows, column, 0, -1, ["G C L* G", "E B E R", "R R C L"])
	_expect_shift("column down by 2 wraps", rows, column, 2, 2, ["R C E G", "G B C R", "E R L* L"])
	_expect_shift("column up by 2 wraps", rows, column, 3, -2, ["R C L* L", "G B E G", "E R C R"])
	_expect_shift("zero offset", rows, row, 0, 0, rows)
	_expect_shift("full length is no change", rows, row, 0, 4, rows)
	_expect_shift("full height is no change", rows, column, 1, -3, rows)
	_expect_shift("more than the length", rows, row, 0, 9, ["G R C L*", "G B E R", "E R C L"])
	_expect_shift("far the other way", rows, row, 0, -9, ["C L* G R", "G B E R", "E R C L"])
	_expect_shift("empty cells move too", ["R . C"], row, 0, 1, ["C R ."])

	var board: BoardModel = _board(rows)
	var tiles: Array[Tile] = _tiles(board)
	MoveSystem.shift_line(board, row, 0, 1)
	_check(board.get_tile(1, 0) == tiles[0] and board.get_tile(0, 0) == tiles[3],
			"the same Tile objects are moved")
	MoveSystem.shift_line(board, row, 0, -1)
	_check(_tiles(board) == tiles, "shift back restores the board")
	var rejected: bool = true
	for line: int in [-1, 3]:
		rejected = rejected and not MoveSystem.shift_line(board, row, line, 1)
	for line: int in [-1, 4]:
		rejected = rejected and not MoveSystem.shift_line(board, column, line, 1)
	_check(rejected and _tiles(board) == tiles, "lines outside the board are rejected")


func _test_matches_after_shift() -> void:
	var row: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
	var column: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
	var board: BoardModel = _board(["R R C", "L G R", "G L* B"])
	var tiles: Array[Tile] = _tiles(board)
	var groups: Array[MatchGroup] = MoveSystem.find_matches_after_shift(board, row, 1, 1)
	_check(groups.size() == 1 and groups[0].color == Tile.AppleColor.RED
			and groups[0].size() == 3 and Vector2i(0, 1) in groups[0].cells,
			"groups after a row shift")
	_check(MoveSystem.find_matches_after_shift(board, row, 1, -2).size() == 1,
			"the same shift the other way")
	_check(MoveSystem.find_matches_after_shift(board, column, 2, -1).size() == 1,
			"groups after a column shift")
	_check(MoveSystem.find_matches_after_shift(board, row, 2, 1).is_empty(), "shift without groups")
	_check(MoveSystem.find_matches_after_shift(board, row, 1, 3).is_empty()
			and MoveSystem.find_matches_after_shift(_board(["R R R"]), row, 0, 0).is_empty(),
			"unchanged line gives no groups")
	_check(MoveSystem.find_matches_after_shift(board, row, 3, 1).is_empty(), "no such line")
	_check(_tiles(board) == tiles, "find_matches_after_shift does not change the board")


func _test_normalize_offset() -> void:
	var board: BoardModel = _board(["R C L G", "G B E R", "E R C L"])
	var row_results: Array = []
	var column_results: Array = []
	for offset: int in [0, 1, 4, 9, -1, -4, -9]:
		row_results.append(MoveSystem.normalize_offset(board, MoveSystem.Axis.HORIZONTAL, offset))
		column_results.append(MoveSystem.normalize_offset(board, MoveSystem.Axis.VERTICAL, offset))
	_check(row_results == [0, 1, 0, 1, 3, 0, 3], "normalized row offsets")
	_check(column_results == [0, 1, 1, 0, 2, 2, 0], "normalized column offsets")


func _expect_shift(label: String, rows: Array, axis: MoveSystem.Axis, line: int, offset: int,
		expected: Array) -> void:
	var board: BoardModel = _board(rows)
	var ok: bool = MoveSystem.shift_line(board, axis, line, offset)
	_check(ok and board.to_debug_string() == "\n".join(PackedStringArray(expected)), label)


func _test_possible_moves() -> void:
	_expect("row by 1", ["R R C", "L G R"], true)
	_expect("row by 1 the other way", ["C R R", "R G L"], true)
	_expect("column by 1", ["R L", "R G", "C R"], true)
	_expect("column through the edge", ["C R", "R L", "R G"], true)
	_expect("line split by the edge joins after a shift", ["R R C L G R"], true)
	_expect("SUPER counts as its color", ["L L* C", "R G L"], true)


func _test_no_possible_moves() -> void:
	_expect("at most 2 apples of a color", ["R R C", "C L L", "G B E"], false)
	_expect("single row, pieces too far apart", ["R C R L R G"], false)
	_expect("single column, pieces too far apart", ["R", "C", "R", "L", "R", "G"], false)
	_expect("single cell", ["R"], false)


func _test_board_is_not_changed() -> void:
	for rows: Array in [["R R C", "L* G R"], ["R R C", "C L* L", "G B E"]]:
		var board: BoardModel = _board(rows)
		var text: String = board.to_debug_string()
		var tiles: Array[Tile] = _tiles(board)
		MoveSystem.has_possible_move(board)
		_check(board.to_debug_string() == text and _tiles(board) == tiles,
				"board is not changed: %s" % [rows])


## Compares with an independent check that shifts plain strings in both directions.
func _test_random_boards() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77
	var sizes: Array[Vector2i] = [
		Vector2i(3, 3), Vector2i(4, 2), Vector2i(2, 4), Vector2i(4, 3), Vector2i(3, 4),
	]
	var with_move: int = 0
	var without_move: int = 0
	var mismatches: int = 0
	for i: int in 2000:
		var grid: Array = _random_grid(sizes[i % sizes.size()], rng)
		if _has_group(grid):
			continue
		var expected: bool = _has_move(grid)
		if expected:
			with_move += 1
		else:
			without_move += 1
		if MoveSystem.has_possible_move(_board(_rows(grid))) != expected:
			mismatches += 1
	_check(mismatches == 0 and with_move > 0 and without_move > 0,
			"random boards agree with brute force (%d with a move, %d without)"
			% [with_move, without_move])


func _random_grid(size: Vector2i, rng: RandomNumberGenerator) -> Array:
	var grid: Array = []
	for row: int in size.y:
		var line: Array = []
		for col: int in size.x:
			line.append(COLORS.keys()[rng.randi_range(0, COLORS.size() - 1)])
		grid.append(line)
	return grid


func _rows(grid: Array) -> Array:
	var rows: Array = []
	for line: Array in grid:
		rows.append(" ".join(PackedStringArray(line)))
	return rows


func _has_move(grid: Array) -> bool:
	return _has_row_move(grid) or _has_row_move(_transposed(grid))


func _has_row_move(grid: Array) -> bool:
	for row: int in grid.size():
		for direction: int in [-1, 1]:
			var shifted: Array = grid.duplicate(true)
			for step: int in grid[row].size() - 1:
				if direction == 1:
					shifted[row].push_front(shifted[row].pop_back())
				else:
					shifted[row].push_back(shifted[row].pop_front())
				if _has_group(shifted):
					return true
	return false


func _transposed(grid: Array) -> Array:
	var result: Array = []
	for col: int in grid[0].size():
		var line: Array = []
		for row: int in grid.size():
			line.append(grid[row][col])
		result.append(line)
	return result


## A group of 3+ exists exactly when some cell has 2+ neighbors of its color.
func _has_group(grid: Array) -> bool:
	for row: int in grid.size():
		for col: int in grid[row].size():
			var same: int = 0
			for d: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
				var r: int = row + d.y
				var c: int = col + d.x
				if r >= 0 and r < grid.size() and c >= 0 and c < grid[row].size():
					if grid[r][c] == grid[row][col]:
						same += 1
			if same >= 2:
				return true
	return false


func _expect(label: String, rows: Array, expected: bool) -> void:
	var board: BoardModel = _board(rows)
	_check(MatchFinder.find_matches(board).is_empty(), label + " (no ready-made groups)")
	_check(MoveSystem.has_possible_move(board) == expected, label)


func _board(rows: Array) -> BoardModel:
	var width: int = rows[0].split(" ").size()
	var board: BoardModel = BoardModel.new(width, rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ")
		for col: int in width:
			if symbols[col] == ".":
				continue
			var kind: Tile.TileKind = Tile.TileKind.NORMAL
			if symbols[col].ends_with("*"):
				kind = Tile.TileKind.SUPER
			board.set_tile(col, row, Tile.new(COLORS[symbols[col][0]], kind))
	return board


func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			tiles.append(board.get_tile(col, row))
	return tiles


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
