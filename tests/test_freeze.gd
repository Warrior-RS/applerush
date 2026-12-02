extends SceneTree
## Run: godot --headless --path . --script res://tests/test_freeze.gd
##
## Expected messages: "LevelConfig: ..." for every wrong config and one
## "BoardGenerator: no suitable" warning for a board that cannot exist.
##
## Boards are drawn as text: color symbols (BLUE is U), "*" after SUPER, "~" after frozen,
## "#" for a stone, "." for empty.

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const ROW: MoveSystem.Axis = MoveSystem.Axis.HORIZONTAL
const COLUMN: MoveSystem.Axis = MoveSystem.Axis.VERTICAL
const S: Dictionary = GameStateMachine.State
const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
	"U": Tile.AppleColor.BLUE,
}
const GOOD: Dictionary = {
	"id": 2, "mode": "test", "width": 8, "height": 6,
	"colors": ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE", "BLUE"],
	"supers_enabled": ["LIME", "BLUE"], "target_score": 1000000,
	"debuffs_enabled": ["FROZEN"], "start": {"frozen": 3, "stone": 0}, "spawn": {"frozen_blue": 0.15},
}

var _failures: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_tile()
	_test_move_rules()
	_test_shift()
	_test_possible_moves()
	_test_random_possible_moves()
	_test_match_and_effects()
	_test_gravity()
	_test_spawn()
	_test_generator()
	_test_level_config()
	_test_one_place()
	await _test_gestures_and_finder_agree()
	await _test_gesture_cannot_cheat()
	await _test_lines_become_free()
	await _test_no_moves()
	await _test_view()
	await _test_restart()
	await _test_long_game()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------ the model

func _test_tile() -> void:
	var only_blue: bool = true
	for color: Tile.AppleColor in Tile.AppleColor.values():
		for kind: Tile.TileKind in Tile.TileKind.values():
			var tile: Tile = Tile.new(color, kind)
			tile.frozen = true
			only_blue = only_blue and tile.frozen == (
					color == Tile.AppleColor.BLUE and kind == Tile.TileKind.NORMAL)
	_check(only_blue, "only a NORMAL BLUE apple can be frozen")
	var blue: Tile = Tile.new(Tile.AppleColor.BLUE)
	_check(not blue.frozen and blue.to_debug_string() == "U" and blue.is_plain(), "a new BLUE is an ordinary one")
	blue.frozen = true
	var id: int = blue.id
	_check(blue.kind == Tile.TileKind.NORMAL and blue.color == Tile.AppleColor.BLUE and not blue.is_plain()
			and blue.to_debug_string() == "U~" and blue.id == id, "ice is a mark, not another kind")
	blue.kind = Tile.TileKind.SUPER
	_check(not blue.frozen, "ice does not outlive a change of kind")


func _test_move_rules() -> void:
	var wrong: int = 0
	for frozen: Vector2i in [Vector2i(0, 0), Vector2i(3, 2), Vector2i(7, 5), Vector2i(0, 5), Vector2i(4, 0)]:
		var board: BoardModel = _full(8, 6)
		_freeze(board, frozen)
		for row: int in 6:
			if MoveRules.can_move(board, ROW, row) != (row != frozen.y):
				wrong += 1
			if MoveRules.find_blockers(board, ROW, row) != _cells([frozen] if row == frozen.y else []):
				wrong += 1
		for col: int in 8:
			if MoveRules.can_move(board, COLUMN, col) != (col != frozen.x):
				wrong += 1
			if MoveRules.find_blockers(board, COLUMN, col) != _cells([frozen] if col == frozen.x else []):
				wrong += 1
	_check(wrong == 0, "a frozen apple holds its row and its column and nothing else")

	var board: BoardModel = _full(8, 6)
	_freeze(board, Vector2i(1, 2))
	_freeze(board, Vector2i(6, 2))
	_check(MoveRules.find_blockers(board, ROW, 2) == _cells([Vector2i(1, 2), Vector2i(6, 2)]),
			"every frozen apple of the line is a blocker")
	board = _board(["U U* #", "U R C"])
	var free: bool = true
	for row: int in 2:
		free = free and MoveRules.can_move(board, ROW, row)
	for col: int in 3:
		free = free and MoveRules.can_move(board, COLUMN, col)
	_check(free, "ordinary BLUE, BLUE SUPER and stones hold nothing")
	_check(not MoveRules.can_move(board, ROW, -1) and not MoveRules.can_move(board, ROW, 2)
			and not MoveRules.can_move(board, COLUMN, 3) and MoveRules.can_move(board, COLUMN, 2),
			"lines that do not exist cannot be moved")
	board = _board([". U~ .", ". . ."])
	_check(not MoveRules.can_move(board, ROW, 0) and MoveRules.can_move(board, ROW, 1)
			and not MoveRules.can_move(board, COLUMN, 1) and MoveRules.can_move(board, COLUMN, 0), "empty cells do not matter")


