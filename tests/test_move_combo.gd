extends SceneTree
## Run: godot --headless --path . --script res://tests/test_move_combo.gd
##
## Worms and ice together. Boards are written as in BoardSerializer; worms as
## [source col, row, target col, row].

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
const S: Dictionary = GameStateMachine.State
const V: Dictionary = MoveRules.Verdict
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
	_test_pipeline()
	_test_worm_without_ice()
	_test_ice_on_main_line()
	_test_ice_on_remote_line()
	_test_stricter()
	_test_pinned()
	_test_one_source()
	_test_random_against_brute_force()
	_test_start_boards()
	await _test_gestures_from_every_line()
	await _test_gestures_and_finder_agree()
	await _test_no_moves()
	await _test_commit_and_rollback()
	await _test_restart_during_drag()
	await _test_mixed_level()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ the rules

func _test_pipeline() -> void:
	var board: BoardModel = _board(_with_ice(PLAIN, [Vector2i(3, 3)]), [[1, 0, 4, 3], [2, 3, 2, 1]])
	var options: MoveRules.Options = MoveRules.evaluate(board, ROW, 1)
	_check(options.lines == _ints([0, 1, 3]) and options.verdict == V.FROZEN
			and options.frozen_cells == _cells([Vector2i(3, 3)]) and options.worm_ends.size() == 4
			and options.back == 0 and options.forward == 0 and not options.can_move() and not options.allows(0)
			and options.get_blockers() == _cells([Vector2i(3, 3)]) and options.clamp(2.5) == 0.0,
			"one evaluation: lines, ice, worm ends, verdict")
	options = MoveRules.evaluate(board, ROW, 2)
	_check(options.lines == _ints([2]) and options.verdict == V.FREE and options.is_cyclic()
			and options.allows(-17) and options.clamp(9.5) == 9.5 and options.get_blockers().is_empty(), "a free row")
	options = MoveRules.evaluate(board, COLUMN, 1)
	_check(options.lines == _ints([1, 4]) and options.verdict == V.LIMITED and options.back == 0
			and options.forward == 1 and options.allows(1) and not options.allows(-1) and options.clamp(-3.0) == 0.0,
			"columns limited by worms")
	_check(MoveRules.evaluate(board, ROW, 9).verdict == V.NO_LINE and not MoveRules.evaluate(board, COLUMN, -1).can_move(),
			"no line")
	var text: String = board.to_debug_string()
	for axis: MoveSystem.Axis in [ROW, COLUMN]:
		for line: int in 6:
			MoveRules.evaluate(board, axis, line)
	_check(board.to_debug_string() == text and board.get_worms().size() == 2, "evaluating changes nothing")


func _test_worm_without_ice() -> void:
	var board: BoardModel = _board(PLAIN, [[2, 0, 3, 3]])
	var options: MoveRules.Options = MoveRules.evaluate(board, ROW, 3)
	_check(options.lines == _ints([0, 3]) and options.verdict == V.LIMITED and options.back == -2
			and options.forward == 2, "worm without ice: as in 0.2.8")
	var plain: BoardModel = _board(PLAIN)
	_check(MoveRules.evaluate(plain, ROW, 3).verdict == V.FREE and MoveRules.evaluate(plain, ROW, 3).lines == _ints([3]),
			"no worm, no ice: free")


func _test_ice_on_main_line() -> void:
	for start: int in [1, 3]:
		var board: BoardModel = _board(_with_ice(PLAIN, [Vector2i(5, 1)]), [[2, 1, 3, 3]])
		var tiles: Array[Tile] = _tiles(board)
		var options: MoveRules.Options = MoveRules.evaluate(board, ROW, start)
		_check(options.verdict == V.FROZEN and options.lines == _ints([1, 3])
				and not MoveSystem.shift_line(board, ROW, start, 1) and _tiles(board) == tiles,
				"ice in row 1 holds rows 1 and 3, from row %d" % start)


