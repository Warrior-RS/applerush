extends SceneTree
## Run: godot --headless --path . --script res://tests/test_worm_move.gd
##
## Lines joined by worms move together; the ends of worms do not go over the edge.
## Boards are written as in BoardSerializer; worms as [source col, row, target col, row].

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
const S: Dictionary = GameStateMachine.State
const PLAIN: Array = [
	"R C L G B E",
	"C L G B E R",
	"L G B E R C",
	"G B E R C L",
	"B E R C L G",
]

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_rows_together()
	_test_columns_together()
	_test_chains()
	_test_ranges()
	_test_shift_refused()
	_test_wrap_of_other_apples()
	_test_preview()
	_test_possible_moves()
	_test_random_against_brute_force()
	await _test_gesture_rows()
	await _test_gesture_columns()
	await _test_gesture_from_any_line()
	await _test_strong_drag()
	await _test_view_during_drag()
	await _test_valid_and_invalid()
	await _test_freeze()
	await _test_restart()
	await _test_dev_level()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ the rules

func _test_rows_together() -> void:
	var board: BoardModel = _board(PLAIN, [[2, 0, 3, 3]])
	_check(MoveRules.find_moved_lines(board, ROW, 0) == _ints([0, 3])
			and MoveRules.find_moved_lines(board, ROW, 3) == _ints([0, 3])
			and MoveRules.find_moved_lines(board, ROW, 1) == _ints([1]), "a worm joins rows 0 and 3, not row 1")
	var before: String = board.to_debug_string()
	_check(MoveSystem.shift_line(board, ROW, 0, 1), "row 0 moves")
	var rows: PackedStringArray = board.to_debug_string().split("\n")
	var old: PackedStringArray = before.split("\n")
	_check(rows[0] == _shifted_text(old[0], 1) and rows[3] == _shifted_text(old[3], 1)
			and rows[1] == old[1] and rows[2] == old[2] and rows[4] == old[4], "rows 0 and 3 by one cell, the others stay")
	var worm: WormConnection = board.get_worms()[0]
	_check(board.find_cell(worm.source) == Vector2i(3, 0) and board.find_cell(worm.target) == Vector2i(4, 3),
			"the worm goes with them")
	var from_target: BoardModel = _board(PLAIN, [[2, 0, 3, 3]])
	MoveSystem.shift_line(from_target, ROW, 3, 1)
	_check(from_target.to_debug_string() == board.to_debug_string(), "the same from the row of the target")
	var back: BoardModel = _board(PLAIN, [[2, 0, 3, 3]])
	MoveSystem.shift_line(back, ROW, 0, -2)
	_check(back.to_debug_string().split("\n")[3] == _shifted_text(old[3], -2), "and the other way")


func _test_columns_together() -> void:
	var board: BoardModel = _board(PLAIN, [[1, 2, 4, 1]])
	_check(MoveRules.find_moved_lines(board, COLUMN, 1) == _ints([1, 4])
			and MoveRules.find_moved_lines(board, COLUMN, 4) == _ints([1, 4]), "a worm joins columns 1 and 4")
	var before: Array = _columns(board)
	MoveSystem.shift_line(board, COLUMN, 4, -1)
	var after: Array = _columns(board)
	_check(after[1] == _shifted_text(before[1], -1) and after[4] == _shifted_text(before[4], -1)
			and after[0] == before[0] and after[2] == before[2] and after[3] == before[3] and after[5] == before[5],
			"columns 1 and 4 together, from either")
	var same: BoardModel = _board(PLAIN, [[1, 2, 4, 1]])
	MoveSystem.shift_line(same, COLUMN, 1, -1)
	_check(same.to_debug_string() == board.to_debug_string(), "symmetric")
	board = _board(PLAIN, [[1, 2, 4, 2]])
	_check(MoveRules.find_moved_lines(board, COLUMN, 1) == _ints([1, 4])
			and MoveRules.find_moved_lines(board, ROW, 2) == _ints([2]), "a worm along a row joins columns, not rows")