func _test_shift() -> void:
	var rows: Array = ["R C L G", "G U~ E R", "E R C L"]
	var ok: bool = true
	for offset: int in [1, -1, 2, 3, 4, -7, 0]:
		for blocked: Array in [[ROW, 1], [COLUMN, 1]]:
			var board: BoardModel = _board(rows)
			var tiles: Array[Tile] = _tiles(board)
			ok = ok and not MoveSystem.shift_line(board, blocked[0], blocked[1], offset)
			ok = ok and _tiles(board) == tiles
			ok = ok and MoveSystem.find_matches_after_shift(board, blocked[0], blocked[1], offset).is_empty()
	_check(ok, "a blocked line is not shifted by any number of cells")
	var board: BoardModel = _board(rows)
	_check(MoveSystem.shift_line(board, ROW, 0, 1) and MoveSystem.shift_line(board, COLUMN, 0, 1)
			and board.get_tile(1, 1).frozen, "the other lines are, and the ice stays in its cell")
	board = _board(["U U C", "U~ R E", "G L B"])
	_check(MoveSystem.find_matches_after_shift(board, ROW, 1, 1).is_empty(), "no preview for a blocked line")


func _test_possible_moves() -> void:
	for case: Array in [
		["no ice", ["R R U", "U G R", "B E B"], true],
		["ice in row 0 and column 2 leaves row 1", ["R R U~", "U G R", "B E B"], true],
		["ice in row 1 and column 0 leaves row 0", ["R R U", "U~ G R", "B E B"], true],
		["both leave none", ["R R U~", "U~ G R", "B E B"], false],
	]:
		_check(MoveSystem.has_possible_move(_board(case[1])) == case[2], "possible moves: %s" % case[0])
	# A BLUE under the ice is brought to by moving the neighbor lines.
	var board: BoardModel = _board(["U C U", "R U~ G", "L E B"])
	var moves: Array = MoveSystem.find_possible_moves(board).map(
			func(move: MoveSystem.Move) -> Array: return [move.axis, move.line])
	_check([ROW, 0] in moves and [ROW, 1] not in moves and [COLUMN, 1] not in moves,
			"a frozen apple is matched by moving other lines")
	_check(MoveSystem.find_possible_moves(_board(["U~ R", "C U~"])).is_empty(), "everything blocked: no moves")


## Against a check of its own: every line without ice, shifted as plain text.
func _test_random_possible_moves() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 41
	var wrong: int = 0
	var checked: int = 0
	var blocked_all: int = 0
	var fewer: int = 0
	while checked < 250:
		var board: BoardModel = BoardModel.new(6, 5)
		for row: int in 5:
			for col: int in 6:
				var tile: Tile = Tile.new([0, 1, 2, 3, 4, 5, 6, 6][rng.randi_range(0, 7)])
				tile.frozen = rng.randf() < (0.35 if checked % 2 == 0 else 0.8)
				board.set_tile(col, row, tile)
		if not MatchFinder.find_matches(board).is_empty():
			continue
		checked += 1
		var text: String = board.to_debug_string()
		var expected: Array = []
		var without_ice: int = 0
		for axis: MoveSystem.Axis in [ROW, COLUMN]:
			for line: int in (5 if axis == ROW else 6):
				for offset: int in range(1, 6 if axis == ROW else 5):
					if not _shifted_has_group(board, axis, line, offset):
						continue
					without_ice += 1
					if not _line_has_ice(board, axis, line):
						expected.append([axis, line, offset])
		var found: Array = MoveSystem.find_possible_moves(board).map(
				func(move: MoveSystem.Move) -> Array: return [move.axis, move.line, move.offset])
		if found != expected or MoveSystem.has_possible_move(board) == expected.is_empty():
			wrong += 1
		if expected.size() < without_ice:
			fewer += 1
		if expected.is_empty() and without_ice > 0:
			blocked_all += 1
		if board.to_debug_string() != text or MoveSystem.find_possible_moves(board, 1).size() > 1:
			wrong += 1
	_check(wrong == 0 and fewer > 50 and blocked_all > 3,
			"moves of 250 random boards (ice takes some from %d, all from %d)" % [fewer, blocked_all])