func _test_ice_on_remote_line() -> void:
	# 0 - 2 - 4 by worms; the ice is in row 4, the gesture in row 0.
	var rows: Array = _with_ice(PLAIN, [Vector2i(0, 4)])
	for start: int in [0, 2, 4]:
		var board: BoardModel = _board(rows, [[1, 0, 2, 2], [4, 2, 3, 4]])
		_check(MoveRules.evaluate(board, ROW, start).verdict == V.FROZEN
				and MoveRules.evaluate(board, ROW, start).get_blockers() == _cells([Vector2i(0, 4)]),
				"ice two worms away holds the whole chain, from row %d" % start)
	var board: BoardModel = _board(rows, [[1, 0, 2, 2], [4, 2, 3, 4]])
	_check(MoveRules.evaluate(board, ROW, 1).verdict == V.FREE and MoveRules.evaluate(board, ROW, 3).verdict == V.FREE,
			"rows outside the chain stay free")
	_check(MoveRules.evaluate(board, COLUMN, 0).verdict == V.FROZEN and MoveRules.evaluate(board, COLUMN, 1).verdict == V.LIMITED,
			"columns: the ice holds its own; the worm columns are only limited")


func _test_stricter() -> void:
	# The worm would allow 0..2, the ice allows nothing.
	var board: BoardModel = _board(_with_ice(PLAIN, [Vector2i(4, 3)]), [[0, 1, 3, 3]])
	var worms_only: Vector2i = MoveRules.find_offset_range(board, ROW, 1)
	var options: MoveRules.Options = MoveRules.evaluate(board, ROW, 1)
	_check(worms_only == Vector2i(0, 2) and options.verdict == V.FROZEN and options.back == 0 and options.forward == 0,
			"ice and a worm bound together: the ice wins")
	board = _board(_with_ice(PLAIN, [Vector2i(4, 2)]), [[0, 1, 3, 3]])
	options = MoveRules.evaluate(board, ROW, 1)
	_check(options.verdict == V.LIMITED and options.back == 0 and options.forward == 2, "ice elsewhere: the worm bound stays")


func _test_pinned() -> void:
	var board: BoardModel = _board(PLAIN, [[0, 2, 5, 4]])
	var options: MoveRules.Options = MoveRules.evaluate(board, ROW, 4)
	_check(options.verdict == V.PINNED and not options.can_move() and options.lines == _ints([2, 4])
			and _sorted(options.get_blockers()) == _cells([Vector2i(0, 2), Vector2i(5, 4)]), "ends at both edges pin the rows")
	_check(not MoveSystem.has_possible_move(_board(["R R C", "L G R", "B E B"], [[0, 1, 2, 1]]))
			or MoveRules.evaluate(_board(["R R C", "L G R", "B E B"], [[0, 1, 2, 1]]), ROW, 1).verdict == V.PINNED,
			"a pinned row offers no move")


## The rules of movement live in MoveRules only.
func _test_one_source() -> void:
	var users: Array = []
	# BoardView draws ice and worms but decides nothing about moving.
	for path: String in ["board/move_system", "input/input_controller", "game/game"]:
		var text: String = FileAccess.get_file_as_string("res://scripts/%s.gd" % path)
		text = text.replace("frozen_blue_chance", "").replace("start_frozen", "")
		if "frozen" in text or "worm_id" in text or "get_worm" in text:
			users.append(path)
	_check(users.is_empty(), "no other module decides about ice or worms in a move %s" % [users])