func _test_chains() -> void:
	# 0 - 3 - 1 - 4, and 2 alone.
	var board: BoardModel = _board(PLAIN, [[0, 0, 5, 3], [1, 3, 2, 1], [4, 1, 0, 4]])
	var all: bool = true
	for line: int in [0, 1, 3, 4]:
		all = all and MoveRules.find_moved_lines(board, ROW, line) == _ints([0, 1, 3, 4])
	_check(all and MoveRules.find_moved_lines(board, ROW, 2) == _ints([2]), "a chain collects every row from any of them")
	# A circle and two worms between the same rows.
	board = _board(PLAIN, [[0, 0, 1, 1], [2, 1, 3, 2], [4, 2, 5, 0], [1, 0, 0, 1]])
	_check(MoveRules.find_moved_lines(board, ROW, 1) == _ints([0, 1, 2]), "a circle gives every row once")
	var before: String = board.to_debug_string()
	MoveSystem.shift_line(board, ROW, 1, 0)
	_check(board.to_debug_string() == before, "and no row moves twice")
	board = _board(PLAIN, [[0, 0, 1, 0], [2, 0, 3, 0]])
	_check(MoveRules.find_moved_lines(board, ROW, 0) == _ints([0]) and MoveRules.find_moved_lines(board, COLUMN, 0) == _ints([0, 1]),
			"worms inside one row join no rows")
	_check(MoveRules.find_moved_lines(board, ROW, 7).is_empty() and MoveRules.find_moved_lines(board, ROW, -1).is_empty(),
			"no line, no lines")


func _test_ranges() -> void:
	for case: Array in [
		["source at the left edge", [[0, 1, 3, 3]], ROW, 1, Vector2i(0, 2)],
		["source at the right edge", [[5, 1, 3, 3]], ROW, 1, Vector2i(-3, 0)],
		["target nearer to an edge", [[2, 1, 4, 3]], ROW, 3, Vector2i(-2, 1)],
		["ends in the middle", [[2, 1, 3, 3]], ROW, 1, Vector2i(-2, 2)],
		["at the top", [[1, 0, 3, 2]], COLUMN, 3, Vector2i(0, 2)],
		["at the bottom", [[1, 4, 3, 2]], COLUMN, 1, Vector2i(-2, 0)],
		["two worms, the nearest end", [[1, 1, 3, 3], [4, 3, 0, 0]], ROW, 0, Vector2i(0, 1)],
		["ends at both edges", [[0, 2, 5, 4]], ROW, 2, Vector2i(0, 0)],
	]:
		var board: BoardModel = _board(PLAIN, case[1])
		_check(MoveRules.find_offset_range(board, case[2], case[3]) == case[4] and not MoveRules.is_cyclic(board, case[2], case[3]),
				"range with %s: %s" % [case[0], case[4]])
	var board: BoardModel = _board(PLAIN, [[2, 1, 3, 3]])
	_check(MoveRules.find_offset_range(board, ROW, 0).y == MoveRules.UNLIMITED and MoveRules.is_cyclic(board, ROW, 0)
			and MoveRules.clamp_offset(board, ROW, 0, 17.5) == 17.5, "rows without worms are not limited")
	_check(MoveRules.clamp_offset(board, ROW, 1, 9.0) == 2.0 and MoveRules.clamp_offset(board, ROW, 3, -9.0) == -2.0
			and MoveRules.clamp_offset(board, ROW, 1, 1.4) == 1.4, "a drag is clamped to the range")


func _test_shift_refused() -> void:
	var ok: bool = true
	for case: Array in [[[0, 1, 3, 3], ROW, 1, -1], [[5, 1, 3, 3], ROW, 3, 1], [[1, 0, 3, 2], COLUMN, 1, -1],
			[[1, 4, 3, 2], COLUMN, 3, 1], [[2, 1, 3, 3], ROW, 1, 3], [[2, 1, 3, 3], ROW, 1, -6]]:
		var board: BoardModel = _board(PLAIN, [case[0]])
		var tiles: Array[Tile] = _tiles(board)
		ok = ok and not MoveSystem.shift_line(board, case[1], case[2], case[3]) and _tiles(board) == tiles
		ok = ok and not MoveRules.can_shift(board, case[1], case[2], case[3])
		ok = ok and MoveSystem.find_matches_after_shift(board, case[1], case[2], case[3]).is_empty()
	_check(ok, "no shift takes an end over an edge, and nothing moves then")
	var board: BoardModel = _board(PLAIN, [[2, 1, 3, 3]])
	_check(MoveSystem.normalize_offset(board, ROW, -2, 1) == -2 and MoveSystem.normalize_offset(board, ROW, -2, 0) == 4
			and MoveSystem.normalize_offset(board, ROW, -2) == 4, "only worms keep the offset as it is")