func _test_match_and_effects() -> void:
	_expect("frozen and ordinary BLUE match in a line", ["U~ U U~", "R C L"], [". . .", "R C L"], 30 + 100)
	_expect("in a corner", ["U~ R", "U U~"], [". R", ". ."], 30 + 100)
	_expect("not diagonally", ["U~ R", "C U~"], ["U~ R", "C U~"], 0)
	_expect("not with another color", ["U~ R U~", "C L G"], ["U~ R U~", "C L G"], 0)
	_expect("4 with ice make a BLUE SUPER without it", ["U~ U~ U U~", "R C L G"], ["U* . . .", "R C L G"], 90 + 150)
	_expect("BLUE SUPER removes all frozen", ["U* U U R", "C R L U~", "U~ C R U"],
			[". . . R", "C R L .", ". C R ."], 30 + 3 * 15 + 100)
	_expect("LIME SUPER removes frozen of its column", ["L* L L R", "U~ C G E", "R U~ C G"],
			[". . . R", ". C G E", ". U~ C G"], -1)
	_expect("a match beside it does not touch the ice", ["R R R C", "U~ L G E"], [". . . C", "U~ L G E"], 30)
	var board: BoardModel = _board(["U~ U~ U~", "R C L"])
	var resolver: BoardResolver = BoardResolver.new(BoardGenerator.new())
	resolver.begin(board, _all_colors())
	resolver.remove_matches()
	_check(resolver.debuffs_removed == 3 and MoveRules.can_move(board, ROW, 0), "removed ice holds nothing any more")


func _test_gravity() -> void:
	var board: BoardModel = _board(["U~ R", ". U~", "U .", ". ."])
	var ice: Array = [board.get_tile(0, 0), board.get_tile(1, 1)]
	var plain: Tile = board.get_tile(0, 2)
	BoardResolver.new(BoardGenerator.new()).apply_gravity(board)
	_check(board.to_debug_string() == ". .\n. .\nU~ R\nU U~" and board.get_tile(0, 2) == ice[0]
			and board.get_tile(1, 3) == ice[1] and board.get_tile(0, 3) == plain and not plain.frozen,
			"ice falls with its apple and does not spread")
	_check(MoveRules.can_move(board, ROW, 0) and not MoveRules.can_move(board, ROW, 2)
			and not MoveRules.can_move(board, ROW, 3), "and holds its new lines")

	board = _board(["R U~ C", "L L L", "G B E"])
	var frozen: Tile = board.get_tile(1, 0)
	var resolver: BoardResolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(["C", "R", "G"] as Array[String]))
	resolver.resolve_all(board, _all_colors())
	_check(board.get_tile(1, 1) == frozen and frozen.frozen and _frozen(board) == 1,
			"gravity and spawn of a whole move keep it")


func _test_spawn() -> void:
	var counts: Array = []
	for chance: float in [0.0, 0.15, 1.0]:
		var generator: BoardGenerator = BoardGenerator.new()
		generator.set_seed(6)
		generator.frozen_blue_chance = chance
		var resolver: BoardResolver = BoardResolver.new(generator)
		var blue: int = 0
		var frozen: int = 0
		var other: int = 0
		for i: int in 60:
			var board: BoardModel = BoardModel.new(8, 6)
			resolver.fill_empty_cells(board, _all_colors())
			for tile: Tile in _tiles(board):
				if tile.color == Tile.AppleColor.BLUE:
					blue += 1
				if tile.frozen:
					frozen += 1
					if tile.color != Tile.AppleColor.BLUE:
						other += 1
		counts.append([frozen == 0, frozen == blue, float(frozen) / blue, other])
	_check(counts[0][0] and counts[0][3] == 0, "chance 0: no ice")
	_check(counts[1][2] > 0.09 and counts[1][2] < 0.21 and counts[1][3] == 0, "chance 0.15: %.2f of new BLUE" % counts[1][2])
	_check(counts[2][1] and counts[2][3] == 0, "chance 1: every new BLUE and nothing else")

	var texts: Array = []
	for i: int in 2:
		var generator: BoardGenerator = BoardGenerator.new()
		generator.set_seed(9)
		generator.frozen_blue_chance = 0.5
		var board: BoardModel = BoardModel.new(8, 6)
		BoardResolver.new(generator).fill_empty_cells(board, _all_colors())
		texts.append(board.to_debug_string())
	_check(texts[0] == texts[1] and "~" in texts[0], "the same seed gives the same ice")


