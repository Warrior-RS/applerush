extends SceneTree
## Run: godot --headless --path . --script res://tests/test_preview_finder.gd
##
## The preview and the search for moves with every mechanic of 0.2. All boards are fixed;
## random boards come from fixed seeds. Worms are [source col, row, target col, row].

const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
const S: Dictionary = GameStateMachine.State

## Row 0 right by one: R at (1, 0) makes an L with (1, 1) and (2, 1).
const L_BOARD: Array = ["R C L G B E", "C R R B E L", "L G B E R C", "G B E R C L"]
## Row 1 by -3: R R under R R, a square.
const SQUARE_BOARD: Array = ["R R C L G B", "C L G R R E", "L G B E C R", "G B E C L G"]
## Row 1 by -3: R at (1, 1) joins two pairs into a snake of five.
const SNAKE_BOARD: Array = ["R R C L G B", "C L G B R E", "L R R E C G", "G B E C L R"]
## Column 0 by 1: R at (0, 0) would touch (5, 0) and (5, 1) only across the edge.
const EDGE_BOARD: Array = ["C L G B E R", "L G B E C R", "G B E C L G", "R E C L G B"]
## Rows 0 and 2 joined; both by -1: R wraps to (5, 0) and makes an L.
const WORM_BOARD: Array = ["R C L G B E", "C L G B R R", "L G B E C L", "G B E C L G"]
const WORM: Array = [2, 0, 3, 2]

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_shapes()
	_test_no_group_across_edges()
	_test_finder_finds_move()
	_test_finder_respects_rules()
	_test_fixed_boards()
	_test_limits()
	_test_performance()
	await _test_preview_plain()
	await _test_preview_worm()
	await _test_preview_worm_and_ice()
	await _test_preview_goes_at_once()
	await _test_preview_shapes_in_game()
	await _test_no_super_targets()
	await _test_preview_is_commit()
	await _test_game_no_moves()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ the finder

func _test_shapes() -> void:
	for case: Array in [
		["an L", L_BOARD, 0, 1, [Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1)]],
		["a square", SQUARE_BOARD, 1, -3, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]],
		["a snake", SNAKE_BOARD, 1, -3, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)]],
	]:
		var board: BoardModel = _board(case[1])
		var groups: Array[MatchGroup] = MoveSystem.find_matches_after_shift(board, ROW, case[2], case[3])
		_check(groups.size() == 1 and _sorted(groups[0].cells) == _sorted(_cells(case[4]))
				and _sorted(groups[0].cells) == _sorted(_brute_group_cells(_shift_rows(case[1], ROW, [case[2]], case[3]))),
				"%s is one group of %d" % [case[0], case[4].size()])


func _test_no_group_across_edges() -> void:
	var board: BoardModel = _board(EDGE_BOARD)
	_check(MoveSystem.find_matches_after_shift(board, COLUMN, 0, 1).is_empty()
			and not _has(MoveSystem.find_possible_moves(board), [COLUMN, 0, 1]),
			"R at the left edge does not join R R at the right edge")
	var direct: BoardModel = _board(["R L G B E R", "C G B E C R", "L B E C L G"])
	var columns: BoardModel = _board(["R L G", "C G B", "L B E", "G E C", "R C R"])
	_check(MatchFinder.find_matches(direct).is_empty() and MatchFinder.find_matches(columns).is_empty(),
			"no group around a row or a column")


func _test_finder_finds_move() -> void:
	for case: Array in [[L_BOARD, [ROW, 0, 1]], [SQUARE_BOARD, [ROW, 1, 3]], [SNAKE_BOARD, [ROW, 1, 3]]]:
		var board: BoardModel = _board(case[0])
		var moves: Array[MoveSystem.Move] = MoveSystem.find_possible_moves(board)
		_check(_has(moves, case[1]) and _moves(moves) == _brute_moves(case[0], [], []),
				"the finder finds %s and every other move" % [case[1]])
	var board: BoardModel = _board(WORM_BOARD, [WORM])
	var hint: MoveSystem.Move = MoveFinder.find_hint(board)
	_check(_has(MoveSystem.find_possible_moves(board), [ROW, 0, -1]) and hint != null
			and _moves([hint]) == [_moves(MoveSystem.find_possible_moves(board))[0]]
			and MoveRules.evaluate(board, hint.axis, hint.line).allows(hint.offset)
			and not MoveSystem.find_matches_after_shift(board, hint.axis, hint.line, hint.offset).is_empty(),
			"a worm move back by one, and the hint is the first move")
	_check(MoveFinder.find_hint(_board(["R C L", "G B E", "L R C"])) == null, "no hint without a move")