## An independent check of every line: plain grids, worms as cell pairs, ice as cells.
func _test_random_against_brute_force() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 91
	var wrong: int = 0
	var counted: Dictionary = {}
	var moves_wrong: int = 0
	var boards: int = 0
	while boards < 250:
		var grid: Array = []
		var ice: Array = []
		for row: int in 5:
			var line: Array = []
			for col: int in 6:
				var symbol: String = ["R", "C", "L", "G", "B", "U"][rng.randi_range(0, 5)]
				if symbol == "U" and rng.randf() < 0.3:
					ice.append(Vector2i(col, row))
				line.append(symbol)
			grid.append(line)
		var worms: Array = []
		var used: Dictionary = {}
		for i: int in rng.randi_range(0, 3):
			var a: Vector2i = Vector2i(rng.randi_range(0, 5), rng.randi_range(0, 4))
			var b: Vector2i = Vector2i(rng.randi_range(0, 5), rng.randi_range(0, 4))
			if a != b and not used.has(a) and not used.has(b) and grid[a.y][a.x] != "U" and grid[b.y][b.x] != "U":
				used[a] = true
				used[b] = true
				worms.append([a, b])
		if _grid_has_group(grid):
			continue
		boards += 1
		var rows: Array = []
		for row: int in 5:
			var symbols: PackedStringArray = []
			for col: int in 6:
				symbols.append(grid[row][col] + ("~" if Vector2i(col, row) in ice else ""))
			rows.append(" ".join(symbols))
		var board: BoardModel = _board(rows, worms.map(func(w: Array) -> Array: return [w[0].x, w[0].y, w[1].x, w[1].y]))
		var expected_moves: Array = []
		for axis: MoveSystem.Axis in [ROW, COLUMN]:
			var length: int = 6 if axis == ROW else 5
			var done: Dictionary = {}
			for line: int in (5 if axis == ROW else 6):
				var lines: Array = _brute_lines(worms, axis, line)
				lines.sort()
				var ends: Array = []
				for w: Array in worms:
					for end: Vector2i in w:
						if (end.y if axis == ROW else end.x) in lines:
							ends.append(end.x if axis == ROW else end.y)
				var frozen: bool = false
				for cell: Vector2i in ice:
					frozen = frozen or (cell.y if axis == ROW else cell.x) in lines
				var verdict: int = V.FREE
				var back: int = 0
				var forward: int = 0
				if frozen:
					verdict = V.FROZEN
				elif not ends.is_empty():
					back = -ends.min()
					forward = length - 1 - ends.max()
					verdict = V.PINNED if back == 0 and forward == 0 else V.LIMITED
				counted[verdict] = counted.get(verdict, 0) + 1
				var options: MoveRules.Options = MoveRules.evaluate(board, axis, line)
				if options.lines != _ints(lines) or options.verdict != verdict:
					wrong += 1
				if verdict == V.LIMITED and (options.back != back or options.forward != forward):
					wrong += 1
				if done.has(line):
					continue
				for l: int in lines:
					done[l] = true
				if verdict == V.FROZEN or verdict == V.PINNED:
					continue
				var offsets: Array = range(1, length) if verdict == V.FREE else range(back, forward + 1)
				offsets.erase(0)
				for offset: int in offsets:
					if _grid_has_group(_brute_shift(grid, axis, lines, offset)):
						expected_moves.append([axis, line, offset])
		if MoveSystem.find_possible_moves(board).map(_move_array) != expected_moves:
			moves_wrong += 1
		if MoveSystem.has_possible_move(board) == expected_moves.is_empty():
			moves_wrong += 1
	_check(wrong == 0, "every line of 250 random boards: lines, verdict and range %s" % [counted])
	_check(moves_wrong == 0 and counted.get(V.FROZEN, 0) > 300 and counted.get(V.PINNED, 0) > 5,
			"and their possible moves agree with brute force")