func _test_generator() -> void:
	var wrong: int = 0
	for count: int in [0, 1, 3, 5]:
		for seed_value: int in 8:
			var generator: BoardGenerator = BoardGenerator.new()
			generator.set_seed(seed_value)
			generator.frozen_blue_chance = 1.0
			var board: BoardModel = generator.generate(8, 6, _all_colors(), count)
			if (board == null or _frozen(board) != count or not MoveSystem.has_possible_move(board)
					or not MatchFinder.find_matches(board).is_empty()):
				wrong += 1
	_check(wrong == 0, "starting boards have exactly the given ice, no groups and a move")
	var first: BoardGenerator = BoardGenerator.new()
	var second: BoardGenerator = BoardGenerator.new()
	first.set_seed(3)
	second.set_seed(3)
	_check(first.generate(8, 6, _all_colors(), 4).to_debug_string()
			== second.generate(8, 6, _all_colors(), 4).to_debug_string(), "the same seed gives the same board")
	var generator: BoardGenerator = BoardGenerator.new()
	generator.max_attempts = 30
	_check(generator.generate(8, 6, [Tile.AppleColor.RED, Tile.AppleColor.CYAN, Tile.AppleColor.LIME,
			Tile.AppleColor.GREEN, Tile.AppleColor.BROWN, Tile.AppleColor.BEIGE] as Array[Tile.AppleColor], 1) == null,
			"no ice without BLUE")


func _test_level_config() -> void:
	var level: LevelConfig = LevelConfig.parse(JSON.stringify(GOOD), "test")
	_check(level != null and level.debuffs_enabled == (["FROZEN"] as Array[String]) and level.start_frozen == 3
			and is_equal_approx(level.frozen_blue_chance, 0.15), "ice from the config")
	var plain: LevelConfig = LevelConfig.load_from_file("res://levels/level_001.json")
	_check(plain.debuffs_enabled.is_empty() and plain.start_frozen == 0 and plain.frozen_blue_chance == 0.0,
			"level_001 has no ice")
	for change: Array in [
		["debuffs_enabled", []], ["debuffs_enabled", "FROZEN"], ["debuffs_enabled", ["STONE"]],
		["debuffs_enabled", ["FROZEN", "WORM"]], ["debuffs_enabled", [1]], ["start", []], ["spawn", 3],
		["start", {"frozen": -1}], ["start", {"frozen": 1.5}], ["start", {"frozen": "3"}],
		["start", {"worm": 1}], ["start", {"stone": 2}], ["spawn", {"frozen_blue": 1.1}],
		["spawn", {"frozen_blue": -0.1}], ["spawn", {"frozen_blue": null}], ["spawn", {"worm": 0.1}],
		["colors", ["RED", "CYAN", "LIME"]],
	]:
		var data: Dictionary = GOOD.duplicate(true)
		data[change[0]] = change[1]
		_check(LevelConfig.parse(JSON.stringify(data), "test") == null, "wrong %s: %s" % [change[0], change[1]])
	var data: Dictionary = GOOD.duplicate(true)
	data["debuffs_enabled"] = []
	data["start"] = {"frozen": 0, "worm": 0}
	data.erase("spawn")
	_check(LevelConfig.parse(JSON.stringify(data), "test") != null, "zeros need nothing enabled")


## The rule about ice is written once.
func _test_one_place() -> void:
	var users: Array = []
	for path: String in ["board/move_system", "input/input_controller", "game/game", "ui/board_view",
			"board/match_finder", "board/board_model"]:
		if "frozen" in FileAccess.get_file_as_string("res://scripts/%s.gd" % path).replace(
				"frozen_blue_chance", "").replace("start_frozen", ""):
			users.append(path)
	_check(users.is_empty(), "input, move search, preview and game know nothing about ice %s" % [users])


# ------------------------------------------------------------ the game