func _test_finder_respects_rules() -> void:
	# Without the worm the row goes around: 5 is the same as -1.
	var plain: Array = _moves(MoveSystem.find_possible_moves(_board(WORM_BOARD)))
	# The end at column 0 forbids going left.
	var bound: Array = _moves(MoveSystem.find_possible_moves(_board(WORM_BOARD, [[0, 2, 3, 0]])))
	var frozen_rows: Array = WORM_BOARD.duplicate()
	frozen_rows[2] = "L G U~ E C L"
	var frozen: Array = _moves(MoveSystem.find_possible_moves(_board(frozen_rows, [WORM])))
	_check(plain.has([ROW, 0, 5]) and not bound.any(func(m: Array) -> bool: return m[0] == ROW and m[1] == 0 and m[2] < 0),
			"no move takes a worm end over the edge")
	_check(not frozen.any(func(m: Array) -> bool: return m[0] == ROW and m[1] in [0, 2])
			and not frozen.any(func(m: Array) -> bool: return m[0] == COLUMN and m[1] == 2)
			and frozen == _brute_moves(frozen_rows, [WORM], [Vector2i(2, 2)]), "no move of lines held by ice")
	_check(bound == _brute_moves(WORM_BOARD, [[0, 2, 3, 0]], []), "and both agree with brute force")


## Fixed boards with a known answer, then boards from fixed seeds against brute force.
func _test_fixed_boards() -> void:
	var cases: Array = [
		["two colors in stripes", ["R C R C", "C R C R", "R C R C"], [], false],
		["two of each color at most", ["R C L", "G B E", "L R C"], [], true],
		["only move held by ice", ["R C B B", "U G C U~", "U B C L"], [[2, 1, 1, 0]], true],
		["the same without ice", ["R C B B", "U G C U", "U B C L"], [[2, 1, 1, 0]], false],
		["worm pinned at both edges", ["R C L G", "C L G B", "G R R E"], [[0, 0, 3, 2]], null],
		["L board", L_BOARD, [], false],
		["edge board", EDGE_BOARD, [], null],
	]
	for case: Array in cases:
		var ice: Array = []
		for row: int in case[1].size():
			var symbols: PackedStringArray = case[1][row].split(" ")
			for col: int in symbols.size():
				if symbols[col].ends_with("~"):
					ice.append(Vector2i(col, row))
		var board: BoardModel = _board(case[1], case[2])
		var dead: bool = _brute_moves(case[1], case[2], ice).is_empty()
		_check(MoveFinder.is_dead(board) == dead and (case[3] == null or dead == case[3]),
				"%s: %s" % [case[0], "NO MOVES" if dead else "has a move"])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2010
	var wrong: int = 0
	var dead_count: int = 0
	var boards: int = 0
	while boards < 300:
		var size: Vector2i = [Vector2i(4, 3), Vector2i(5, 4), Vector2i(8, 6), Vector2i(9, 7)][boards % 4]
		var symbols: Array = ["R", "C", "L", "G", "B", "E", "U"]
		var rows: Array = []
		var ice: Array = []
		for row: int in size.y:
			var line: PackedStringArray = []
			for col: int in size.x:
				var symbol: String = symbols[rng.randi_range(0, symbols.size() - 1)]
				if symbol == "U" and rng.randf() < 0.4:
					symbol = "U~"
					ice.append(Vector2i(col, row))
				line.append(symbol)
			rows.append(" ".join(line))
		if not _brute_group_cells(rows).is_empty():
			continue
		var worms: Array = []
		var used: Dictionary = {}
		for i: int in rng.randi_range(0, 3):
			var a: Vector2i = Vector2i(rng.randi_range(0, size.x - 1), rng.randi_range(0, size.y - 1))
			var b: Vector2i = Vector2i(rng.randi_range(0, size.x - 1), rng.randi_range(0, size.y - 1))
			if a != b and not used.has(a) and not used.has(b) and _symbol(rows, a)[0] != "U" and _symbol(rows, b)[0] != "U":
				used[a] = true
				used[b] = true
				worms.append([a.x, a.y, b.x, b.y])
		boards += 1
		var board: BoardModel = _board(rows, worms)
		var expected: Array = _brute_moves(rows, worms, ice)
		if expected.is_empty():
			dead_count += 1
		if _moves(MoveSystem.find_possible_moves(board)) != expected or MoveFinder.is_dead(board, 0, 0) != expected.is_empty():
			wrong += 1
		if MoveSystem.has_possible_move(board) == expected.is_empty():
			wrong += 1
	_check(wrong == 0 and dead_count > 20 and dead_count < 280,
			"300 boards of 4x3 to 9x7 with ice and worms: moves and NO MOVES agree with brute force (%d dead)" % dead_count)


