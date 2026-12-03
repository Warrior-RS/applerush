extends SceneTree
## Run: godot --headless --path . --script res://tests/test_lime_super.gd
##
## Boards are drawn as text: color symbols, "*" after SUPER, "." for empty.

const CascadeBoard: GDScript = preload("res://tests/cascade_test_board.gd")
const NONE: Vector2i = BoardResolver.NO_CELL
const COLORS: Dictionary[String, Tile.AppleColor] = {
	"R": Tile.AppleColor.RED,
	"C": Tile.AppleColor.CYAN,
	"L": Tile.AppleColor.LIME,
	"G": Tile.AppleColor.GREEN,
	"B": Tile.AppleColor.BROWN,
	"E": Tile.AppleColor.BEIGE,
}

var _failures: int = 0
var _all_colors: Array[Tile.AppleColor] = []


func _initialize() -> void:
	_all_colors.assign(Tile.AppleColor.values().slice(0, 6))
	_run()


func _run() -> void:
	_test_creation()
	_test_no_creation()
	_test_position()
	_test_not_activated_at_once()
	_test_activation()
	_test_activation_and_creation()
	_test_gravity()
	_test_cascade()
	_test_random_boards()
	await _test_game_position()
	await _test_game_view()
	print("RESULT: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_creation() -> void:
	_expect("row of 4", ["L L L L", "C G C G"], NONE, ["L* . . .", "C G C G"])
	_expect("column of 4", ["L C", "L G", "L C", "L G"], NONE, ["L* C", ". G", ". C", ". G"])
	_expect("square", ["C L L", "G L L"], NONE, ["C L* .", "G . ."])
	_expect("L of 4", ["L C G", "L L L"], NONE, ["L* C G", ". . ."])
	_expect("5 give one SUPER", ["L L L L L", "C G C G C"], NONE, ["L* . . . .", "C G C G C"])
	_expect("6 give one SUPER", ["L L L", "L L L"], NONE, ["L* . .", ". . ."])
	_expect("two groups give two", ["L L L L", "C G C G", "L L L L"], NONE,
			["L* . . .", "C G C G", "L* . . ."])


func _test_no_creation() -> void:
	_expect("3 LIME are only removed", ["L L L", "C G C"], NONE, [". . .", "C G C"])
	_expect("L of 3 LIME is only removed", ["L C", "L L"], NONE, [". C", ". ."])
	for symbol: String in ["R", "C", "G", "B", "E"]:
		var row: String = " ".join(PackedStringArray([symbol, symbol, symbol, symbol, symbol]))
		_expect("5 %s give no SUPER" % symbol, [row, "L . L . L"], Vector2i(2, 0),
				[". . . . .", "L . L . L"])


func _test_position() -> void:
	_expect("dragged tile in the group", ["L L L L", "C G C G"], Vector2i(2, 0),
			[". . L* .", "C G C G"])
	_expect("dragged tile outside the group", ["L L L L", "C G C G"], Vector2i(2, 1),
			["L* . . .", "C G C G"])
	_expect("only its own group", ["L L L L", "C G C G", "L L L L"], Vector2i(3, 2),
			["L* . . .", "C G C G", ". . . L*"])
	_expect("top-left: row first, then column", ["G C L", "L L L"], NONE, ["G C L*", ". . ."])
	_expect("cascade ignores the dragged tile", ["L L L L", "C G C G"], Vector2i(2, 0),
			["L* . . .", "C G C G"], 1)


func _test_not_activated_at_once() -> void:
	var board: BoardModel = _board(["L L L L", "C G C G", "R B R B"])
	var kept: Array[Tile] = [board.get_tile(0, 1), board.get_tile(0, 2)]
	var resolver: BoardResolver = _resolver(["B", "R", "E"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(resolver.activated_supers.is_empty() and resolver.created_supers == [Vector2i(0, 0)],
			"a new SUPER is created, not used")
	resolver.refill()
	_check(not resolver.advance() and board.to_debug_string()
			== "L* B R E\nC G C G\nR B R B", "it stays on the board")
	_check([board.get_tile(0, 1), board.get_tile(0, 2)] == kept, "its column is not cleared")


func _test_activation() -> void:
	_expect("SUPER in a row of 3", ["B L* L L", "C G R E", "R C B G", "E B R C"], NONE,
			["B . . .", "C . R E", "R . B G", "E . R C"])
	_expect("SUPER at the end of the row", ["B L L L*", "C G R E", "R C B G"], NONE,
			["B . . .", "C G R .", "R C B ."])
	_expect("SUPER in a column of 3", ["B C R", "L L* G", "L R B", "E B C"], NONE,
			["B . R", ". . G", ". . B", "E . C"])
	_expect("two SUPER clear two columns", ["L* L L* B", "C G R E"], NONE, [". . . B", ". G . E"])
	_expect("SUPER of another column is not used", ["R R R C", "G L* C L"], NONE,
			[". . . C", "G L* C L"])
	_expect("SUPER outside the LIME group is not used", ["L L L C", "G B C G", "R C L* B"],
			NONE, [". . . C", "G B C G", "R C L* B"])
	_expect("a second SUPER in the column goes too", ["L* L L", "C G R", "L* B C", "G R B"], NONE,
			[". . .", ". G R", ". B C", ". R B"])
	_expect("a column clears a part of another group",
			["L* L L C", "G B C G", "R R R B", "E C B E"], NONE,
			[". . . C", ". B C G", ". . . B", ". C B E"])


## Both rules at once: an old SUPER works, and a group of 4+ gives a new one.
func _test_activation_and_creation() -> void:
	# 0.2: the only old SUPER of the group decides the cell.
	_expect("new SUPER in another column", ["L L* L L", "C G R E", "R C B G"], NONE,
			[". L* . .", "C . R E", "R . B G"])
	_expect("new SUPER in the place of the old one", ["L L* L L", "C G R E", "R C B G"],
			Vector2i(1, 0), [". L* . .", "C . R E", "R . B G"])
	_expect("new SUPER survives in the cleared column", ["C L* G", "R L B", "B L R", "G L C", "C E G"],
			Vector2i(1, 2), ["C L* G", "R . B", "B . R", "G . C", "C . G"])


func _test_gravity() -> void:
	var board: BoardModel = _board(["E C R", "B L* G", "L L C", "R B E", "C G B"])
	var left: Array[Tile] = [board.get_tile(0, 0), board.get_tile(0, 1)]
	var below: Array[Tile] = [board.get_tile(0, 3), board.get_tile(0, 4)]
	var right: Array[Tile] = []
	for row: int in 5:
		right.append(board.get_tile(2, row))
	var resolver: BoardResolver = _resolver(["G", "B", "R", "E", "R", "C"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	resolver.refill()
	_check([board.get_tile(0, 1), board.get_tile(0, 2)] == left
			and [board.get_tile(0, 3), board.get_tile(0, 4)] == below,
			"tiles beside the cleared column fall in order")
	var same: bool = true
	for row: int in 5:
		same = same and board.get_tile(2, row) == right[row]
	_check(same, "untouched column stays")
	_check("." not in board.to_debug_string(), "cleared column is filled again")

	board = _board(["C G C G", "L L L L", "R B R B", ". . . ."])
	resolver = _resolver(["R"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	resolver.apply_gravity(board)
	var new_super: Tile = board.get_tile(0, 2)
	_check(new_super != null and new_super.kind == Tile.TileKind.SUPER
			and new_super.color == Tile.AppleColor.LIME, "a new SUPER falls like any tile")


## The tiles that fall after the effect make R R R.
func _test_cascade() -> void:
	var board: BoardModel = _board(["E R R G", "L* L L C", "B G R E", "C B G B"])
	var resolver: BoardResolver = _resolver(["C", "E", "C", "B", "E", "B", "R", "B", "R"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(board.to_debug_string() == ". R R G\n. . . C\n. G R E\n. B G B", "SUPER clears column 0")
	resolver.refill()
	_check(resolver.advance() and resolver.cascade_step == 1
			and resolver.matches[0].color == Tile.AppleColor.RED
			and resolver.matches[0].size() == 3, "then R R R match as cascade 1")
	resolver.remove_matches()
	resolver.refill()
	_check(not resolver.advance() and board.to_debug_string()
			== "C R B G\nB E R C\nE G C E\nB B G B", "and the board becomes stable")

	# A SUPER made by the move is used by a later cascade.
	board = _board(["L L L L", "C G C G", "L L B R", "C G B E"])
	resolver = _resolver(["R", "B", "E", "G"])
	resolver.begin(board, _all_colors)
	resolver.remove_matches()
	_check(resolver.created_supers == [Vector2i(0, 0)], "the move creates a SUPER")
	board.set_tile(0, 1, null)
	resolver.refill()
	board.set_tile(1, 1, Tile.new(Tile.AppleColor.LIME))
	_check(resolver.advance(), "a later LIME group includes it")
	resolver.remove_matches()
	_check(resolver.activated_supers == [Vector2i(0, 1)] and board.get_tile(0, 3) == null,
			"then it works")


func _test_random_boards() -> void:
	var generator: BoardGenerator = BoardGenerator.new()
	generator.set_seed(8)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 8
	var resolver: BoardResolver = BoardResolver.new(generator)
	var created: int = 0
	var used: int = 0
	var wrong: int = 0
	for i: int in 20:
		var board: BoardModel = generator.generate(8, 6, _all_colors)
		for move: int in 25:
			var valid: Array = _valid_moves(board)
			if valid.is_empty():
				break
			var picked: Array = valid[rng.randi_range(0, valid.size() - 1)]
			MoveSystem.shift_line(board, picked[0], picked[1], picked[2])
			var more: bool = resolver.begin(board, _all_colors)
			while more:
				var supers: int = _supers(board)
				resolver.remove_matches()
				created += resolver.created_supers.size()
				used += resolver.activated_supers.size()
				for cell: Vector2i in resolver.created_supers:
					if board.get_tile(cell.x, cell.y).kind != Tile.TileKind.SUPER:
						wrong += 1
				if _supers(board) > supers + resolver.created_supers.size() - resolver.activated_supers.size():
					wrong += 1
				resolver.refill()
				more = resolver.advance()
			if not MatchFinder.find_matches(board).is_empty() or "." in board.to_debug_string():
				wrong += 1
	_check(wrong == 0 and created > 0 and used > 0,
			"random play (%d SUPER created, %d used)" % [created, used])


func _test_game_position() -> void:
	var game: Game = await _create_game()
	for touch: bool in [false, true]:
		var name: String = "touch" if touch else "mouse"
		game.show_board(_board(["L L C L", "R G L B", "C E B R"]))
		_drag(game, touch, Vector2i(2, 1), Vector2(0, -1))
		_check(_super_cells(game.board) == [Vector2i(2, 0)], name + ": SUPER where the drag tile is")
		game.show_board(_board(["L L C L", "R G L B", "C E B R"]))
		_drag(game, touch, Vector2i(2, 2), Vector2(0, -1))
		_check(_super_cells(game.board) == [Vector2i(0, 0)],
				name + ": top-left if the drag tile is not in the group")
		game.show_board(_board(["C L L G", "L B R L", "E G C R"]))
		_drag(game, touch, Vector2i(3, 1), Vector2(2, 0))
		_check(_super_cells(game.board) == [Vector2i(1, 1)],
				name + ": drag tile that went through the edge")
	game.free()


func _test_game_view() -> void:
	var game: Game = await _create_game()
	game.show_board(_board(["L L C L", "R G L B", "C E B R"]))
	_drag(game, false, Vector2i(2, 1), Vector2(0, -1))
	var tile_view: TileView = game.board_view.get_tile_view(Vector2i(2, 0))
	_check(tile_view != null and tile_view.kind == Tile.TileKind.SUPER
			and tile_view.color == Tile.AppleColor.LIME, "view shows the new SUPER")
	await _wait_ready(game)
	_check(_view_matches(game), "view matches after the loop")

	game.show_board(_board(["B G L* R", "L L C E", "R B G C", "C E B G"]))
	_drag(game, false, Vector2i(2, 0), Vector2(0, 1))
	_check(_column_is_empty(game.board, 2) and game.board_view.get_tile_view(Vector2i(2, 3)) == null,
			"a moved SUPER clears the column it is in")
	await _wait_ready(game)
	_check(_view_matches(game) and "." not in game.board.to_debug_string()
			and MatchFinder.find_matches(game.board).is_empty(), "then the board is full and stable")
	game.free()


func _create_game() -> Game:
	var game: Game = load("res://scenes/main.tscn").instantiate()
	# 0.3.6: Level 1 has no SUPER any more (owner's decision); the SUPER rules are tested on
	# the level of Prototype 0.1, given here in its old format.
	game.level = LevelConfig.parse('{"id": 1, "mode": "prototype", "width": 8, "height": 6, "colors": ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE"], "supers_enabled": ["LIME"], "target_score": 1000}', "level of 0.1")
	root.add_child(game)
	await process_frame
	await process_frame
	game.board_view.snap_duration = 0.0
	game.board_view.set_resolve_durations(0.0)
	game.score_system.target_score = 1000000
	game.cascade_diagnostics = false
	return game


func _drag(game: Game, touch: bool, cell: Vector2i, cells: Vector2) -> void:
	var from: Vector2 = game.board_view.cell_to_screen(cell)
	var to: Vector2 = from + cells * game.board_view.get_cell_size()
	for phase: int in 3:
		var event: InputEvent
		if phase == 1:
			event = InputEventScreenDrag.new() if touch else InputEventMouseMotion.new()
		elif touch:
			event = InputEventScreenTouch.new()
			event.pressed = phase == 0
		else:
			event = InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = phase == 0
		event.position = from if phase == 0 else to
		root.push_input(event, true)


func _wait_ready(game: Game) -> void:
	var started: int = Time.get_ticks_msec()
	while game.is_resolving() and Time.get_ticks_msec() - started < 8000:
		await process_frame


func _view_matches(game: Game) -> bool:
	for row: int in game.board.get_height():
		for col: int in game.board.get_width():
			var tile: Tile = game.board.get_tile(col, row)
			var tile_view: TileView = game.board_view.get_tile_view(Vector2i(col, row))
			if tile == null or tile_view == null:
				return false
			if tile_view.color != tile.color or tile_view.kind != tile.kind:
				return false
	return true


## The board right after the removal of one step.
func _expect(label: String, rows: Array, drag_cell: Vector2i, expected: Array, step: int = 0) -> void:
	var board: BoardModel = _board(rows)
	var resolver: BoardResolver = _resolver(["R"])
	resolver.begin(board, _all_colors, drag_cell)
	resolver.cascade_step = step
	resolver.remove_matches()
	var ok: bool = board.to_debug_string() == "\n".join(PackedStringArray(expected))
	_check(ok, label)
	if not ok:
		print(board.to_debug_string())


func _resolver(spawn: Array[String]) -> BoardResolver:
	return BoardResolver.new(CascadeBoard.ScriptedGenerator.new(spawn))


func _valid_moves(board: BoardModel) -> Array:
	var moves: Array = []
	for axis: MoveSystem.Axis in MoveSystem.Axis.values():
		var horizontal: bool = axis == MoveSystem.Axis.HORIZONTAL
		for line: int in (board.get_height() if horizontal else board.get_width()):
			for offset: int in range(1, board.get_width() if horizontal else board.get_height()):
				if not MoveSystem.find_matches_after_shift(board, axis, line, offset).is_empty():
					moves.append([axis, line, offset])
	return moves


func _super_cells(board: BoardModel) -> Array:
	var cells: Array = []
	for row: int in board.get_height():
		for col: int in board.get_width():
			var tile: Tile = board.get_tile(col, row)
			if tile != null and tile.kind == Tile.TileKind.SUPER:
				cells.append(Vector2i(col, row))
	return cells


func _supers(board: BoardModel) -> int:
	return _super_cells(board).size()


func _column_is_empty(board: BoardModel, col: int) -> bool:
	for row: int in board.get_height():
		if board.get_tile(col, row) != null:
			return false
	return true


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


func _check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