func _test_start_boards() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/level_dev_mixed.json"))
	_check(LevelConfig.parse(JSON.stringify(data), "test") != null, "the mixed dev level is a valid start")
	# The moves are in row 0, joined by a worm to the ice of row 1: no move, so no start.
	# 0.3.1: the level file is schema_version 2, so the board is in "board" and "dev".
	var dead: Dictionary = data.duplicate(true)
	dead["board"] = {"width": 4, "height": 3}
	var rows: Array = ["R C B B", "U G C U~", "U B C L"]
	var worms: Array = [{"source": [2, 1], "target": [1, 0]}]
	dead["dev"]["test_board"] = {"rows": rows, "worms": worms}
	var board: BoardModel = BoardSerializer.from_data(dead["dev"]["test_board"])
	var thawed_rows: Array = ["R C B B", "U G C U", "U B C L"]
	var thawed: BoardModel = BoardSerializer.from_data({"rows": thawed_rows, "worms": worms})
	var alive: Dictionary = dead.duplicate(true)
	alive["dev"]["test_board"]["rows"] = thawed_rows
	_check(MoveSystem.has_possible_move(thawed) and not MoveSystem.has_possible_move(board)
			and LevelConfig.parse(JSON.stringify(dead), "test") == null
			and LevelConfig.parse(JSON.stringify(alive), "test") != null,
			"a start whose only moves are held by ice in a joined row is refused")
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(3)
	var ok: bool = true
	for i: int in 20:
		var start: BoardModel = generator.generate(8, 6, _colors(), 4)
		ok = ok and start != null and MoveSystem.has_possible_move(start)
		for move: MoveSystem.Move in MoveSystem.find_possible_moves(start):
			ok = ok and MoveRules.evaluate(start, move.axis, move.line).allows(move.offset)
	_check(ok, "generated starts with ice have a move the rules allow")


# ------------------------------------------------------------ the game

## Rows 0, 2, 4 joined; ice in row 4. No cell of any of them starts a move.
func _test_gestures_from_every_line() -> void:
	var game: Game = await _create_game()
	var rows: Array = _with_ice(PLAIN, [Vector2i(0, 4)])
	var worms: Array = [[1, 0, 2, 2], [4, 2, 3, 4]]
	var tiles: Array[Tile] = []
	var ok: bool = true
	var rejected: Array = [0]
	game.input_controller.line_rejected.connect(func(_a: int, _l: int) -> void: rejected[0] += 1)
	for touch: bool in [false, true]:
		for row: int in [0, 2, 4]:
			for col: int in 6:
				for length: float in [1.0, -2.3, 4.0]:
					game.show_board(_board(rows, worms))
					tiles = _tiles(game.board)
					_gesture(game, touch, Vector2i(col, row), Vector2(length, 0))
					ok = ok and _tiles(game.board) == tiles and game.state == S.READY
					ok = ok and game.board_view.get_flashed_cells() == _cells([Vector2i(0, 4)])
	_check(ok and rejected[0] == 108, "108 gestures from every cell of the chain: none moves, the ice flashes")
	game.free()


## For every line of random boards: the finder and a real drag of each offered move agree,
## and so do the lines that refuse.
func _test_gestures_and_finder_agree() -> void:
	var game: Game = await _create_game()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 17
	var wrong: int = 0
	var made: int = 0
	var refused: int = 0
	var boards: int = 0
	while boards < 8:
		var generator: BoardGenerator = BoardGenerator.new()
		generator.set_seed(100 + boards + refused)
		var start: BoardModel = generator.generate(8, 6, _colors(), 3)
		var data: Dictionary = BoardSerializer.to_data(start)
		var copy: BoardModel = BoardSerializer.from_data(data)
		for i: int in 4:
			copy.add_worm(copy.get_tile(rng.randi_range(0, 7), rng.randi_range(0, 5)),
					copy.get_tile(rng.randi_range(0, 7), rng.randi_range(0, 5)))
		data = BoardSerializer.to_data(copy)
		if not MoveSystem.has_possible_move(copy):
			continue
		boards += 1
		var offered: Dictionary = {}
		for move: MoveSystem.Move in MoveSystem.find_possible_moves(copy):
			for line: int in MoveRules.evaluate(copy, move.axis, move.line).lines:
				offered[[move.axis, line, move.offset]] = true
		for axis: MoveSystem.Axis in [ROW, COLUMN]:
			for line: int in (6 if axis == ROW else 8):
				var options: MoveRules.Options = MoveRules.evaluate(copy, axis, line)
				var cell: Vector2i = MoveRules.line_cell(axis, line, rng.randi_range(0, 5))
				var side: Vector2 = Vector2.RIGHT if axis == ROW else Vector2.DOWN
				game.show_board(BoardSerializer.from_data(data))
				_press(game, false, cell)
				_move(game, false, cell, side * 0.7)
				var dragging: bool = game.state == S.DRAGGING
				game.input_controller.cancel()
				if dragging != options.can_move():
					wrong += 1
				if not options.can_move():
					refused += 1
				for offset: int in range(-7, 8):
					if offset == 0 or not offered.has([axis, line, offset]):
						continue
					game.show_board(BoardSerializer.from_data(data))
					_gesture(game, rng.randf() < 0.5, cell, side * offset)
					made += 1
					if game.score_system.score == 0:
						wrong += 1
	_check(wrong == 0 and made > 40 and refused > 20,
			"8 boards with ice and worms: drag and finder agree (%d moves made, %d refusals)" % [made, refused])
	game.free()