func _test_limits() -> void:
	var dead: BoardModel = _board(["R C L", "G B E", "L R C"])
	var stopped: MoveFinder.Result = MoveFinder.search(dead, 1, 3, 0)
	var full: MoveFinder.Result = MoveFinder.search(dead, 1, 0, 0)
	_check(not stopped.complete and stopped.shifts_tried == 3 and not stopped.is_dead()
			and full.complete and full.is_dead() and full.shifts_tried == 12 and not MoveFinder.is_dead(dead, 3, 0),
			"a search stopped by its limit is never NO MOVES")
	var again: MoveFinder.Result = MoveFinder.search(_board(L_BOARD), 0, 0, 0)
	_check(_moves(again.moves) == _moves(MoveFinder.search(_board(L_BOARD), 0, 0, 0).moves) and again.complete,
			"the same board gives the same moves in the same order")


func _test_performance() -> void:
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(77)
	var colors: Array[Tile.AppleColor] = []
	colors.assign(Tile.AppleColor.values().slice(0, 9))
	for size: Vector2i in [Vector2i(8, 6), Vector2i(9, 7)]:
		var worst: int = 0
		var total: int = 0
		for i: int in 20:
			var board: BoardModel = generator.generate(size.x, size.y, colors, 4)
			for w: int in 3:
				board.add_worm(board.get_tile(w * 2, w % size.y), board.get_tile(w * 2 + 1, size.y - 1 - w))
			var started: int = Time.get_ticks_usec()
			var result: MoveFinder.Result = MoveFinder.search(board, 0, 0, 0)
			var spent: int = Time.get_ticks_usec() - started
			worst = maxi(worst, spent)
			total += spent
			if not result.complete:
				worst = 1 << 30
		print("     %dx%d: every move of a board in %.1f ms on average, %.1f ms at most"
				% [size.x, size.y, total / 20000.0, worst / 1000.0])
		_check(worst < 100000, "%dx%d: a full search under 100 ms" % [size.x, size.y])


# ------------------------------------------------------------ the preview in the game

func _test_preview_plain() -> void:
	var game: Game = await _create_game()
	game.show_board(_board(L_BOARD))
	_press(game, Vector2i(3, 0))
	_move(game, Vector2i(3, 0), Vector2(1.1, 0))
	var expected: Array[Vector2i] = _sorted(_cells([Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1)]))
	_check(_sorted(game.board_view.get_highlighted_cells()) == expected and game.board.to_debug_string() == "\n".join(L_BOARD),
			"plain drag: the L lights up, the board stays")
	game.input_controller.cancel()
	game.free()


func _test_preview_worm() -> void:
	var game: Game = await _create_game()
	for start: Vector2i in [Vector2i(4, 2), Vector2i(1, 0)]:
		game.show_board(_board(WORM_BOARD, [WORM]))
		_press(game, start)
		_move(game, start, Vector2(-1.1, 0))
		var expected: Array[Vector2i] = _sorted(_brute_group_cells(_shift_rows(WORM_BOARD, ROW, [0, 2], -1)))
		_check(not expected.is_empty() and expected.has(Vector2i(5, 0))
				and _sorted(game.board_view.get_highlighted_cells()) == expected,
				"worm drag by -1 from row %d: the groups of both rows moved" % start.y)
		game.input_controller.cancel()
	game.free()


func _test_preview_worm_and_ice() -> void:
	var game: Game = await _create_game()
	var frozen_rows: Array = WORM_BOARD.duplicate()
	frozen_rows[2] = "L G U~ E C L"
	game.show_board(_board(frozen_rows, [WORM]))
	_press(game, Vector2i(4, 2))
	_move(game, Vector2i(4, 2), Vector2(-1.1, 0))
	_check(game.board_view.get_highlighted_cells().is_empty() and game.state == S.READY,
			"worm and ice: nothing moves, nothing lights up")
	game.input_controller.cancel()
	var other: Array = WORM_BOARD.duplicate()
	other[3] = "G U~ E C L G"
	game.show_board(_board(other, [WORM]))
	_press(game, Vector2i(4, 2))
	_move(game, Vector2i(4, 2), Vector2(-1.1, 0))
	_check(_sorted(game.board_view.get_highlighted_cells()) == _sorted(_brute_group_cells(_shift_rows(other, ROW, [0, 2], -1))),
			"ice in a row outside the worm: the preview as usual")
	game.input_controller.cancel()
	game.free()