func _test_wrap_of_other_apples() -> void:
	var board: BoardModel = _board(PLAIN, [[1, 1, 2, 3]])
	var row: Array = _tiles_of_row(board, 1)
	MoveSystem.shift_line(board, ROW, 1, 3)
	var after: Array = _tiles_of_row(board, 1)
	_check(after[0] == row[3] and after[1] == row[4] and after[2] == row[5] and after[4] == row[1]
			and board.find_cell(board.get_worms()[0].target) == Vector2i(5, 3), "other apples go around, the ends do not")


# ------------------------------------------------------------ preview and moves

## The row of the source goes right by one: R R R in row 0. Row 2 goes with it.
func _test_preview() -> void:
	var rows: Array = ["R R E R", "L G B C", "C B G L", "B L C G"]
	var board: BoardModel = _board(rows, [[2, 0, 1, 2]])
	var text: String = board.to_debug_string()
	var groups: Array[MatchGroup] = MoveSystem.find_matches_after_shift(board, ROW, 2, -1)
	_check(groups.is_empty() and MoveSystem.find_matches_after_shift(board, ROW, 0, 1).size() == 1,
			"the preview sees the group only when both rows are moved the right way")
	groups = MoveSystem.find_matches_after_shift(board, ROW, 2, 1)
	_check(groups.size() == 1 and groups[0].cells.size() == 3 and board.to_debug_string() == text,
			"from the other row the same group, and the board stays")
	# On random boards: the preview is the groups of the board with all joined rows moved.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 12
	var wrong: int = 0
	var both: int = 0
	for i: int in 300:
		var random_rows: Array = []
		for row: int in 5:
			var symbols: PackedStringArray = []
			for col: int in 6:
				symbols.append(["R", "C", "L", "G", "B"][rng.randi_range(0, 4)])
			random_rows.append(" ".join(symbols))
		var source: Vector2i = Vector2i(rng.randi_range(1, 4), rng.randi_range(0, 2))
		var target: Vector2i = Vector2i(rng.randi_range(1, 4), rng.randi_range(3, 4))
		board = _board(random_rows, [[source.x, source.y, target.x, target.y]])
		if not MatchFinder.find_matches(board).is_empty():
			continue
		for offset: int in [-1, 1]:
			var cells: Array = []
			for group: MatchGroup in MoveSystem.find_matches_after_shift(board, ROW, target.y, offset):
				cells.append_array(group.cells)
			var copy: BoardModel = board.copy()
			MoveSystem.shift_line(copy, ROW, source.y, offset)
			var expected: Array = []
			for group: MatchGroup in MatchFinder.find_matches(copy):
				expected.append_array(group.cells)
			cells.sort()
			expected.sort()
			if cells != expected:
				wrong += 1
			var rows_hit: Dictionary = {}
			for cell: Vector2i in cells:
				rows_hit[cell.y] = true
			if rows_hit.has(source.y) and rows_hit.has(target.y):
				both += 1
	_check(wrong == 0 and both > 5, "the preview is the groups of the board with all rows moved (%d in both rows)" % both)


func _test_possible_moves() -> void:
	# Only row 0 left by one makes a group: as a worm row it is offset -1, not 3.
	var board: BoardModel = _board(["C R R E", "R G B L", "B L G C"], [[1, 0, 1, 2]])
	var moves: Array = MoveSystem.find_possible_moves(board).map(_move_array)
	_check(moves.has([ROW, 0, -1]) and not moves.has([ROW, 0, 3]) and not moves.has([ROW, 2, -1]),
			"moves of worm rows go both ways, once for the rows together")
	for move: Array in moves:
		var copy: BoardModel = _board(["C R R E", "R G B L", "B L G C"], [[1, 0, 1, 2]])
		if not MoveSystem.shift_line(copy, move[0], move[1], move[2]) or MatchFinder.find_matches(copy).is_empty():
			_check(false, "move %s" % [move])
	_check(true, "every offered move is allowed and makes a group")