## A real gesture, MoveRules and the search for moves give one answer for every line.
func _test_gestures_and_finder_agree() -> void:
	var game: Game = await _create_game()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 13
	var wrong: int = 0
	var gestures: int = 0
	var refused: int = 0
	var dragged: Array = []
	var rejected: Array = []
	game.input_controller.line_dragged.connect(
			func(axis: int, line: int, _o: float) -> void: dragged.append([axis, line]))
	game.input_controller.line_rejected.connect(
			func(axis: int, line: int) -> void: rejected.append([axis, line]))
	for i: int in 12:
		var generator: BoardGenerator = BoardGenerator.new()
		generator.set_seed(i)
		game.show_board(generator.generate(8, 6, _all_colors(), i % 5))
		var offered: Dictionary = {}
		for move: MoveSystem.Move in MoveSystem.find_possible_moves(game.board):
			offered[[move.axis, move.line]] = true
		for axis: MoveSystem.Axis in [ROW, COLUMN]:
			for line: int in (6 if axis == ROW else 8):
				for touch: bool in [false, true]:
					dragged.clear()
					rejected.clear()
					var before: String = game.board.to_debug_string()
					var cell: Vector2i = MoveRules.line_cell(axis, line, rng.randi_range(0, 5))
					var side: Vector2 = Vector2.RIGHT if axis == ROW else Vector2.DOWN
					_press(game, touch, cell)
					_move(game, touch, cell, side * 0.7)
					var went: bool = game.state == S.DRAGGING
					_move(game, touch, cell, side * 0.01)
					_release(game, touch, cell, Vector2.ZERO)
					gestures += 1
					var allowed: bool = MoveRules.can_move(game.board, axis, line)
					if not allowed:
						refused += 1
					if went != allowed or dragged.is_empty() == allowed or rejected != ([] if allowed else [[axis, line]]):
						wrong += 1
					if offered.has([axis, line]) and not went:
						wrong += 1
					if game.can_move_line(axis, line) != allowed or game.state != S.READY:
						wrong += 1
					if game.board.to_debug_string() != before:
						wrong += 1
	_check(wrong == 0 and refused > 40, "%d gestures: input and search agree (%d refused)" % [gestures, refused])

	# Every offered move can really be made.
	wrong = 0
	var made: int = 0
	for i: int in 4:
		var generator: BoardGenerator = BoardGenerator.new()
		generator.set_seed(50 + i)
		var start: BoardModel = generator.generate(8, 6, _all_colors(), 3)
		for move: MoveSystem.Move in MoveSystem.find_possible_moves(start):
			game.show_board(_copy(start))
			var cell: Vector2i = MoveRules.line_cell(move.axis, move.line, 1)
			var cells: Vector2 = (Vector2.RIGHT if move.axis == ROW else Vector2.DOWN) * move.offset
			_press(game, false, cell)
			_move(game, false, cell, cells)
			_release(game, false, cell, cells)
			made += 1
			if game.score_system.score == 0:
				wrong += 1
	_check(wrong == 0 and made > 20, "all %d offered moves can be made by a gesture" % made)
	game.free()


func _test_gesture_cannot_cheat() -> void:
	var rows: Array = ["R R C G", "L U~ R E", "B E L C", "G B E R"]
	var game: Game = await _create_game()
	game.show_board(_board(rows))
	var tiles: Array[Tile] = _tiles(game.board)
	var states: Array = []
	game.state_changed.connect(func(state: int) -> void: states.append(S.find_key(state)))
	var still: Callable = func() -> bool:
		return _tiles(game.board) == tiles and game.state == S.READY and states.is_empty() and _view_is_still(game)

	for touch: bool in [false, true]:
		var name: String = "touch" if touch else "mouse"
		var ok: bool = true
		for index: int in 4:
			for length: float in [0.1, 0.6, 1.0, 2.3, 4.0, 9.0, -1.0, -5.5]:
				for axis: MoveSystem.Axis in [ROW, COLUMN]:
					var cell: Vector2i = MoveRules.line_cell(axis, 1, index)
					var cells: Vector2 = (Vector2.RIGHT if axis == ROW else Vector2.DOWN) * length
					_press(game, touch, cell)
					for part: int in range(1, 5):
						_move(game, touch, cell, cells * part / 4.0)
					_release(game, touch, cell, cells)
					ok = ok and still.call()
		_check(ok, "%s: no gesture from any cell moves the blocked lines" % name)

		_press(game, touch, Vector2i(0, 1))
		_release(game, touch, Vector2i(0, 1), Vector2(2, 0))
		_check(still.call(), "%s: nor does a quick one" % name)

		# Refused as a row, it must not become a column, although column 0 is free.
		_press(game, touch, Vector2i(0, 1))
		_move(game, touch, Vector2i(0, 1), Vector2(0.5, 0.1))
		_move(game, touch, Vector2i(0, 1), Vector2(0.0, 2.0))
		_move(game, touch, Vector2i(0, 1), Vector2(0.0, 1.0))
		_release(game, touch, Vector2i(0, 1), Vector2(0.0, 1.0))
		_check(still.call(), "%s: a refused gesture does not change its axis" % name)

		# Nor start again without a new press.
		_press(game, touch, Vector2i(0, 1))
		_move(game, touch, Vector2i(0, 1), Vector2(0.5, 0))
		_move(game, touch, Vector2i(0, 0), Vector2.ZERO)
		_move(game, touch, Vector2i(0, 0), Vector2(1.0, 0))
		_release(game, touch, Vector2i(0, 0), Vector2(1.0, 0))
		_check(still.call(), "%s: nor move to another line" % name)

	# A second finger while the first one is refused.
	_press(game, true, Vector2i(0, 1), 0)
	_move(game, true, Vector2i(0, 1), Vector2(0.6, 0), 0)
	_press(game, true, Vector2i(3, 1), 1)
	_move(game, true, Vector2i(3, 1), Vector2(-0.6, 0), 1)
	_release(game, true, Vector2i(3, 1), Vector2(-1, 0), 1)
	_release(game, true, Vector2i(0, 1), Vector2(1, 0), 0)
	_check(still.call(), "nor do two fingers")

	# Signals as if from a gesture.
	for axis: MoveSystem.Axis in [ROW, COLUMN]:
		game.input_controller.line_dragged.emit(axis, 1, 0.7)
		game.input_controller.line_released.emit(axis, 1, 1.0)
	game.input_controller.line_dragged.emit(ROW, 99, 0.7)
	game.input_controller.line_released.emit(ROW, -1, 1.0)
	_check(still.call(), "nor do signals of a gesture")

	# The neighbor lines work at once after all that.
	_press(game, false, Vector2i(0, 0))
	_move(game, false, Vector2i(0, 0), Vector2(0.6, 0))
	_check(game.state == S.DRAGGING, "a free line is dragged right after")
	game.input_controller.cancel()
	game.free()