func _test_no_moves() -> void:
	# After the move the only possible moves are in rows joined to the ice: NO MOVES.
	for frozen: bool in [true, false]:
		var game: Game = await _create_game()
		game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(["L", "E", "G"] as Array[String]))
		var rows: Array = ["R R C U", "L G R E", "B E B C", "G L C U"]
		if frozen:
			rows[3] = "G L C U~"
		game.show_board(_board(rows, [[3, 2, 0, 0]]))
		game.input_controller.line_released.emit(ROW, 1, 1.0)
		var expected: bool = MoveSystem.has_possible_move(game.board)
		_check(game.state == (S.READY if expected else S.NO_MOVES), "with%s ice: %s, as the finder says"
				% ["" if frozen else "out", S.find_key(game.state)])
		game.free()
	var game: Game = await _create_game(LevelConfig.load_from_file("res://levels/level_dev_mixed.json"))
	game._generator.set_seed(6)
	game._resolver.super_system.set_seed(6)
	game.score_system.target_score = 1000000000
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 6
	var wrong: int = 0
	var no_moves: int = 0
	game.state_changed.connect(func(state: int) -> void:
		if state == S.NO_MOVES:
			no_moves += 1
		if (state == S.NO_MOVES) == MoveSystem.has_possible_move(game.board) and state in [S.READY, S.NO_MOVES]:
			wrong += 1)
	for i: int in 120:
		if game.state != S.READY:
			game.restart()
		var moves: Array = MoveSystem.find_possible_moves(game.board)
		var move: MoveSystem.Move = moves[rng.randi_range(0, moves.size() - 1)]
		game.input_controller.line_released.emit(move.axis, move.line, float(move.offset))
	_check(wrong == 0, "120 moves of the mixed level: NO MOVES exactly when the finder finds none (%d times)" % no_moves)
	game.free()


func _test_commit_and_rollback() -> void:
	var game: Game = await _create_game()
	game.board_view.snap_duration = 0.1
	game.board_view.rollback_duration = 0.1
	# Rows 1 and 3 joined, ice in row 2 does not concern them.
	game.show_board(_board(_with_ice(PLAIN, [Vector2i(5, 2)]), [[1, 1, 3, 3]]))
	var tiles: Array[Tile] = _tiles(game.board)
	var states: Array = []
	game.state_changed.connect(func(state: int) -> void: states.append(S.find_key(state)))
	var shifted: BoardModel = game.board.copy()
	MoveSystem.shift_line(shifted, ROW, 1, 1)
	_gesture(game, false, Vector2i(1, 3), Vector2(1.2, 0))
	# While the snap plays, the model holds both rows moved; the rollback restores both.
	var during: bool = game.state == S.SNAPPING and _tiles(game.board) == _tiles(shifted)
	for i: int in 30:
		_step(0.02)
	_check(during and states == ["DRAGGING", "SNAPPING", "VALIDATING", "ROLLBACK", "READY"] and _tiles(game.board) == tiles and _view_matches(game) and game.state == S.READY,
			"an invalid move of joined rows next to ice: everything back at once")
	game.board_view.snap_duration = 0.0
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(["E", "G", "L"] as Array[String]))
	game.show_board(_board(["R R E R", "L G B C", "C B G L", "B L U~ G"], [[2, 0, 1, 2]]))
	var row_two: Array = [game.board.get_tile(0, 2), game.board.get_tile(3, 2)]
	_gesture(game, false, Vector2i(3, 0), Vector2(1, 0))
	_check(game.score_system.score > 0 and game.board.get_tile(1, 2) == row_two[0] and game.board.get_tile(0, 2) == row_two[1],
			"a valid move with ice in another row keeps both rows moved")
	game.free()