## An independent check: plain text grids, worms as cell pairs.
func _test_random_against_brute_force() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 33
	var wrong: int = 0
	var checked: int = 0
	var limited: int = 0
	while checked < 200:
		var grid: Array = []
		for row: int in 5:
			var line: Array = []
			for col: int in 6:
				line.append(["R", "C", "L", "G", "B"][rng.randi_range(0, 4)])
			grid.append(line)
		var worms: Array = []
		var used: Dictionary = {}
		for i: int in rng.randi_range(1, 3):
			var a: Vector2i = Vector2i(rng.randi_range(0, 5), rng.randi_range(0, 4))
			var b: Vector2i = Vector2i(rng.randi_range(0, 5), rng.randi_range(0, 4))
			if a != b and not used.has(a) and not used.has(b):
				used[a] = true
				used[b] = true
				worms.append([a, b])
		if _grid_has_group(grid):
			continue
		var rows: Array = grid.map(func(line: Array) -> String: return " ".join(PackedStringArray(line)))
		var board: BoardModel = _board(rows, worms.map(func(w: Array) -> Array: return [w[0].x, w[0].y, w[1].x, w[1].y]))
		checked += 1
		var expected: Array = []
		for axis: MoveSystem.Axis in [ROW, COLUMN]:
			var count: int = 5 if axis == ROW else 6
			var length: int = 6 if axis == ROW else 5
			var done: Dictionary = {}
			for line: int in count:
				if done.has(line):
					continue
				var group: Array = _brute_lines(worms, axis, line)
				for g: int in group:
					done[g] = true
				var ends: Array = []
				for w: Array in worms:
					for end: Vector2i in w:
						if (end.y if axis == ROW else end.x) in group:
							ends.append(end.x if axis == ROW else end.y)
				var offsets: Array = range(1, length)
				if not ends.is_empty():
					limited += 1
					offsets = range(-ends.min(), length - ends.max())
					offsets.erase(0)
				for offset: int in offsets:
					if _grid_has_group(_brute_shift(grid, axis, group, offset)):
						expected.append([axis, line, offset])
		if MoveSystem.find_possible_moves(board).map(_move_array) != expected:
			wrong += 1
	_check(wrong == 0 and limited > 150, "moves of 200 random boards with worms agree with brute force")


# ------------------------------------------------------------ the game

func _test_gesture_rows() -> void:
	var game: Game = await _create_game()
	for touch: bool in [false, true]:
		var results: Array = []
		for start: Vector2i in [Vector2i(2, 0), Vector2i(3, 3), Vector2i(5, 0), Vector2i(0, 3)]:
			game.show_board(_board(PLAIN, [[2, 0, 3, 3]]))
			var lines: Array = []
			game.state_changed.connect(func(state: int) -> void:
				if state == S.DRAGGING:
					lines.append(game.board_view._moved_lines.duplicate()), CONNECT_ONE_SHOT)
			_press(game, touch, start)
			_move(game, touch, start, Vector2(1.2, 0))
			results.append([lines, game.board_view._moved_lines.duplicate()])
			game.input_controller.cancel()
		var same: bool = true
		for result: Array in results:
			same = same and result[1] == [0, 3]
		_check(same, "%s: a drag of row 0 or 3, from an end or not, moves both rows" % ["mouse", "touch"][int(touch)])
	game.free()


func _test_gesture_columns() -> void:
	var game: Game = await _create_game()
	var boards: Array = []
	for start: Vector2i in [Vector2i(1, 2), Vector2i(4, 1), Vector2i(1, 4), Vector2i(4, 0)]:
		game.show_board(_board(PLAIN, [[1, 2, 4, 1]]))
		_gesture(game, false, start, Vector2(0, 1.1))
		boards.append(game.board.to_debug_string())
	var expected: BoardModel = _board(PLAIN, [[1, 2, 4, 1]])
	MoveSystem.shift_line(expected, COLUMN, 1, 1)
	_check(boards.count(boards[0]) == 4 and game.board_view._moved_line == BoardView.NO_LINE,
			"columns 1 and 4 move the same from source, target and any cell")
	game.free()