func _test_lines_become_free() -> void:
	var game: Game = await _create_game()
	# Row 0 shifted left by one puts U over U~: L of three U, one of them frozen.
	game.show_board(_board(["R U U C", "U~ L G E", "B E C R", "G B L E"]))
	_check(not game.can_move_line(ROW, 1) and not game.can_move_line(COLUMN, 0), "held by the ice")
	_gesture(game, false, Vector2i(1, 0), Vector2(-1, 0))
	_check(game.score_system.score >= 30 + 50 and _frozen(game.board) == 0
			and game.can_move_line(ROW, 1) and game.can_move_line(COLUMN, 0), "free when it is matched")
	game.free()


func _test_no_moves() -> void:
	var game: Game = await _create_game()
	game._resolver = BoardResolver.new(CascadeBoard.ScriptedGenerator.new(["L", "E", "G"] as Array[String]))
	# Row 1 right by one makes R R / R; what is left has no more than two of a color, or ice.
	game.show_board(_board(["R R C", "L G R", "B E B"]))
	game.input_controller.line_released.emit(ROW, 1, 1.0)
	_check(game.state == S.NO_MOVES, "no moves without ice")
	game.free()

	# The new apples make U over U and a third U in row 2: ice holds all rows.
	for frozen: bool in [true, false]:
		game = await _create_game()
		var generator: ListGenerator = ListGenerator.new()
		generator.tiles = ["U", "E", "U"]
		generator.frozen_now = frozen
		game._resolver = BoardResolver.new(generator)
		game.show_board(_board(["R R C", "L G R", "B E %s" % ("U~" if frozen else "U")]))
		game.input_controller.line_released.emit(ROW, 1, 1.0)
		var expected: bool = MoveSystem.has_possible_move(game.board)
		_check(game.state == (S.READY if expected else S.NO_MOVES) and expected != frozen
				and game.board.to_debug_string().replace("~", "") == "U E C
U L G
B E U",
				"the same board with BLUE %s: %s" % ["frozen" if frozen else "free", S.find_key(game.state)])
		game.free()


func _test_view() -> void:
	var game: Game = await _create_game()
	game.show_board(_board(["R R C G", "L U~ R E", "B E U C", "G B E R"]))
	_check(game.board_view.get_tile_view(Vector2i(1, 1)).frozen
			and not game.board_view.get_tile_view(Vector2i(2, 2)).frozen, "ice is shown on frozen BLUE only")
	_gesture(game, false, Vector2i(3, 1), Vector2(1, 0))
	_check(game.board_view.get_flashed_cells() == _cells([Vector2i(1, 1)]), "a refused row shows what holds it")
	game.board_view.clear_flashes()
	_gesture(game, true, Vector2i(1, 3), Vector2(0, 1))
	_check(game.board_view.get_flashed_cells() == _cells([Vector2i(1, 1)]), "a refused column too")
	_check(game.board_view.get_highlighted_cells().is_empty(), "there is no preview")
	game.free()