func _test_preview_goes_at_once() -> void:
	var game: Game = await _create_game()
	game.show_board(_board(L_BOARD))
	var seen: Array = []
	var expected: Array = []
	_press(game, Vector2i(3, 0))
	for offset: float in [0.3, 1.0, 0.4, 0.6, 1.4, 2.6, 3.0, 0.9, -0.2, -2.0]:
		_move(game, Vector2i(3, 0), Vector2(offset, 0))
		seen.append(_sorted(game.board_view.get_highlighted_cells()))
		expected.append(_sorted(_brute_group_cells(_shift_rows(L_BOARD, ROW, [0], roundi(offset)))))
	var lit_and_dark: bool = expected.any(func(c: Array) -> bool: return c.is_empty()) 			and expected.any(func(c: Array) -> bool: return not c.is_empty())
	_check(seen == expected and lit_and_dark, "after every motion exactly the groups of that offset, dark at once without one")
	game.input_controller.cancel()
	_check(game.board_view.get_highlighted_cells().is_empty(), "and on cancel")
	game.free()


func _test_preview_shapes_in_game() -> void:
	var game: Game = await _create_game()
	for case: Array in [["square", SQUARE_BOARD, 4], ["snake", SNAKE_BOARD, 5]]:
		game.show_board(_board(case[1]))
		_press(game, Vector2i(3, 1))
		_move(game, Vector2i(3, 1), Vector2(-3.1, 0))
		var lit: Array[Vector2i] = game.board_view.get_highlighted_cells()
		_check(lit.size() == case[2] and _sorted(lit) == _sorted(_brute_group_cells(_shift_rows(case[1], ROW, [1], -3))),
				"the %s lights up as one group" % case[0])
		game.input_controller.cancel()
	game.free()


## A RED SUPER in the group would take its 8 neighbours.
func _test_no_super_targets() -> void:
	var game: Game = await _create_game()
	for symbol: String in ["R*"]:
		var rows: Array = L_BOARD.duplicate()
		rows[1] = "C R %s B E L" % symbol
		game.show_board(_board(rows))
		_press(game, Vector2i(3, 0))
		_move(game, Vector2i(3, 0), Vector2(1.1, 0))
		var lit: Array[Vector2i] = _sorted(game.board_view.get_highlighted_cells())
		_check(lit == _sorted(_cells([Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1)])),
				"%s in the group: only the group lights up, not what it would take" % symbol)
		_release(game, Vector2i(3, 0), Vector2(1.1, 0))
		_check(game.board_view.get_flashed_cells().size() > 3, "after release the effect does take more")
	game.free()


func _test_preview_is_commit() -> void:
	var game: Game = await _create_game()
	for case: Array in [[L_BOARD, [], Vector2i(3, 0), 1.0], [SNAKE_BOARD, [], Vector2i(3, 1), -3.0], [WORM_BOARD, [WORM], Vector2i(4, 2), -1.0]]:
		game.show_board(_board(case[0], case[1]))
		var removed: Array = []
		var listener: Callable = func(state: int) -> void:
			if state == S.MATCH_REMOVAL and removed.is_empty():
				for group: MatchGroup in game.current_matches:
					removed.append_array(group.cells)
		game.state_changed.connect(listener)
		_press(game, case[2])
		_move(game, case[2], Vector2(case[3] + 0.1, 0))
		var lit: Array[Vector2i] = _sorted(game.board_view.get_highlighted_cells())
		_release(game, case[2], Vector2(case[3] + 0.1, 0))
		game.state_changed.disconnect(listener)
		_check(not lit.is_empty() and lit == _sorted(_cells(removed)), "what lit up is what goes (%d cells)" % lit.size())
	game.free()


func _test_game_no_moves() -> void:
	var game: Game = await _create_game()
	var dead: BoardModel = _board(["R C L", "G B E", "L R C"])
	game.move_search_max_shifts = 3
	_check(not game._is_dead(dead), "a stopped search does not end the game")
	game.move_search_max_shifts = MoveFinder.DEFAULT_MAX_SHIFTS
	_check(game._is_dead(dead) and not game._is_dead(_board(L_BOARD)), "a full one does")
	game.free()


# ------------------------------------------------------------ brute force

func _grid(rows: Array) -> Array:
	return rows.map(func(text: String) -> Array: return Array(text.split(" ")).map(func(s: String) -> String: return s[0]))


func _symbol(rows: Array, cell: Vector2i) -> String:
	return rows[cell.y].split(" ")[cell.x]