func _test_gesture_from_any_line() -> void:
	var game: Game = await _create_game()
	# 0.2.9: the ends stay off the edges, so the chain has room (-1..1). The old chain
	# touched both edges; such a chain is now refused, checked below.
	var worms: Array = [[1, 0, 4, 3], [1, 3, 2, 1], [4, 1, 1, 4]]
	var seen: Dictionary = {}
	for start: Vector2i in [Vector2i(1, 0), Vector2i(4, 3), Vector2i(2, 1), Vector2i(3, 4), Vector2i(5, 1)]:
		game.show_board(_board(PLAIN, worms))
		_press(game, false, start)
		_move(game, false, start, Vector2(0.4, 0))
		seen[str(game.board_view._moved_lines)] = true
		game.input_controller.cancel()
	_check(seen.size() == 1 and seen.has(str([0, 1, 3, 4])), "a chain moves the same rows from any of them")
	var pinned: Array = [[0, 0, 5, 3], [1, 3, 2, 1], [4, 1, 0, 4]]
	var refused: bool = true
	for start: Vector2i in [Vector2i(0, 0), Vector2i(5, 3), Vector2i(2, 1), Vector2i(3, 4)]:
		game.show_board(_board(PLAIN, pinned))
		var text: String = game.board.to_debug_string()
		_gesture(game, false, start, Vector2(0.4, 0))
		refused = refused and game.state == S.READY and game.board.to_debug_string() == text
		refused = refused and game.board_view.get_flashed_cells().size() == 6
	_check(refused, "a chain with ends at both edges does not start, from any of its rows")
	game.free()


func _test_strong_drag() -> void:
	var game: Game = await _create_game()
	for case: Array in [[[1, 1, 3, 3], Vector2(9.0, 0), 2, ROW], [[1, 1, 3, 3], Vector2(-9.0, 0), -1, ROW],
			[[1, 1, 3, 3], Vector2(0, 9.0), 1, COLUMN], [[1, 0, 3, 3], Vector2(0, -9.0), 0, COLUMN]]:
		game.show_board(_board(PLAIN, [case[0]]))
		var worm: WormConnection = game.board.get_worms()[0]
		var start: Vector2i = Vector2i(case[0][0], case[0][1])
		var size: float = game.board_view.get_cell_size()
		var inside: bool = true
		_press(game, false, start)
		for part: int in range(1, 21):
			_move(game, false, start, case[1] * part / 20.0)
			for end: Vector2 in game.board_view.get_worm_ends(worm.id):
				inside = inside and end.x > 0.0 and end.y > 0.0 and end.x < 6 * size and end.y < 5 * size
		var offset: float = game.board_view._moved_offset
		_release(game, false, start, case[1])
		var moved: Vector2i = game.board.find_cell(worm.source) - start
		_check(inside and offset == case[2] and (moved.x if case[3] == ROW else moved.y) in [case[2], 0],
				"a drag by %s stops at %d, the ends stay on the board" % [case[1], case[2]])
	game.free()


func _test_view_during_drag() -> void:
	var game: Game = await _create_game()
	game.show_board(_board(PLAIN, [[1, 1, 3, 3]]))
	_press(game, false, Vector2i(1, 1))
	_move(game, false, Vector2i(1, 1), Vector2(1.5, 0))
	var view: BoardView = game.board_view
	var step: float = view.get_cell_size()
	var ok: bool = true
	for row: int in [1, 3]:
		for col: int in 6:
			var place: Vector2 = view.get_tile_view(Vector2i(col, row)).position
			ok = ok and is_equal_approx(place.x, fposmod(col + 1.5, 6.0) * step + step * 0.5)
	for row: int in [0, 2, 4]:
		ok = ok and view.get_tile_view(Vector2i(0, row)).position.x == step * 0.5
	var edges: int = 0
	for edge: TileView in view._edge_tiles:
		if edge.visible:
			edges += 1
	_check(ok and edges == 2, "both rows are drawn moved, each with its own tile over the edge")
	game.input_controller.cancel()
	_check(not view._edge_tiles.any(func(edge: TileView) -> bool: return edge.visible)
			and view._moved_lines.is_empty(), "cancel puts everything back")
	game.free()