func _test_restart() -> void:
	var game: Game = await _create_game(LevelConfig.parse(JSON.stringify(GOOD), "test"))
	var wrong: int = 0
	for i: int in 10:
		game.restart()
		if _frozen(game.board) != 3 or not MoveSystem.has_possible_move(game.board) or game.state != S.READY:
			wrong += 1
	_check(wrong == 0, "every Restart gives the ice of the level")
	var blocked: int = 0
	for row: int in 6:
		if not game.can_move_line(ROW, row):
			blocked += 1
	_gesture(game, false, Vector2i(0, _blocked_row(game.board)), Vector2(1, 0))
	game.restart()
	_check(blocked > 0 and game.board_view.get_flashed_cells().is_empty(), "Restart clears the flash of a refused gesture")
	game.free()

	game = await _create_game()
	var ice: int = 0
	for i: int in 5:
		game.restart()
		for move: MoveSystem.Move in MoveSystem.find_possible_moves(game.board, 1):
			game.input_controller.line_released.emit(move.axis, move.line, float(move.offset))
		ice += _frozen(game.board)
	_check(ice == 0, "a level without FROZEN never has ice")
	game.free()


## Random gestures on a level with ice; no line with ice ever moves.
func _test_long_game() -> void:
	var game: Game = await _create_game(LevelConfig.load_from_file("res://levels/level_dev_freeze.json"))
	game.score_system.target_score = 1000000000
	game._generator.set_seed(21)
	game._resolver.super_system.set_seed(21)
	game.restart()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 21
	var wrong: int = 0
	var moved: int = 0
	var most: int = 0
	var lost: int = 0
	var counter: Array = [0]
	game.input_controller.line_rejected.connect(func(_a: int, _l: int) -> void: counter[0] += 1)
	var no_moves: int = 0
	for i: int in 300:
		if game.state == S.NO_MOVES:
			no_moves += 1
			if not MoveSystem.find_possible_moves(game.board).is_empty():
				wrong += 1
			game.restart()
		var before: BoardModel = _copy(game.board)
		if i % 2 == 0:
			var moves: Array = MoveSystem.find_possible_moves(game.board)
			var move: MoveSystem.Move = moves[rng.randi_range(0, moves.size() - 1)]
			var cells: Vector2 = (Vector2.RIGHT if move.axis == ROW else Vector2.DOWN) * move.offset
			_gesture(game, false, MoveRules.line_cell(move.axis, move.line, 0), cells)
			moved += 1
			if game.board.to_debug_string() == before.to_debug_string():
				lost += 1
		else:
			var axis: MoveSystem.Axis = rng.randi_range(0, 1) as MoveSystem.Axis
			var line: int = rng.randi_range(0, 5)
			_gesture(game, rng.randf() < 0.5, MoveRules.line_cell(axis, line, rng.randi_range(0, 5)),
					(Vector2.RIGHT if axis == ROW else Vector2.DOWN) * rng.randi_range(1, 4))
			if not MoveRules.can_move(before, axis, line) and _tiles(game.board) != _tiles(before):
				wrong += 1
		for tile: Tile in _tiles(game.board):
			if tile.frozen and (tile.color != Tile.AppleColor.BLUE or tile.kind != Tile.TileKind.NORMAL):
				wrong += 1
		most = maxi(most, _frozen(game.board))
		if not MatchFinder.find_matches(game.board).is_empty() or "." in game.board.to_debug_string():
			wrong += 1
	_check(wrong == 0 and lost == 0 and counter[0] > 10 and most >= 3,
			"300 gestures with ice (%d moves, %d refused, up to %d frozen, %d NO MOVES)"
			% [moved, counter[0], most, no_moves])
	game.free()


# ------------------------------------------------------------ helpers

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


func _expect(label: String, rows: Array, expected: Array, points: int) -> void:
	var board: BoardModel = _board(rows)
	var resolver: BoardResolver = BoardResolver.new(BoardGenerator.new())
	resolver.super_system.enabled_colors = [Tile.AppleColor.BLUE]
	if resolver.begin(board, _all_colors()):
		resolver.remove_matches()
	var ok: bool = board.to_debug_string() == "\n".join(PackedStringArray(expected))
	if points >= 0:
		ok = ok and ScoreSystem.new(ScoreConfig.new(), 1).add_step(resolver.matches, resolver.effect_apples, 0,
				resolver.debuffs_removed, resolver.shared_cells) == points
	_check(ok, label)
	if not ok:
		print(board.to_debug_string())


func _all_colors() -> Array[Tile.AppleColor]:
	var colors: Array[Tile.AppleColor] = []
	colors.assign(Tile.AppleColor.values().slice(0, 7))
	return colors


func _board(rows: Array) -> BoardModel:
	var width: int = rows[0].split(" ").size()
	var board: BoardModel = BoardModel.new(width, rows.size())
	for row: int in rows.size():
		var symbols: PackedStringArray = rows[row].split(" ")
		for col: int in width:
			if symbols[col] == ".":
				continue
			if symbols[col] == "#":
				board.set_tile(col, row, Tile.new(Tile.AppleColor.BLUE, Tile.TileKind.STONE))
				continue
			var kind: Tile.TileKind = Tile.TileKind.SUPER if symbols[col].ends_with("*") else Tile.TileKind.NORMAL
			var tile: Tile = Tile.new(COLORS[symbols[col][0]], kind)
			tile.frozen = symbols[col].ends_with("~")
			board.set_tile(col, row, tile)
	return board