func _test_restart_during_drag() -> void:
	var game: Game = await _create_game()
	for touch: bool in [false, true]:
		for row: int in [1, 3]:
			game.show_board(_board(_with_ice(PLAIN, [Vector2i(5, 2)]), [[1, 1, 3, 3]]))
			_press(game, touch, Vector2i(2, row))
			_move(game, touch, Vector2i(2, row), Vector2(1.5, 0))
			var dragging: bool = game.state == S.DRAGGING and game.board_view._moved_lines == [1, 3]
			game.restart()
			var clean: bool = game.state == S.READY and game.board_view._moved_lines.is_empty() and _view_matches(game)
			clean = clean and game._drag_options == null
			_move(game, touch, Vector2i(2, row), Vector2(2.5, 0))
			_release(game, touch, Vector2i(2, row), Vector2(2.5, 0))
			_check(dragging and clean and game.state == S.READY and _view_matches(game),
					"%s: Restart during a joined drag from row %d" % [["mouse", "touch"][int(touch)], row])
	game.free()


## The five situations of the mixed dev level, through the game.
func _test_mixed_level() -> void:
	var game: Game = await _create_game(LevelConfig.load_from_file("res://levels/level_dev_mixed.json"))
	var cases: Array = [
		["rows 1, 2, 5: worms only", ROW, 2, V.LIMITED, [1, 2, 5]],
		["rows 0, 3, 4: ice two worms away", ROW, 4, V.FROZEN, [0, 3, 4]],
		["columns 1, 2, 5, 6: ice in column 6", COLUMN, 2, V.FROZEN, [1, 2, 5, 6]],
		["column 4: a worm lets it go down by one", COLUMN, 4, V.LIMITED, [4]],
		["column 3: free", COLUMN, 3, V.FREE, [3]],
	]
	for case: Array in cases:
		var options: MoveRules.Options = MoveRules.evaluate(game.board, case[1], case[2])
		_check(options.verdict == case[3] and options.lines == _ints(case[4]), "mixed level: %s" % case[0])
	game.free()


# ------------------------------------------------------------ helpers

func _with_ice(rows: Array, cells: Array) -> Array:
	var result: Array = []
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ")
		for cell: Vector2i in cells:
			if cell.y == row:
				symbols[cell.x] = "U~"
		result.append(" ".join(symbols))
	return result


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
	for line: int in lines:
		if axis == ROW:
			for col: int in grid[0].size():
				result[line][posmod(col + offset, grid[0].size())] = grid[line][col]
		else:
			for row: int in grid.size():
				result[posmod(row + offset, grid.size())][line] = grid[row][line]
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


func _board(rows: Array, worms: Array = []) -> BoardModel:
	var entries: Array = []
	for worm: Array in worms:
		entries.append({"source": [worm[0], worm[1]], "target": [worm[2], worm[3]]})
	var board: BoardModel = BoardSerializer.from_data({"rows": rows, "worms": entries})
	assert(board != null and board.get_worms().size() == worms.size())
	return board


func _colors() -> Array[Tile.AppleColor]:
	var colors: Array[Tile.AppleColor] = []
	colors.assign(Tile.AppleColor.values().slice(0, 7))
	return colors


func _sorted(list: Array[Vector2i]) -> Array[Vector2i]:
	var result: Array[Vector2i] = list.duplicate()
	result.sort()
	return result


func _ints(list: Array) -> Array[int]:
	var result: Array[int] = []
	result.assign(list)
	return result


func _cells(list: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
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
			if view == null or view.tile_id != game.board.get_tile(col, row).id:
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