func _test_valid_and_invalid() -> void:
	var game: Game = await _create_game()
	game.board_view.snap_duration = 0.1
	game.board_view.rollback_duration = 0.1
	# Invalid: rows 1 and 3 one cell right make no group.
	game.show_board(_board(PLAIN, [[1, 1, 3, 3]]))
	var tiles: Array[Tile] = _tiles(game.board)
	var states: Array = []
	game.state_changed.connect(func(state: int) -> void: states.append(S.find_key(state)))
	_gesture(game, false, Vector2i(1, 1), Vector2(1, 0))
	var during: bool = game.state == S.ROLLBACK and _tiles(game.board) == tiles
	for i: int in 30:
		_step(0.02)
	_check(during and _tiles(game.board) == tiles and states == ["DRAGGING", "SNAPPING", "VALIDATING", "ROLLBACK", "READY"],
			"an invalid move puts both rows back at once")
	_check(_view_matches(game), "and the view too")

	# Valid: row 0 right by one makes R R R; row 2 goes with it and stays moved.
	var rows: Array = ["R R E R", "L G B C", "C B G L", "B L C G"]
	game.board_view.snap_duration = 0.0
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(["E", "G", "L"] as Array[String]))
	game.show_board(_board(rows, [[2, 0, 1, 2]]))
	var row_two: Array = _tiles_of_row(game.board, 2)
	var shown: Array = []
	game.state_changed.connect(func(state: int) -> void:
		if state == S.VALIDATING:
			shown.append(_view_matches(game)))
	_gesture(game, false, Vector2i(0, 2), Vector2(1.2, 0))
	_check(shown == [true], "when the move is judged, the view shows both rows moved")
	var after: Array = _tiles_of_row(game.board, 2)
	_check(game.score_system.score > 0 and after[1] == row_two[0] and after[2] == row_two[1] and after[0] == row_two[3],
			"a valid move keeps both rows moved")
	game.free()


func _test_freeze() -> void:
	var game: Game = await _create_game()
	game.show_board(_board(["R C L G B E", "C L G B E R", "L G U~ E R C", "G B E R C L", "B E R C L G"], [[1, 0, 4, 2]]))
	var text: String = game.board.to_debug_string()
	_gesture(game, false, Vector2i(5, 0), Vector2(1, 0))
	_check(game.board.to_debug_string() == text and game.board_view.get_flashed_cells() == ([Vector2i(2, 2)] as Array[Vector2i])
			and not MoveRules.can_move(game.board, ROW, 0), "ice in a joined row keeps both, and shows where")
	game.free()


func _test_restart() -> void:
	var game: Game = await _create_game()
	game.board_view.snap_duration = 0.1
	for touch: bool in [false, true]:
		game.show_board(_board(PLAIN, [[1, 1, 3, 3]]))
		_press(game, touch, Vector2i(1, 1))
		_move(game, touch, Vector2i(1, 1), Vector2(1.5, 0))
		game.restart()
		var clean: bool = game.state == S.READY and game.board_view._moved_lines.is_empty() and _view_matches(game)
		_move(game, touch, Vector2i(1, 1), Vector2(2.0, 0))
		_release(game, touch, Vector2i(1, 1), Vector2(2.0, 0))
		_check(clean and game.state == S.READY and _view_matches(game), "%s: Restart during a joined drag" % ["mouse", "touch"][int(touch)])
	game.free()


func _test_dev_level() -> void:
	var game: Game = await _create_game(LevelConfig.load_from_file("res://levels/level_dev_worm.json"))
	game._generator.set_seed(8)
	game._resolver.super_system.set_seed(8)
	game.score_system.target_score = 1000000000
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 8
	var wrong: int = 0
	var joined: int = 0
	for i: int in 100:
		if game.state != S.READY or game.board.get_worms().size() < 2:
			game.restart()
		var before: BoardModel = game.board.copy()
		var moves: Array = MoveSystem.find_possible_moves(game.board)
		if moves.is_empty():
			game.restart()
			continue
		var move: MoveSystem.Move = moves[rng.randi_range(0, moves.size() - 1)]
		var lines: Array[int] = MoveRules.find_moved_lines(game.board, move.axis, move.line)
		if lines.size() > 1:
			joined += 1
		var start: Vector2i = MoveRules.line_cell(move.axis, lines[rng.randi_range(0, lines.size() - 1)], rng.randi_range(0, 5))
		_gesture(game, rng.randf() < 0.5, start, (Vector2.RIGHT if move.axis == ROW else Vector2.DOWN) * move.offset)
		var expected: BoardModel = before.copy()
		if not MoveSystem.shift_line(expected, move.axis, move.line, move.offset) or game.score_system.score == 0:
			wrong += 1
		for worm: WormConnection in game.board.get_worms():
			var a: Vector2i = game.board.find_cell(worm.source)
			var b: Vector2i = game.board.find_cell(worm.target)
			if a == Vector2i(-1, -1) or b == Vector2i(-1, -1):
				wrong += 1
		if not MatchFinder.find_matches(game.board).is_empty():
			wrong += 1
	_check(wrong == 0 and joined > 20, "100 moves of the dev level by gestures (%d of joined lines)" % joined)
	game.free()


# ------------------------------------------------------------ helpers