## No groups, all colors but BLUE.
func _full(width: int, height: int) -> BoardModel:
	var board: BoardModel = BoardModel.new(width, height)
	for row: int in height:
		for col: int in width:
			board.set_tile(col, row, Tile.new((row + col) % 6))
	return board


func _freeze(board: BoardModel, cell: Vector2i) -> void:
	var tile: Tile = Tile.new(Tile.AppleColor.BLUE)
	tile.frozen = true
	board.set_tile(cell.x, cell.y, tile)


func _frozen(board: BoardModel) -> int:
	return board.to_debug_string().count("~")


func _blocked_row(board: BoardModel) -> int:
	for row: int in board.get_height():
		if "~" in board.to_debug_string().split("\n")[row]:
			return row
	return -1


func _line_has_ice(board: BoardModel, axis: MoveSystem.Axis, line: int) -> bool:
	var rows: PackedStringArray = board.to_debug_string().split("\n")
	if axis == ROW:
		return "~" in rows[line]
	for row: String in rows:
		if "~" in row.split(" ")[line]:
			return true
	return false


func _shifted_has_group(board: BoardModel, axis: MoveSystem.Axis, line: int, offset: int) -> bool:
	var grid: Array = []
	for row: String in board.to_debug_string().replace("~", "").split("\n"):
		grid.append(Array(row.split(" ")))
	if axis == ROW:
		for i: int in offset:
			grid[line].push_front(grid[line].pop_back())
	else:
		for i: int in offset:
			var last: String = grid[-1][line]
			for row: int in range(grid.size() - 1, 0, -1):
				grid[row][line] = grid[row - 1][line]
			grid[0][line] = last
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


func _copy(board: BoardModel) -> BoardModel:
	var result: BoardModel = BoardModel.new(board.get_width(), board.get_height())
	for row: int in board.get_height():
		for col: int in board.get_width():
			result.set_tile(col, row, board.get_tile(col, row))
	return result


func _tiles(board: BoardModel) -> Array[Tile]:
	var tiles: Array[Tile] = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			if board.get_tile(col, row) != null:
				tiles.append(board.get_tile(col, row))
	return tiles


func _cells(cells: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(cells)
	return result


func _view_is_still(game: Game) -> bool:
	if game.board_view._moved_line != BoardView.NO_LINE or not game.board_view.get_highlighted_cells().is_empty():
		return false
	for row: int in game.board.get_height():
		for col: int in game.board.get_width():
			var place: Vector2 = game.board_view.get_tile_view(
					Vector2i(col, row)).get_global_transform_with_canvas().origin
			if place.distance_to(game.board_view.cell_to_screen(Vector2i(col, row))) > 0.1:
				return false
	return true


func _gesture(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	_press(game, touch, cell)
	_move(game, touch, cell, cells)
	_release(game, touch, cell, cells)


func _press(game: Game, touch: bool, cell: Vector2i, index: int = 0) -> void:
	_button(touch, game.board_view.cell_to_screen(cell), true, index)


func _release(game: Game, touch: bool, cell: Vector2i, cells: Vector2, index: int = 0) -> void:
	_button(touch, game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size(), false, index)


func _button(touch: bool, position: Vector2, pressed: bool, index: int) -> void:
	if touch:
		var event: InputEventScreenTouch = InputEventScreenTouch.new()
		event.index = index
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)
	else:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)


func _move(game: Game, touch: bool, cell: Vector2i, cells: Vector2, index: int = 0) -> void:
	var position: Vector2 = game.board_view.cell_to_screen(cell) + cells * game.board_view.get_cell_size()
	if touch:
		var event: InputEventScreenDrag = InputEventScreenDrag.new()
		event.index = index
		event.position = position
		root.push_input(event, true)
	else:
		var event: InputEventMouseMotion = InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		event.position = position
		root.push_input(event, true)


## New apples from a list.
class ListGenerator extends BoardGenerator:
	var tiles: Array = []
	var frozen_now: bool = false
	var used: int = 0

	func create_random_tile(_available_colors: Array[Tile.AppleColor]) -> Tile:
		used += 1
		var tile: Tile = Tile.new(COLORS[tiles[(used - 1) % tiles.size()]])
		tile.frozen = frozen_now
		return tile


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