func _shift_rows(rows: Array, axis: MoveSystem.Axis, lines: Array, offset: int) -> Array:
	var grid: Array = []
	for text: String in rows:
		grid.append(Array(text.split(" ")))
	var result: Array = grid.duplicate(true)
	for line: int in lines:
		if axis == ROW:
			for col: int in grid[0].size():
				result[line][posmod(col + offset, grid[0].size())] = grid[line][col]
		else:
			for row: int in grid.size():
				result[posmod(row + offset, grid.size())][line] = grid[row][line]
	return result.map(func(line: Array) -> String: return " ".join(PackedStringArray(line)))


## The cells of all groups: plain flood fill by the first letter.
func _brute_group_cells(rows: Array) -> Array[Vector2i]:
	var grid: Array = _grid(rows)
	var result: Array[Vector2i] = []
	var seen: Dictionary = {}
	for row: int in grid.size():
		for col: int in grid[0].size():
			if seen.has(Vector2i(col, row)):
				continue
			var area: Array[Vector2i] = [Vector2i(col, row)]
			seen[Vector2i(col, row)] = true
			var i: int = 0
			while i < area.size():
				for d: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
					var next: Vector2i = area[i] + d
					if next.x >= 0 and next.y >= 0 and next.x < grid[0].size() and next.y < grid.size() \
							and not seen.has(next) and grid[next.y][next.x] == grid[row][col]:
						seen[next] = true
						area.append(next)
				i += 1
			if area.size() >= 3:
				result.append_array(area)
	return result


func _brute_lines(worms: Array, axis: MoveSystem.Axis, line: int) -> Array:
	var lines: Array = [line]
	var grown: bool = true
	while grown:
		grown = false
		for w: Array in worms:
			var a: int = w[1] if axis == ROW else w[0]
			var b: int = w[3] if axis == ROW else w[2]
			if a in lines and b not in lines:
				lines.append(b)
				grown = true
			elif b in lines and a not in lines:
				lines.append(a)
				grown = true
	lines.sort()
	return lines


func _brute_moves(rows: Array, worms: Array, ice: Array) -> Array:
	var width: int = rows[0].split(" ").size()
	var height: int = rows.size()
	var moves: Array = []
	for axis: MoveSystem.Axis in [ROW, COLUMN]:
		var length: int = width if axis == ROW else height
		var done: Dictionary = {}
		for line: int in (height if axis == ROW else width):
			if done.has(line):
				continue
			var lines: Array = _brute_lines(worms, axis, line)
			for l: int in lines:
				done[l] = true
			if ice.any(func(c: Vector2i) -> bool: return (c.y if axis == ROW else c.x) in lines):
				continue
			var ends: Array = []
			for w: Array in worms:
				for end: Vector2i in [Vector2i(w[0], w[1]), Vector2i(w[2], w[3])]:
					if (end.y if axis == ROW else end.x) in lines:
						ends.append(end.x if axis == ROW else end.y)
			var offsets: Array = range(1, length) if ends.is_empty() else range(-ends.min(), length - ends.max())
			offsets.erase(0)
			for offset: int in offsets:
				if not _brute_group_cells(_shift_rows(rows, axis, lines, offset)).is_empty():
					moves.append([axis, line, offset])
	return moves


# ------------------------------------------------------------ helpers

func _board(rows: Array, worms: Array = []) -> BoardModel:
	var entries: Array = []
	for worm: Array in worms:
		entries.append({"source": [worm[0], worm[1]], "target": [worm[2], worm[3]]})
	var board: BoardModel = BoardSerializer.from_data({"rows": rows, "worms": entries})
	assert(board != null and board.get_worms().size() == worms.size() and MatchFinder.find_matches(board).is_empty())
	return board


func _moves(moves: Array) -> Array:
	return moves.map(func(m: MoveSystem.Move) -> Array: return [m.axis, m.line, m.offset])


func _has(moves: Array, move: Array) -> bool:
	return _moves(moves).has(move)


func _cells(list: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(list)
	return result


func _sorted(list: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = _cells(list)
	result.sort()
	return result


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	game.cascade_diagnostics = false
	root.add_child(game)
	await process_frame
	await process_frame
	game.resolve_pause = 0.0
	game.board_view.snap_duration = 0.0
	game.board_view.rollback_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.score_system.target_score = 1000000
	return game


func _press(game: Game, cell: Vector2i) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = game.board_view.cell_to_screen(cell)
	event.pressed = true
	root.push_input(event, true)


func _release(game: Game, cell: Vector2i, cells: Vector2) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size()
	event.pressed = false
	root.push_input(event, true)


func _move(game: Game, cell: Vector2i, cells: Vector2) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size()
	root.push_input(event, true)


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