func _brute_lines(worms: Array, axis: MoveSystem.Axis, line: int) -> Array:
	var lines: Array = [line]
	var grown: bool = true
	while grown:
		grown = false
		for w: Array in worms:
			var a: int = w[0].y if axis == ROW else w[0].x
			var b: int = w[1].y if axis == ROW else w[1].x
			if a in lines and b not in lines:
				lines.append(b)
				grown = true
			elif b in lines and a not in lines:
				lines.append(a)
				grown = true
	return lines


func _brute_shift(grid: Array, axis: MoveSystem.Axis, lines: Array, offset: int) -> Array:
	var result: Array = grid.duplicate(true)
	var height: int = grid.size()
	var width: int = grid[0].size()
	for line: int in lines:
		if axis == ROW:
			for col: int in width:
				result[line][posmod(col + offset, width)] = grid[line][col]
		else:
			for row: int in height:
				result[posmod(row + offset, height)][line] = grid[row][line]
	return result


func _grid_has_group(grid: Array) -> bool:
	for row: int in grid.size():
		for col: int in grid[row].size():
			var same: int = 0
			for d: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				var r: int = row + d.y
				var c: int = col + d.x
				if r >= 0 and c >= 0 and r < grid.size() and c < grid[row].size() and grid[r][c] == grid[row][col]:
					same += 1
			if same >= 2:
				return true
	return false


func _move_array(move: MoveSystem.Move) -> Array:
	return [move.axis, move.line, move.offset]


func _shifted_text(text: String, offset: int) -> String:
	var symbols: PackedStringArray = text.split(" ")
	var result: PackedStringArray = symbols.duplicate()
	for i: int in symbols.size():
		result[posmod(i + offset, symbols.size())] = symbols[i]
	return " ".join(result)


func _columns(board: BoardModel) -> Array:
	var result: Array = []
	for col: int in board.get_width():
		var symbols: PackedStringArray = []
		for row: int in board.get_height():
			symbols.append(board.get_tile(col, row).to_debug_string())
		result.append(" ".join(symbols))
	return result


func _tiles_of_row(board: BoardModel, row: int) -> Array:
	var result: Array = []
	for col: int in board.get_width():
		result.append(board.get_tile(col, row))
	return result


func _board(rows: Array, worms: Array = []) -> BoardModel:
	var entries: Array = []
	for worm: Array in worms:
		entries.append({"source": [worm[0], worm[1]], "target": [worm[2], worm[3]]})
	var board: BoardModel = BoardSerializer.from_data({"rows": rows, "worms": entries})
	assert(board != null and board.get_worms().size() == worms.size())
	return board


func _ints(list: Array) -> Array[int]:
	var result: Array[int] = []
	result.assign(list)
	return result


func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			tiles.append(board.get_tile(col, row))
	return tiles


func _view_matches(game: Game) -> bool:
	for row: int in game.board.get_height():
		for col: int in game.board.get_width():
			var view: TileView = game.board_view.get_tile_view(Vector2i(col, row))
			var tile: Tile = game.board.get_tile(col, row)
			if view == null or view.tile_id != tile.id:
				return false
			if view.get_global_transform_with_canvas().origin.distance_to(game.board_view.cell_to_screen(Vector2i(col, row))) > 0.1:
				return false
	return true


func _create_game(level: LevelConfig = null) -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	game.level = level
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.score_system.target_score = 1000000
	return game


func _step(seconds: float) -> void:
	for tween: Tween in get_processed_tweens():
		if tween.is_valid() and tween.is_running():
			tween.custom_step(seconds)


func _gesture(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	_press(game, touch, cell)
	_move(game, touch, cell, cells * 0.5)
	_move(game, touch, cell, cells)
	_release(game, touch, cell, cells)


func _press(game: Game, touch: bool, cell: Vector2i) -> void:
	_button(touch, game.board_view.cell_to_screen(cell), true)


func _release(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	_button(touch, game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size(), false)


func _button(touch: bool, position: Vector2, pressed: bool) -> void:
	if touch:
		var event: InputEventScreenTouch = InputEventScreenTouch.new()
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)
	else:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)


func _move(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	var position: Vector2 = game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size()
	if touch:
		var event: InputEventScreenDrag = InputEventScreenDrag.new()
		event.position = position
		root.push_input(event, true)
	else:
		var event: InputEventMouseMotion = InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		event.position = position
		root.push_input(event, true)


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
